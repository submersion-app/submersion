import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/database/change_log/change_log_policy.dart';
import 'package:submersion/core/database/change_log/change_log_trigger_sql.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/change_log/record_edit_label.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_event.dart';

/// Manual saves on one record this close together are one entry.
const Duration kChangeLogManualGroupWindow = Duration(seconds: 5);

/// How many unsettled events a pass reads at a time.
const int _readChunk = 50;

/// Turns raw trigger events into the operations the diver sees (issue
/// #3922). Runs on its own, never inside a save, so a failure here cannot
/// affect one; unsettled events are simply tried again.
class ChangeLogSettler {
  ChangeLogSettler(this._db)
    : _specs = {for (final spec in changeLogSpecsFor(_db)) spec.table: spec};

  final AppDatabase _db;
  final Map<String, ChangeLogTableSpec> _specs;

  /// Settles up to [batch] events, oldest first, and returns how many.
  ///
  /// With a [budget], the pass also ends after the first event that finds
  /// it spent, and settles at least one. A pass is one transaction, and
  /// nothing else reaches the database until it commits: in a browser
  /// drawing without a GPU each statement waited about a frame, and a full
  /// batch held the database for minutes (#4186).
  Future<int> settle({int batch = 500, Duration? budget}) async {
    final settled = await _db.transaction(
      () => _SettlePass(_db, _specs).run(batch, budget),
    );
    if (settled > 0) {
      _db.notifyUpdates({
        TableUpdate.onTable(_db.changeLogOperations, kind: UpdateKind.update),
      });
    }
    return settled;
  }
}

/// What an operation records about the one record it is about.
typedef _RootFacts = ({String? table, String? id, String? label, int? ordinal});

const _RootFacts _noRoot = (table: null, id: null, label: null, ordinal: null);

/// What became of an insert that may be the second half of a replace.
enum _Fold { notAReplace, changed, nothingChanged }

class _Event {
  _Event(Map<String, Object?> row)
    : id = row['id']! as int,
      operationId = row['operation_id'] as String?,
      table = row['table_name']! as String,
      recordId = row['record_id']! as String,
      action = row['action']! as String,
      changedAt = row['changed_at']! as int;

  final int id;
  final String? operationId;
  final String table;
  final String recordId;
  final String action;
  final int changedAt;
}

/// An operation while it is being settled. Written back when the pass ends.
class _Operation {
  const _Operation({
    required this.id,
    required this.source,
    required this.label,
    required this.diverId,
    required this.root,
    required this.startedAt,
    required this.endedAt,
    required this.hasEvents,
    this.pinned,
  });

  _Operation.fromRow(Map<String, Object?> row, {ChangeLogRoot? pinned})
    : this(
        id: row['id']! as String,
        source: row['source']! as String,
        label: row['label'] as String?,
        diverId: row['diver_id'] as String?,
        root: (
          table: row['root_table'] as String?,
          id: row['root_id'] as String?,
          label: row['root_label'] as String?,
          ordinal: row['root_ordinal'] as int?,
        ),
        startedAt: row['started_at']! as int,
        endedAt: row['ended_at']! as int,
        hasEvents: (row['event_count']! as int) > 0,
        pinned: pinned,
      );

  final String id;
  final String source;
  final String? label;
  final String? diverId;
  final _RootFacts root;
  final int startedAt;
  final int endedAt;

  /// False until the first event, which is what tells "no root yet" from
  /// "touched several roots", both of which leave [root] empty.
  final bool hasEvents;

  /// The record this operation is about whatever else it touches (issue
  /// #4527): an editing sitting's record, and that of the sitting a revert
  /// undoes. Null for every other operation, whose root is the one record
  /// all its events share, if any.
  final ChangeLogRoot? pinned;

  /// A save with no scope. A labelled bulk action is manual too, but it is
  /// over when it ends, so the next save does not join it.
  bool get isPlainSave =>
      source == ChangeLogSource.manual.name && label == null;

