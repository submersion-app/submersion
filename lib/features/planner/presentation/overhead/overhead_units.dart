import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';

/// Display and input conversion for an overhead plan's numbers, in the
/// active diver's units (issue #5534). Stored values are metric: bar, litres,
/// L/min and m/min.
class OverheadUnits {
  OverheadUnits(this.units);

  final UnitFormatter units;

  bool get imperialVolume => units.settings.volumeUnit == VolumeUnit.cubicFeet;

  String pressure(double bar) => units.formatPressure(bar);
  double pressureDisplay(double bar) => units.convertPressure(bar);
  double pressureBar(double display) => units.pressureToBar(display);
  String get pressureSymbol => units.pressureSymbol;

  String volume(double liters) => units.formatVolume(liters);

  String sac(double litersPerMin) => units.formatRmv(litersPerMin);
  double sacDisplay(double litersPerMin) => units.convertRmv(litersPerMin);
  double sacLitersPerMin(double display) => units.volumeToLiters(display);
  String get sacSymbol => units.rmvSymbol;

  /// A cylinder as divers name it: its water volume in litres, or in cubic
  /// feet its gas capacity at [startBar].
  String cylinder(double liters, double startBar) =>
      units.formatTankVolume(liters, startBar);
  double cylinderDisplay(double liters, double startBar) =>
      imperialVolume ? units.convertVolume(liters * startBar) : liters;
  double cylinderLiters(double display, double startBar) =>
      imperialVolume ? units.volumeToLiters(display) / startBar : display;
  String get cylinderSymbol => units.volumeSymbol;

  /// A swim speed or a current, per minute in the depth unit.
  String speed(double metersPerMin) =>
      units.formatDepthRate(metersPerMin, decimals: 0);

  /// A current, with one decimal only where it has one: rounded away, a weak
  /// one would read as none.
  String current(double metersPerMin) {
    final tenths = (speedDisplay(metersPerMin) * 10).round();
    return units.formatDepthRate(
      metersPerMin,
      decimals: tenths % 10 == 0 ? 0 : 1,
    );
  }

  double speedDisplay(double metersPerMin) => units.convertDepth(metersPerMin);
  double speedMetersPerMin(double display) => units.depthToMeters(display);
  String get speedSymbol => units.depthRateSymbol;

  String heading(double degrees) => '${degrees.round() % 360}°';

  /// A fraction as a percentage with one decimal, in the locale's notation.
  String percent(double fraction) =>
      '${formatFixedForDisplay(fraction * 100, 1)} %';

  /// A factor (stress, current) with two decimals, in the locale's notation.
  String factor(double value) => formatFixedForDisplay(value, 2);

  /// Gas needed for the worst case; "--" where current leaves no way out to
  /// need it for (issue #5534).
  String need(double liters) => liters.isFinite ? volume(liters) : '--';
}
