import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/event_scope_tombstone.dart'
    show tryParseHlc;

/// The columns only one row may have, by sync entity, for the synced tables
/// whose rows have random ids, their own clock and values a diver edits:
/// two devices apart can each write one, under two ids (issue #6125). The first
/// column names the row's parent.
///
/// A plain link has no values to keep and is settled by `applySettlingLinks`
/// instead.
const Map<String, List<String>> settledRowKeys = {
  'equipmentComponents': ['parent_equipment_id', 'component_equipment_id'],
  'equipmentAttributes': ['equipment_id', 'attr_key', 'is_custom'],
};

/// A row as the sync payload carries it.
typedef _Row = Map<String, dynamic>;

/// Writes incoming rows of one of [settledRowKeys] with [write], settling
/// rows that mean the same thing under two ids on ONE: the lower id, as every
/// settled table keeps, with the values and the clock of the row saved last.
///
/// Every device decides from the same rows, so all of them end with the same
/// one. The clock is kept, not renewed: a renewed one would beat an edit
/// another device made to the row and has not sent yet. The kept row is
/// marked for sync at once when its published copy may be missing or older,
/// and is noted in [replaced] in any case.
///
/// Every id dropped is logged as deleted, dated with the clock of the values
/// it had. A later edit under that id, from a device that has not settled
/// yet, thus still arrives and is settled in turn.
Future<void> applySettlingRows(
  AppDatabase db,
  SyncRepository sync,
  String entityType,
  List<Map<String, dynamic>> records, {
  required TableInfo<Table, dynamic> table,
  required ReplacedRows replaced,
  required Future<void> Function(List<Map<String, dynamic>> rows) write,
}) async {
  final columns = settledRowKeys[entityType]!;
  String keyOf(_Row row) => _keyOf(columns, row);

  final incoming = {for (final row in records) _idOf(row): row};
  final local = await _localRows(db, table, columns.first, incoming.values);
  // As the table stands once the incoming rows replace their own ids, which
  // may have moved to another key: two parts can swap places.
  final byKey = {...local, ...incoming}.values.groupListsBy(keyOf);

  final writes = <_Row>[];
  final dropped = <_Row>[];
  final toSend = <_Row>[];
  for (final rows in byKey.values) {
    if (!rows.any((row) => incoming.containsKey(row['id']))) continue;
    final newest = rows.reduce(_newerOf);
    final kept = minBy(rows, _idOf)!;
    final settled = {...newest, 'id': kept['id']};
    writes.add(settled);
    if (rows.length == 1) continue;
    replaced.add(entityType, settled);
    dropped.addAll(rows.where((row) => row['id'] != kept['id']));
    final neverPublished =
        kept['hlc'] == null && !incoming.containsKey(kept['id']);
    if (neverPublished || newest['id'] != kept['id']) toSend.add(settled);
  }

  // Gone before the writes, which only give way to a row with their own id.
  final leaving = {
    ...dropped.map(_idOf),
    for (final row in incoming.values)
      if (local[row['id']] case final before? when keyOf(before) != keyOf(row))
        _idOf(row),
  };

  await db.transaction(() async {
    for (final chunk in leaving.slices(_chunkSize)) {
      await db.customUpdate(
        'DELETE FROM ${table.actualTableName} '
        'WHERE id IN (${_marks(chunk.length)})',
        variables: [for (final id in chunk) Variable.withString(id)],
        updates: {table},
        updateKind: UpdateKind.delete,
      );
    }
    await write(writes);
    for (final row in dropped) {
      final clock = row['hlc'] as String?;
      await sync.logDeletion(
        entityType: entityType,
        recordId: _idOf(row),
        relayed: clock != null,
        originHlc: clock,
      );
      // An edit of the dropped id may have met its deletion first.
      await sync.clearConflict(entityType: entityType, recordId: _idOf(row));
    }
    for (final row in toSend) {
      await sync.markRecordPending(
        entityType: entityType,
        recordId: _idOf(row),
        localUpdatedAt: row['updatedAt'] as int,
        stampClock: row['hlc'] == null,
      );
    }
  });
}

