import 'package:drift/drift.dart' show BooleanExpressionOperators;

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_child_row_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/dive_consolidation_builder.dart';
import 'package:submersion/features/dive_log/domain/services/starter_cylinder.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/tank_presets/data/repositories/tank_preset_repository.dart';
import 'package:submersion/features/tank_presets/domain/services/default_tank_preset_resolver.dart';

const _log = LoggerService('StarterCylinderStore');

/// The starter cylinder of [diverId]'s new dives (issue #5798), read from
/// their default tank settings the way the new-dive form reads them: the
/// default preset resolved among the diver's own presets and the built-in
/// ones, else the default volume.
///
/// Null when [diverId] is null, the diver has no settings row, or the read
/// fails: without the diver's defaults no cylinder is taken for a
/// placeholder, so a merge keeps every stored cylinder as it did before.
Future<StarterCylinder?> readStarterCylinder(
  String? diverId, {
  DiverSettingsRepository? settings,
  TankPresetRepository? presets,
}) async {
  if (diverId == null || diverId.isEmpty) return null;
  try {
    final stored = await (settings ?? DiverSettingsRepository())
        .getSettingsForDiver(diverId);
    if (stored == null) return null;
    final preset = await DefaultTankPresetResolver(
      repository: presets ?? TankPresetRepository(),
    ).resolve(stored.defaultTankPreset, diverId: diverId);
    return StarterCylinder(
      presetName: preset?.name,
      volume: preset?.volumeLiters ?? stored.defaultTankVolume,
      workingPressure: preset?.workingPressureBar,
      material: preset?.material,
      startPressure: stored.defaultStartPressure,
    );
  } catch (e, st) {
    _log.warning(
      'Default tank settings unavailable, keeping every stored cylinder',
      error: e,
      stackTrace: st,
    );
    return null;
  }
}

/// Deletes the cylinder rows [tankIds] the way the dive page removes a
/// cylinder (`DiveChildRowRepository.deleteTank`): its pressure series and
/// the gas switches SQLite cascades with it are tombstoned, and a profile
/// event naming it loses the link. Records nothing in the removed-cylinder
/// list: a starter cylinder is no computer's, so no re-parse would read it
/// back. Call it inside the merge's transaction.
Future<void> deleteStarterCylinders(
  AppDatabase db,
  Iterable<String> tankIds,
) async {
  final rows = DiveChildRowRepository(database: db);
  for (final tankId in tankIds) {
    await rows.deleteTank(tankId);
  }
}

/// Removes from dive [diveId] the starter cylinders the diver never touched
/// whose gas none of [recorded], the gases a dive computer recorded for the
/// dive, matches (issue #5798): placeholders the new-dive form added, which
/// would otherwise stand beside the computer's cylinders and feed every
/// calculation. Returns how many it removed.
///
/// Called once Replace Source has cleared the computer's earlier reading
/// and before it imports the new one, so the merge cannot pair a
/// placeholder with one of the computer's cylinders by its place in the
/// list. The clear takes the diver's own gas switches too, so the cylinders
/// they named, read before it ([diverSwitchedTankIds]), come as [keep]. Best
/// effort: a failure is logged and removes nothing, so it never fails the
/// download.
Future<int> removeUnclaimedStarterCylinders(
  String diveId,
  Iterable<GasMix> recorded, {
  DiveRepository? dives,
  Set<String> keep = const {},
}) async {
  final gases = recorded.toList();
  if (gases.isEmpty) return 0;
  try {
    final db = DatabaseService.instance.database;
    // Read and decided inside the transaction that deletes, so a save or a
    // sync landing while the download is parsed cannot have a cylinder it
    // just edited removed on what an earlier read said.
    final removed = await db.transaction(() async {
      final dive =
          (await (dives ?? DiveRepository()).getDivesByIdsWithoutSamples(
            [diveId],
            // A dive that still needs its samples decodes them off the UI
            // isolate, as getDiveById does.
            offUiIsolate: true,
          )).firstOrNull;
      if (dive == null) return 0;
      final drop = unclaimedStarterCylinders(
        dive.tanks,
        gases,
        await readStarterCylinder(dive.diverId),
      );
      final ids = await _withoutGasSwitches(db, [
        for (final t in drop)
          if (!keep.contains(t.id)) t.id,
      ]);
      await deleteStarterCylinders(db, ids);
      return ids.length;
    });
    if (removed > 0) {
      _log.info('Removed $removed untouched starter cylinder(s) of $diveId');
    }
    return removed;
  } catch (e, st) {
    _log.warning(
      'Removing an untouched default cylinder failed',
      error: e,
      stackTrace: st,
    );
    return 0;
  }
}

