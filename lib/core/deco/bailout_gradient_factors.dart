import 'dart:math' as math;

/// The gradient factors (0-100) an open-circuit bailout is calculated at,
/// from the [low] and [high] asked for (issue #5924).
///
/// The low is never below the dive's own [normalLow]: the bailout would then
/// owe deeper stops than the loop it leaves, which may already be above them.
/// It never passes the high either, and is held to it, the more conservative
/// of the two readings.
({int low, int high}) heldBailoutGf({
  required int low,
  required int high,
  required int normalLow,
}) {
  final heldHigh = math.max(high, normalLow);
  return (low: low.clamp(normalLow, heldHigh), high: heldHigh);
}

/// The pair a bailout uses for a dive at [normalLow]/[normalHigh] (issue
/// #5924), given the [low] and [high] set for it, null where not set.
///
/// With neither set it is the dive's own pair as it stands, even one with its
/// high below its low: holding that would only make it less conservative.
/// Otherwise each side falls back on the dive's, and [heldBailoutGf] settles
/// the two.
({int low, int high}) resolvedBailoutGf({
  required int? low,
  required int? high,
  required int normalLow,
  required int normalHigh,
}) => low == null && high == null
    ? (low: normalLow, high: normalHigh)
    : heldBailoutGf(
        low: low ?? normalLow,
        high: high ?? normalHigh,
        normalLow: normalLow,
      );
