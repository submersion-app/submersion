import 'package:collection/collection.dart';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';
import 'package:submersion/features/dive_log/domain/services/breathing_gas_switches.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/domain/services/tank_source_index.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration.dart';

/// Sorts [dive] into its base configuration and extras (issue #3421).
///
/// A rebreather dive is Sidemount rebreather when its rebreather item is worn
/// in sidemount, else Rebreather (issue #5785).
///
/// The base reads cylinder roles alone (issue #3374): a dive is twin
/// backmount only when a cylinder's role is Twin Set, never by a name, a
/// size or a matched pair of Back Gas rows, so a sidemount dive logged as
/// two untagged cylinders stays a single until the diver says otherwise.
///
/// A suit inflation bottle is not breathing gas (issue #4243): the dive is
/// sorted as if it were not carried, so a dive with only one has no tanks
/// and one never adds a gas. A switch naming one counts against the
/// breathing cylinder on its mix, or is dropped when none holds it, as every
/// breathing gas reading takes it.
TankConfigurationResult classifyTankConfiguration(TankConfigurationDive dive) {
  final breathing = _breathingOnly(dive);
  return (base: _base(breathing), extras: _extras(breathing));
}

TankConfigurationDive _breathingOnly(TankConfigurationDive dive) {
  if (dive.tanks.every((t) => t.role.isBreathingGas)) return dive;
  return TankConfigurationDive(
    diveMode: dive.diveMode,
    tanks: breathingTanks(dive.tanks),
    gasSwitches: breathingSwitchesOf(
      dive.gasSwitches,
      dive.tanks,
      tankIdOf: (s) => s.tankId,
      moveTo: (s, tank) => (tankId: tank.id, timestamp: s.timestamp),
    ),
    hasProfile: dive.hasProfile,
    hasSidemountRebreather: dive.hasSidemountRebreather,
  );
}

TankBaseConfiguration _base(TankConfigurationDive dive) {
  final tanks = dive.tanks;
  if (dive.diveMode == DiveMode.ccr ||
      dive.diveMode == DiveMode.scr ||
      tanks.any((t) => rebreatherRoles.contains(t.role))) {
    return dive.hasSidemountRebreather
        ? TankBaseConfiguration.sidemountRebreather
        : TankBaseConfiguration.rebreather;
  }
  // A surface supply hose is the dive's gas, whatever cylinders ride along
  // as bailout or pony (issue #5753).
  if (tanks.any((t) => t.role == TankRole.surfaceSupply)) {
    return TankBaseConfiguration.surfaceSupply;
  }
  if (tanks.isEmpty) return TankBaseConfiguration.noTanks;
  if (tanks.any((t) => sidemountRoles.contains(t.role))) {
    return TankBaseConfiguration.sidemount;
  }
  if (tanks.any((t) => t.role == TankRole.twinSet)) {
    return TankBaseConfiguration.twinBackmount;
  }
  if (!tanks.any((t) => backmountRoles.contains(t.role))) {
    return TankBaseConfiguration.other;
  }
  return TankBaseConfiguration.singleBackmount;
}

Set<TankConfigurationExtra> _extras(TankConfigurationDive dive) => {
  if (dive.tanks.any((t) => t.role == TankRole.stage))
    TankConfigurationExtra.stages,
  if (dive.tanks.any((t) => t.role == TankRole.deco))
    TankConfigurationExtra.decoGas,
  if (_isMultiGas(dive)) TankConfigurationExtra.multiGas,
};

/// Two breathed open-circuit mixes that differ by more than
/// [sameGasTolerancePct]. A rebreather's diluent and oxygen are left out,
/// or every rebreather dive would count.
bool _isMultiGas(TankConfigurationDive dive) {
  final mixes = [
    for (final t in _breathed(dive))
      if (!rebreatherRoles.contains(t.role)) t.gasMix,
  ];
  final first = mixes.firstOrNull;
  if (first == null) return false;
  return mixes.any(
    (m) =>
        (m.o2 - first.o2).abs() > sameGasTolerancePct ||
        (m.he - first.he).abs() > sameGasTolerancePct,
  );
}

/// Emergency gas: carried so as not to be breathed.
const Set<TankRole> _emergencyRoles = {TankRole.pony, TankRole.bailout};

/// Whether a download wrote [tank]: it names a computer or a parsed tank
/// index, [kNoSourceTankIndex] included, which only a series exchange
/// writes. A cylinder added in the editor carries neither.
bool _stamped(DiveTank tank) =>
    tank.computerId != null || tank.sourceTankIndex != null;

/// The cylinders [dive] is known to have breathed: those with a pressure
/// drop, those a gas switch names, and the starting cylinder. A hand-logged
/// dive (no profile, no switches, no drops) breathed every cylinder it
/// lists, since nothing else says otherwise; a recorded dive with no switch
/// stayed on its starting gas.
///
/// A cylinder the diver added by hand to a downloaded dive counts too
/// (issue #5730): the computer never knew of it, so its missing switch says
/// nothing, and the diver logged it because it was carried to be breathed.
/// Its pressures alone can say otherwise, when both are logged and did not
/// drop. A pony or bailout bottle is carried in order not to be breathed, so
/// it needs a switch or a drop like any other.
///
/// Added by hand means what `isDiverAddedTank` reads: no computer and no
/// parsed tank index, listed after a cylinder that carries one. A row a
/// series exchange left with [kNoSourceTankIndex] is still the computer's,
/// and an unstamped row listed first is a download from before the stamp.
/// With no stamped cylinder at all (a file import, an older download), a
/// hand-added cylinder cannot be told apart from the computer's.
List<DiveTank> _breathed(TankConfigurationDive dive) {
  final tanks = dive.tanks;
  if (tanks.isEmpty) return const [];
  bool dropped(DiveTank t) {
    final start = t.startPressure;
    final end = t.endPressure;
    return start != null && end != null && start > end;
  }

  final ids = {for (final t in tanks) t.id};
  final switches =
      dive.gasSwitches.where((s) => ids.contains(s.tankId)).toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  if (!dive.hasProfile && switches.isEmpty && !tanks.any(dropped)) {
    return tanks;
  }
  final first = switches.firstOrNull;
  final startingId =
      first != null && first.timestamp <= startingSwitchGraceSeconds
      ? first.tankId
      // A surface supply hose is the start wherever it is listed (#5753).
      : (surfaceSupplyTankOf(tanks) ?? sacReferenceTankOf(tanks)!).id;
  final switched = {for (final s in switches) s.tankId};
  bool addedByHand(DiveTank t) {
    if (_emergencyRoles.contains(t.role) || _stamped(t)) return false;
    if (!tanks.any((s) => _stamped(s) && s.order < t.order)) return false;
    return t.startPressure == null || t.endPressure == null;
  }

  return [
    for (final t in tanks)
      if (dropped(t) ||
          switched.contains(t.id) ||
          t.id == startingId ||
          addedByHand(t))
        t,
  ];
}
