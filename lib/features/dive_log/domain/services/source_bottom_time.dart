import 'package:submersion/features/dive_log/domain/entities/profile_series.dart';
import 'package:submersion/features/dive_log/domain/services/bottom_time_calculator.dart';

/// The bottom time one data source's own profile yields, in seconds.
///
/// A source row stores what its computer measured, the runtime; bottom time
/// is derived from a profile with a depth threshold and is never stored in
/// its place (issue #2421). Anything that rebuilds a dive's bottom time from
/// a single source (split, a primary swap) derives it here instead.
///
/// The source's series are the ones it owns by [sourceId]; a series that
/// predates the owning-source column and carries no owner counts when it
/// shares the source's [computerId]. A series another source owns never
/// counts. Among several, the primary series wins. The result never exceeds
/// [runtimeSeconds]; null when there is no series or it is too sparse.
int? sourceBottomTimeSeconds(
  Iterable<ProfileSeries> series, {
  required String sourceId,
  required String? computerId,
  required int? runtimeSeconds,
}) {
  final chosen = _sourceSeries(
    series,
    sourceId: sourceId,
    computerId: computerId,
  );
  if (chosen == null) return null;
  return BottomTimeCalculator.secondsFromSamples([
    for (final sample in chosen.samples)
      (timestamp: sample.timestamp, depth: sample.depth),
  ], totalDurationSeconds: runtimeSeconds);
}

/// The average depth one data source's own profile yields: the plain mean
/// of its samples, as a dive whose samples speak for it stores (see
/// `profileDepthSummary`). The series is chosen as for
/// [sourceBottomTimeSeconds]; null when there is none or it has no samples.
/// A dive rebuilt from a source whose row reports no average takes this,
/// never the average of the recording that left.
double? sourceAvgDepth(
  Iterable<ProfileSeries> series, {
  required String sourceId,
  required String? computerId,
}) {
  final samples = _sourceSeries(
    series,
    sourceId: sourceId,
    computerId: computerId,
  )?.samples;
  if (samples == null || samples.isEmpty) return null;
  return samples.fold<double>(0, (sum, s) => sum + s.depth) / samples.length;
}

/// The series [sourceId] owns, or that predates the owning-source column and
/// shares [computerId]; the primary one among several, else the first.
ProfileSeries? _sourceSeries(
  Iterable<ProfileSeries> series, {
  required String sourceId,
  required String? computerId,
}) {
  final owned = [
    for (final s in series)
      if (s.sourceId == sourceId ||
          (s.sourceId == null &&
              computerId != null &&
              s.computerId == computerId))
        s,
  ];
  if (owned.isEmpty) return null;
  return owned.firstWhere((s) => s.isPrimary, orElse: () => owned.first);
}
