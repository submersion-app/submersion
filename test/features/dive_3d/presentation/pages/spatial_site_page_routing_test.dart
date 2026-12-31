import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/application/spatial_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_feature_providers.dart';
import 'package:submersion/features/dive_3d/presentation/pages/spatial_site_page.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/dive_3d_interactive_viewport.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/site_lake_scene.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_pane.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../lake_map/domain/terrain/sea/sea_fixtures.dart';
import '../../../lake_map/presentation/lake_map_fixtures.dart';
import '../../../site_scape/presentation/site_terrain_pane_test_support.dart'
    show noLake, readyState;

const _site = DiveSite(
  id: 'site-1',
  name: 'Salt Pier',
  location: GeoPoint(12.15, -68.3),
);

void main() {
  testWidgets(
    'a dive with a site routes to SiteTerrainPane with a dive playback context',
    (tester) async {
      final overrides = await getBaseOverrides();
      // Never completes until told to: lets the assertion below observe the
      // frame BEFORE diveProvider resolves, so a regression that reads
      // .valueOrNull before the dive settles (routing to the standalone
      // implementation's own expensive fetch while still loading) would
      // actually fail this test instead of passing once everything settles.
      final completer = Completer<Dive>();
      addTearDown(() {
        if (!completer.isCompleted) {
          completer.complete(
            Dive(id: 'd1', dateTime: DateTime.utc(2026, 7, 28)),
          );
        }
      });
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...overrides,
            diveProvider('d1').overrideWith((ref) => completer.future),
            siteSeascapeProvider((
              siteId: 'site-1',
              isolatePaths: true,
            )).overrideWith((ref) async => readyState()),
            siteFeaturesProvider('site-1').overrideWith((ref) async => []),
            siteActivePathOverlayProvider((
              siteId: 'site-1',
              pathId: 'd1',
              source: PathOverlaySource.dive,
              isolatePaths: true,
            )).overrideWith((ref) async => null),
            noLake,
            // No measured route: the dive stays in the site's seascape.
            spatialReckonedPathProvider('d1').overrideWith((ref) async => null),
          ],
          child: const SpatialSitePage(diveId: 'd1'),
        ),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(SiteTerrainPane), findsNothing);
      expect(find.byType(Dive3dInteractiveViewport), findsNothing);

      completer.complete(
        Dive(id: 'd1', dateTime: DateTime.utc(2026, 7, 28), site: _site),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final pane = tester.widget<SiteTerrainPane>(find.byType(SiteTerrainPane));
      expect(pane.siteId, 'site-1');
      expect(pane.playbackContext, isA<DivePlaybackContext>());
      expect((pane.playbackContext as DivePlaybackContext).diveId, 'd1');
    },
  );

  // A measured route used to get the route-scale standalone scene (#1445),
  // which has no detail levels, markers or features. The site seascape's
  // inner detail grid reads the route fine, so the dive stays there and the
  // route rides on it as the path overlay (#3219).
  testWidgets('a dive with a measured route stays in the site seascape', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          diveProvider('d1').overrideWith(
            (ref) async => Dive(
              id: 'd1',
              dateTime: DateTime.utc(2026, 7, 28),
              site: _site,
            ),
          ),
          siteSeascapeProvider((
            siteId: 'site-1',
            isolatePaths: true,
          )).overrideWith((ref) async => readyState()),
          siteFeaturesProvider('site-1').overrideWith((ref) async => []),
          siteActivePathOverlayProvider((
            siteId: 'site-1',
            pathId: 'd1',
            source: PathOverlaySource.dive,
            isolatePaths: true,
          )).overrideWith((ref) async => null),
          spatialReckonedPathProvider('d1').overrideWith(
            (ref) async => const ReckonedPath(
              points: [
                ReckonedPoint(east: 0, north: 0, depth: 2, timeSeconds: 0),
                ReckonedPoint(east: 30, north: 40, depth: 18, timeSeconds: 600),
              ],
              provenance: PathProvenance.measured,
              minEast: 0,
              maxEast: 30,
              minNorth: 0,
              maxNorth: 40,
              maxDepth: 18,
              durationSeconds: 600,
            ),
          ),
          noLake,
          // The standalone scene must not even be asked for.
          spatialGeometryProvider(
            'd1',
          ).overrideWith((ref) async => fail('route-scale scene requested')),
        ],
        child: const SpatialSitePage(diveId: 'd1'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final pane = tester.widget<SiteTerrainPane>(find.byType(SiteTerrainPane));
    expect(pane.siteId, 'site-1');
    expect((pane.playbackContext as DivePlaybackContext).diveId, 'd1');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a dive at a sea site goes to the pane when the place has a '
      'sea terrain, where today it would go to the standalone view', (
    tester,
  ) async {
    // Neither drawing nor known to be unsupported: a view that found no
    // Flutter GPU would send the page back to the seascape.
    withRendererLoading();
    final overrides = await getBaseOverrides();
    Future<void> open({required bool offered}) => tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          diveProvider('d1').overrideWith(
            (ref) async => Dive(
              id: 'd1',
              dateTime: DateTime.utc(2026, 7, 28),
              site: _site,
            ),
          ),
          lakeMapOfferedProvider.overrideWithValue(true),
          siteLakeProvider.overrideWith((ref, id) async => null),
          // The real switch where it is on: on by default, on a device that
          // can draw the lake renderer.
          if (offered)
            lakeRendererAvailableProvider.overrideWithValue(true)
          else
            seaTerrainOfferedProvider.overrideWithValue(false),
          siteSeaGroundProvider.overrideWith(
            (ref, id) async => const SeaGround(GeoPoint(12.151, -68.299)),
          ),
          seaSquareLoaderProvider.overrideWithValue((cell) async => dry),
          seaPatchLoaderProvider.overrideWithValue((_, _) async => dry),
          lakeSiteOverlayProvider.overrideWith(
            (ref, request) async => const LakeSiteOverlay(
              center: GeoPoint(12.151, -68.299),
              paths: [],
              sites: [],
              features: [],
            ),
          ),
          lakeActivePathProvider.overrideWith((ref, request) async => null),
          lakeMeshPoolProvider.overrideWith((ref) async => null),
          siteSeascapeProvider((
            siteId: 'site-1',
            isolatePaths: true,
          )).overrideWith((ref) async => const SiteSeascapeNoData()),
          siteFeaturesProvider('site-1').overrideWith((ref) async => []),
          spatialReckonedPathProvider('d1').overrideWith((ref) async => null),
        ],
        child: const SpatialSitePage(diveId: 'd1'),
      ),
    );

    await open(offered: true);
    // The dive or route, its site, the lake and the sea terrain each
    // answer in a frame of their own.
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
    final pane = tester.widget<SiteTerrainPane>(find.byType(SiteTerrainPane));
    expect((pane.playbackContext as DivePlaybackContext).diveId, 'd1');
    expect(
      tester.widget<SiteLakeScene>(find.byType(SiteLakeScene)).ground,
      isA<SeaGround>(),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));

    // The same dive in a build without it.
    await open(offered: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(SiteTerrainPane), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a dive whose sea view fails goes to the standalone view and '
      'stays there', (tester) async {
    withRendererLoading();
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          diveProvider('d1').overrideWith(
            (ref) async => Dive(
              id: 'd1',
              dateTime: DateTime.utc(2026, 7, 28),
              site: _site,
            ),
          ),
          lakeMapOfferedProvider.overrideWithValue(true),
          siteLakeProvider.overrideWith((ref, id) async => null),
          lakeRendererAvailableProvider.overrideWithValue(true),
          // The real question: the site, and its own depth square.
          siteProvider.overrideWith((ref, id) async => _site),
          bathymetryGridProvider.overrideWith(
            (ref, cell) async =>
                grid(south: cell.lat, west: cell.lon, depth: (_, _) => 20),
          ),
          lakeNetworkProvider.overrideWith(
            (ref) => Stream.value(NetworkKind.unmetered),
          ),
          seaSquareLoaderProvider.overrideWithValue((cell) async => dry),
          seaPatchLoaderProvider.overrideWithValue((_, _) async => dry),
          lakeSiteOverlayProvider.overrideWith(
            (ref, request) async => LakeSiteOverlay(
              center: _site.location!,
              paths: const [],
              sites: const [],
              features: const [],
            ),
          ),
          lakeActivePathProvider.overrideWith((ref, request) async => null),
          lakeMeshPoolProvider.overrideWith((ref) async => null),
          siteSeascapeProvider((
            siteId: 'site-1',
            isolatePaths: true,
          )).overrideWith((ref) async => const SiteSeascapeNoData()),
          siteFeaturesProvider('site-1').overrideWith((ref) async => []),
          spatialReckonedPathProvider('d1').overrideWith((ref) async => null),
        ],
        child: const SpatialSitePage(diveId: 'd1'),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
    expect(find.byType(SiteTerrainPane), findsOneWidget);

    tester.widget<LakeTerrainView>(find.byType(LakeTerrainView)).onStatus!(
      LakeViewStatus.failed,
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (i > 2) expect(find.byType(SiteTerrainPane), findsNothing);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a lake dive whose lake cannot be read, at a site whose '
      'seascape has no terrain either, falls back to the standalone view', (
    tester,
  ) async {
    final overrides = await getBaseOverrides(lakePack: lakeManifest());
    final water = lakeWater();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          diveProvider('d1').overrideWith(
            (ref) async => Dive(
              id: 'd1',
              dateTime: DateTime.utc(2026, 7, 28),
              site: _site,
            ),
          ),
          lakeMapOfferedProvider.overrideWithValue(true),
          siteLakeProvider.overrideWith((ref, id) async => water),
          lakeSiteOverlayProvider.overrideWith(
            (ref, request) async => LakeSiteOverlay(
              water: water,
              center: const GeoPoint(47.05, 9.05),
              paths: const [],
              sites: const [],
              features: const [],
            ),
          ),
          lakeActivePathProvider.overrideWith((ref, request) async => null),
          lakePackManifestProvider.overrideWith((ref) async => lakeManifest()),
          lakeTileRepositoryProvider.overrideWith(
            (ref) async =>
                LakeTileRepository(cache: LakeTileCache(Directory.systemTemp)),
          ),
          lakeMeshPoolProvider.overrideWith((ref) async => null),
          // The real offline store would reach the device's cache folder.
          offlineLakeCopyProvider.overrideWith((ref, id) async => null),
          siteSeascapeProvider((
            siteId: 'site-1',
            isolatePaths: true,
          )).overrideWith((ref) async => const SiteSeascapeNoData()),
          siteFeaturesProvider('site-1').overrideWith((ref) async => []),
          spatialReckonedPathProvider('d1').overrideWith((ref) async => null),
        ],
        child: const SpatialSitePage(diveId: 'd1'),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(SiteLakeScene), findsOneWidget);

    tester.widget<SiteLakeScene>(find.byType(SiteLakeScene)).onStatus!(
      LakeViewStatus.failed,
      drawnLake(water),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(SiteTerrainPane), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a dive with no site keeps the standalone implementation', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          diveProvider('d1').overrideWith(
            (ref) async => Dive(id: 'd1', dateTime: DateTime.utc(2026, 7, 28)),
          ),
        ],
        child: const SpatialSitePage(diveId: 'd1'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(SiteTerrainPane), findsNothing);
    expect(find.byType(Dive3dInteractiveViewport), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'a dive whose site has no coordinates keeps the standalone implementation',
    (tester) async {
      // SiteTerrainPane would only show a "no coordinates" message there,
      // with no path or timeline; the standalone view still plays it back.
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...overrides,
            diveProvider('d1').overrideWith(
              (ref) async => Dive(
                id: 'd1',
                dateTime: DateTime.utc(2026, 7, 28),
                site: _site,
              ),
            ),
            siteSeascapeProvider((
              siteId: 'site-1',
              isolatePaths: true,
            )).overrideWith((ref) async => const SiteSeascapeNoCoordinates()),
            noLake,
          ],
          child: const SpatialSitePage(diveId: 'd1'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(SiteTerrainPane), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
