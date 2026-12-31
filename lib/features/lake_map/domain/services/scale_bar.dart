import 'dart:math' as math;

import 'package:submersion/core/constants/units.dart';

/// What a scale bar shows: its length on the ground in metres, and that
/// length as a round number in the diver's unit.
typedef ScaleBarStep = ({double meters, String label});

/// The longest bar with a round length (1, 2 or 5 times a power of ten) that
/// covers at most [maxMeters] of ground; null for a view without an extent.
///
/// Kilometres and miles go down to whole metres and feet, as in
/// `UnitFormatter.formatGeoDistance`.
ScaleBarStep? scaleBarStep(double maxMeters, DistanceUnit unit) {
  if (!maxMeters.isFinite || maxMeters <= 0) return null;
  final metric = unit == DistanceUnit.kilometers;
  final bigMeters = 1000 * unit.convert(1, DistanceUnit.kilometers);
  final smallMeters = metric
      ? 1.0
      : DepthUnit.feet.convert(1, DepthUnit.meters);
  final big = maxMeters >= bigMeters;
  final unitMeters = big ? bigMeters : smallMeters;
  final steps = maxMeters / unitMeters;
  final power = math.pow(10, (math.log(steps) / math.ln10).floor()).toDouble();
  final value =
      power * [5, 2, 1].firstWhere((f) => f * power <= steps, orElse: () => 1);
  final symbol = big
      ? unit.symbol
      : (metric ? DepthUnit.meters : DepthUnit.feet).symbol;
  final number = value >= 1 ? value.round().toString() : '$value';
  return (meters: value * unitMeters, label: '$number $symbol');
}
