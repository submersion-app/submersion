import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_feature_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/site_lake_scene.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/presentation/pages/nav_track_seascape_page.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_pane.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../lake_map/domain/terrain/sea/sea_fixtures.dart';
import '../../../lake_map/presentation/lake_map_fixtures.dart';
import '../../../site_scape/presentation/site_terrain_pane_test_support.dart'
    show noLake, readyState;

NavTrack _track({required String id, String? siteId}) => NavTrack(
  id: id,
  siteId: siteId,
  source: NavTrackSource.seacraftEnc,
  startTime: 0,
  endTime: 60,
  pointCount: 0,
  createdAt: DateTime.utc(2026, 7, 28),
  updatedAt: DateTime.utc(2026, 7, 28),
);

/// Stands in for what siteLakeProvider watches (the site, the pack):
/// bumping it reloads the lake the way a change there does.
class _LakeInputs extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final _lakeInputs = NotifierProvider<_LakeInputs, int>(_LakeInputs.new);

void main() {
  // No Flutter GPU, at once and in every run, bundled ones included.
  setUp(withoutFlutterGpu);

  testWidgets(
    'a route with a site routes to SiteTerrainPane with a nav-track playback context',
    (tester) async {
      final overrides = await getBaseOverrides();
      // Never completes until told to: lets the assertion below observe
      // the frame BEFORE navTrackByIdProvider resolves (see the matching
      // dive-side test for why this matters).
      final completer = Completer<NavTrack>();
      addTearDown(() {
        if (!completer.isCompleted) completer.complete(_track(id: 't1'));
      });
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...overrides,
            navTrackByIdProvider('t1').overrideWith((ref) => completer.future),
            siteSeascapeProvider((
              siteId: 'site-1',
              isolatePaths: true,
            )).overrideWith((ref) async => readyState()),
            noLake,
            siteFeaturesProvider('site-1').overrideWith((ref) async => []),
            siteActivePathOverlayProvider((
              siteId: 'site-1',
              pathId: 't1',
              source: PathOverlaySource.navTrack,
              isolatePaths: true,
            )).overrideWith((ref) async => null),
          ],
          child: const NavTrackSeascapePage(trackId: 't1'),
        ),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(SiteTerrainPane), findsNothing);

      completer.complete(_track(id: 't1', siteId: 'site-1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final pane = tester.widget<SiteTerrainPane>(find.byType(SiteTerrainPane));
      expect(pane.siteId, 'site-1');
      expect(pane.playbackContext, isA<NavTrackPlaybackContext>());
      expect((pane.playbackContext as NavTrackPlaybackContext).trackId, 't1');
    },
  );

  testWidgets('a route with no site keeps the standalone implementation', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          navTrackByIdProvider(
            't1',
          ).overrideWith((ref) async => _track(id: 't1')),
        ],
        child: const NavTrackSeascapePage(trackId: 't1'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(SiteTerrainPane), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'a route whose site has no coordinates keeps the standalone implementation',
    (tester) async {
      // SiteTerrainPane would only show a "no coordinates" message there,
      // with no path or timeline; the standalone view still plays it back.
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...overrides,
            navTrackByIdProvider(
              't1',
            ).overrideWith((ref) async => _track(id: 't1', siteId: 'site-1')),
            siteSeascapeProvider((
              siteId: 'site-1',
              isolatePaths: true,
            )).overrideWith((ref) async => const SiteSeascapeNoCoordinates()),
            noLake,
          ],
          child: const NavTrackSeascapePage(trackId: 't1'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(SiteTerrainPane), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('a route at a sea site goes to the pane when the place has a '
      'sea terrain, where today it would go to its own start', (tester) async {
    // Neither drawing nor known to be unsupported: a view that found no
    // Flutter GPU would send the page back to the seascape.
    withRendererLoading();
    final overrides = await getBaseOverrides();
    Future<void> open({required bool offered}) => tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          lakeMapOfferedProvider.overrideWithValue(true),
          navTrackByIdProvider(
            't1',
          ).overrideWith((ref) async => _track(id: 't1', siteId: 'site-1')),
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
          siteSeascapeProvider((
            siteId: 'site-1',
            isolatePaths: true,
          )).overrideWith((ref) async => const SiteSeascapeNoData()),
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
        ],
        child: const NavTrackSeascapePage(trackId: 't1'),
      ),
    );

    await open(offered: true);
    // The dive or route, its site, the lake and the sea terrain each
    // answer in a frame of their own.
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
    expect(find.byType(SiteTerrainPane), findsOneWidget);
    expect(
      tester.widget<SiteLakeScene>(find.byType(SiteLakeScene)).ground,
      isA<SeaGround>(),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));

    // The same route in a build without it.
    await open(offered: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(SiteTerrainPane), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a route whose sea view fails leaves the pane and stays '
      'away', (tester) async {
    withRendererLoading();
    final overrides = await getBaseOverrides();
    const site = DiveSite(
      id: 'site-1',
      name: 'Salt Pier',
      location: GeoPoint(12.151, -68.299),
    );
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          lakeMapOfferedProvider.overrideWithValue(true),
          navTrackByIdProvider(
            't1',
          ).overrideWith((ref) async => _track(id: 't1', siteId: 'site-1')),
          siteLakeProvider.overrideWith((ref, id) async => null),
          lakeRendererAvailableProvider.overrideWithValue(true),
          // The real question: the site, and its own depth square.
          siteProvider.overrideWith((ref, id) async => site),
          bathymetryGridProvider.overrideWith(
            (ref, cell) async =>
                grid(south: cell.lat, west: cell.lon, depth: (_, _) => 20),
          ),
          lakeNetworkProvider.overrideWith(
            (ref) => Stream.value(NetworkKind.unmetered),
          ),
          seaSquareLoaderProvider.overrideWithValue((cell) async => dry),
          seaPatchLoaderProvider.overrideWithValue((_, _) async => dry),
          siteSeascapeProvider((
            siteId: 'site-1',
            isolatePaths: true,
          )).overrideWith((ref) async => const SiteSeascapeNoData()),
          lakeSiteOverlayProvider.overrideWith(
            (ref, request) async => LakeSiteOverlay(
              center: site.location!,
              paths: const [],
              sites: const [],
              features: const [],
            ),
          ),
          lakeActivePathProvider.overrideWith((ref, request) async => null),
          lakeMeshPoolProvider.overrideWith((ref) async => null),
        ],
        child: const NavTrackSeascapePage(trackId: 't1'),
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

  testWidgets(
    'a route at a site in a pack lake opens the pane without building the '
    'seascape first',
    (tester) async {
      final overrides = await getBaseOverrides();
      final temp = Directory.systemTemp.createTempSync('nav_lake_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final water = lakeWater();
      var seascapeBuilt = false;
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...overrides,
            lakeMapOfferedProvider.overrideWithValue(true),
            navTrackByIdProvider(
              't1',
            ).overrideWith((ref) async => _track(id: 't1', siteId: 'site-1')),
            siteLakeProvider('site-1').overrideWith((ref) async => water),
            siteSeascapeProvider((
              siteId: 'site-1',
              isolatePaths: true,
            )).overrideWith((ref) async {
              seascapeBuilt = true;
              return readyState();
            }),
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
            lakePackManifestProvider.overrideWith(
              (ref) async => lakeManifest(),
            ),
            lakeTileRepositoryProvider.overrideWith(
              (ref) async => LakeTileRepository(cache: LakeTileCache(temp)),
            ),
            lakeMeshPoolProvider.overrideWith((ref) async => null),
            offlineLakeCopyProvider.overrideWith((ref, id) async => null),
          ],
          child: const NavTrackSeascapePage(trackId: 't1'),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(SiteTerrainPane), findsOneWidget);
      expect(find.byType(SiteLakeScene), findsOneWidget);
      expect(seascapeBuilt, isFalse);
    },
  );

  testWidgets('the lake stays while its lookup reloads', (tester) async {
    final overrides = await getBaseOverrides();
    final temp = Directory.systemTemp.createTempSync('nav_lake_reload_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final water = lakeWater();
    final reload = Completer<LakeWater?>();
    addTearDown(() {
      if (!reload.isCompleted) reload.complete(water);
    });
    var seascapeBuilt = false;
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          lakeMapOfferedProvider.overrideWithValue(true),
          navTrackByIdProvider(
            't1',
          ).overrideWith((ref) async => _track(id: 't1', siteId: 'site-1')),
          siteLakeProvider('site-1').overrideWith((ref) async {
            // The first lookup answers; the one after a change never does.
            return ref.watch(_lakeInputs) == 0 ? water : reload.future;
          }),
          siteSeascapeProvider((
            siteId: 'site-1',
            isolatePaths: true,
          )).overrideWith((ref) async {
            seascapeBuilt = true;
            return readyState();
          }),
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
            (ref) async => LakeTileRepository(cache: LakeTileCache(temp)),
          ),
          lakeMeshPoolProvider.overrideWith((ref) async => null),
          offlineLakeCopyProvider.overrideWith((ref, id) async => null),
        ],
        child: const NavTrackSeascapePage(trackId: 't1'),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(SiteLakeScene), findsOneWidget);

    ProviderScope.containerOf(
      tester.element(find.byType(NavTrackSeascapePage)),
    ).read(_lakeInputs.notifier).bump();
    // The frame the reload starts in, which is where a read of the lake
    // that ignores the kept value would fall back. (The fixture has no
    // terrain tiles, so a few frames later the view gives way to the
    // seascape for that reason instead.)
    await tester.pump();

    // Still the lake, not the seascape it would fall back to.
    expect(find.byType(SiteLakeScene), findsOneWidget);
    expect(seascapeBuilt, isFalse);
  });
}
