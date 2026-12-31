import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import 'package:submersion/features/change_log/domain/entities/change_log_event.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_dependencies.dart';
import 'package:submersion/features/change_log/data/services/change_log_record_planner.dart';
import 'package:submersion/features/change_log/data/services/change_log_settler.dart';
import 'package:submersion/features/change_log/data/services/change_log_shared_documents.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_revert_plan.dart';

/// Whether two column values are the same, blobs by their bytes.
bool sameChangeLogValue(Object? a, Object? b) =>
    const DeepCollectionEquality().equals(a, b);

String _keyOf(ChangeLogRevertItem item) =>
    changeLogRecordKey(item.event.table, item.event.recordId);

/// How the parts of a revert bear on each other: worked out when a revert is
/// planned, and again when one that keeps what changed since is applied.
class ChangeLogRevertChecks {
  ChangeLogRevertChecks(
    this._db,
    this._repository,
    this._dependencies,
    this._planner,
  );

  final AppDatabase _db;
  final ChangeLogRepository _repository;
  final ChangeLogDependencyIndex _dependencies;
  final ChangeLogRecordPlanner _planner;

  /// One list of [restores], [edits] and [removals], each marked for what
  /// the others say about it.
  Future<List<ChangeLogRevertItem>> assemble({
    required List<ChangeLogRevertItem> restores,
    required List<ChangeLogRevertItem> edits,
    required List<ChangeLogRevertItem> removals,
  }) async {
    final paired = await _planner.pairReadings(restores, removals);
    final profiles = await _planner.pairProfileActivations(
      edits,
      paired.removals,
    );
    final held = await _holdWithRestores(
      paired.restores,
      profiles.edits,
      restoring: _returning(restores),
    );
    return blockSharedDocumentItems(_db, [
      ...held.restores,
      ...held.edits,
      ...profiles.removals,
    ]);
  }

  /// The items of [plan] as the data stands now, for a revert that keeps
  /// what changed since: a sync or an edit can land after the plan was made.
  /// What already stands as the revert would leave it drops out, as it does
  /// from a new plan. What the plan held back stays held back.
  ///
  /// A save moments after the entry joins it, and only the plan's
  /// [ChangeLogRevertPlan.newestEventId] tells it from what the plan covers.
  ///
  /// Runs in the transaction that writes, so nothing can land after it.
  Future<List<ChangeLogRevertItem>> recheck(ChangeLogRevertPlan plan) async {
    await _settle();
    final items = plan.items;
    final events = [
      for (final item in items)
        if (item.column == null) item.event,
    ];
    final restores = await _holdDeletedAgain(
      _keepingHeld(
        items.where((item) => item.restoresRecord),
        await _planner.planRestores(events),
      ),
      plan.logNewestEventId,
    );
    final restoring = _returning(restores);
    final edits = [
      for (final item in items)
        if (item.column != null) ?await _recheckEdit(item, restoring),
    ];
    final removals = _keepingHeld(
      items.where((item) => item.removesRecord),
      await _planner.planRemovals(
        events,
        releasing: ChangeLogRecordPlanner.releasedLinks(edits),
        plannedUpTo: plan.newestEventId,
      ),
    );
    return assemble(restores: restores, edits: edits, removals: removals);
  }

  /// Files what was saved up to now under the record it belongs to, which is
  /// how a removal knows of a new row of its record. By the settler itself:
  /// [ChangeLogRepository.settleAll] joins a settle already running, which
  /// waits for the transaction this runs in. A failure is not caught, since
  /// a removal could then take a row it does not know of.
  Future<void> _settle() async {
    final settler = ChangeLogSettler(_db);
    while (await settler.settle() > 0) {}
  }

  /// [restores], with a record that came back after the plan and was deleted
  /// once more as changed since. It is gone, as when it was planned, but the
  /// copy the entry holds is not the one deleted last. [plannedAt] is the
  /// log's newest event at the plan, null when not noted.
  Future<List<ChangeLogRevertItem>> _holdDeletedAgain(
    List<ChangeLogRevertItem> restores,
    int? plannedAt,
  ) async {
    if (plannedAt == null || restores.isEmpty) return restores;
    final since = await _recordsChangedAfter(plannedAt);
    return [
      for (final item in restores)
        if (!item.isBlocked && since.contains(_keyOf(item)))
          item.copyWith(changedSince: true)
        else
          item,
    ];
  }

