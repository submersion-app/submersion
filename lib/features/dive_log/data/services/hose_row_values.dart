import 'package:drift/drift.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';

/// [values] as a `dive_tanks` write may store them (issue #5753): a row
/// whose role is Surface Supply is a hose from the surface, not a cylinder,
/// so it stores no cylinder data, whatever path sets the role or writes it.
///
/// The role is [values]' own when the write sets one, else [storedRole], the
/// row's role before the write: a bulk spec edit or a re-parse that writes
/// only a size or pressures onto a hose row must not store them either.
/// When that role is Surface Supply, every cylinder-only column is written
/// as null; the gas, the name, the regulators and the computer identity are
/// the hose's own and pass through. Any other write is returned unchanged.
DiveTanksCompanion withHoseRowRule(
  DiveTanksCompanion values, {
  String? storedRole,
}) {
  final role = values.tankRole.present ? values.tankRole.value : storedRole;
  if (role != TankRole.surfaceSupply.name) return values;
  return values.copyWith(
    volume: const Value(null),
    workingPressure: const Value(null),
    startPressure: const Value(null),
    endPressure: const Value(null),
    tankMaterial: const Value(null),
    presetName: const Value(null),
    surfaceBreathingDuration: const Value(null),
    tripCylinderId: const Value(null),
    fillCardId: const Value(null),
    fillCardFills: const Value(null),
    passportId: const Value(null),
    twinPassportId: const Value(null),
    equipmentId: const Value(null),
    transmitterSerial: const Value(null),
  );
}