  bool hasRoot(ChangeLogRoot other) =>
      root.table == other.table && root.id == other.id;

  _Operation copyWith({
    String? diverId,
    _RootFacts? root,
    int? startedAt,
    int? endedAt,
    bool? hasEvents,
  }) => _Operation(
    id: id,
    source: source,
    label: label,
    diverId: diverId ?? this.diverId,
    root: root ?? this.root,
    startedAt: startedAt ?? this.startedAt,
    endedAt: endedAt ?? this.endedAt,
    hasEvents: hasEvents ?? this.hasEvents,
    pinned: pinned,
  );
}

class _SettlePass {
  _SettlePass(this._db, this._specs);

  final AppDatabase _db;
  final Map<String, ChangeLogTableSpec> _specs;

  final _operations = <String, _Operation>{};

  /// The pinned record of each operation read for its pin alone (the one a
  /// revert undoes, up the chain), by id. Kept apart from [_operations],
  /// which are written back when the pass ends, though nothing about these
  /// changed.
  final _pins = <String, ChangeLogRoot?>{};

  /// The newest plain save of each root, by operation id.
  final _latestManual = <ChangeLogRoot, String>{};
  final _columns = <String, Object?>{};

  /// Events are read [_readChunk] at a time: a pass a budget ends early
  /// would otherwise read a whole batch to settle one or two.
  Future<int> run(int batch, Duration? budget) async {
    final clock = Stopwatch()..start();
    var settled = 0;
    var spent = false;
    while (!spent && settled < batch) {
      final rows = await _db
          .customSelect(
            'SELECT * FROM change_log_events WHERE settled = 0 '
            'ORDER BY id LIMIT ?',
            variables: [
              Variable.withInt(math.min(_readChunk, batch - settled)),
            ],
          )
          .get();
      for (final row in rows) {
        await _settle(_Event(row.data));
        settled++;
        spent = budget != null && clock.elapsed >= budget;
        if (spent) break;
      }
      if (rows.length < _readChunk) break;
    }
    await _writeOperations();
    await _deleteEmptyOperations();
    return settled;
  }

  Future<void> _settle(_Event event) async {
    final root = await _rootOf(event);

    // Machine rows are kept only to bring back a deleted record. While the
    // record lives, a sweep replacing them is nothing the diver did. An
    // operation that asked for its machine rows (changeLogOptInUpdateTables)
    // is the exception: its revert needs every one, including a series it
    // deleted with no owning source or tank gone (a legacy row with no
    // source_id), and an update's trigger fires only inside such an
    // operation anyway.
    if (changeLogTables[event.table] == ChangeLogClass.deleteCopyOnly &&
        event.action != 'U' &&
        (!await _optedInMachineRows(event) || await _putBack(event)) &&
        await _exists(root) &&
        !await _machineOwnerGone(event)) {
      await _deleteEvents([event.id]);
      return;
    }

    final owner = await _ownerOf(root);
    final operation = await _operationFor(event, root, owner);

    if (event.action == 'I') {
      switch (await _foldReplace(event, operation)) {
        case _Fold.notAReplace:
          break;
        case _Fold.changed:
          await _note(operation.id, event, root, owner);
          return;
        case _Fold.nothingChanged:
          await _forgetRootIfEmpty(operation.id);
          return;
      }
    }
    if (event.action == 'D' && await _cancelInsert(event, operation)) {
      await _forgetRootIfEmpty(operation.id);
      return;
    }

    await _db.customStatement(
      'UPDATE change_log_events SET operation_id = ?, settled = 1, '
      'root_table = ?, root_id = ? WHERE id = ?',
      [operation.id, root.table, root.id, event.id],
    );
    await _note(operation.id, event, root, owner);
  }

