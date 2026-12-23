import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/dive_3d_interactive_viewport.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_feature_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/site_lake_scene.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/presentation/pages/nav_track_seascape_page.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_pane.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../lake_map/presentation/lake_map_fixtures.dart';
import '../../../site_scape/presentation/site_terrain_pane_test_support.dart'
    show readyState;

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

/// Watched by a provider in a test to make it reload: a dependency that
/// changed, as a sync or a settings change would be.
final _reloads = StateProvider<int>((ref) => 0);

/// Opens the route `t1` at a site in a pack lake; [lake] and [seascape]
/// answer for the site.
Future<void> _openInLake(
  WidgetTester tester, {
  required Future<LakeWater?> Function(Ref ref) lake,
  required Future<SiteSeascapeState> Function(Ref ref) seascape,
}) async {
  final water = lakeWater();
  await tester.pumpWidget(
    testApp(
      overrides: [
        ...await getBaseOverrides(),
        navTrackByIdProvider(
          't1',
        ).overrideWith((ref) async => _track(id: 't1', siteId: 'site-1')),
        lakeMapOfferedProvider.overrideWithValue(true),
        siteLakeProvider.overrideWith((ref, id) => lake(ref)),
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
        siteActivePathOverlayProvider.overrideWith(
          (ref, request) async => null,
        ),
        lakeScreenManifestProvider.overrideWith((ref) async => lakeManifest()),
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
        )).overrideWith(seascape),
        siteFeaturesProvider('site-1').overrideWith((ref) async => []),
      ],
      child: const NavTrackSeascapePage(trackId: 't1'),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

Future<void> _reload(WidgetTester tester) async {
  ProviderScope.containerOf(
    tester.element(find.byType(NavTrackSeascapePage)),
  ).read(_reloads.notifier).state++;
  await tester.pump();
  await tester.pump();
}

void main() {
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

  testWidgets('a route at a site in a pack lake opens the lake without '
      'waiting for the seascape, and falls back when neither has terrain', (
    tester,
  ) async {
    final seascape = Completer<SiteSeascapeState>();
    var seascapeBuilds = 0;
    await _openInLake(
      tester,
      lake: (ref) async => lakeWater(),
      seascape: (ref) {
        seascapeBuilds++;
        return seascape.future;
      },
    );
    expect(find.byType(SiteLakeScene), findsOneWidget);
    expect(seascapeBuilds, 0);

    // The lake cannot be read, and the seascape that may stand in has no
    // terrain either.
    seascape.complete(const SiteSeascapeNoData());
    tester.widget<SiteLakeScene>(find.byType(SiteLakeScene)).onStatus!(
      LakeViewStatus.failed,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(SiteTerrainPane), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('playback goes on while the site\'s lake is looked up again', (
    tester,
  ) async {
    await _openInLake(
      tester,
      lake: (ref) {
        // A new release published, say: the second look-up never answers.
        if (ref.watch(_reloads) > 0) return Completer<LakeWater?>().future;
        return Future.value(lakeWater());
      },
      seascape: (ref) async => const SiteSeascapeNoData(),
    );
    final pane = tester.state(find.byType(SiteTerrainPane));
    await _reload(tester);
    expect(find.byType(SiteLakeScene), findsOneWidget);
    expect(tester.state(find.byType(SiteTerrainPane)), same(pane));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a seascape standing in for the lake stays while it is built '
      'again', (tester) async {
    await _openInLake(
      tester,
      lake: (ref) async => lakeWater(),
      seascape: (ref) {
        // The exaggeration changed, say: the second build never ends.
        if (ref.watch(_reloads) > 0) {
          return Completer<SiteSeascapeState>().future;
        }
        return Future.value(readyState());
      },
    );
    tester.widget<SiteLakeScene>(find.byType(SiteLakeScene)).onStatus!(
      LakeViewStatus.failed,
    );
    await tester.pump();
    await tester.pump();
    final viewport = tester.state(find.byType(Dive3dInteractiveViewport));
    await _reload(tester);
    expect(find.byType(SiteLakeScene), findsNothing);
    expect(
      tester.state(find.byType(Dive3dInteractiveViewport)),
      same(viewport),
      reason: 'its camera would be lost',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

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
}
