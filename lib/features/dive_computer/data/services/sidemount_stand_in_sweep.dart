import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_computer/data/services/parsed_tank_resolver.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/domain/services/sidemount_stand_in.dart';
import 'package:submersion/features/rules/data/services/rule_applier_support.dart';

/// One stored cylinder's write, as the sweep plans it: its new mix, or
/// null to keep it, and its new role, or null to keep it.
typedef _TankWrite = ({
  String tankId,
  ({double o2, double he})? mix,
  TankRole? role,
});

/// Fixes the dives already downloaded from a computer whose sidemount
/// stand-in setting was turned on (issue #5484), with the rule a download
/// applies ([sidemountStandInChanges]), as one History entry.
///
/// A cylinder is this computer's when it names it, or names none on a dive
/// the computer is primary for; its transmitter slot is its source index, or
/// its order on a row from before v200. A row a reassignment left without a
/// parsed tank, and a cylinder the diver added on a dive whose computer rows
/// are attributed, are not the computer's. Planned dives are left out, and
/// so are cylinders another computer owns that this one also logged
/// (`shared_computer_ids`): their source index is the other computer's. A gas
/// marked as set by hand stays, and so does a role the diver chose: only a
/// role the setting wrote, or the importer's O2 guess, is replaced.
class SidemountStandInSweep {
  SidemountStandInSweep({
    required this.db,
    void Function(Iterable<String> diveIds) afterDiveWrites =
        refreshAfterRuleWrites,
  }) : _sync = SyncRepository(database: db),
       _afterDiveWrites = afterDiveWrites;

  final AppDatabase db;
  final SyncRepository _sync;

  /// Refreshes what is derived from the changed dives (SAC, oxygen exposure,
  /// quality findings), as a rule's bulk writes do.
  final void Function(Iterable<String> diveIds) _afterDiveWrites;

  /// How many of the computer's dives the sweep would change.
  Future<int> countQualifying(
    String computerId,
    StandInSetting setting,
  ) async => (await _plan(computerId, setting)).length;

  /// Applies the setting to the computer's dives and returns how many
  /// changed.
  Future<int> apply(String computerId, StandInSetting setting) async {
    var changed = const <String>[];
    await ChangeLogScope.run(
      db,
      source: ChangeLogSource.manual,
      label: ChangeLogLabels.sidemountStandIn,
      body: () => db.transaction(() async {
        changed = await _write(await _plan(computerId, setting));
      }),
    );
    _announce(changed);
    return changed.length;
  }

  /// Applies the setting to the one dive [diveId], inside the caller's
  /// History entry (a download onto a dive already in the log), answering
  /// whether it changed.
  Future<bool> applyToDive(
    String computerId,
    String diveId,
    StandInSetting setting,
  ) async {
    final changed = await db.transaction(
      () async => _write(await _plan(computerId, setting, diveId: diveId)),
    );
    _announce(changed);
    return changed.isNotEmpty;
  }

  void _announce(List<String> changed) {
    if (changed.isEmpty) return;
    SyncEventBus.notifyLocalChange();
    _afterDiveWrites(changed);
  }

  /// Writes [plan], stamping each cylinder and dive for sync, and returns
  /// the dives it changed. The marks are set-based, one per table, so a
  /// computer with thousands of dives is fixed in a few statements per
  /// cylinder rather than a clock and a mark each.
  Future<List<String>> _write(Map<String, List<_TankWrite>> plan) async {
    if (plan.isEmpty) return const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    final tankIds = <String>[];
    for (final writes in plan.values) {
      for (final w in writes) {
        // child-clock: markRecordsPending below stamps every row's clock.
        await (db.update(
          db.diveTanks,
        )..where((t) => t.id.equals(w.tankId))).write(
          DiveTanksCompanion(
            o2Percent: w.mix == null ? const Value.absent() : Value(w.mix!.o2),
            hePercent: w.mix == null ? const Value.absent() : Value(w.mix!.he),
            tankRole: w.role == null
                ? const Value.absent()
                : Value(w.role!.name),
            roleSource: w.role == null
                ? const Value.absent()
                : Value(TankRoleSource.sidemountStandIn.name),
          ),
        );
        tankIds.add(w.tankId);
      }
    }
    final diveIds = plan.keys.toList();
    for (final chunk in seriesIdChunks(diveIds)) {
      await (db.update(db.dives)..where((t) => t.id.isIn(chunk))).write(
        DivesCompanion(updatedAt: Value(now)),
      );
    }
    await _sync.markRecordsPending(
      entityType: 'diveTanks',
      recordIds: tankIds,
      localUpdatedAt: now,
    );
    await _sync.markRecordsPending(
      entityType: 'dives',
      recordIds: diveIds,
      localUpdatedAt: now,
    );
    return diveIds;
  }

