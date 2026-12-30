import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/application/spatial_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/dead_reckoning_service.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/dive_3d/domain/spatial/spatial_geometry_service.dart';
import 'package:submersion/features/dive_3d/presentation/pages/spatial_site_page.dart';
import 'package:submersion/features/dive_3d/presentation/renderer/tissue_chrome_painters.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/dive_3d_interactive_viewport.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track_point.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_scape/presentation/overlay_bar_handle.dart';
import 'package:submersion/features/site_scape/presentation/overlay_bar_provider.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

ReckonedPath reckoned() {
  const n = 30;
  return const DeadReckoningService().reckon(
    times: [for (var i = 0; i < n; i++) (i * 20).toDouble()],
    depths: [for (var i = 0; i < n; i++) (i < 15 ? i * 2.0 : (30 - i) * 2.0)],
    headings: [for (var i = 0; i < n; i++) (i * 6).toDouble()],
    swimSpeedMps: 0.4,
  );
}

/// Placed nowhere: these are about the standalone view.
Future<List<Override>> _overrides({NavTrack? primaryNavTrack}) async => [
  ...await getBaseOverrides(primaryNavTrack: primaryNavTrack),
  divePositionProvider.overrideWith((ref, id) => null),
];

void main() {
  Future<void> pumpStandalone(WidgetTester tester) async {
    final overrides = await _overrides();
    final path = reckoned();
    final scene = const SpatialGeometryService().build(path, siteMaxDepth: 30);
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          spatialReckonedPathProvider('d1').overrideWith((ref) async => path),
          spatialGeometryProvider(
            'd1',
          ).overrideWith((ref) async => SpatialSceneResult(scene: scene)),
        ],
        child: const SpatialSitePage(diveId: 'd1'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('renders the seascape and the honesty captions', (tester) async {
    final overrides = await _overrides();
    final path = reckoned();
    final scene = const SpatialGeometryService().build(path, siteMaxDepth: 30);
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          spatialReckonedPathProvider('d1').overrideWith((ref) async => path),
          spatialGeometryProvider(
            'd1',
          ).overrideWith((ref) async => SpatialSceneResult(scene: scene)),
        ],
        child: const SpatialSitePage(diveId: 'd1'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
    // The reconstruction captions are always shown.
    expect(find.text('Synthesized seafloor'), findsOneWidget);
    expect(find.text('Estimated path (dead reckoning)'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('real-terrain scene shows chips and legend, contours on', (
    tester,
  ) async {
    final overrides = await _overrides();
    final path = reckoned();
    // Sloping 5 -> 45 m grid: contours and a labeled 25 m major exist.
    final grid = BathymetryGrid(
      originLat: 0,
      originLon: 0,
      cellSizeLatDeg: 100.0 / 110540.0,
      cellSizeLonDeg: 100.0 / 111320.0,
      rows: 3,
      cols: 3,
      depthsMeters: const [5, 5, 5, 25, 25, 25, 45, 45, 45],
      sourceId: 'gmrt',
      resolutionMeters: 61,
      fetchedAt: DateTime.utc(2026, 8, 15),
    );
    final built = const SpatialGeometryService().buildWithFrame(
      path,
      grid: grid,
      gridCenter: const GeoPoint(0, 0),
    );
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          spatialReckonedPathProvider('d1').overrideWith((ref) async => path),
          spatialGeometryProvider('d1').overrideWith(
            (ref) async => SpatialSceneResult(
              scene: built.scene,
              bathymetrySourceId: 'gmrt',
              bathymetryResolutionMeters: 61,
              axisInputs: built.frame,
              grid: grid,
              contourLabels: built.contourLabels,
            ),
          ),
        ],
        child: const SpatialSitePage(diveId: 'd1'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final viewport = tester.widget<Dive3dInteractiveViewport>(
      find.byType(Dive3dInteractiveViewport),
    );
    expect(viewport.visibleOverlays, contains(SceneOverlay.contours));
    expect(viewport.visibleOverlays, contains(SceneOverlay.water));
    expect(viewport.chartMode, isFalse);
    expect(viewport.contourLabels, isNotEmpty);
    expect(find.text('Contours'), findsOneWidget);
    expect(find.text('Steep walls'), findsOneWidget);

    // The same remembered choice as the site's view (issue #6202).
    await tester.tap(find.text('Steep walls'));
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SpatialSitePage)),
    );
    Set<SceneOverlay> saved() =>
        container.read(settingsProvider).seascapeAppearance.visibleOverlays;
    Set<SceneOverlay> shown() => tester
        .widget<Dive3dInteractiveViewport>(
          find.byType(Dive3dInteractiveViewport),
        )
        .visibleOverlays;
    expect(saved(), contains(SceneOverlay.steepWalls));
    expect(shown(), contains(SceneOverlay.steepWalls));
    await tester.tap(find.text('Contours'));
    await tester.pump();
    expect(saved(), isNot(contains(SceneOverlay.contours)));
    expect(shown(), isNot(contains(SceneOverlay.contours)));
    // The depth labels go with their lines.
    final chrome = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .expand((p) => [p.painter, p.foregroundPainter])
        .whereType<AxisChromePainter>();
    expect(chrome, isNotEmpty);
    expect(chrome.every((p) => p.contourLabels == null), isTrue);

    // Markers have no switch here, so hiding them elsewhere leaves them on.
    await container
        .read(settingsProvider.notifier)
        .setSeascapeAppearance(const SeascapeAppearance(visibleOverlays: {}));
    await tester.pump();
    expect(shown(), {SceneOverlay.markers, SceneOverlay.water});
    expect(find.byKey(const ValueKey('seascapeDepthLegend')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('seascapeAppearanceButton')),
      findsOneWidget,
    );

    // The switches fold away here as in every other terrain view.
    await tester.tap(find.byType(OverlayBarHandle));
    await tester.pump();
    expect(find.byType(FilterChip), findsNothing);
    expect(container.read(overlayBarOpenProvider), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('play toggles to pause and back', (tester) async {
    await pumpStandalone(tester);

    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.byIcon(Icons.pause));
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('scrubbing while playing stops playback', (tester) async {
    await pumpStandalone(tester);

    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);

    await tester.drag(find.byType(Slider), const Offset(20, 0));
    await tester.pump();

    expect(find.byIcon(Icons.play_arrow), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the play icon returns when the timeline ends', (tester) async {
    await pumpStandalone(tester);
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);

    await tester.pump(const Duration(seconds: 46));

    expect(find.byIcon(Icons.play_arrow), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('synthesized scene hides chips and legend', (tester) async {
    final overrides = await _overrides();
    final path = reckoned();
    final scene = const SpatialGeometryService().build(path, siteMaxDepth: 30);
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          spatialReckonedPathProvider('d1').overrideWith((ref) async => path),
          spatialGeometryProvider(
            'd1',
          ).overrideWith((ref) async => SpatialSceneResult(scene: scene)),
        ],
        child: const SpatialSitePage(diveId: 'd1'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Contours'), findsNothing);
    expect(find.byKey(const ValueKey('seascapeDepthLegend')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'the "Show underwater track" toggle appears only when a track is linked, and '
    'switching it off falls back to the dead-reckoned estimate',
    (tester) async {
      final route = NavTrack(
        id: 'route-1',
        diveId: 'd1',
        source: NavTrackSource.seacraftEnc,
        startTime: 0,
        endTime: 20000,
        pointCount: 3,
        points: const [
          NavTrackPoint(timestamp: 0, north: 0, east: 0, depth: 0),
          NavTrackPoint(timestamp: 10, north: 10, east: 0, depth: 5),
          NavTrackPoint(timestamp: 20, north: 20, east: 0, depth: 0),
        ],
        createdAt: DateTime(2026, 9, 10),
        updatedAt: DateTime(2026, 9, 10),
      );
      final overrides = await _overrides(primaryNavTrack: route);
      final measuredScene = const SpatialGeometryService().build(
        reckoned(),
        siteMaxDepth: 30,
      );
      final estimateScene = const SpatialGeometryService().build(
        reckoned(),
        siteMaxDepth: 30,
      );

      await tester.pumpWidget(
        testApp(
          overrides: [
            ...overrides,
            spatialGeometryProvider('d1').overrideWith((ref) async {
              final showRoute = ref.watch(showMeasuredRouteProvider('d1'));
              return SpatialSceneResult(
                scene: showRoute ? measuredScene : estimateScene,
              );
            }),
          ],
          child: const SpatialSitePage(diveId: 'd1'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final toggleFinder = find.byKey(
        const ValueKey('spatial-site-show-route-toggle'),
      );
      expect(toggleFinder, findsOneWidget);
      // On by default: showMeasuredRouteProvider defaults to true.
      expect(tester.widget<FilterChip>(toggleFinder).selected, isTrue);

      await tester.tap(toggleFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.widget<FilterChip>(toggleFinder).selected, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'the "Show underwater track" toggle is absent with no track linked',
    (tester) async {
      final overrides = await _overrides();
      final path = reckoned();
      final scene = const SpatialGeometryService().build(
        path,
        siteMaxDepth: 30,
      );
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...overrides,
            spatialReckonedPathProvider('d1').overrideWith((ref) async => path),
            spatialGeometryProvider(
              'd1',
            ).overrideWith((ref) async => SpatialSceneResult(scene: scene)),
          ],
          child: const SpatialSitePage(diveId: 'd1'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.byKey(const ValueKey('spatial-site-show-route-toggle')),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('shows a message when the path cannot be reconstructed', (
    tester,
  ) async {
    final overrides = await _overrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          spatialReckonedPathProvider('d1').overrideWith((ref) async => null),
          spatialGeometryProvider('d1').overrideWith((ref) async => null),
        ],
        child: const SpatialSitePage(diveId: 'd1'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      find.text('Not enough data to reconstruct the dive path'),
      findsOneWidget,
    );
  });
}
