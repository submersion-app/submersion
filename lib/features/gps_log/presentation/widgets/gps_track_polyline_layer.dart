import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/theme/map_track_colors.dart';
import 'package:submersion/features/gps_log/domain/track_colorization.dart';
import 'package:submersion/features/maps/presentation/widgets/map_track_style.dart';

/// Sequential ramp endpoints for each colorization mode.
///
/// Speed runs slow (dark green) to fast (yellow); elapsed time runs start
/// (light amber) to end (magenta). The colours come from [MapTrackColors],
/// not the theme: the map tiles under a track do not change with the theme,
/// and a theme colour turned blue-on-blue over water in dark mode.
List<Color> trackBucketColors(TrackColorMode mode, int buckets) {
  if (mode == TrackColorMode.uniform) return const [MapTrackColors.track];

  final (Color from, Color to) = switch (mode) {
    TrackColorMode.speed => MapTrackColors.speedRamp,
    TrackColorMode.elapsed => MapTrackColors.elapsedRamp,
    TrackColorMode.uniform => (MapTrackColors.track, MapTrackColors.track),
  };

  if (buckets <= 1) return [to];
  return [
    for (var i = 0; i < buckets; i++) Color.lerp(from, to, i / (buckets - 1))!,
  ];
}

List<LatLng> _latLngs(TrackRun run) => [
  for (final p in run.points) LatLng(p.latitude, p.longitude),
];

/// The whole track as one unbroken line, from runs already turned into
/// points: the runs follow on from each other, so it is their points in
/// order, with a point that ends one run and starts the next kept once.
List<LatLng> _joined(List<List<LatLng>> runPoints) {
  final joined = <LatLng>[];
  for (final points in runPoints) {
    for (final point in points) {
      if (joined.isEmpty || joined.last != point) joined.add(point);
    }
  }
  return joined;
}

/// Converts colorization runs into one [Polyline] per run.
///
/// Each polyline carries its run index as [Polyline.hitValue] so a tap can be
/// resolved back to a specific span of the track. The runs carry no edge of
/// their own; [GpsTrackPolylineLayer] draws the edges once, under all of
/// them ([MapTrackStyle.underlay]).
List<Polyline<int>> buildTrackPolylines({
  required List<TrackRun> runs,
  required TrackColorMode mode,
  double strokeWidth = 4.0,
  Color? uniformColor,
}) {
  return _runPolylines(
    runs: runs,
    runPoints: [for (final run in runs) _latLngs(run)],
    mode: mode,
    strokeWidth: strokeWidth,
    uniformColor: uniformColor,
  );
}

List<Polyline<int>> _runPolylines({
  required List<TrackRun> runs,
  required List<List<LatLng>> runPoints,
  required TrackColorMode mode,
  required double strokeWidth,
  Color? uniformColor,
}) {
  if (runs.isEmpty) return const [];

  final colors = trackBucketColors(mode, kTrackColorBuckets);

  return [
    for (var i = 0; i < runs.length; i++)
      MapTrackStyle.line<int>(
        points: runPoints[i],
        color: mode == TrackColorMode.uniform
            ? (uniformColor ?? colors.first)
            : colors[runs[i].bucket.clamp(0, colors.length - 1)],
        strokeWidth: strokeWidth,
        hitValue: i,
      ),
  ];
}

/// Draws a colorized track as flutter_map layers: the edges under the whole
/// track as one line ([MapTrackStyle.underlay]), then the coloured runs on
/// top. Only the runs answer a tap.
class GpsTrackPolylineLayer extends StatelessWidget {
  const GpsTrackPolylineLayer({
    super.key,
    required this.runs,
    required this.mode,
    this.strokeWidth = 4.0,
    this.uniformColor,
    this.hitNotifier,
  });

  final List<TrackRun> runs;
  final TrackColorMode mode;
  final double strokeWidth;
  final Color? uniformColor;
  final LayerHitNotifier<int>? hitNotifier;

  @override
  Widget build(BuildContext context) {
    // Each run's points are built once and shared by both layers.
    final runPoints = [for (final run in runs) _latLngs(run)];
    return Stack(
      children: [
        // No hit notifier: a tap resolves against the coloured runs only.
        PolylineLayer(
          key: MapTrackStyle.underlayKey,
          polylines: MapTrackStyle.underlay([
            _joined(runPoints),
          ], strokeWidth: strokeWidth),
        ),
        PolylineLayer<int>(
          hitNotifier: hitNotifier,
          polylines: _runPolylines(
            runs: runs,
            runPoints: runPoints,
            mode: mode,
            strokeWidth: strokeWidth,
            uniformColor: uniformColor,
          ),
        ),
      ],
    );
  }
}