  /// The records an event after [eventId] names.
  Future<Set<String>> _recordsChangedAfter(int eventId) async {
    final rows = await _db
        .customSelect(
          'SELECT DISTINCT table_name, record_id FROM change_log_events '
          'WHERE id > ?',
          variables: [Variable<int>(eventId)],
        )
        .get();
    return {
      for (final row in rows)
        changeLogRecordKey(
          row.read<String>('table_name'),
          row.read<String>('record_id'),
        ),
    };
  }

  /// [item], an edit, as its value stands now, or null when that is already
  /// the value it would put back.
  Future<ChangeLogRevertItem?> _recheckEdit(
    ChangeLogRevertItem item,
    Set<String> restoring,
  ) async {
    if (item.isBlocked || item.changedSince) return item;
    final (:table, :recordId) = (
      table: item.event.table,
      recordId: item.event.recordId,
    );
    final column = item.column!;
    // A record this revert brings back returns with the value logged last.
    final returning = restoring.contains(_keyOf(item));
    if (!returning && !await _repository.recordExists(table, recordId)) {
      return item.copyWith(block: ChangeLogBlock.recordGone);
    }
    final missing = await _dependencies.missingParents(table, {
      column: item.target,
    }, restoring);
    if (missing.isNotEmpty) {
      return item.copyWith(block: ChangeLogBlock.parentGone);
    }
    if (returning) return item;
    final current = await _repository.liveValue(table, recordId, column);
    if (sameChangeLogValue(current, item.target)) return null;
    return item.copyWith(
      current: current,
      changedSince: !sameChangeLogValue(current, item.logged),
    );
  }

  /// [now], with whatever [planned] held back held back still. A planned
  /// record missing from [now] has nothing left to do.
  static List<ChangeLogRevertItem> _keepingHeld(
    Iterable<ChangeLogRevertItem> planned,
    List<ChangeLogRevertItem> now,
  ) {
    final before = {for (final item in planned) _keyOf(item): item};
    return [
      for (final item in now)
        if (before[_keyOf(item)] case final was?)
          if (was.isBlocked)
            was
          else if (was.changedSince)
            item.copyWith(changedSince: true)
          else
            item,
    ];
  }

  /// The records [restores] bring back.
  static Set<String> _returning(List<ChangeLogRevertItem> restores) => {
    for (final item in restores)
      if (!item.isBlocked) _keyOf(item),
  };

  /// [restores] and [edits], with what needs a record whose restore is held
  /// back as changed since held too: a restore that needs that record, as a
  /// series' lineage row needs its series, an edit to it, or a link to it.
  /// A revert of only the rest could not write them without it (issue
  /// #4848).
  Future<
    ({List<ChangeLogRevertItem> restores, List<ChangeLogRevertItem> edits})
  >
  _holdWithRestores(
    List<ChangeLogRevertItem> restores,
    List<ChangeLogRevertItem> edits, {
    required Set<String> restoring,
  }) async {
    String keyOf(ChangeLogRevertItem item) =>
        changeLogRecordKey(item.event.table, item.event.recordId);
    bool holdable(ChangeLogRevertItem item) =>
        !item.isBlocked && !item.changedSince;
    final held = {
      for (final item in restores)
        if (!item.isBlocked && item.changedSince) keyOf(item),
    };
    if (held.isEmpty) return (restores: restores, edits: edits);
    Future<bool> needsHeld(
      ChangeLogRevertItem item,
      Map<String, Object?> row,
    ) async =>
        held.contains(keyOf(item)) ||
        (await _dependencies.missingParents(
          item.event.table,
          row,
          restoring.difference(held),
        )).any(held.contains);

    // Holding a restore can hold another that needs it, so this repeats.
    var grew = true;
    while (grew) {
      grew = false;
      for (final item in restores) {
        if (!holdable(item) || held.contains(keyOf(item))) continue;
        final row = {for (final f in item.event.fields) f.column: f.oldValue};
        if (!await needsHeld(item, row)) continue;
        held.add(keyOf(item));
        grew = true;
      }
    }
    return (
      restores: [
        for (final item in restores)
          if (holdable(item) && held.contains(keyOf(item)))
            item.copyWith(changedSince: true)
          else
            item,
      ],
      edits: [
        for (final item in edits)
          if (holdable(item) &&
              await needsHeld(item, {item.column!: item.target}))
            item.copyWith(changedSince: true)
          else
            item,
      ],
    );
  }
}
