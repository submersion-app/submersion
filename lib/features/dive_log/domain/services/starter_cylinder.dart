import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/computer_recorded_tank.dart';

/// The cylinder the new-dive form starts every dive with (`newSittingTank`),
/// as the diver's default tank settings describe it: the default preset's
/// size, or the default volume when no preset is set, the default start
/// pressure, 50 bar at the end, air, back gas (issue #5798).
///
/// A hand-logged or planned dive that the diver never gave a cylinder of
/// their own still carries this one. When a dive computer's data arrives
/// for the dive, it is a placeholder, not a cylinder the dive was made on.
class StarterCylinder {
  const StarterCylinder({
    this.presetName,
    required this.volume,
    this.workingPressure,
    this.material,
    required this.startPressure,
  });

  /// The default preset's name, or null when the diver set none.
  final String? presetName;

  /// Litres: the preset's, else the diver's default volume.
  final double volume;

  /// The preset's rated pressure in bar; null without a preset.
  final double? workingPressure;

  /// The preset's material; null without a preset.
  final TankMaterial? material;

  /// The diver's default start pressure in bar.
  final double startPressure;

  /// The end pressure the form gives every new cylinder, in bar.
  static const double endPressure = 50.0;
}

/// How far apart two cylinders' oxygen or helium shares may be, in
/// percentage points, and still be the same gas when a computer's cylinder
/// is paired with a stored one.
const double cylinderGasTolerancePct = 0.5;

/// Oxygen at or above this share is pure oxygen for pairing: Shearwater and
/// other computers store oxygen as 99% where the diver enters 100%.
const double _pureOxygenPct = 99.0;

/// Whether [a] and [b] are the same breathing gas when a computer's cylinder
/// is paired with a stored one: within [cylinderGasTolerancePct] in oxygen
/// and in helium, or both oxygen of 99% or more with no helium between them
/// (issue #5798).
bool sameCylinderGas(GasMix a, GasMix b) {
  final heClose = (a.he - b.he).abs() <= cylinderGasTolerancePct;
  if (!heClose) return false;
  if ((a.o2 - b.o2).abs() <= cylinderGasTolerancePct) return true;
  return a.o2 >= _pureOxygenPct &&
      b.o2 >= _pureOxygenPct &&
      a.he <= cylinderGasTolerancePct &&
      b.he <= cylinderGasTolerancePct;
}

/// Whether [tank] is the form's starter cylinder exactly as [starter]
/// builds it, never touched since: no value the diver set by hand, no
/// computer reading (a source index, a transmitter, another computer that
/// logged it), no name, gear, regulator, trip slot, fill card or passport,
/// and every value the form's default.
///
/// Its source does not count: a merge attributes a cylinder the diver added
/// by hand to the dive's only source without the diver doing anything. A
/// computer does: a merge stamps one only on a cylinder a reading recorded
/// ([isComputerRecordedTank]), a download from before v200 included.
///
/// The hand-set marks alone cannot say this: a Save marks only a value it
/// changed on a stored cylinder, so a cylinder typed in when the dive was
/// first saved carries none. Its values then tell it from the starter.
bool isUntouchedStarterCylinder(DiveTank tank, StarterCylinder starter) {
  final marks = tank.handSetFields;
  final unmarked = marks == null || marks.isEmpty || marks == '[]';
  final name = tank.name;
  return unmarked &&
      !isComputerRecordedTank(tank) &&
      tank.sourceTankIndex == null &&
      tank.transmitterSerial == null &&
      (tank.sharedComputerIds?.isEmpty ?? true) &&
      tank.equipmentId == null &&
      (name == null || name.trim().isEmpty) &&
      tank.regulatorEquipmentId == null &&
      tank.extraRegulatorIds.isEmpty &&
      tank.tripCylinderId == null &&
      tank.fillCardId == null &&
      tank.passportId == null &&
      tank.twinPassportId == null &&
      tank.usageDuration == null &&
      tank.surfaceBreathingDuration == null &&
      !tank.hasPressureSeries &&
      tank.decoSwitchDepth == null &&
      !tank.isTravelGas &&
      !tank.diluentAlsoBailout &&
      tank.role == TankRole.backGas &&
      tank.roleSource == null &&
      tank.gasMix == const GasMix() &&
      tank.startPressure == starter.startPressure &&
      tank.endPressure == StarterCylinder.endPressure &&
      _samePreset(tank.presetName, starter.presetName) &&
      tank.volume == starter.volume &&
      tank.workingPressure == starter.workingPressure &&
      tank.material == starter.material;
}

bool _samePreset(String? a, String? b) =>
    a == null || b == null ? a == b : a.toLowerCase() == b.toLowerCase();

/// The cylinders of [stored] that are the diver's untouched [starter] and
/// whose air none of [recorded], the gases a dive computer recorded for the
/// dive, matches: placeholders a merge of that computer's data removes
/// (issue #5798).
///
/// None when [starter] is unknown, or when the computer recorded no gas at
/// all, so a gauge-mode download never empties the dive of cylinders.
List<DiveTank> unclaimedStarterCylinders(
  Iterable<DiveTank> stored,
  Iterable<GasMix> recorded,
  StarterCylinder? starter,
) {
  if (starter == null || recorded.isEmpty) return const [];
  return [
    for (final tank in stored)
      if (isUntouchedStarterCylinder(tank, starter) &&
          !recorded.any((gas) => sameCylinderGas(gas, tank.gasMix)))
        tank,
  ];
}

/// Whether a dive computer read [tank]: a computer recorded it
/// ([isComputerRecordedTank], which a download from before v200 meets by
/// its computer alone), a transmitter reported it, or other computers
/// logged it too.
bool isComputerReadCylinder(DiveTank tank) =>
    isComputerRecordedTank(tank) ||
    tank.transmitterSerial != null ||
    (tank.sharedComputerIds?.isNotEmpty ?? false);