/// The rows that lost one of their ids in this device's pull, as
/// `ReplacedLinks` keeps them for plain links: whoever passes the deletion of
/// an id on passes the row that took its place on too, since a device may
/// read the one and not the other. By itself a device passes on only a row
/// newer than all it has published.
class ReplacedRows {
  final _rows = <String, Map<String, _Row>>{};

  /// Notes what [record] stands for, if [entityType] is one of
  /// [settledRowKeys].
  void add(String entityType, Map<String, dynamic> record) {
    final columns = settledRowKeys[entityType];
    if (columns == null) return;
    (_rows[entityType] ??= {})[_keyOf(columns, record)] = record;
  }

  void clear() => _rows.clear();

  /// Marks every noted row that still stands for sync under the clock it has,
  /// and forgets them all. Call it after a pull: a row marked before that
  /// ignores a removal the pull has yet to read.
  Future<void> resend(
    AppDatabase db,
    SyncRepository sync, {
    required String? Function(String entityType) tableOf,
  }) async {
    final noted = {..._rows};
    _rows.clear();
    for (final MapEntry(key: entityType, value: rows) in noted.entries) {
      final columns = settledRowKeys[entityType]!;
      final name = tableOf(entityType);
      final table = db.allTables.firstWhereOrNull(
        (table) => table.actualTableName == name,
      );
      if (table == null) continue;
      final held = await _localRows(db, table, columns.first, rows.values);
      await sync.markRecordsPending(
        entityType: entityType,
        recordIds: [
          for (final row in held.values)
            if (rows.containsKey(_keyOf(columns, row))) _idOf(row),
        ],
        localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
        stampClock: false,
      );
    }
  }
}

/// Bound values per statement, under SQLite's limit.
const _chunkSize = 400;

/// The local rows under the parents of [incoming] or with their ids, by id.
Future<Map<String, _Row>> _localRows(
  AppDatabase db,
  TableInfo<Table, dynamic> table,
  String parentColumn,
  Iterable<_Row> incoming,
) async {
  final found = <String, _Row>{};
  for (final (column, values) in [
    (parentColumn, {for (final r in incoming) r[_wireKey(parentColumn)]}),
    ('id', {for (final r in incoming) r['id']}),
  ]) {
    for (final chunk in values.whereType<String>().slices(_chunkSize)) {
      final rows = await db
          .customSelect(
            'SELECT * FROM ${table.actualTableName} '
            'WHERE $column IN (${_marks(chunk.length)})',
            variables: [for (final v in chunk) Variable.withString(v)],
          )
          .get();
      for (final row in rows) {
        final data = await table.map(row.data);
        if (data is DataClass) found[row.read<String>('id')] = data.toJson();
      }
    }
  }
  return found;
}

/// The row saved last. The clock decides, as it does between two copies of
/// one row; a row with a clock beats one without. Without clocks updatedAt
/// decides, and on a full tie the lower id, so every device agrees.
_Row _newerOf(_Row a, _Row b) {
  final clockA = tryParseHlc(a['hlc'] as String?);
  final clockB = tryParseHlc(b['hlc'] as String?);
  if ((clockA == null) != (clockB == null)) return clockA != null ? a : b;
  if (clockA != null && clockB != null) {
    final byClock = clockA.compareTo(clockB);
    if (byClock != 0) return byClock > 0 ? a : b;
  }
  final byTime = (a['updatedAt'] as int).compareTo(b['updatedAt'] as int);
  if (byTime != 0) return byTime > 0 ? a : b;
  return _idOf(a).compareTo(_idOf(b)) <= 0 ? a : b;
}

/// The values of [columns] in [row], as one key.
String _keyOf(List<String> columns, _Row row) =>
    [for (final column in columns) row[_wireKey(column)]].join('\n');

String _idOf(_Row row) => row['id'] as String;

String _marks(int count) => List.filled(count, '?').join(', ');

String _wireKey(String column) => column.replaceAllMapped(
  RegExp('_([a-z])'),
  (match) => match[1]!.toUpperCase(),
);
