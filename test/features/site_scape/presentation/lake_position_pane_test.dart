import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/application/spatial_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/dive_3d/domain/spatial/spatial_geometry_service.dart';
import 'package:submersion/features/dive_3d/presentation/pages/spatial_site_page.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/scene_player_bar.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_scene_subject.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/site_lake_scene.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_scape/presentation/lake_position_pane.dart';
import 'package:submersion/features/site_scape/presentation/site_lake_pane_body.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_pane.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';
import '../../lake_map/domain/terrain/sea/sea_fixtures.dart';
import '../../lake_map/presentation/lake_map_fixtures.dart';

const _entry = GeoPoint(47.05, 9.05);
const _located = DiveSite(
  id: 'site-1',
  name: 'Harbour',
  location: GeoPoint(47.06, 9.06),
);

ReckonedPath _pathOf(PathProvenance provenance) => ReckonedPath(
  points: const [],
  provenance: provenance,
  minEast: 0,
  maxEast: 0,
  minNorth: 0,
  maxNorth: 0,
  maxDepth: 0,
  durationSeconds: 0,
);

/// What the standalone view draws, with its timeline.
final _standaloneScene = SpatialSceneResult(
  scene: const SpatialGeometryService().build(
    const ReckonedPath(
      points: [
        ReckonedPoint(east: 0, north: 0, depth: 5, timeSeconds: 0),
        ReckonedPoint(east: 40, north: 20, depth: 18, timeSeconds: 600),
      ],
      provenance: PathProvenance.deadReckoned,
      minEast: 0,
      maxEast: 40,
      minNorth: 0,
      maxNorth: 20,
      maxDepth: 18,
      durationSeconds: 600,
    ),
    siteMaxDepth: 30,
  ),
);

NavTrack _route(GeoPoint start) => NavTrack(
  id: 'route-1',
  diveId: 'd1',
  source: NavTrackSource.seacraftEnc,
  startTime: 0,
  endTime: 20000,
  pointCount: 0,
  anchorLatitude: start.latitude,
  anchorLongitude: start.longitude,
  createdAt: DateTime.utc(2026, 9, 10),
  updatedAt: DateTime.utc(2026, 9, 10),
);

