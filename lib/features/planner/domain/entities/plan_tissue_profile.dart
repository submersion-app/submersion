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
  PlanTissueSample at(double? cursor) {
    if (cursor == null) return bottom;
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
    final sample = samples[low];
    // Use the scheduler's exact bottom state even when the cursor is active.
    return sample.seconds == bottom.seconds ? bottom : sample;
  }
}
