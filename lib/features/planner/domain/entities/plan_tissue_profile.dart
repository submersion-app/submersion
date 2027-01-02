import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';

typedef PlanTissueSample = ({int seconds, double depth, BuhlmannState state});

/// States retained from the chart replay, including the seed and surfacing.
/// Keep the environment with them, even when previewing a contingency.
class PlanTissueProfile {
  const PlanTissueProfile({
    required this.samples,
    required this.bottom,
    required this.environment,
    required this.gfLow,
    required this.gfHigh,
  });

  final List<PlanTissueSample> samples;

  /// Default reading at the end of the deepest leg, or at loop failure
  /// when the displayed profile is a bailout.
  final PlanTissueSample bottom;
  final DiveEnvironment environment;
  final double gfLow;
  final double gfHigh;

  /// Report a real sample with its own clock, never interpolate pressures.
  PlanTissueSample at(double? cursor) =>
      cursor == null ? bottom : sampleAt(indexAt(cursor));

  /// Which of [samples] is nearest to [cursor] seconds.
  int indexAt(double cursor) {
    var low = 0;
    var high = samples.length - 1;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (cursor <= (samples[mid].seconds + samples[mid + 1].seconds) / 2) {
        high = mid;
      } else {
        low = mid + 1;
      }
    }
    return low;
  }

  /// The reading at [index] of [samples]. The bottom is the scheduler's exact
  /// bottom state, as when no time is chosen.
  PlanTissueSample sampleAt(int index) {
    final sample = samples[index];
    return sample.seconds == bottom.seconds ? bottom : sample;
  }

  /// Whether [other] reads the same depths at the same times, so a time
  /// chosen on one still means the same point of the dive on the other.
  bool sameTimelineAs(PlanTissueProfile other) {
    if (identical(samples, other.samples)) return true;
    if (samples.length != other.samples.length) return false;
    for (var i = 0; i < samples.length; i++) {
      final a = samples[i], b = other.samples[i];
      if (a.seconds != b.seconds || a.depth != b.depth) return false;
    }
    return true;
  }
}
