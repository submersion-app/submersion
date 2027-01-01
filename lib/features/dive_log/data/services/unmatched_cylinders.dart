import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/domain/services/dive_consolidation_builder.dart';

/// What a cylinder holds that is more than an entry in a computer's gas
/// list (issue #6410).
enum CylinderHold {
  /// The diver set a value or linked gear, a trip cylinder or a fill card.
  diver,

  /// The computer recorded it in use: a pressure, a pressure series, a time
  /// breathed, a gas switch or another profile event.
  readings,
}

/// What each of [tankIds] holds of its own. One with nothing but its mix,
/// size and role is not in the answer: a gas a computer had programmed
/// leaves exactly that behind.
Future<Map<String, CylinderHold>> cylinderHolds(
  AppDatabase db,
  Iterable<String> tankIds,
) async {
  final holds = <String, CylinderHold>{};
  for (final chunk in seriesIdChunks(tankIds.toList())) {
    final marks = List.filled(chunk.length, '?').join(',');
    final rows = await db
        .customSelect(
          'SELECT t.id, '
          "(COALESCE(t.hand_set_fields, '[]') NOT IN ('', '[]') "
          'OR t.regulator_equipment_id IS NOT NULL '
          "OR COALESCE(t.extra_regulator_ids, '[]') NOT IN ('', '[]') "
          'OR t.trip_cylinder_id IS NOT NULL OR t.fill_card_id IS NOT NULL '
          'OR t.surface_breathing_duration IS NOT NULL) AS by_diver, '
          '(t.start_pressure IS NOT NULL OR t.end_pressure IS NOT NULL '
          'OR COALESCE(t.usage_duration, 0) > 0 '
          'OR EXISTS (SELECT 1 FROM tank_pressure_series s '
          'WHERE s.tank_id = t.id) '
          'OR EXISTS (SELECT 1 FROM gas_switches g WHERE g.tank_id = t.id) '
          'OR EXISTS (SELECT 1 FROM dive_profile_events e '
          'WHERE e.dive_id = t.dive_id AND e.tank_id = t.id)) '
          'AS has_readings '
          'FROM dive_tanks t WHERE t.id IN ($marks)',
          variables: [for (final id in chunk) Variable.withString(id)],
          readsFrom: {
            db.diveTanks,
            db.tankPressureSeries,
            db.gasSwitches,
            db.diveProfileEvents,
          },
        )
        .get();
    for (final row in rows) {
      final id = row.read<String>('id');
      if (row.read<bool>('by_diver')) {
        holds[id] = CylinderHold.diver;
      } else if (row.read<bool>('has_readings')) {
        holds[id] = CylinderHold.readings;
      }
    }
  }
  return holds;
}

/// A cylinder a merge found no match for on the primary dive.
class UnmatchedCylinder {
  const UnmatchedCylinder({
    required this.tankId,
    required this.diveId,
    required this.hold,
    required this.fromBackup,
  });

  final String tankId;

  /// The dive it comes from, one of the plan's secondaries.
  final String diveId;

  /// Null when it is only a gas the computer listed.
  final CylinderHold? hold;

  /// Whether its computer is marked as a backup.
  final bool fromBackup;

  /// Whether the merge leaves it out unless the diver says otherwise: only a
  /// backup's, and only one that would take nothing recorded with it.
  bool get leftOutByDefault => fromBackup && hold == null;
}

/// The cylinders [plan] would add to the primary dive, in its order.
///
/// None when the primary lists no cylinder to breathe from, [removedTankIds]
/// (placeholders the merge takes away) not counted: the other computer's are
/// then the only ones the dive has. None from a copy of the primary's own
/// recording either, nor a placeholder. [treatAsBackup] stands in for the
/// secondaries' own backup setting.
Future<List<UnmatchedCylinder>> unmatchedCylindersOf(
  AppDatabase db,
  DiveConsolidationPlan plan, {
  Set<String> removedTankIds = const {},
  bool? treatAsBackup,
}) async {
  final keepsOne = plan.primary.tanks.any(
    (t) => t.role.isBreathingGas && !removedTankIds.contains(t.id),
  );
  if (!keepsOne) return const [];
  final unmatched = [
    for (final dive in plan.secondaries)
      if (!plan.duplicateIds.contains(dive.id))
        for (final tank in dive.tanks)
          if (!plan.tankMerges.containsKey(tank.id) &&
              !removedTankIds.contains(tank.id))
            (tankId: tank.id, diveId: dive.id),
  ];
  if (unmatched.isEmpty) return const [];
  final holds = await cylinderHolds(db, [for (final u in unmatched) u.tankId]);
  final diveIds = {for (final u in unmatched) u.diveId};
  final backups = switch (treatAsBackup) {
    null => await _divesFromBackups(db, diveIds),
    true => diveIds,
    false => const <String>{},
  };
  return [
    for (final u in unmatched)
      UnmatchedCylinder(
        tankId: u.tankId,
        diveId: u.diveId,
        hold: holds[u.tankId],
        fromBackup: backups.contains(u.diveId),
      ),
  ];
}

Future<Set<String>> _divesFromBackups(
  AppDatabase db,
  Set<String> diveIds,
) async {
  final query = db.select(db.dives).join([
    innerJoin(
      db.diveComputers,
      db.diveComputers.id.equalsExp(db.dives.computerId),
      useColumns: false,
    ),
  ])..where(db.dives.id.isIn(diveIds) & db.diveComputers.isBackup.equals(true));
  return {for (final row in await query.get()) row.readTable(db.dives).id};
}
