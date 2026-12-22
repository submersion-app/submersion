import 'dart:math' as math;

/// The range of an equipment set geofence's radius and the logarithmic scale
/// its slider moves along (issue #5380).
///
/// The range runs from a single bay to a whole region: 500 m to 500 km. On a
/// linear slider that range leaves the first few kilometres, where most
/// fences sit, in a sliver at the left end, so the slider position is the
/// logarithm of the radius instead: each third of the slider multiplies the
/// radius by ten.
abstract final class GeofenceRadiusScale {
  static const double minMeters = 500;
  static const double maxMeters = 500000;

  /// A new fence's radius: one dive area.
  static const double defaultMeters = 15000;

  static final double _logSpan = math.log(maxMeters / minMeters);

  /// [meters] clamped to the range.
  static double clamp(double meters) =>
      meters.clamp(minMeters, maxMeters).toDouble();

  /// The slider position, 0 to 1, of [meters].
  static double toPosition(double meters) =>
      math.log(clamp(meters) / minMeters) / _logSpan;

  /// The radius at slider [position], snapped with [snap].
  static double fromPosition(double position) => snap(
    minMeters * math.exp(position.clamp(0.0, 1.0).toDouble() * _logSpan),
  );

  /// One screen-reader step along the slider, as a fraction of its track: the
  /// same 5% a Flutter slider without divisions steps by.
  static const double step = 0.05;

  /// [meters] moved one [step] up or down the slider, snapped and clamped.
  /// The map's resize handle offers this to screen readers, which cannot drag.
  static double nudge(double meters, {required bool up}) =>
      fromPosition(toPosition(meters) + (up ? step : -step));

  /// [meters] clamped to the range and rounded to a step that grows with it
  /// (50 m under 1 km, 100 m under 10 km, 1 km under 100 km, then 10 km), so
  /// the readout shows a round number however the radius was set.
  static double snap(double meters) {
    final clamped = clamp(meters);
    final increment = clamped < 1000
        ? 50.0
        : clamped < 10000
        ? 100.0
        : clamped < 100000
        ? 1000.0
        : 10000.0;
    return clamp((clamped / increment).round() * increment);
  }
}