/// The cylinders of dive [diveId] that a gas switch the diver entered (one
/// naming no computer) points at, for [removeUnclaimedStarterCylinders].
/// Null when the read fails.
Future<Set<String>?> diverSwitchedTankIds(String diveId) async {
  try {
    final db = DatabaseService.instance.database;
    return {
      for (final row in await (db.select(
        db.gasSwitches,
      )..where((t) => t.diveId.equals(diveId) & t.computerId.isNull())).get())
        row.tankId,
    };
  } catch (e, st) {
    _log.warning(
      "Reading the diver's gas switches failed",
      error: e,
      stackTrace: st,
    );
    return null;
  }
}

/// The untouched starter cylinders a fold of [plan] leaves out (issue
/// #5798): the target's that no secondary cylinder merged into, and a
/// secondary's that merges into none of the target's, each only when
/// another dive of the fold brings a dive computer's cylinders. Folding
/// hand-logged dives together removes nothing.
///
/// The cylinders are read again from the database rather than taken from
/// the plan, which was built before the merge's transaction opened: called
/// inside it, a cylinder edited since is judged as it now stands. Read
/// without the dives' samples, which the check never looks at and which
/// would hold the transaction for their decode; a dive that still needs
/// them decodes them off the UI isolate. With [among], only those
/// cylinders can go: the merge passes the ones its undo snapshot holds, so
/// one saved after the snapshot, which undo could not put back, stays.
Future<Set<String>> unclaimedStarterIdsOfFold(
  DiveConsolidationPlan plan, {
  DiveRepository? dives,
  Set<String>? among,
}) async {
  final planned = [plan.primary, ...plan.secondaries];
  final current = {
    for (final dive
        in await (dives ?? DiveRepository()).getDivesByIdsWithoutSamples([
          for (final d in planned) d.id,
        ], offUiIsolate: true))
      dive.id: dive,
  };
  final folded = [
    for (final dive in planned)
      current[dive.id] ?? dive.copyWith(tanks: const []),
  ];
  final computerRead = {
    for (final dive in folded)
      if (dive.tanks.any(isComputerReadCylinder)) dive.id,
  };
  final claimed = plan.tankMerges.values.toSet();
  final starters = <String, StarterCylinder?>{};
  final ids = <String>[];
  for (final dive in folded) {
    if (!computerRead.any((id) => id != dive.id)) continue;
    final key = dive.diverId ?? '';
    final starter = starters.containsKey(key)
        ? starters[key]
        : starters[key] = await readStarterCylinder(dive.diverId);
    if (starter == null) continue;
    final onTarget = dive.id == plan.primary.id;
    for (final tank in dive.tanks) {
      final merged = onTarget
          ? claimed.contains(tank.id)
          : plan.tankMerges.containsKey(tank.id);
      if (!merged &&
          (among == null || among.contains(tank.id)) &&
          isUntouchedStarterCylinder(tank, starter)) {
        ids.add(tank.id);
      }
    }
  }
  return (await _withoutGasSwitches(
    DatabaseService.instance.database,
    ids,
  )).toSet();
}

/// The untouched starter cylinders among the stored ones of [diveIds], for a
/// reader that must not take one for a cylinder the dive was made on. One
/// another computer's cylinder merged into is no placeholder: the merge
/// records that computer on it. Read as [unclaimedStarterIdsOfFold] reads
/// them.
Future<Set<String>> untouchedStarterIdsOf(
  Iterable<String> diveIds, {
  DiveRepository? dives,
}) async {
  final starters = <String, StarterCylinder?>{};
  final ids = <String>[];
  for (final dive
      in await (dives ?? DiveRepository()).getDivesByIdsWithoutSamples(
        diveIds.toList(),
        offUiIsolate: true,
      )) {
    final key = dive.diverId ?? '';
    final starter = starters.containsKey(key)
        ? starters[key]
        : starters[key] = await readStarterCylinder(dive.diverId);
    if (starter == null) continue;
    for (final tank in dive.tanks) {
      if (isUntouchedStarterCylinder(tank, starter)) ids.add(tank.id);
    }
  }
  return (await _withoutGasSwitches(
    DatabaseService.instance.database,
    ids,
  )).toSet();
}

/// [tankIds] less every cylinder a gas switch names: a diver who recorded a
/// switch onto the starter cylinder breathed it, so it is theirs, and
/// deleting it would take the switch with it.
Future<List<String>> _withoutGasSwitches(
  AppDatabase db,
  List<String> tankIds,
) async {
  if (tankIds.isEmpty) return const [];
  final switched = {
    for (final row in await (db.select(
      db.gasSwitches,
    )..where((t) => t.tankId.isIn(tankIds))).get())
      row.tankId,
  };
  return [
    for (final id in tankIds)
      if (!switched.contains(id)) id,
  ];
}
