import 'package:submersion/features/dive_log/domain/services/bottom_time_calculator.dart';

/// One moment of a dive: where the diver is and where the deco zone starts.
typedef DecoZoneSample = ({int seconds, double depthMeters, double zoneMeters});

/// Where the final ascent enters the deco zone.
typedef DecoZoneEntry = ({double seconds, double depthMeters});

/// Where the final ascent of [samples] enters the deco zone, or null when it
/// never does (issue #5275).
///
/// The last entry at or deeper than the depth that ends bottom time. A long
/// oxygen stop can clear the tissues past the diver, who then enters again
/// near the surface; that is not where the decompression started. With no
/// entry that deep, the deepest one.
DecoZoneEntry? decoZoneEntryOf(List<DecoZoneSample> samples) {
  var maxDepth = 0.0;
  for (final sample in samples) {
    if (sample.depthMeters > maxDepth) maxDepth = sample.depthMeters;
  }
  final threshold = BottomTimeCalculator.ascentThresholdMeters(maxDepth);

  DecoZoneEntry? lastDeep;
  DecoZoneEntry? deepest;
  for (var i = 1; i < samples.length; i++) {
    final before = samples[i - 1];
    final after = samples[i];
    final gapBefore = before.depthMeters - before.zoneMeters;
    final gapAfter = after.depthMeters - after.zoneMeters;
    if (gapBefore < 0 || gapAfter >= 0) continue;
    final t = gapBefore / (gapBefore - gapAfter);
    final entry = (
      seconds: before.seconds + (after.seconds - before.seconds) * t,
      depthMeters:
          before.depthMeters + (after.depthMeters - before.depthMeters) * t,
    );
    if (entry.depthMeters >= threshold) lastDeep = entry;
    if (deepest == null || entry.depthMeters > deepest.depthMeters) {
      deepest = entry;
    }
  }
  return lastDeep ?? deepest;
}
