import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/bathymetry/data/terrain_imagery_service.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/terrain_imagery_frame.dart';
import 'package:submersion/features/dive_3d/application/spatial_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/dead_reckoning_service.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_3d/domain/scene_3d.dart';
import 'package:submersion/features/dive_3d/domain/spatial/spatial_geometry_service.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/dive_3d_interactive_viewport.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/time_scrub_bar.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/nav_track/application/nav_track_scene_providers.dart';
import 'package:submersion/features/nav_track/presentation/pages/nav_track_seascape_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

ReckonedPath _reckoned() {
  const n = 10;
  return const DeadReckoningService().reckon(
    times: [for (var i = 0; i < n; i++) (i * 20).toDouble()],
    depths: [for (var i = 0; i < n; i++) (i * 1.5)],
    headings: [for (var i = 0; i < n; i++) (i * 6).toDouble()],
    swimSpeedMps: 0.4,
  );
}

void main() {
  Future<void> pumpStandalone(WidgetTester tester) async {
    final overrides = await getBaseOverrides();
    final path = _reckoned();
    final scene = const SpatialGeometryService().build(path, siteMaxDepth: 15);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          navTrackSceneProvider(
            't1',
          ).overrideWith((ref) async => SpatialSceneResult(scene: scene)),
        ],
        child: const NavTrackSeascapePage(trackId: 't1'),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows a loading indicator while the scene resolves', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    final completer = Completer<void>();
    addTearDown(() {
      if (!completer.isCompleted) completer.complete();
    });
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          // Never completes during the test: pump once without settling to
          // observe the loading state.
          navTrackSceneProvider('t1').overrideWith((ref) async {
            await completer.future;
            return null;
          }),
        ],
        child: const NavTrackSeascapePage(trackId: 't1'),
      ),
    );
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    completer.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('shows the no-scene message when the route has no scene', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          navTrackSceneProvider('t1').overrideWith((ref) async => null),
        ],
        child: const NavTrackSeascapePage(trackId: 't1'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('This track has no usable seascape.'), findsOneWidget);
    expect(find.byType(Dive3dInteractiveViewport), findsNothing);
  });

  testWidgets('shows the no-scene message when the scene has no layers', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    final path = _reckoned();
    final scene = const SpatialGeometryService().build(path, siteMaxDepth: 15);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          navTrackSceneProvider('t1').overrideWith(
            (ref) async => SpatialSceneResult(
              scene: Scene3d(
                layers: const [],
                markers: scene.markers,
                bounds: scene.bounds,
              ),
            ),
          ),
        ],
        child: const NavTrackSeascapePage(trackId: 't1'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('This track has no usable seascape.'), findsOneWidget);
  });

  testWidgets('renders the 3D viewport and scrub bar for a populated scene', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    final path = _reckoned();
    final scene = const SpatialGeometryService().build(path, siteMaxDepth: 15);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          navTrackSceneProvider(
            't1',
          ).overrideWith((ref) async => SpatialSceneResult(scene: scene)),
        ],
        child: const NavTrackSeascapePage(trackId: 't1'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
    expect(find.byType(TimeScrubBar), findsOneWidget);
    expect(find.text('Track seascape'), findsOneWidget);

    final viewport = tester.widget<Dive3dInteractiveViewport>(
      find.byType(Dive3dInteractiveViewport),
    );
    expect(viewport.scene, scene);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  group('over real terrain', () {
    Dive3dInteractiveViewport viewport(WidgetTester tester) =>
        tester.widget(find.byType(Dive3dInteractiveViewport));

    Future<void> pumpTerrain(
      WidgetTester tester, {
      TerrainImagery? imagery,
    }) async {
      final overrides = await getBaseOverrides();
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
        _reckoned(),
        grid: grid,
        gridCenter: const GeoPoint(0, 0),
      );
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            ...overrides,
            navTrackSceneProvider('t1').overrideWith(
              (ref) async => SpatialSceneResult(
                scene: built.scene,
                grid: grid,
                contourLabels: built.contourLabels,
                imagery: imagery,
              ),
            ),
          ],
          child: const NavTrackSeascapePage(trackId: 't1'),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('contours and steep walls follow the shared choice', (
      tester,
    ) async {
      await pumpTerrain(tester);
      expect(viewport(tester).visibleOverlays, {
        SceneOverlay.markers,
        SceneOverlay.water,
        SceneOverlay.contours,
      });
      await tester.tap(find.text('Steep walls'));
      await tester.pump();
      await tester.tap(find.text('Contours'));
      await tester.pump();
      expect(viewport(tester).visibleOverlays, {
        SceneOverlay.markers,
        SceneOverlay.water,
        SceneOverlay.steepWalls,
      });
      final saved = ProviderScope.containerOf(
        tester.element(find.byType(NavTrackSeascapePage)),
      ).read(settingsProvider).seascapeAppearance.visibleOverlays;
      expect(saved, contains(SceneOverlay.steepWalls));
      expect(saved, isNot(contains(SceneOverlay.contours)));
    });

    testWidgets('the map imagery is laid over it', (tester) async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xFF336699), BlendMode.src);
      final image = recorder.endRecording().toImageSync(4, 4);
      addTearDown(image.dispose);
      await pumpTerrain(
        tester,
        imagery: TerrainImagery(
          image: image,
          frame: const TerrainImageryFrame(
            u0MercX: 0,
            u1MercX: 1,
            v0MercY: 0,
            v1MercY: 1,
            whiteU: 0.25,
            whiteV: 0.75,
          ),
        ),
      );
      expect(viewport(tester).terrainImagery, same(image));
      expect(viewport(tester).imageryWhiteTexel, (u: 0.25, v: 0.75));
    });
  });

  testWidgets('a seafloor made up from the track has no terrain switches', (
    tester,
  ) async {
    await pumpStandalone(tester);
    expect(find.text('Contours'), findsNothing);
    expect(find.text('Steep walls'), findsNothing);
  });

  testWidgets('its settings open from the app bar', (tester) async {
    await pumpStandalone(tester);
    await tester.tap(find.byTooltip('3D view settings'));
    await tester.pumpAndSettle();
    expect(find.text('Terrain appearance'), findsOneWidget);
    expect(find.text('Controls'), findsOneWidget);
    expect(tester.takeException(), isNull);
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

    await tester.pump(const Duration(seconds: 31));

    expect(find.byIcon(Icons.play_arrow), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('shows the no-scene message when the scene fails to build', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          navTrackSceneProvider(
            't1',
          ).overrideWith((ref) async => throw StateError('no terrain')),
        ],
        child: const NavTrackSeascapePage(trackId: 't1'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('This track has no usable seascape.'), findsOneWidget);
    expect(find.byType(Dive3dInteractiveViewport), findsNothing);
  });
}