  /// Adds [event] to the in-memory operation [operationId].
  Future<void> _note(
    String operationId,
    _Event event,
    ChangeLogRoot root,
    String? owner,
  ) async {
    final operation = _operations[operationId]!;
    final first = !operation.hasEvents;
    // A pinned operation is about its record whichever record this event
    // changed, so it takes that record's name and owner.
    final pinned = operation.pinned;
    final about = pinned ?? root;
    final label = first ? await _labelOf(about) : null;
    final later = event.changedAt > operation.endedAt || operation.isPlainSave;
    _operations[operationId] = operation.copyWith(
      diverId: await _scopeOwnerOf(operation) ?? owner,
      root: first
          ? (
              table: about.table,
              id: about.id,
              label: label?.label,
              ordinal: label?.ordinal,
            )
          : (pinned != null || operation.hasRoot(root) ? null : _noRoot),
      startedAt: first ? event.changedAt : null,
      endedAt: later ? event.changedAt : null,
      hasEvents: true,
    );
    if (operation.isPlainSave) _latestManual[root] = operationId;
  }

  /// When the only record an operation had so far cancelled out, the next
  /// one is its first. Unsettled events do not count: a scope's carry its id
  /// from the trigger, and the next one is what this makes room for.
  Future<void> _forgetRootIfEmpty(String operationId) async {
    final remaining = await _db
        .customSelect(
          'SELECT 1 FROM change_log_events WHERE operation_id = ? '
          'AND settled = 1 LIMIT 1',
          variables: [Variable.withString(operationId)],
        )
        .getSingleOrNull();
    if (remaining != null) return;
    _operations[operationId] = _operations[operationId]!.copyWith(
      root: _noRoot,
      hasEvents: false,
    );
  }

  /// The operation [event] belongs to, by its scope or by the manual window.
  Future<_Operation> _operationFor(
    _Event event,
    ChangeLogRoot root,
    String? owner,
  ) async {
    final scopeId = event.operationId;
    if (scopeId != null) {
      final scope = await _loadOperation(scopeId);
      if (scope != null) return _forOwner(scope, owner);
    }

    final latestId = _latestManual[root];
    final latest = latestId == null
        ? await _loadLatestManual(root)
        : _operations[latestId];
    if (latest != null) {
      final gap = event.changedAt - latest.endedAt;
      if (gap >= 0 && gap <= kChangeLogManualGroupWindow.inMilliseconds) {
        return latest;
      }
    }
    return _createManual(event);
  }

  /// A feed shows one diver's entries, so a scope that touched two divers'
  /// records, as a sync pull can, is filed as one operation each.
  ///
  /// A pinned scope is the exception: a sitting is one entry about its
  /// record, listed and reverted whole, whoever owns the other records it
  /// wrote (issue #4527). The owner of such a record sees that record's rows
  /// of it (`ChangeLogRepository.getFeed`).
  Future<_Operation> _forOwner(_Operation scope, String? owner) async {
    if (scope.pinned != null) return scope;
    final scopeOwner = scope.diverId;
    if (owner == null || scopeOwner == null || scopeOwner == owner) {
      return scope;
    }
    final id = '${scope.id}:$owner';
    final existing = await _loadOperation(id);
    if (existing != null) return existing;

    await _db.customStatement(
      'INSERT INTO change_log_operations (id, source, label, device_id, '
      'diver_id, started_at, ended_at, closed, revert_of_id) '
      'SELECT ?, source, label, device_id, ?, started_at, ended_at, 1, '
      'revert_of_id FROM change_log_operations WHERE id = ?',
      [id, owner, scope.id],
    );
    return (await _loadOperation(id))!;
  }

  /// Who [operation] belongs to: its owner so far, or before its first event
  /// the owner of the record it is pinned to, if any.
  Future<String?> _scopeOwnerOf(_Operation operation) async {
    final pinned = operation.pinned;
    return operation.diverId ??
        (pinned == null ? null : await _ownerOf(pinned));
  }

