/// Pure bottom-time computation shared by the Dive entity and the dive
/// computer repository.
///
/// Bottom time is defined as surface departure to the start of the final
/// ascent (US Navy / dive-table convention): the descent counts; stops
/// shallower than the threshold (safety stops, shallow deco) do not,
/// while a stop deeper than the threshold -- a deep stop -- still counts
/// (the accepted trade-off in the design spec). The start of the final
/// ascent is approximated as the last profile sample at or deeper than a
/// depth threshold, which makes multilevel dives (a deep excursion followed by a
/// long shallower tail) measure correctly -- the retired heuristic (time
/// at/above 85% of max depth) collapsed them to the deep segment only.
class BottomTimeCalculator {
  BottomTimeCalculator._();

  /// Depth (meters) below which a sample never marks the end of bottom
  /// time; keeps shallow safety stops (3-5 m) out of the bottom phase.
  static const double defaultAbsoluteFloorMeters = 6.0;

  /// Fraction of max depth used for the ascent threshold on deeper dives,
  /// so mid-depth multilevel tails still count as bottom.
  static const double defaultMaxDepthFraction = 0.33;

  /// Cap on the threshold as a fraction of max depth. Guarantees the
  /// deepest sample always qualifies; without it, dives shallower than the
  /// absolute floor could never produce a result.
  static const double defaultThresholdCapFraction = 0.85;

  /// The depth the final ascent starts from on a dive to [maxDepth] meters:
  /// the last sample this deep or deeper ends the bottom time.
  static double ascentThresholdMeters(
    double maxDepth, {
    double absoluteFloorMeters = defaultAbsoluteFloorMeters,
    double maxDepthFraction = defaultMaxDepthFraction,
    double thresholdCapFraction = defaultThresholdCapFraction,
  }) {
    var threshold = maxDepth * maxDepthFraction;
    if (threshold < absoluteFloorMeters) threshold = absoluteFloorMeters;
    final cap = maxDepth * thresholdCapFraction;
    return threshold > cap ? cap : threshold;
  }

  /// Bottom time in seconds from (timestamp, depth) samples, or null when
  /// the profile is too small or degenerate. Samples need not be sorted;
  /// timestamps are seconds from dive start, depths are meters.
  ///
  /// [totalDurationSeconds] is the dive's own reported total duration. When
  /// given, the result never exceeds it: bottom time is a strict subset of
  /// total dive time by definition, so a larger number is always wrong. The
  /// case that motivated the bound (issue #1642) is a sample stream that
  /// keeps logging at the surface after the dive ended; on a shallow dive the
  /// threshold sits so close to the surface that wave action or sensor noise
  /// in that tail can register as the start of the final ascent.
  static int? secondsFromSamples(
    List<({int timestamp, double depth})> samples, {
    double absoluteFloorMeters = defaultAbsoluteFloorMeters,
    double maxDepthFraction = defaultMaxDepthFraction,
    double thresholdCapFraction = defaultThresholdCapFraction,
    int? totalDurationSeconds,
  }) {
    if (samples.length < 3) return null;

    final sorted = [...samples]
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    var maxDepth = 0.0;
    for (final sample in sorted) {
      if (sample.depth > maxDepth) maxDepth = sample.depth;
    }
    if (maxDepth <= 0) return null;

    final threshold = ascentThresholdMeters(
      maxDepth,
      absoluteFloorMeters: absoluteFloorMeters,
      maxDepthFraction: maxDepthFraction,
      thresholdCapFraction: thresholdCapFraction,
    );

    int? ascentStart;
    for (var i = sorted.length - 1; i >= 0; i--) {
      if (sorted[i].depth >= threshold) {
        ascentStart = sorted[i].timestamp;
        break;
      }
    }
    if (ascentStart == null) return null;

    var bottomSeconds = ascentStart - sorted.first.timestamp;
    if (totalDurationSeconds != null && bottomSeconds > totalDurationSeconds) {
      bottomSeconds = totalDurationSeconds;
    }
    return bottomSeconds > 0 ? bottomSeconds : null;
  }

  /// Bottom time in seconds for a dive a computer recorded: the one the
  /// source reported when it gives one (issue #1798), bounded by
  /// [totalDurationSeconds] so it cannot come out longer than the dive
  /// (issue #1642), else the one worked out from [samples].
  ///
  /// Null when neither gives one. Never falls back to the total duration:
  /// that is the runtime, ascent and stops included (issue #5184).
  static int? secondsForRecordedDive({
    int? reportedSeconds,
    required List<({int timestamp, double depth})> samples,
    required int totalDurationSeconds,
  }) {
    if (reportedSeconds != null) {
      return reportedSeconds < totalDurationSeconds
          ? reportedSeconds
          : totalDurationSeconds;
    }
    return secondsFromSamples(
      samples,
      totalDurationSeconds: totalDurationSeconds,
    );
  }
}
