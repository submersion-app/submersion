import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/constants/units.dart';

/// Litres of gas at one bar in a cubic foot: the ideal-gas factor the dive
/// log's tank size display and the tank editor convert with.
const double _litersPerCuft = 28.3168;

/// A cylinder's size in cubic feet, by the rule the dive log displays tank
/// sizes with: a rated preset's published capacity when [waterLiters] and
/// [workingPressureBar] match one, otherwise the ideal-gas figure.
///
/// The diver's gas model plays no part, as it plays none in that display, so
/// the converter and the logbook never disagree about the same tank. An AL80
/// therefore reads 77.4, its rating, not the 81.1 its water volume would give.
double ratedCuftFor(double waterLiters, double workingPressureBar) =>
    TankPresets.matchBySpecs(
      waterLiters,
      workingPressureBar,
    )?.ratedCapacityCuft ??
    waterLiters * workingPressureBar / _litersPerCuft;

/// The water volume behind [ratedCuft] at [workingPressureBar], the inverse of
/// [ratedCuftFor]: a preset's rating reads back as that preset's water volume,
/// anything else through the ideal-gas inverse.
double waterLitersFor(double ratedCuft, double workingPressureBar) =>
    TankPresets.matchByCapacity(ratedCuft, workingPressureBar)?.volumeLiters ??
    ratedCuft * _litersPerCuft / workingPressureBar;

/// Litres of gas per bar of pressure drop in the cylinder: what joins a SAC
/// (pressure per minute) to an RMV (volume per minute).
///
/// Rated capacity over working pressure, the "tank factor" divers use by
/// hand, built on [ratedCuftFor] so it agrees with the cylinder size the
/// converter shows. For an unrated cylinder it is the water volume.
double litersPerBar(double waterLiters, double workingPressureBar) =>
    ratedCuftFor(waterLiters, workingPressureBar) *
    _litersPerCuft /
    workingPressureBar;

/// The preset [waterLiters] and [workingPressureBar] describe, rated or not,
/// for a "Matches AL80" caption; null when they match none.
TankPreset? presetMatching(double waterLiters, double workingPressureBar) =>
    TankPresets.matchAnyBySpecs(waterLiters, workingPressureBar);

const List<TankPreset> _metricChoices = [
  TankPresets.steel10,
  TankPresets.steel12,
  TankPresets.steel15,
];

const List<TankPreset> _imperialChoices = [
  TankPresets.al63,
  TankPresets.al80,
  TankPresets.hp100,
  TankPresets.al100,
  TankPresets.hp120,
];

/// The quick-pick cylinders, the same ones the gas calculators offer, with
/// the diver's own list ([unit]) first.
List<TankPreset> cylinderChoices(VolumeUnit unit) => unit == VolumeUnit.liters
    ? const [..._metricChoices, ..._imperialChoices]
    : const [..._imperialChoices, ..._metricChoices];

/// The cylinder the converter starts on: Steel 12 for a diver in litres, AL80
/// for one in cubic feet.
TankPreset defaultCylinder(VolumeUnit unit) =>
    unit == VolumeUnit.liters ? TankPresets.steel12 : TankPresets.al80;
