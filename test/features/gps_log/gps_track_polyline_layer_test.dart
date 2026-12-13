import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/map_track_colors.dart';
import 'package:submersion/features/gps_log/domain/entities/gps_track.dart';
import 'package:submersion/features/gps_log/domain/track_colorization.dart';
import 'package:submersion/features/gps_log/presentation/widgets/gps_track_polyline_layer.dart';

GpsTrackPoint p(int t) =>
    GpsTrackPoint(timestamp: t, latitude: t * 0.001, longitude: 0.0);

TrackRun run(int bucket, int count) => TrackRun(
  points: List.generate(count, (i) => p(bucket * 100 + i)),
  bucket: bucket,
);

void main() {
  group('trackBucketColors', () {
    test('returns one colour per bucket', () {
      final colors = trackBucketColors(TrackColorMode.speed, 8);
      expect(colors.length, 8);
    });

    test('produces visually distinct endpoints', () {
      final colors = trackBucketColors(TrackColorMode.speed, 8);
      expect(colors.first, isNot(equals(colors.last)));
    });

    test('uniform mode returns a single colour', () {
      final colors = trackBucketColors(TrackColorMode.uniform, 8);
      expect(colors.length, 1);
    });

    test('colours come from the map palette, not the theme', () {
      expect(trackBucketColors(TrackColorMode.uniform, 8), [
        MapTrackColors.track,
      ]);
      final speed = trackBucketColors(TrackColorMode.speed, 8);
      expect(speed.first, MapTrackColors.speedRamp.$1);
      expect(speed.last, MapTrackColors.speedRamp.$2);
      final elapsed = trackBucketColors(TrackColorMode.elapsed, 8);
      expect(elapsed.first, MapTrackColors.elapsedRamp.$1);
      expect(elapsed.last, MapTrackColors.elapsedRamp.$2);
    });

    test('runs carry no edge of their own; the layer draws one casing', () {
      final lines = buildTrackPolylines(
        runs: [run(0, 3)],
        mode: TrackColorMode.uniform,
      );
      expect(lines.single.borderStrokeWidth, 0);
      expect(lines.single.color, MapTrackColors.track);
    });
  });

  group('buildTrackPolylines', () {
    test('emits one polyline per run', () {
      final runs = [run(0, 3), run(3, 4), run(7, 2)];
      final lines = buildTrackPolylines(runs: runs, mode: TrackColorMode.speed);
      expect(lines.length, 3);
    });

    test('carries the run index as hitValue for tap resolution', () {
      final runs = [run(0, 3), run(3, 4)];
      final lines = buildTrackPolylines(runs: runs, mode: TrackColorMode.speed);
      expect(lines[0].hitValue, 0);
      expect(lines[1].hitValue, 1);
    });

    test('maps each run to the colour for its bucket', () {
      final colors = trackBucketColors(TrackColorMode.speed, 8);
      final runs = [run(0, 2), run(7, 2)];
      final lines = buildTrackPolylines(runs: runs, mode: TrackColorMode.speed);
      expect(lines[0].color, colors[0]);
      expect(lines[1].color, colors[7]);
    });

    test('uniform mode honours an explicit uniformColor override', () {
      final runs = [run(0, 3)];
      final lines = buildTrackPolylines(
        runs: runs,
        mode: TrackColorMode.uniform,
        uniformColor: const Color(0xFF123456),
      );
      expect(lines.single.color, const Color(0xFF123456));
    });

    test('converts every point to a LatLng in order', () {
      final runs = [run(0, 3)];
      final lines = buildTrackPolylines(
        runs: runs,
        mode: TrackColorMode.uniform,
      );
      expect(lines.single.points.length, 3);
      expect(lines.single.points.first.latitude, closeTo(0.0, 1e-9));
    });

    test('returns empty for no runs', () {
      final lines = buildTrackPolylines(
        runs: const [],
        mode: TrackColorMode.speed,
      );
      expect(lines, isEmpty);
    });

    test('clamps an out-of-range bucket rather than throwing', () {
      final lines = buildTrackPolylines(
        runs: [run(99, 2)],
        mode: TrackColorMode.speed,
      );
      expect(lines.length, 1);
    });
  });
}
