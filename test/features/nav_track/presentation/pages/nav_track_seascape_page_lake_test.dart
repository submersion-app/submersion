import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_3d/domain/spatial/site_active_path_overlay_builder.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/scene_player_bar.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_scene_subject.dart';
import 'package:submersion/features/lake_map/presentation/widgets/site_lake_scene.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track_point.dart';
import 'package:submersion/features/nav_track/presentation/pages/nav_track_seascape_page.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_preview_provider.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';
import 'package:submersion/features/site_scape/presentation/lake_position_pane.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_pane.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../lake_map/presentation/lake_map_fixtures.dart';
import '../../../site_scape/presentation/site_terrain_pane_test_support.dart'
    show noLake;

const _start = GeoPoint(47.05, 9.05);

NavTrack _track({String? siteId, GeoPoint? start, int points = 3}) => NavTrack(
  id: 't1',
  siteId: siteId,
  source: NavTrackSource.seacraftEnc,
  startTime: 0,
  endTime: 60,
  pointCount: points,
  points: [
    for (var i = 0; i < points; i++)
      NavTrackPoint(timestamp: i * 60, north: i * 10, east: 0, depth: 5),
  ],
  anchorLatitude: start?.latitude,
  anchorLongitude: start?.longitude,
  createdAt: DateTime.utc(2026, 7, 28),
  updatedAt: DateTime.utc(2026, 7, 28),
);

/// The 3D page of a route without a site to place it at (issue #6204).
void main() {
  setUp(withRendererLoading);

  Future<void> pumpTrack(
    WidgetTester tester, {
    GeoPoint? start = _start,
    String? siteId,
    bool inLake = true,
    bool offered = true,
    bool previewing = false,
    int points = 3,
  }) async {
    final overrides = await getBaseOverrides(lakePack: lakeManifest());
    final water = lakeWater();
    final track = _track(siteId: siteId, start: start, points: points);
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          navTrackByIdProvider('t1').overrideWith((ref) async => track),
          navTrackWithMarkersProvider('t1').overrideWith((ref) async => track),
          if (previewing)
            navTrackPreviewProvider('t1').overrideWith((ref) => track),
          siteSeascapeProvider.overrideWith(
            (ref, request) async => const SiteSeascapeNoCoordinates(),
          ),
          noLake,
          lakeMapOfferedProvider.overrideWithValue(offered),
          lakeRendererAvailableProvider.overrideWithValue(true),
          lakeAtProvider.overrideWith(
            (ref, point) async => inLake ? water : null,
          ),
          lakeSitesProvider.overrideWith((ref, id) async => const []),
          lakePositionPathProvider.overrideWith(
            (ref, request) async => (
              path: LakeOverlayPath(
                id: request.path.pathId,
                active: true,
                points: const [
                  LakeOverlayPoint(longitude: 9.05, latitude: 47.05),
                  LakeOverlayPoint(
                    longitude: 9.06,
                    latitude: 47.06,
                    depthMeters: 30,
                  ),
                ],
                timesSeconds: const [0, 600],
              ),
              provenance: PathProvenance.measured,
              sourceLabel: null,
              hasLinkedRoute: false,
            ),
          ),
          lakePackManifestProvider.overrideWith((ref) async => lakeManifest()),
          lakeTileRepositoryProvider.overrideWith(
            (ref) async =>
                LakeTileRepository(cache: LakeTileCache(Directory.systemTemp)),
          ),
          lakeMeshPoolProvider.overrideWith((ref) async => null),
          offlineLakeCopyProvider.overrideWith((ref, id) async => null),
        ],
        child: const NavTrackSeascapePage(trackId: 't1'),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  for (final siteId in [null, 'bare']) {
    testWidgets(
      'a route ${siteId == null ? 'without a site' : 'whose site has '
                'no coordinates'} that starts in a pack lake opens in the lake '
      'renderer, with its timeline',
      (tester) async {
        await pumpTrack(tester, siteId: siteId);
        final scene = tester.widget<SiteLakeScene>(find.byType(SiteLakeScene));
        final subject = scene.subject as LakePositionSubject;
        expect(subject.position, _start);
        expect(subject.path, (
          pathId: 't1',
          source: PathOverlaySource.navTrack,
        ));
        expect(find.byType(ScenePlayerBar), findsOneWidget);
        expect(tester.takeException(), isNull);
        await close(tester);
      },
    );
  }

  testWidgets('a page opened for an unsaved correction keeps its view when '
      'the preview ends', (tester) async {
    await pumpTrack(tester, previewing: true);
    ProviderScope.containerOf(
      tester.element(find.byType(NavTrackSeascapePage)),
    ).read(navTrackPreviewProvider('t1').notifier).state = null;
    await tester.pump();
    await tester.pump();
    expect(find.byType(LakePositionPage), findsNothing);
    await close(tester);
  });

  for (final (name, pump) in [
    ('no start point', (WidgetTester t) => pumpTrack(t, start: null)),
    (
      'a start in no pack lake',
      (WidgetTester t) => pumpTrack(t, inLake: false),
    ),
    (
      'a build without the lake map',
      (WidgetTester t) => pumpTrack(t, offered: false),
    ),
    // It has nothing to draw in the lake; the standalone view says so.
    ('no path', (WidgetTester t) => pumpTrack(t, points: 1)),
    // The lake view reads the route from storage, not the held correction.
    (
      'an unsaved correction shown',
      (WidgetTester t) => pumpTrack(t, previewing: true),
    ),
  ]) {
    testWidgets('keeps the standalone view with $name', (tester) async {
      await pump(tester);
      expect(find.byType(LakePositionPane), findsNothing);
      expect(find.byType(SiteTerrainPane), findsNothing);
      await close(tester);
    });
  }
}