  Future<_Operation?> _loadOperation(String id) async {
    final cached = _operations[id];
    if (cached != null) return cached;
    final row = await _db
        .customSelect(
          'SELECT * FROM change_log_operations WHERE id = ?',
          variables: [Variable.withString(id)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    final pinned = await _pinnedRootOf(row.data);
    return _operations[id] = _Operation.fromRow(row.data, pinned: pinned);
  }

  /// The record an operation row is about whatever else it touches: the
  /// record a diver's editing sitting names in its label, or for a revert
  /// the pinned record of the operation it reverts, up the chain. Null for a
  /// part split off for another owner, which only an unpinned scope makes
  /// ([_forOwner]) and which is about that owner's record, and for every
  /// other operation. An agent's label is its
  /// own free text, so one that happens to read like a sitting's pins
  /// nothing.
  Future<ChangeLogRoot?> _pinnedRootOf(Map<String, Object?> row) async {
    if ((row['id']! as String).contains(':')) return null;
    final revertOf = row['revert_of_id'] as String?;
    if (revertOf != null) return _pinOf(revertOf);
    final label = row['label'] as String?;
    if (label == null || row['source'] != ChangeLogSource.manual.name) {
      return null;
    }
    final edit = RecordEditLabel.decode(label);
    final id = edit?.id;
    return edit == null || id == null ? null : (table: edit.table, id: id);
  }

  /// The pinned record of the operation [id], read without loading it into
  /// [_operations].
  Future<ChangeLogRoot?> _pinOf(String id) async {
    final loaded = _operations[id];
    if (loaded != null) return loaded.pinned;
    if (_pins.containsKey(id)) return _pins[id];
    final row = await _db
        .customSelect(
          'SELECT id, source, label, revert_of_id FROM change_log_operations '
          'WHERE id = ?',
          variables: [Variable.withString(id)],
        )
        .getSingleOrNull();
    return _pins[id] = row == null ? null : await _pinnedRootOf(row.data);
  }

  Future<_Operation?> _loadLatestManual(ChangeLogRoot root) async {
    final row = await _db
        .customSelect(
          'SELECT * FROM change_log_operations WHERE source = ? '
          'AND label IS NULL AND root_table = ? AND root_id = ? '
          'ORDER BY last_event_id DESC LIMIT 1',
          variables: [
            Variable.withString(ChangeLogSource.manual.name),
            Variable.withString(root.table),
            Variable.withString(root.id),
          ],
        )
        .getSingleOrNull();
    if (row == null) return null;
    final id = row.data['id']! as String;
    return _operations[id] ??= _Operation.fromRow(row.data);
  }

  Future<_Operation> _createManual(_Event event) async {
    final id = const Uuid().v4();
    await _db
        .into(_db.changeLogOperations)
        .insert(
          ChangeLogOperationsCompanion.insert(
            id: id,
            source: ChangeLogSource.manual.name,
            startedAt: event.changedAt,
            endedAt: event.changedAt,
            closed: const Value(true),
          ),
        );
    return (await _loadOperation(id))!;
  }

  /// With recursive triggers on, `INSERT OR REPLACE` arrives as a delete and
  /// an insert. When [event] is that insert, turns the pair into one update
  /// of the columns that really differ, or into nothing. The insert's values
  /// come from the live row, since an insert event carries none. It is not a
  /// replace when this is a real insert, or the row has since gone, in which
  /// case the later delete cancels it.
  Future<_Fold> _foldReplace(_Event event, _Operation operation) async {
    final delete = await _db
        .customSelect(
          'SELECT id FROM change_log_events WHERE operation_id = ? '
          "AND table_name = ? AND record_id = ? AND action = 'D' AND id < ? "
          'ORDER BY id DESC LIMIT 1',
          variables: [
            Variable.withString(operation.id),
            Variable.withString(event.table),
            Variable.withString(event.recordId),
            Variable.withInt(event.id),
          ],
        )
        .getSingleOrNull();
    if (delete == null) return _Fold.notAReplace;
    final deleteId = delete.read<int>('id');

    final spec = _specs[event.table];
    if (spec == null) return _Fold.notAReplace;
    final match = changeLogKeyMatch(spec, event.recordId);
    final live = await _db
        .customSelect(
          'SELECT * FROM "${spec.table}" WHERE ${match.where}',
          variables: match.variables,
        )
        .getSingleOrNull();
    if (live == null) return _Fold.notAReplace;

    final copy = await _db
        .customSelect(
          'SELECT column_name, old_value FROM change_log_fields '
          'WHERE event_id = ?',
          variables: [Variable.withInt(deleteId)],
        )
        .get();
    final old = {
      for (final row in copy)
        row.data['column_name']! as String: row.data['old_value'],
    };

    final ignored = changeLogIgnoredColumns(spec.table);
    final changes = [
      for (final column in spec.columns)
        if (!ignored.contains(column) &&
            !const DeepCollectionEquality().equals(
              old[column],
              live.data[column],
            ))
          (column, old[column], live.data[column]),
    ];

    await _deleteEvents([deleteId]);
    if (changes.isEmpty) {
      await _deleteEvents([event.id]);
      return _Fold.nothingChanged;
    }
    for (final (column, before, after) in changes) {
      await _db.customStatement(
        'INSERT INTO change_log_fields '
        '(event_id, column_name, old_value, new_value) VALUES (?, ?, ?, ?)',
        [event.id, column, before, after],
      );
    }
    final root = await _rootOf(event);
    await _db.customStatement(
      "UPDATE change_log_events SET action = 'U', operation_id = ?, "
      'settled = 1, root_table = ?, root_id = ? WHERE id = ?',
      [operation.id, root.table, root.id, event.id],
    );
    return _Fold.changed;
  }

  /// A record created and deleted in one operation never happened as far as
  /// the diver is concerned, so its events all go. Returns false when
  /// [event] deletes a record that existed before the operation.
  Future<bool> _cancelInsert(_Event event, _Operation operation) async {
    final insert = await _db
        .customSelect(
          'SELECT id FROM change_log_events WHERE operation_id = ? '
          "AND table_name = ? AND record_id = ? AND action = 'I' AND id < ? "
          'ORDER BY id DESC LIMIT 1',
          variables: [
            Variable.withString(operation.id),
            Variable.withString(event.table),
            Variable.withString(event.recordId),
            Variable.withInt(event.id),
          ],
        )
        .getSingleOrNull();
    if (insert == null) return false;

    final between = await _db
        .customSelect(
          'SELECT id FROM change_log_events WHERE operation_id = ? '
          'AND table_name = ? AND record_id = ? AND id >= ? AND id <= ?',
          variables: [
            Variable.withString(operation.id),
            Variable.withString(event.table),
            Variable.withString(event.recordId),
            Variable.withInt(insert.read<int>('id')),
            Variable.withInt(event.id),
          ],
        )
        .get();
    await _deleteEvents([
      for (final row in between) row.read<int>('id'),
      event.id,
    ]);
    return true;
  }

  Future<void> _deleteEvents(List<int> ids) async {
    final marks = List.filled(ids.length, '?').join(', ');
    await _db.customStatement(
      'DELETE FROM change_log_fields WHERE event_id IN ($marks)',
      ids,
    );
    await _db.customStatement(
      'DELETE FROM change_log_events WHERE id IN ($marks)',
      ids,
    );
  }

  /// Walks [changeLogParents] from the event's record until a table has no
  /// parent, or a row has none. A photo or video then goes on to its first
  /// dive (issue #5272: it names its dives in owner links, not a column),
  /// so its edits stay in that dive's History.
  Future<ChangeLogRoot> _rootOf(_Event event) async {
    // A photo's dive link is about that dive, even once it is gone: its id
    // names the dive (`<media>:dive:<dive>`, issue #5272).
    if (event.table == 'media_owner_links') {
      final dive = _diveLinkPattern.firstMatch(event.recordId)?.group(1);
      if (dive != null) return (table: 'dives', id: dive);
    }
    // A dive's place on a trip cost line is about the trip, unless the dive's
    // own deletion took it: then undoing that has to bring both back.
    if (event.table == 'trip_cost_dives' && event.action == 'D') {
      final dive = await _diveDeletedWith(event);
      if (dive != null) return (table: 'dives', id: dive);
    }
    var table = event.table;
    var id = event.recordId;
    while (true) {
      final parent = changeLogParents[table];
      if (parent == null) break;
      final value = await _columnOf(table, id, parent.column);
      if (value is! String) break;
      table = parent.rootTable;
      id = value;
    }
    if (table == 'media') {
      final dive = await _firstDiveOf(id);
      if (dive != null) return (table: 'dives', id: dive);
    }
    return (table: table, id: id);
  }

  static final _diveLinkPattern = RegExp(r':dive:(.+)$');

  Future<String?> _firstDiveOf(String mediaId) async {
    final row = await _db
        .customSelect(
          'SELECT dive_id FROM media_owner_links WHERE media_id = ? '
          'AND dive_id IS NOT NULL ORDER BY created_at, id LIMIT 1',
          variables: [Variable.withString(mediaId)],
        )
        .getSingleOrNull();
    return row?.readNullable<String>('dive_id');
  }

  /// The dive of [link], a deleted cost line link, when the dive was deleted
  /// along with it (issue #5959).
  Future<String?> _diveDeletedWith(_Event link) async {
    final dive = await _columnOf(link.table, link.recordId, 'dive_id');
    if (dive is! String) return null;
    final row = await _db
        .customSelect(
          "SELECT 1 FROM change_log_events WHERE table_name = 'dives' "
          "AND record_id = ?1 AND action = 'D' "
          'AND abs(changed_at - ?2) <= ?3 LIMIT 1',
          variables: [
            Variable.withString(dive),
            Variable.withInt(link.changedAt),
            Variable.withInt(kChangeLogManualGroupWindow.inMilliseconds),
          ],
        )
        .getSingleOrNull();
    return row == null ? null : dive;
  }

  Future<String?> _ownerOf(ChangeLogRoot root) async {
    if (root.table == 'divers') return root.id;
    return await _columnOf(root.table, root.id, 'diver_id') as String?;
  }

  Future<({String? label, int? ordinal})> _labelOf(ChangeLogRoot root) async {
    if (root.table == 'dives') {
      final site = await _columnOf('dives', root.id, 'site_id');
      return (
        label: site is String
            ? await _columnOf('dive_sites', site, 'name') as String?
            : null,
        ordinal: await _columnOf('dives', root.id, 'dive_number') as int?,
      );
    }
    final spec = _specs[root.table];
    // A species has a common name, not a name.
    for (final column in const [
      'name',
      'title',
      'label',
      'display_name',
      'common_name',
    ]) {
      if (spec != null && spec.columns.contains(column)) {
        final value = await _columnOf(root.table, root.id, column);
        return (label: value is String ? value : null, ordinal: null);
      }
    }
    return (label: null, ordinal: null);
  }

  /// Whether [event] was recorded inside an operation that keeps its machine
  /// rows: a table [changeLogOptInKeepsDeletes] names, in an operation
  /// [changeLogOptsInMachineRows] accepts.
  Future<bool> _optedInMachineRows(_Event event) async {
    final operationId = event.operationId;
    if (operationId == null || !changeLogOptInKeepsDeletes(event.table)) {
      return false;
    }
    final operation = await _loadOperation(operationId);
    if (operation == null) return false;
    return changeLogOptsInMachineRows(
      label: operation.label,
      source: operation.source,
    );
  }

  /// Whether the row [event] deleted is there again, as an undo leaves the
  /// energy it cleared and wrote back. Asked only of a table whose inserts
  /// are not noted, where no insert can cancel the delete ([_foldReplace]).
  Future<bool> _putBack(_Event event) async =>
      event.action == 'D' &&
      !changeLogOptInLogsInserts(event.table) &&
      await _exists((table: event.table, id: event.recordId));

  /// Whether the row a machine row belongs to, other than its root, has gone.
  Future<bool> _machineOwnerGone(_Event event) async {
    final owners = changeLogMachineOwners[event.table];
    if (owners == null) return false;
    for (final MapEntry(key: column, value: table) in owners.entries) {
      final owner = await _columnOf(event.table, event.recordId, column);
      if (owner is String && !await _exists((table: table, id: owner))) {
        return true;
      }
    }
    return false;
  }

  Future<bool> _exists(ChangeLogRoot root) async {
    final spec = _specs[root.table];
    if (spec == null) return false;
    final match = changeLogKeyMatch(spec, root.id);
    final row = await _db
        .customSelect(
          'SELECT 1 FROM "${spec.table}" WHERE ${match.where}',
          variables: match.variables,
        )
        .getSingleOrNull();
    return row != null;
  }

  /// One column of a record: from the row, or from the newest delete copy
  /// when the row has gone, so a deleted record still resolves.
  Future<Object?> _columnOf(String table, String id, String column) async {
    final spec = _specs[table];
    if (spec == null || !spec.columns.contains(column)) return null;
    final key = '$table|$id|$column';
    if (_columns.containsKey(key)) return _columns[key];

    final match = changeLogKeyMatch(spec, id);
    final live = await _db
        .customSelect(
          'SELECT "$column" AS v FROM "$table" WHERE ${match.where}',
          variables: match.variables,
        )
        .getSingleOrNull();
    if (live != null) return _columns[key] = live.data['v'];

    final copy = await _db
        .customSelect(
          'SELECT f.old_value AS v FROM change_log_events e '
          'JOIN change_log_fields f ON f.event_id = e.id '
          "WHERE e.table_name = ? AND e.record_id = ? AND e.action = 'D' "
          'AND f.column_name = ? ORDER BY e.id DESC LIMIT 1',
          variables: [
            Variable.withString(table),
            Variable.withString(id),
            Variable.withString(column),
          ],
        )
        .getSingleOrNull();
    return _columns[key] = copy?.data['v'];
  }

  Future<void> _writeOperations() async {
    for (final operation in _operations.values) {
      await _db.customStatement(
        'UPDATE change_log_operations SET diver_id = ?2, root_table = ?3, '
        'root_id = ?4, root_label = ?5, root_ordinal = ?6, started_at = ?7, '
        'ended_at = ?8, '
        'event_count = (SELECT COUNT(*) FROM change_log_events '
        'WHERE operation_id = ?1), '
        'last_event_id = (SELECT MAX(id) FROM change_log_events '
        'WHERE operation_id = ?1) '
        'WHERE id = ?1',
        [
          operation.id,
          operation.diverId,
          operation.root.table,
          operation.root.id,
          operation.root.label,
          operation.root.ordinal,
          operation.startedAt,
          operation.endedAt,
        ],
      );
    }
  }

  /// A finished operation that ended up with no events, and a job killed
  /// before it could finish that never wrote any. A summary has none by
  /// design.
  Future<void> _deleteEmptyOperations() async {
    final abandoned =
        DateTime.now().millisecondsSinceEpoch -
        const Duration(days: 1).inMilliseconds;
    await _db.customStatement(
      'DELETE FROM change_log_operations WHERE summary_count IS NULL '
      'AND event_count = 0 AND (closed = 1 OR ended_at < ?) '
      'AND NOT EXISTS (SELECT 1 FROM change_log_events e '
      'WHERE e.operation_id = change_log_operations.id)',
      [abandoned],
    );
  }
}