  /// [row] as the rule sees it. A start or end pressure the diver typed
  /// (marked as set by hand) is not a reading the computer reported.
  static StandInCylinder _cylinderOf(QueryRow row) {
    final marks = HandSetMarks.decode(row.read<String?>('hand_set_fields'));
    bool reported(String column, CylinderHandSetField field) =>
        row.read<double?>(column) != null && !marks.contains(field.name);
    return (
      slot: row.read<int>('slot'),
      o2: row.read<double>('o2_percent'),
      he: row.read<double>('he_percent'),
      breathing: TankRole.fromName(
        row.read<String>('tank_role'),
      ).isBreathingGas,
      hasReadings:
          reported('start_pressure', CylinderHandSetField.startPressure) ||
          reported('end_pressure', CylinderHandSetField.endPressure) ||
          row.read<bool>('has_series'),
    );
  }

  /// The writes per dive, for each of the computer's dives with at least
  /// one.
  Future<Map<String, List<_TankWrite>>> _plan(
    String computerId,
    StandInSetting setting, {
    String? diveId,
  }) async {
    final rows = await db
        .customSelect(
          'SELECT t.id, t.dive_id, t.o2_percent, t.he_percent, t.tank_role, '
          't.role_source, t.hand_set_fields, t.start_pressure, '
          't.end_pressure, COALESCE(t.source_tank_index, t.tank_order) '
          'AS slot, d.dive_mode, '
          // A series this computer wrote, or one from before series named
          // their computer; another computer's is not this one's reading.
          'EXISTS (SELECT 1 FROM tank_pressure_series s WHERE s.tank_id = '
          't.id AND (s.computer_id = ?1 OR s.computer_id IS NULL)) '
          'AS has_series '
          'FROM dive_tanks t JOIN dives d ON d.id = t.dive_id '
          'WHERE (t.computer_id = ?1 OR (t.computer_id IS NULL AND '
          'd.computer_id = ?1)) AND d.is_planned = 0 '
          // A row a reassignment left without a parsed tank.
          'AND COALESCE(t.source_tank_index, 0) != -1 '
          // A cylinder the diver added on a dive whose computer rows are
          // attributed: no computer and no source. On a dive from before
          // either was tracked, every row looks like that and all count.
          'AND NOT (t.computer_id IS NULL AND t.source_tank_index IS NULL '
          'AND EXISTS (SELECT 1 FROM dive_tanks o WHERE o.dive_id = t.dive_id '
          'AND o.computer_id IS NOT NULL)) '
          'AND (?2 IS NULL OR t.dive_id = ?2)',
          variables: [
            Variable.withString(computerId),
            Variable<String>(diveId),
          ],
          readsFrom: {db.diveTanks, db.dives, db.tankPressureSeries},
        )
        .get();
    final byDive = <String, List<QueryRow>>{};
    for (final row in rows) {
      (byDive[row.read<String>('dive_id')] ??= []).add(row);
    }

    final plan = <String, List<_TankWrite>>{};
    for (final MapEntry(key: diveId, value: tanks) in byDive.entries) {
      final cylinders = [for (final t in tanks) _cylinderOf(t)];
      final changes = sidemountStandInChanges(
        cylinders,
        setting,
        mode: DiveMode.fromCode(tanks.first.read<String>('dive_mode')),
      );
      if (changes == null) continue;
      // The row the rule counted for each slot: a slot is a source index or,
      // on an older row, an order, so a cylinder the diver added can share
      // it, and only the reported one is the transmitter's.
      final rowOfSlot = {
        for (final (i, c) in cylinders.indexed)
          if (c.breathing && c.hasReadings) c.slot: tanks[i],
      };
      final writes = <_TankWrite>[];
      for (final change in changes) {
        final t = rowOfSlot[change.slot]!;
        final o2 = t.read<double>('o2_percent');
        final he = t.read<double>('he_percent');
        final role = t.read<String>('tank_role');
        final source = t.read<String?>('role_source');
        final marks = HandSetMarks.decode(t.read<String?>('hand_set_fields'));
        final gasHandSet = marks.contains(CylinderHandSetField.gasMix.name);
        final mixChanges = o2 != change.o2 || he != change.he;
        // As on download and re-parse, the setting outranks a role read
        // off the transmitter's name, but never a role the diver marked as
        // set by hand (issue #5801).
        final roleIsComputers =
            !marks.contains(CylinderHandSetField.role.name) &&
            (source == TankRoleSource.sidemountStandIn.name ||
                source == TankRoleSource.transmitterName.name ||
                (source == null && role == openCircuitGasRole(o2)));
        final roleChanges =
            roleIsComputers &&
            (role != change.role.name ||
                source != TankRoleSource.sidemountStandIn.name);
        if ((!mixChanges || gasHandSet) && !roleChanges) continue;
        writes.add((
          tankId: t.read<String>('id'),
          mix: mixChanges && !gasHandSet
              ? (o2: change.o2, he: change.he)
              : null,
          role: roleChanges ? change.role : null,
        ));
      }
      if (writes.isNotEmpty) plan[diveId] = writes;
    }
    return plan;
  }
}
