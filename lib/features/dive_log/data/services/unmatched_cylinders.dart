import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' hide Dive, DiveTank;
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/computer_recorded_tank.dart';
import 'package:submersion/features/dive_log/domain/services/dive_consolidation_builder.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';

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

/// Whether the diver changed the size, mix or role of cylinder `t`, read off
/// the change log: a cylinder edited before hand-set marks existed has none,
/// and its working pressure, material and preset never get one. A change no
/// operation claims is the diver's, as the log itself reads it. Bound to the
/// labels of the diver's own bulk edits; any other label is a job that
/// rewrites cylinders by itself.
const _editedByDiver =
    'EXISTS (SELECT 1 FROM change_log_events e '
    'JOIN change_log_fields f ON f.event_id = e.id '
    'LEFT JOIN change_log_operations o ON o.id = e.operation_id '
    "WHERE e.table_name = 'dive_tanks' AND e.record_id = t.id "
    "AND e.action = 'U' AND f.column_name IN ('o2_percent', 'he_percent', "
    "'volume', 'working_pressure', 'tank_material', 'preset_name', "
    "'tank_role') "
    "AND (o.id IS NULL OR (o.source IN ('manual', 'agent') "
    "AND (o.label IS NULL OR o.label IN ('${ChangeLogLabels.bulkEdit}', "
    "'${ChangeLogLabels.tableEditor}')))))";

/// The diver's registry entry for the channel cylinder `t` came in on. A
/// download links its gear and names the cylinder from it, whether or not
/// the transmitter reported anything (`applyTransmitterRegistry`).
const _registryEntry =
    'FROM transmitters x '
    'JOIN dives d ON d.id = t.dive_id '
    'LEFT JOIN cylinder_config_items i '
    'ON i.transmitter_equipment_id = x.transmitter_equipment_id '
    'WHERE x.dive_computer_id = COALESCE(t.computer_id, d.computer_id) '
    'AND x.channel_index = t.source_tank_index';

/// What each of [tankIds] holds of its own. One with nothing but its mix,
/// size and role is not in the answer: a gas a computer had programmed
/// leaves exactly that behind, with the gear link and the name of the
/// channel's transmitter when the diver registered one.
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
          'OR t.passport_id IS NOT NULL '
          'OR t.twin_passport_id IS NOT NULL '
          'OR t.regulator_equipment_id IS NOT NULL '
          "OR COALESCE(t.extra_regulator_ids, '[]') NOT IN ('', '[]') "
          'OR t.trip_cylinder_id IS NOT NULL OR t.fill_card_id IS NOT NULL '
          'OR t.surface_breathing_duration IS NOT NULL '
          'OR $_editedByDiver) AS by_diver, '
          "(COALESCE(t.tank_name, '') <> '' "
          'OR t.equipment_id IS NOT NULL) AS is_identified, '
          "((COALESCE(t.tank_name, '') = '' OR EXISTS (SELECT 1 "
          '$_registryEntry AND TRIM(i.label) = t.tank_name)) '
          'AND (t.equipment_id IS NULL OR EXISTS (SELECT 1 '
          '$_registryEntry AND x.equipment_id = t.equipment_id))) '
          'AS by_registry, '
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
            db.dives,
            db.transmitters,
            db.cylinderConfigItems,
            db.tankPressureSeries,
            db.gasSwitches,
            db.diveProfileEvents,
          },
        )
        .get();
    for (final row in rows) {
      final id = row.read<String>('id');
      final hasReadings = row.read<bool>('has_readings');
      // A link the registry made says the cylinder was there only once its
      // transmitter reported something.
      final isIdentified =
          row.read<bool>('is_identified') &&
          (hasReadings || !row.read<bool>('by_registry'));
      if (row.read<bool>('by_diver') || isIdentified) {
        holds[id] = CylinderHold.diver;
      } else if (hasReadings) {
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

  /// Whether every computer that lists it is marked as a backup.
  final bool fromBackup;

  /// Whether it is the gas a computer that lists it was set to
  /// ([soleGasOf]), which the merged dive would not hold without it: that
  /// computer's other cylinders, matched or not, do not say what its
  /// recording starts on.
  final bool isSoleGas;

  /// Whether the merge leaves it out unless the diver says otherwise: only a
  /// backup's, and only one that would take nothing recorded with it.
  bool get leftOutByDefault => fromBackup && hold == null && !isSoleGas;
}

/// How early the analysis of one computer's recording looks at a cylinder of
/// [role] for the gas it starts on, lowest first: the diluent, then a back
/// gas, then any other it breathes from. Null for one it never does.
int? startingGasRank(TankRole role) {
  if (!role.isBreathingGas) return null;
  if (role == TankRole.diluent) return 0;
  return backmountRoles.contains(role) ? 1 : 2;
}

/// The cylinder that alone says which gas a computer was set to, out of
/// [tanks], all it lists on a dive in order: the first of the best
/// [startingGasRank]. Without it, that computer's recording would be analysed
/// on another gas, or as if it had run on air. Null when it lists none.
T? soleGasOf<T>(Iterable<T> tanks, TankRole Function(T tank) roleOf) {
  T? best;
  int? bestRank;
  for (final tank in tanks) {
    final rank = startingGasRank(roleOf(tank));
    if (rank == null || (bestRank != null && rank >= bestRank)) continue;
    best = tank;
    bestRank = rank;
  }
  return best;
}

/// Whether a computer's reading brought [tank], and not the diver by hand:
/// the rule the merge attributes cylinders by. A file import names the
/// computer on the dive only, and on the cylinder the source it came from.
bool _isFromReading(DiveTank tank) =>
    isComputerRecordedTank(tank) ||
    tank.sourceId != null ||
    tank.transmitterSerial != null;

/// The computers that list [tank] on [dive]: the one its row belongs to,
/// else the dive's, and those an earlier merge recorded on it. The first is
/// null when neither the row nor the dive names one.
Set<String?> _computersListing(DiveTank tank, Dive dive) => {
  tank.computerId ?? dive.computerId,
  ...?tank.sharedComputerIds,
};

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
      // What a computer listed: no placeholder, nor one added by hand.
      bool isSetGasOf(String? computer) =>
          soleGasOf(
            dive.tanks.where(
              (t) =>
                  _isFromReading(t) &&
                  !removedTankIds.contains(t.id) &&
                  _computersListing(t, dive).contains(computer),
            ),
            (t) => t.role,
          )?.id ==
          tank.id;
      unmatched.add((
        tank: tank,
        dive: dive,
        soleGas: _computersListing(tank, dive).any(isSetGasOf),
      ));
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
  // A cylinder the diver added by hand is no computer's, and one a main
  // computer lists too is not only a backup's.
  bool isFromBackup(DiveTank tank, Dive dive) =>
      _isFromReading(tank) &&
      _computersListing(tank, dive).every(
        (computer) => treatAsBackup != null && computer == dive.computerId
            ? computer != null && treatAsBackup
            : backups.contains(computer),
      );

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
