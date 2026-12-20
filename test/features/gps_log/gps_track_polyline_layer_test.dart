import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/theme/map_track_colors.dart';
import 'package:submersion/features/gps_log/domain/entities/gps_track.dart';
import 'package:submersion/features/gps_log/domain/track_colorization.dart';
import 'package:submersion/features/gps_log/presentation/widgets/gps_track_polyline_layer.dart';
import 'package:submersion/features/maps/presentation/widgets/map_track_style.dart';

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

    test('a single bucket is the end of the ramp', () {
      expect(trackBucketColors(TrackColorMode.speed, 1), [
        MapTrackColors.speedRamp.$2,
      ]);
    });
  });

  group('buildTrackPolylines', () {
    test('runs carry no edge of their own; the layer draws the edges', () {
      final lines = buildTrackPolylines(
        runs: [run(0, 3)],
        mode: TrackColorMode.uniform,
      );
      expect(lines.single.borderStrokeWidth, 0);
      expect(lines.single.color, MapTrackColors.track);
    });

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

  group('GpsTrackPolylineLayer', () {
    // Two runs along one meridian through the map centre, sharing the point
    // where one ends and the next starts.
    GpsTrackPoint at(double lat) =>
        GpsTrackPoint(timestamp: 0, latitude: lat, longitude: 0);
    final runs = [
      TrackRun(points: [at(-0.002), at(-0.001), at(0)], bucket: 0),
      TrackRun(points: [at(0), at(0.001), at(0.002)], bucket: 7),
    ];

    Future<void> pump(
      WidgetTester tester, {
      LayerHitNotifier<int>? hitNotifier,
    }) {
      return tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FlutterMap(
              options: const MapOptions(
                initialCenter: LatLng(0, 0),
                initialZoom: 16,
              ),
              children: [
                GpsTrackPolylineLayer(
                  runs: runs,
                  mode: TrackColorMode.speed,
                  hitNotifier: hitNotifier,
                ),
              ],
            ),
          ),
        ),
      );
    }

    testWidgets('draws the edges below the runs, as one unbroken line', (
      tester,
    ) async {
      await pump(tester);

      final stack = tester.widget<Stack>(
        find
            .descendant(
              of: find.byType(GpsTrackPolylineLayer),
              matching: find.byType(Stack),
            )
            .first,
      );
      final [underlay, lines] = stack.children;
      expect(underlay.key, MapTrackStyle.underlayKey);
      expect(lines, isA<PolylineLayer<int>>());

      // One line of edges along the whole track, with the shared point kept
      // once: the dark edge, with the light edge as its border.
      final edge = (underlay as PolylineLayer).polylines.single;
      expect(edge.points, hasLength(5));
      expect(edge.points.first.latitude, closeTo(-0.002, 1e-9));
      expect(edge.points.last.latitude, closeTo(0.002, 1e-9));
      expect(edge.color, MapTrackColors.casing);
      expect(edge.borderColor, MapTrackColors.halo);
      expect((lines as PolylineLayer<int>).polylines, hasLength(2));
    });

    testWidgets('only the runs answer a tap', (tester) async {
      final hitNotifier = LayerHitNotifier<int>(null);
      addTearDown(hitNotifier.dispose);
      await pump(tester, hitNotifier: hitNotifier);

      final stack = tester.widget<Stack>(
        find
            .descendant(
              of: find.byType(GpsTrackPolylineLayer),
              matching: find.byType(Stack),
            )
            .first,
      );
      final [underlay, lines] = stack.children;
      expect((underlay as PolylineLayer).hitNotifier, isNull);
      expect((lines as PolylineLayer<int>).hitNotifier, same(hitNotifier));

      // Just below the centre, on the first run.
      final centre = tester.getCenter(find.byType(FlutterMap));
      await tester.tapAt(centre + const Offset(0, 20));
      // Past the map's double-tap window, so no gesture timer is left.
      await tester.pump(const Duration(seconds: 1));
      expect(hitNotifier.value?.hitValues, [0]);
    });
  });
}
