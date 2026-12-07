import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_computer/data/services/parsed_tank_resolver.dart';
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
/// its order on a row from before v200. Planned dives are left out. A gas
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
    final changed = <String>[];
    await ChangeLogScope.run(
      db,
      source: ChangeLogSource.manual,
      label: ChangeLogLabels.sidemountStandIn,
      body: () => db.transaction(() async {
        final plan = await _plan(computerId, setting);
        final now = DateTime.now().millisecondsSinceEpoch;
        for (final MapEntry(key: diveId, value: writes) in plan.entries) {
          for (final w in writes) {
            await (db.update(
              db.diveTanks,
            )..where((t) => t.id.equals(w.tankId))).write(
              DiveTanksCompanion(
                o2Percent: w.mix == null
                    ? const Value.absent()
                    : Value(w.mix!.o2),
                hePercent: w.mix == null
                    ? const Value.absent()
                    : Value(w.mix!.he),
                tankRole: w.role == null
                    ? const Value.absent()
                    : Value(w.role!.name),
                roleSource: w.role == null
                    ? const Value.absent()
                    : Value(TankRoleSource.sidemountStandIn.name),
                hlc: Value(await _sync.issueRowClock()),
              ),
            );
            await _sync.markRecordPending(
              entityType: 'diveTanks',
              recordId: w.tankId,
              localUpdatedAt: now,
            );
          }
          await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
            DivesCompanion(updatedAt: Value(now)),
          );
          await _sync.markRecordPending(
            entityType: 'dives',
            recordId: diveId,
            localUpdatedAt: now,
          );
          changed.add(diveId);
        }
      }),
    );
    if (changed.isNotEmpty) {
      SyncEventBus.notifyLocalChange();
      _afterDiveWrites(changed);
    }
    return changed.length;
  }

  /// The writes per dive, for each of the computer's dives with at least
  /// one.
  Future<Map<String, List<_TankWrite>>> _plan(
    String computerId,
    StandInSetting setting,
  ) async {
    final rows = await db
        .customSelect(
          'SELECT t.id, t.dive_id, t.o2_percent, t.he_percent, t.tank_role, '
          't.role_source, t.hand_set_fields, t.start_pressure, '
          't.end_pressure, COALESCE(t.source_tank_index, t.tank_order) '
          'AS slot, d.dive_mode, EXISTS (SELECT 1 FROM tank_pressure_series s '
          'WHERE s.tank_id = t.id) AS has_series '
          'FROM dive_tanks t JOIN dives d ON d.id = t.dive_id '
          'WHERE (t.computer_id = ?1 OR (t.computer_id IS NULL AND '
          'd.computer_id = ?1)) AND d.is_planned = 0',
          variables: [Variable.withString(computerId)],
          readsFrom: {db.diveTanks, db.dives, db.tankPressureSeries},
        )
        .get();
    final byDive = <String, List<QueryRow>>{};
    for (final row in rows) {
      (byDive[row.read<String>('dive_id')] ??= []).add(row);
    }

    final plan = <String, List<_TankWrite>>{};
    for (final MapEntry(key: diveId, value: tanks) in byDive.entries) {
      final changes = sidemountStandInChanges(
        [
          for (final t in tanks)
            (
              slot: t.read<int>('slot'),
              o2: t.read<double>('o2_percent'),
              he: t.read<double>('he_percent'),
              breathing: TankRole.fromName(
                t.read<String>('tank_role'),
              ).isBreathingGas,
              hasReadings:
                  t.read<double?>('start_pressure') != null ||
                  t.read<double?>('end_pressure') != null ||
                  t.read<bool>('has_series'),
            ),
        ],
        setting,
        mode: DiveMode.fromCode(tanks.first.read<String>('dive_mode')),
      );
      if (changes == null) continue;
      final writes = <_TankWrite>[];
      for (final change in changes) {
        final t = tanks.firstWhere((r) => r.read<int>('slot') == change.slot);
        final o2 = t.read<double>('o2_percent');
        final he = t.read<double>('he_percent');
        final role = t.read<String>('tank_role');
        final source = t.read<String?>('role_source');
        final gasHandSet = HandSetMarks.decode(
          t.read<String?>('hand_set_fields'),
        ).contains(CylinderHandSetField.gasMix.name);
        final mixChanges = o2 != change.o2 || he != change.he;
        final roleIsComputers =
            source == TankRoleSource.sidemountStandIn.name ||
            (source == null && role == openCircuitGasRole(o2));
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
