import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// [dives] in the same order, each without a stored surface interval given
/// the gap the dive page shows, from the previous dive's exit (issue #5999
/// follow-up). A [Dive] carries only the stored value, which a manually
/// logged history mostly lacks, so the PDF logbook printed no interval for
/// most dives. A dive that already carries one keeps it; a first dive, with
/// no previous dive, stays without. One batched read.
Future<List<Dive>> hydrateSurfaceIntervals(
  List<Dive> dives, {
  DiveRepository? repository,
}) async {
  final missing = [
    for (final dive in dives)
      if (dive.surfaceInterval == null) dive.id,
  ];
  if (missing.isEmpty) return dives;
  final byDive = await (repository ?? DiveRepository()).getSurfaceIntervalsFor(
    missing,
  );
  return [
    for (final dive in dives)
      if (dive.surfaceInterval == null && byDive[dive.id] != null)
        dive.copyWith(surfaceInterval: byDive[dive.id])
      else
        dive,
  ];
}
