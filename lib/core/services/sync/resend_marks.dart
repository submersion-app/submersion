import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_mark_status.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';

/// Marks the rows [recordIds] of [entityType] for sending once more, although
/// nothing about them changed here: each took the place of a row whose
/// deletion this device passes on, and has to reach every device that the
/// deletion reaches. By itself a device passes on only what is newer than
/// all it has published.
///
/// Call it in the transaction that logs the deletion, which must not outlive
/// the mark. The rows keep their clocks, or with [newClock] get a new one
/// from [settleResendMarks]: one given at once would outrank a removal the
/// pull has yet to read.
///
/// A row with an open conflict keeps that. So does one edited here and not
/// published yet, which is sent anyway.
Future<void> markForResend(
  AppDatabase db,
  String entityType,
  Iterable<String> recordIds, {
  bool newClock = false,
}) => _write(
  db,
  [
    for (final id in recordIds.toSet())
      _mark(
        '${entityType}_$id',
        entityType,
        id,
        newClock ? SyncMarkStatus.restamp : SyncMarkStatus.resend,
      ),
  ],
  unless: [
    SyncMarkStatus.conflict,
    if (!newClock) ...[SyncMarkStatus.pending, SyncMarkStatus.restamp],
  ],
);

/// Marks the row that has the values [key], in the order of its table's key
/// columns, for sending once more ([markForResend]) as soon as this device
/// has it: a peer's deletion removed or refused [deletedId], which stood for
/// the same thing, and the row that took its place may still be on its way.
Future<void> awaitReplacement(
  AppDatabase db,
  String entityType, {
  required String deletedId,
  required List<Object?> key,
}) => _write(db, [
  _mark(
    // Beside a mark of the row itself, not in its place.
    '${SyncMarkStatus.awaited}_${entityType}_$deletedId',
    entityType,
    deletedId,
    SyncMarkStatus.awaited,
    data: jsonEncode(key),
  ),
], unless: const []);

/// Makes the marks a pull left ready for the next publish: the rows that need
/// a new clock get it, and those another device's deletion waits for are
/// marked if they have come. Call it when the pull is over, never within one.
///
/// [keyOf] names the table of an entity and its key columns.
Future<void> settleResendMarks(
  AppDatabase db,
  SyncRepository sync, {
  required ({String table, List<String> columns})? Function(String entityType)
  keyOf,
}) async {
  final open =
      await (db.select(db.syncRecords)..where(
            (t) => t.syncStatus.isIn(const [
              SyncMarkStatus.restamp,
              SyncMarkStatus.awaited,
            ]),
          ))
          .get();
  if (open.isEmpty) return;
  await db.transaction(() async {
    for (final MapEntry(key: entityType, value: marks)
        in open.groupListsBy((mark) => mark.entityType).entries) {
      final stamp = [
        for (final mark in marks)
          if (mark.syncStatus == SyncMarkStatus.restamp) mark.recordId,
      ];
      await sync.markRecordsPending(
        entityType: entityType,
        recordIds: stamp,
        localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      // Stamped, but still not an edit made here.
      for (final chunk in stamp.slices(_chunkSize)) {
        await (db.update(db.syncRecords)..where(
              (t) => t.id.isIn([for (final id in chunk) '${entityType}_$id']),
            ))
            .write(
              const SyncRecordsCompanion(
                syncStatus: Value(SyncMarkStatus.resend),
              ),
            );
      }
      if (stamp.length == marks.length) continue;
      if (keyOf(entityType) case final key?) {
        await _settleAwaited(db, entityType, key.table, key.columns);
      }
    }
  });
}

/// Forgets every row a deletion waits for: for a device that publishes
/// nothing, and so never passes one on.
Future<void> clearAwaitedReplacements(AppDatabase db) => (db.delete(
  db.syncRecords,
)..where((t) => t.syncStatus.equals(SyncMarkStatus.awaited))).go();

Future<void> _settleAwaited(
  AppDatabase db,
  String entityType,
  String table,
  List<String> columns,
) async {
  final sameKey = [
    for (final (i, column) in columns.indexed)
      "row.$column = json_extract(mark.conflict_data, '\$[$i]')",
  ].join(' AND ');
  final arrived = await db
      .customSelect(
        'SELECT row.id AS row_id, mark.id AS mark_id '
        'FROM sync_records mark JOIN $table row ON $sameKey '
        'WHERE mark.entity_type = ? AND mark.sync_status = ?',
        variables: [
          Variable.withString(entityType),
          Variable.withString(SyncMarkStatus.awaited),
        ],
      )
      .get();
  await markForResend(db, entityType, [
    for (final row in arrived) row.read<String>('row_id'),
  ]);
  for (final chunk in arrived.slices(_chunkSize)) {
    await (db.delete(db.syncRecords)..where(
          (t) => t.id.isIn([for (final row in chunk) row.read('mark_id')]),
        ))
        .go();
  }
}

/// The values of [columns] in [record], a row as the sync payload has it.
List<Object?> keyValuesOf(List<String> columns, Map<String, dynamic> record) =>
    [for (final column in columns) record[wireKeyOf(column)]];

/// The key the sync payload has the values of [column] under.
String wireKeyOf(String column) => column.replaceAllMapped(
  RegExp('_([a-z])'),
  (match) => match[1]!.toUpperCase(),
);

/// Bound values per statement, under SQLite's limit.
const _chunkSize = 400;

SyncRecordsCompanion _mark(
  String id,
  String entityType,
  String recordId,
  String status, {
  String? data,
}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  return SyncRecordsCompanion.insert(
    id: id,
    entityType: entityType,
    recordId: recordId,
    localUpdatedAt: now,
    syncStatus: Value(status),
    conflictData: Value(data),
    createdAt: now,
    updatedAt: now,
  );
}

/// Writes [marks], each in place of the one its row has [unless] that is one
/// of these.
Future<void> _write(
  AppDatabase db,
  List<SyncRecordsCompanion> marks, {
  required List<String> unless,
}) async {
  if (marks.isEmpty) return;
  await db.batch(
    (batch) => batch.insertAll(
      db.syncRecords,
      marks,
      onConflict: DoUpdate<$SyncRecordsTable, SyncRecord>.withExcluded(
        (old, excluded) => SyncRecordsCompanion.custom(
          syncStatus: excluded.syncStatus,
          conflictData: excluded.conflictData,
          updatedAt: excluded.updatedAt,
        ),
        where: (old, _) => old.syncStatus.isNotIn(unless),
      ),
    ),
  );
}
