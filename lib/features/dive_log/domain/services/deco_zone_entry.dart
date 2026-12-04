import 'package:submersion/features/dive_log/domain/services/bottom_time_calculator.dart';

/// One moment of a dive: where the diver is and where the deco zone starts.
typedef DecoZoneSample = ({int seconds, double depthMeters, double zoneMeters});

/// Where the final ascent enters the deco zone.
typedef DecoZoneEntry = ({double seconds, double depthMeters});

/// Where the final ascent of [samples] enters the deco zone, or null when it
/// never does (issue #5275).
///
/// With [ascentStartSeconds], the moment a planned ascent leaves the bottom,
/// it is the first entry from there on: a long stop can clear the tissues
/// past the diver, who then enters again on leaving it, and that is not where
/// the decompression started. A diver already in the zone by then entered it
/// before.
///
/// Otherwise it is the last entry at or deeper than the depth that ends
/// bottom time, which rules out the same second entry near the surface. With
/// no entry that deep, the deepest one.
DecoZoneEntry? decoZoneEntryOf(
  List<DecoZoneSample> samples, {
  int? ascentStartSeconds,
}) {
  final entries = _entries(samples);
  if (ascentStartSeconds == null) return _lastDeepEntry(samples, entries);
  for (final entry in entries) {
    if (entry.seconds >= ascentStartSeconds &&
        !_insideAt(samples, ascentStartSeconds)) {
      return entry;
    }
  }
  return _lastDeepEntry(samples, [
    for (final entry in entries)
      if (entry.seconds < ascentStartSeconds) entry,
  ]);
}

/// Whether the diver was in the zone at the last of [samples] by [seconds].
bool _insideAt(List<DecoZoneSample> samples, int seconds) {
  var inside = false;
  for (final sample in samples) {
    if (sample.seconds > seconds) break;
    inside = sample.depthMeters < sample.zoneMeters;
  }
  return inside;
}

/// Every crossing from at or below the zone to shallower than it.
List<DecoZoneEntry> _entries(List<DecoZoneSample> samples) {
  final entries = <DecoZoneEntry>[];
  for (var i = 1; i < samples.length; i++) {
    final before = samples[i - 1];
    final after = samples[i];
    final gapBefore = before.depthMeters - before.zoneMeters;
    final gapAfter = after.depthMeters - after.zoneMeters;
    if (gapBefore < 0 || gapAfter >= 0) continue;
    final t = gapBefore / (gapBefore - gapAfter);
    entries.add((
      seconds: before.seconds + (after.seconds - before.seconds) * t,
      depthMeters:
          before.depthMeters + (after.depthMeters - before.depthMeters) * t,
    ));
  }
  return entries;
}

DecoZoneEntry? _lastDeepEntry(
  List<DecoZoneSample> samples,
  List<DecoZoneEntry> entries,
) {
  var maxDepth = 0.0;
  for (final sample in samples) {
    if (sample.depthMeters > maxDepth) maxDepth = sample.depthMeters;
  }
  final threshold = BottomTimeCalculator.ascentThresholdMeters(maxDepth);
  DecoZoneEntry? lastDeep;
  DecoZoneEntry? deepest;
  for (final entry in entries) {
    if (entry.depthMeters >= threshold) lastDeep = entry;
    if (deepest == null || entry.depthMeters > deepest.depthMeters) {
      deepest = entry;
    }
  }
  return lastDeep ?? deepest;
}
