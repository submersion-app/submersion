import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' hide Dive, DiveTank;
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/computer_recorded_tank.dart';
import 'package:submersion/features/dive_log/domain/services/dive_consolidation_builder.dart';

/// What a cylinder holds that is more than an entry in a computer's gas
/// list (issue #6410).
enum CylinderHold {
  /// The diver set or named a value, or linked gear, a tagged cylinder, a
  /// trip cylinder or a fill card.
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
          "OR COALESCE(t.tank_name, '') <> '' "
          'OR t.equipment_id IS NOT NULL OR t.passport_id IS NOT NULL '
          'OR t.twin_passport_id IS NOT NULL '
          'OR t.regulator_equipment_id IS NOT NULL '
          "OR COALESCE(t.extra_regulator_ids, '[]') NOT IN ('', '[]') "
          'OR t.trip_cylinder_id IS NOT NULL OR t.fill_card_id IS NOT NULL '
          'OR t.surface_breathing_duration IS NOT NULL) AS by_diver, '
          '(t.start_pressure IS NOT NULL OR t.end_pressure IS NOT NULL '
          'OR COALESCE(t.usage_duration, 0) > 0 '
          'OR EXISTS (SELECT 1 FROM tank_pressure_series s '
          'WHERE s.dive_id = t.dive_id AND s.tank_id = t.id) '
          'OR EXISTS (SELECT 1 FROM gas_switches g '
          'WHERE g.dive_id = t.dive_id AND g.tank_id = t.id) '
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
    this.isSoleGas = false,
  });

  final String tankId;

  /// The dive it comes from, one of the plan's secondaries.
  final String diveId;

  /// Null when it is only a gas the computer listed.
  final CylinderHold? hold;

  /// Whether its computer is marked as a backup.
  final bool fromBackup;

  /// Whether the merged dive would hold no gas of its computer without it:
  /// none of that computer's cylinders matched, and this is the one it was
  /// set to ([soleGasOf]).
  final bool isSoleGas;

  /// Whether the merge leaves it out unless the diver says otherwise: only a
  /// backup's, and only one that would take nothing recorded with it.
  bool get leftOutByDefault => fromBackup && hold == null && !isSoleGas;
}

/// The cylinder that alone says which gas a computer was set to, out of
/// [tanks], all it lists on a dive in order: the diluent, else the first one
/// breathed from. Without it, that computer's recording would be analysed as
/// if it had run on air. Null when it lists none.
T? soleGasOf<T>(Iterable<T> tanks, TankRole Function(T tank) roleOf) {
  T? first;
  for (final tank in tanks) {
    final role = roleOf(tank);
    if (role == TankRole.diluent) return tank;
    if (role.isBreathingGas) first ??= tank;
  }
  return first;
}

/// The cylinders [plan] would add to the primary dive, in its order.
///
/// None when the primary lists no cylinder to breathe from, [removedTankIds]
/// (placeholders the merge takes away) not counted: the other computer's are
/// then the only ones the dive has. None from a copy of the primary's own
/// recording either, nor a placeholder. [treatAsBackup] stands in for the
/// backup setting of the secondaries' own computers.
Future<List<UnmatchedCylinder>> unmatchedCylindersOf(
  AppDatabase db,
  DiveConsolidationPlan plan, {
  required Set<String> removedTankIds,
  bool? treatAsBackup,
}) async {
  final keepsOne = plan.primary.tanks.any(
    (t) => t.role.isBreathingGas && !removedTankIds.contains(t.id),
  );
  if (!keepsOne) return const [];
  final unmatched = <({DiveTank tank, Dive dive, bool soleGas})>[];
  for (final dive in plan.secondaries) {
    if (plan.duplicateIds.contains(dive.id)) continue;
    bool isMatched(DiveTank t) => plan.tankMerges.containsKey(t.id);
    for (final tank in dive.tanks) {
      if (isMatched(tank) || removedTankIds.contains(tank.id)) continue;
      final computer = tank.computerId ?? dive.computerId;
      final listed = dive.tanks.where(
        (t) => (t.computerId ?? dive.computerId) == computer,
      );
      final soleGas =
          !listed.any((t) => t.role.isBreathingGas && isMatched(t)) &&
          soleGasOf(listed, (t) => t.role)?.id == tank.id;
      unmatched.add((tank: tank, dive: dive, soleGas: soleGas));
    }
  }
  if (unmatched.isEmpty) return const [];
  final holds = await cylinderHolds(db, [for (final u in unmatched) u.tank.id]);
  final backups = {
    for (final c in await (db.select(
      db.diveComputers,
    )..where((c) => c.isBackup.equals(true))).get())
      c.id,
  };
  // A cylinder the diver added by hand is no computer's.
  bool isFromBackup(DiveTank tank, Dive dive) {
    if (!isComputerRecordedTank(tank)) return false;
    final computer = tank.computerId ?? dive.computerId;
    if (computer == null) return false;
    if (treatAsBackup != null && computer == dive.computerId) {
      return treatAsBackup;
    }
    return backups.contains(computer);
  }

  return [
    for (final (:tank, :dive, :soleGas) in unmatched)
      UnmatchedCylinder(
        tankId: tank.id,
        diveId: dive.id,
        hold: holds[tank.id],
        fromBackup: isFromBackup(tank, dive),
        isSoleGas: soleGas,
      ),
  ];
}