/// The 3D page of a dive without a site to place it at (issue #6203).
void main() {
  setUp(withRendererLoading);

  Future<void> pumpDive(
    WidgetTester tester, {
    GeoPoint? entry = _entry,
    DiveSite? site,
    bool inLake = true,
    bool offered = true,
    bool unsupported = false,
    bool canDraw = true,
    bool hasPath = true,
    // Whether the dive has a path besides its linked route.
    bool hasEstimate = true,
    bool seaOffered = false,
    bool seaGround = false,
    // With the real question behind it: the position's own depth square.
    bool realSeaGround = false,
    GeoPoint? routeStart,
    bool routeShown = false,
    // Whose lake is not known before [answer], if ever.
    GeoPoint? unanswered,
    Future<LakeWater?>? answer,
    // Answers whether a place has a sea terrain, in place of [seaGround].
    Future<SeaGround?>? seaLookup,
    Size? surface,
    Widget child = const SpatialSitePage(diveId: 'd1'),
  }) async {
    if (surface != null) {
      await tester.binding.setSurfaceSize(surface);
      addTearDown(() => tester.binding.setSurfaceSize(null));
    }
    final overrides = await getBaseOverrides(
      lakePack: lakeManifest(),
      primaryNavTrack: routeStart == null ? null : _route(routeStart),
    );
    final water = lakeWater();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          diveProvider('d1').overrideWith(
            (ref) async => Dive(
              id: 'd1',
              dateTime: DateTime.utc(2026, 7, 28),
              entryLocation: entry,
              site: site,
            ),
          ),
          spatialReckonedPathProvider.overrideWith(
            (ref, id) async => _pathOf(
              routeShown && ref.watch(showMeasuredRouteProvider(id))
                  ? PathProvenance.measured
                  : PathProvenance.deadReckoned,
            ),
          ),
          lakeMapOfferedProvider.overrideWithValue(offered),
          lakeRendererUnsupportedProvider.overrideWith((ref) => unsupported),
          lakeRendererAvailableProvider.overrideWithValue(canDraw),
          lakeAtProvider.overrideWith(
            (ref, point) => point == unanswered
                ? answer ?? Completer<LakeWater?>().future
                : Future.value(inLake ? water : null),
          ),
          lakeSitesProvider.overrideWith((ref, id) async => const [_located]),
          // At sea the overlay lists the diver's sites nearby.
          sitesProvider.overrideWith((ref) async => const [_located]),
          siteLakeProvider.overrideWith((ref, id) async => null),
          // Left to the real switch where it is on (on by default, on a
          // device that can draw).
          if (!seaOffered) seaTerrainOfferedProvider.overrideWithValue(false),
          if (realSeaGround) ...[
            bathymetryGridProvider.overrideWith(
              (ref, cell) async =>
                  grid(south: cell.lat, west: cell.lon, depth: (_, _) => 20),
            ),
            lakeNetworkProvider.overrideWith(
              (ref) => Stream.value(NetworkKind.unmetered),
            ),
          ] else
            seaGroundAtProvider.overrideWith(
              (ref, position) =>
                  seaLookup ??
                  Future.value(seaGround ? SeaGround(position) : null),
            ),
          seaSquareLoaderProvider.overrideWithValue((cell) async => dry),
          seaPatchLoaderProvider.overrideWithValue((_, _) async => dry),
          spatialGeometryProvider.overrideWith(
            (ref, id) async => _standaloneScene,
          ),
          siteSeascapeProvider.overrideWith(
            (ref, request) async => const SiteSeascapeNoCoordinates(),
          ),
          lakePositionPathProvider.overrideWith((ref, request) async {
            final measured =
                routeShown &&
                ref.watch(showMeasuredRouteProvider(request.path.pathId));
            return hasPath && (measured || hasEstimate)
                ? (
                    path: LakeOverlayPath(
                      id: 'd1',
                      active: true,
                      points: [
                        const LakeOverlayPoint(
                          longitude: 9.05,
                          latitude: 47.05,
                        ),
                        LakeOverlayPoint(
                          longitude: 9.06,
                          latitude: measured ? 47.06 : 47.07,
                          depthMeters: 30,
                        ),
                      ],
                      timesSeconds: const [0, 600],
                    ),
                    provenance: measured
                        ? PathProvenance.measured
                        : PathProvenance.deadReckoned,
                    sourceLabel: null,
                    hasLinkedRoute: routeStart != null,
                  )
                : null;
          }),
          lakePackManifestProvider.overrideWith((ref) async => lakeManifest()),
          lakeTileRepositoryProvider.overrideWith(
            (ref) async =>
                LakeTileRepository(cache: LakeTileCache(Directory.systemTemp)),
          ),
          lakeMeshPoolProvider.overrideWith((ref) async => null),
          offlineLakeCopyProvider.overrideWith((ref, id) async => null),
        ],
        child: child,
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a dive without a site whose entry lies in a pack lake opens in '
      'the lake renderer, with its timeline', (tester) async {
    await pumpDive(tester);
    final scene = tester.widget<SiteLakeScene>(find.byType(SiteLakeScene));
    expect(scene.subject, isA<LakePositionSubject>());
    expect((scene.subject as LakePositionSubject).position, _entry);
    expect(scene.ground.id, 'ch-test');
    expect(find.byType(ScenePlayerBar), findsOneWidget);
    expect(find.text('Estimated path (dead reckoning)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('a dive without a site at a place at sea opens in the lake '
      'renderer where the build offers it', (tester) async {
    await pumpDive(tester, inLake: false, seaOffered: true, seaGround: true);
    expect(find.byType(LakePositionPane), findsOneWidget);
    final scene = tester.widget<SiteLakeScene>(find.byType(SiteLakeScene));
    expect(scene.ground, const SeaGround(_entry));
    expect(scene.subject, isA<LakePositionSubject>());
    await close(tester);
  });

  testWidgets('a dive at sea keeps the standalone view where the build does '
      'not offer it, or the place has no sea terrain', (tester) async {
    await pumpDive(tester, inLake: false, seaGround: true);
    expect(find.byType(LakePositionPane), findsNothing);
    await close(tester);
    await pumpDive(tester, inLake: false, seaOffered: true);
    expect(find.byType(LakePositionPane), findsNothing);
    await close(tester);
  });

  testWidgets('a sea view that fails gives way to the standalone view and '
      'stays there', (tester) async {
    await pumpDive(
      tester,
      inLake: false,
      seaOffered: true,
      realSeaGround: true,
    );
    expect(find.byType(LakePositionPane), findsOneWidget);
    tester.widget<LakeTerrainView>(find.byType(LakeTerrainView)).onStatus!(
      LakeViewStatus.failed,
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (i > 2) expect(find.byType(LakePositionPane), findsNothing);
    }
    await close(tester);
  });

  testWidgets('a dive in a pack lake opens on its lake, sea terrain or '
      'not', (tester) async {
    await pumpDive(tester, seaOffered: true, seaGround: true);
    final scene = tester.widget<SiteLakeScene>(find.byType(SiteLakeScene));
    expect(scene.ground, isA<LakeGround>());
    await close(tester);
  });

  testWidgets('offers no switch for features or paths, but a chart', (
    tester,
  ) async {
    await pumpDive(tester);
    for (final label in ['Markers', 'Contours', 'Steep walls']) {
      expect(find.widgetWithText(FilterChip, label), findsOneWidget);
    }
    // Features belong to a site, and its one path is always drawn.
    for (final label in ['Dive paths', 'Features']) {
      expect(find.widgetWithText(FilterChip, label), findsNothing);
    }
    LakeTerrainView view() =>
        tester.widget<LakeTerrainView>(find.byType(LakeTerrainView));
    expect(view().chart, isFalse);
    await tester.tap(find.byKey(const ValueKey('seascapeChartButton')));
    await tester.pump();
    expect(view().chart, isTrue);
    expect(find.byKey(const ValueKey('seascapeHomeButton')), findsOneWidget);
    await close(tester);
  });

  testWidgets('its switches reach the scene and every other terrain view', (
    tester,
  ) async {
    await pumpDive(tester);
    Set<SceneOverlay> visible() =>
        tester.widget<SiteLakeScene>(find.byType(SiteLakeScene)).visible;
    await tester.tap(find.text('Steep walls'));
    await tester.tap(find.text('Contours'));
    await tester.pump();
    expect(visible(), {
      SceneOverlay.markers,
      SceneOverlay.paths,
      SceneOverlay.steepWalls,
      SceneOverlay.features,
    });
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SiteLakeScene)),
    );
    expect(
      container.read(settingsProvider).seascapeAppearance.visibleOverlays,
      visible(),
    );
    await close(tester);
  });

  testWidgets('its appearance sheet opens without a site', (tester) async {
    await pumpDive(tester);
    await tester.tap(find.byKey(const ValueKey('seascapeAppearanceButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('seascapeWallAngleSlider')), findsOne);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('fits a phone', (tester) async {
    await pumpDive(tester, surface: const Size(360, 640));
    expect(find.byType(SiteLakeScene), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  for (final entry in [_entry, null]) {
    testWidgets('a linked route places the dive at its own start, with '
        '${entry == null ? 'no' : 'another'} GPS entry', (tester) async {
      const start = GeoPoint(47.055, 9.055);
      await pumpDive(tester, entry: entry, routeStart: start, routeShown: true);
      final scene = tester.widget<SiteLakeScene>(find.byType(SiteLakeScene));
      expect((scene.subject as LakePositionSubject).position, start);
      await close(tester);
    });
  }

  testWidgets('switching the linked route off moves the dive to its entry and '
      'keeps the timeline running', (tester) async {
    const start = GeoPoint(47.055, 9.055);
    await pumpDive(tester, routeStart: start, routeShown: true);
    GeoPoint position() =>
        (tester.widget<SiteLakeScene>(find.byType(SiteLakeScene)).subject
                as LakePositionSubject)
            .position;
    double time() => tester
        .widget<SiteLakePaneBody>(find.byType(SiteLakePaneBody))
        .scrub
        .value;
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    await tester.pump(const Duration(seconds: 9));
    final before = time();
    expect(before, closeTo(0.2, 0.01));
    expect(position(), start);

    await tester.tap(
      find.byKey(const ValueKey('spatial-site-show-route-toggle')),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.byType(LakePositionPane), findsOneWidget, reason: 'pump $i');
    }
    expect(position(), _entry);
    expect(time(), greaterThan(before));
    expect(find.byIcon(Icons.pause), findsOneWidget);
    await close(tester);
  });

  const estimated = 'Estimated path (dead reckoning)';

  Future<void> switchTrack(WidgetTester tester) async {
    await tester.tap(
      find.byKey(const ValueKey('spatial-site-show-route-toggle')),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  testWidgets('the path shown stays with its terrain until the place moved to '
      'is known', (tester) async {
    const start = GeoPoint(47.055, 9.055);
    final entryLake = Completer<LakeWater?>();
    await pumpDive(
      tester,
      routeStart: start,
      routeShown: true,
      unanswered: _entry,
      answer: entryLake.future,
    );
    LakePositionSubject subject() =>
        tester.widget<SiteLakeScene>(find.byType(SiteLakeScene)).subject
            as LakePositionSubject;
    LakeOverlayPath path() => tester
        .widget<LakeTerrainView>(find.byType(LakeTerrainView))
        .paths
        .single;
    final measured = path();
    expect(find.text(estimated), findsNothing);
    await tester.tap(find.byIcon(Icons.play_arrow));

    // Every frame of it: neither another path nor none.
    await tester.tap(
      find.byKey(const ValueKey('spatial-site-show-route-toggle')),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      expect(subject().position, start, reason: 'pump $i');
      expect(path(), same(measured), reason: 'pump $i');
      expect(find.text(estimated), findsNothing, reason: 'pump $i');
      expect(find.byIcon(Icons.pause), findsOneWidget, reason: 'pump $i');
    }

    entryLake.complete(lakeWater());
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(subject().position, _entry);
    expect(path(), isNot(same(measured)));
    expect(find.text(estimated), findsOneWidget);
    expect(find.byIcon(Icons.pause), findsOneWidget);
    await close(tester);
  });

  testWidgets('a path that changes where it is takes over in place', (
    tester,
  ) async {
    await pumpDive(tester, routeStart: _entry, routeShown: true);
    expect(find.text(estimated), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('spatial-site-show-route-toggle')),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.byType(ScenePlayerBar), findsOneWidget, reason: 'pump $i');
    }
    expect(find.text(estimated), findsOneWidget);
    await close(tester);
  });

  testWidgets('playback stops when the path is gone where the dive stays', (
    tester,
  ) async {
    await pumpDive(
      tester,
      routeStart: _entry,
      routeShown: true,
      hasEstimate: false,
    );
    final player = tester
        .widget<ScenePlayerBar>(find.byType(ScenePlayerBar))
        .player;
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(player.isPlaying, isTrue);
    ProviderScope.containerOf(
      tester.element(find.byType(LakePositionPane)),
    ).read(showMeasuredRouteProvider('d1').notifier).state = false;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(find.byType(ScenePlayerBar), findsNothing);
    expect(player.isPlaying, isFalse);
    await close(tester);
  });

  for (final site in [null, const DiveSite(id: 'bare', name: 'Bare')]) {
    testWidgets('the timeline runs on in the standalone view and back, '
        '${site == null ? 'without a site' : 'at a site without '
                  'coordinates'}', (tester) async {
      await pumpDive(
        tester,
        entry: null,
        site: site,
        routeStart: const GeoPoint(47.055, 9.055),
        routeShown: true,
      );
      double time() => tester
          .widget<ScenePlayerBar>(find.byType(ScenePlayerBar))
          .player
          .position
          .value;
      await tester.tap(find.byIcon(Icons.play_arrow));
      await tester.pump();
      await tester.pump(const Duration(seconds: 9));
      final before = time();
      expect(before, closeTo(0.2, 0.01));

      // Without a GPS entry the estimated path has no place in the lake.
      await switchTrack(tester);
      expect(find.byType(LakePositionPane), findsNothing);
      final standalone = time();
      expect(standalone, inExclusiveRange(before, before + 0.02));
      expect(find.byIcon(Icons.pause), findsOneWidget);

      await switchTrack(tester);
      expect(find.byType(LakePositionPane), findsOneWidget);
      expect(time(), inExclusiveRange(standalone, standalone + 0.02));
      expect(find.byIcon(Icons.pause), findsOneWidget);
      await close(tester);
    });
  }

  testWidgets('another path starts its own timeline', (tester) async {
    LakePositionPage pageOf(String diveId) => LakePositionPage(
      position: FutureProvider((ref) async => _entry),
      playbackContext: DivePlaybackContext(diveId),
      title: diveId,
      fallback: (_) => const SizedBox.shrink(),
    );
    final shown = ValueNotifier(pageOf('d1'));
    addTearDown(shown.dispose);
    await pumpDive(
      tester,
      child: ValueListenableBuilder(
        valueListenable: shown,
        builder: (context, page, _) => page,
      ),
    );
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    await tester.pump(const Duration(seconds: 9));
    shown.value = pageOf('d2');
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(find.text('d2'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(
      tester
          .widget<SiteLakePaneBody>(find.byType(SiteLakePaneBody))
          .scrub
          .value,
      0,
    );
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('the standalone view stays as well while the place moved to is '
      'looked up', (tester) async {
    const elsewhere = GeoPoint(47.055, 9.055);
    await pumpDive(
      tester,
      inLake: false,
      unanswered: elsewhere,
      child: LakePositionPage(
        position: FutureProvider(
          (ref) async =>
              ref.watch(showMeasuredRouteProvider('d1')) ? _entry : elsewhere,
        ),
        playbackContext: const DivePlaybackContext('d1'),
        title: 'd1',
        fallback: (_) => const Scaffold(body: TextField()),
      ),
    );
    final standalone = tester.state(find.byType(TextField));
    ProviderScope.containerOf(
      tester.element(find.byType(TextField)),
    ).read(showMeasuredRouteProvider('d1').notifier).state = false;
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.state(find.byType(TextField)), same(standalone));
    await close(tester);
  });

  Future<void> fail(WidgetTester tester) async {
    tester.widget<LakeTerrainView>(find.byType(LakeTerrainView)).onStatus!(
      LakeViewStatus.failed,
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  testWidgets('a lake view that fails is not kept while its sea terrain is '
      'looked up', (tester) async {
    final sea = Completer<SeaGround?>();
    await pumpDive(tester, seaOffered: true, seaLookup: sea.future);
    expect(find.byType(LakePositionPane), findsOneWidget);
    await tester.tap(find.byIcon(Icons.play_arrow));
    await fail(tester);
    expect(find.byType(LakePositionPane), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // Longer than the whole timeline, which waits for a view to show it.
    await tester.pump(const Duration(seconds: 60));
    sea.complete(const SeaGround(_entry));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(
      tester.widget<SiteLakeScene>(find.byType(SiteLakeScene)).ground,
      const SeaGround(_entry),
    );
    expect(find.byIcon(Icons.pause), findsOneWidget);
    await close(tester);
  });

  testWidgets('a view kept for a moved dive still gives way when it fails', (
    tester,
  ) async {
    await pumpDive(
      tester,
      routeStart: const GeoPoint(47.055, 9.055),
      routeShown: true,
      unanswered: _entry,
    );
    ProviderScope.containerOf(
      tester.element(find.byType(LakePositionPane)),
    ).read(showMeasuredRouteProvider('d1').notifier).state = false;
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(find.byType(LakePositionPane), findsOneWidget);
    await fail(tester);
    expect(find.byType(LakePositionPane), findsNothing);
    await close(tester);
  });

  testWidgets('a lake that failed is not tried again when the dive moves '
      'within it', (tester) async {
    const elsewhere = GeoPoint(47.055, 9.055);
    await pumpDive(
      tester,
      child: LakePositionPage(
        position: FutureProvider(
          (ref) async =>
              ref.watch(showMeasuredRouteProvider('d1')) ? _entry : elsewhere,
        ),
        playbackContext: const DivePlaybackContext('d1'),
        title: 'd1',
        fallback: (_) => const Scaffold(body: TextField()),
      ),
    );
    await fail(tester);
    final standalone = tester.state(find.byType(TextField));
    ProviderScope.containerOf(
      tester.element(find.byType(TextField)),
    ).read(showMeasuredRouteProvider('d1').notifier).state = false;
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.byType(LakePositionPane), findsNothing, reason: 'pump $i');
    }
    expect(tester.state(find.byType(TextField)), same(standalone));
    await close(tester);
  });

  testWidgets('another path waits for its own place, without the last one', (
    tester,
  ) async {
    const elsewhere = GeoPoint(47.055, 9.055);
    LakePositionPage pageOf(String diveId, GeoPoint position) =>
        LakePositionPage(
          position: FutureProvider((ref) async => position),
          playbackContext: DivePlaybackContext(diveId),
          title: diveId,
          fallback: (_) => const SizedBox.shrink(),
        );
    final shown = ValueNotifier(pageOf('d1', _entry));
    addTearDown(shown.dispose);
    await pumpDive(
      tester,
      unanswered: elsewhere,
      child: ValueListenableBuilder(
        valueListenable: shown,
        builder: (context, page, _) => page,
      ),
    );
    expect(find.byType(LakePositionPane), findsOneWidget);
    shown.value = pageOf('d2', elsewhere);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(find.text('d2'), findsOneWidget);
    expect(find.byType(LakePositionPane), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await close(tester);
  });

  testWidgets('a linked route that is not shown leaves it to the entry', (
    tester,
  ) async {
    await pumpDive(tester, routeStart: const GeoPoint(47.055, 9.055));
    final scene = tester.widget<SiteLakeScene>(find.byType(SiteLakeScene));
    expect((scene.subject as LakePositionSubject).position, _entry);
    await close(tester);
  });

  testWidgets('a site without coordinates leaves it to the entry', (
    tester,
  ) async {
    await pumpDive(
      tester,
      site: const DiveSite(id: 'bare', name: 'Bare'),
    );
    expect(find.byType(LakePositionPane), findsOneWidget);
    await close(tester);
  });

  testWidgets('a dive without a usable path says so', (tester) async {
    await pumpDive(tester, hasPath: false);
    expect(find.byType(SiteLakeScene), findsOneWidget);
    expect(find.byType(ScenePlayerBar), findsNothing);
    await close(tester);
  });

  for (final (name, pump) in [
    ('no entry position', (WidgetTester t) => pumpDive(t, entry: null)),
    (
      'an entry in no pack lake',
      (WidgetTester t) => pumpDive(t, inLake: false),
    ),
    (
      'a build without the lake map',
      (WidgetTester t) => pumpDive(t, offered: false),
    ),
    (
      'a lake view that found the device cannot draw it',
      (WidgetTester t) => pumpDive(t, unsupported: true),
    ),
    (
      'a device known not to draw it before any lake view was tried',
      (WidgetTester t) => pumpDive(t, canDraw: false),
    ),
  ]) {
    testWidgets('keeps the standalone view with $name', (tester) async {
      await pump(tester);
      expect(find.byType(LakePositionPane), findsNothing);
      expect(find.byType(SiteTerrainPane), findsNothing);
      await close(tester);
    });
  }

  for (final status in [
    LakeViewStatus.unsupported,
    LakeViewStatus.failed,
    LakeViewStatus.empty,
  ]) {
    testWidgets('falls back once the lake view reports ${status.name}', (
      tester,
    ) async {
      await pumpDive(tester);
      // As the view itself reports it, with the terrain it was given.
      tester.widget<LakeTerrainView>(find.byType(LakeTerrainView)).onStatus!(
        status,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(LakePositionPane), findsNothing);
      await close(tester);
    });
  }
}
