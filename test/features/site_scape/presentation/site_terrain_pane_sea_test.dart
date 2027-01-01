import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/dive_3d_interactive_viewport.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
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
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../lake_map/domain/terrain/sea/sea_fixtures.dart';
import '../../lake_map/presentation/lake_map_fixtures.dart';
import 'site_terrain_pane_test_support.dart';

/// Where the support file's seascape lies.
const place = GeoPoint(12.151, -68.299);
const ground = SeaGround(place);

/// A dive site outside the lake pack, with the build flag for sea sites in
/// the lake renderer switched by each test.
void main() {
  setUp(withRendererLoading);

  var groundReads = 0;
  setUp(() => groundReads = 0);

  Future<List<Override>> seaOverrides({
    bool offered = true,
    // Whether the device is known to draw the lake renderer.
    bool canDraw = true,
    bool inLake = false,
    bool hasGround = true,
    // With the real question behind it: the site's own depth square.
    bool realGround = false,
    Future<SeaGround?> Function()? groundAnswer,
    Stream<NetworkKind>? network,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final water = lakeWater();
    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      lakeMapOfferedProvider.overrideWithValue(true),
      // The real switch where it is on: on by default, on a device that can
      // draw the lake renderer.
      if (offered)
        lakeRendererAvailableProvider.overrideWithValue(canDraw)
      else
        seaTerrainOfferedProvider.overrideWithValue(false),
      siteLakeProvider.overrideWith((ref, id) async => inLake ? water : null),
      if (realGround) ...[
        siteProvider.overrideWith(
          (ref, id) async =>
              const DiveSite(id: 'site-1', name: 'Salt Pier', location: place),
        ),
        bathymetryGridProvider.overrideWith(
          (ref, cell) async =>
              grid(south: cell.lat, west: cell.lon, depth: (_, _) => 20),
        ),
      ] else
        siteSeaGroundProvider.overrideWith((ref, id) {
          groundReads++;
          return groundAnswer?.call() ??
              Future.value(hasGround ? ground : null);
        }),
      lakeSiteOverlayProvider.overrideWith(
        (ref, request) async => LakeSiteOverlay(
          water: inLake ? water : null,
          center: place,
          paths: const [],
          sites: const [],
          features: const [],
        ),
      ),
      seaSquareLoaderProvider.overrideWithValue((cell) async => dry),
      seaPatchLoaderProvider.overrideWithValue((_, _) async => dry),
      lakePackManifestProvider.overrideWith((ref) async => lakeManifest()),
      lakeCoverage(lakeManifest()),
      lakeTileRepositoryProvider.overrideWith(
        (ref) async =>
            LakeTileRepository(cache: LakeTileCache(Directory.systemTemp)),
      ),
      lakeMeshPoolProvider.overrideWith((ref) async => null),
      offlineLakeCopyProvider.overrideWith((ref, id) async => null),
      lakeNetworkProvider.overrideWith(
        (ref) => network ?? Stream.value(NetworkKind.unmetered),
      ),
    ];
  }

  Future<void> open(WidgetTester tester, List<Override> overrides) async {
    await tester.pumpWidget(
      page(readyState(), ownLake: true, extraOverrides: overrides),
    );
    await settle(tester);
  }

  SceneGround groundOf(WidgetTester tester) =>
      tester.widget<SiteLakeScene>(find.byType(SiteLakeScene)).ground;

  void expectSeascape() {
    expect(find.byType(SiteLakeScene), findsNothing);
    expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
  }

  void report(WidgetTester tester, LakeViewStatus status) => tester
      .widget<LakeTerrainView>(find.byType(LakeTerrainView))
      .onStatus!(status);

  testWidgets('with the flag off a sea site keeps its seascape, and nothing '
      'asks whether it has a sea terrain', (tester) async {
    await open(tester, await seaOverrides(offered: false));
    expectSeascape();
    expect(groundReads, 0);
    expect(find.byKey(const ValueKey('seascapeHomeButton')), findsNothing);
  });

  testWidgets('with the flag on a sea site opens in the lake renderer', (
    tester,
  ) async {
    await open(tester, await seaOverrides());
    expect(groundOf(tester), ground);
    expect(find.byType(Dive3dInteractiveViewport), findsNothing);
    final view = tester.widget<LakeTerrainView>(find.byType(LakeTerrainView));
    expect(view.terrain.id, ground.id);
    expect(view.exaggeration, 1.0);
    expect(
      find.byKey(const ValueKey('seascapeHomeButton')),
      findsOneWidget,
      reason: 'the way back to the start view',
    );
  });

  testWidgets('a site in a pack lake still opens on its lake', (tester) async {
    await open(tester, await seaOverrides(inLake: true));
    expect(groundOf(tester), isA<LakeGround>());
    expect(groundReads, 0, reason: 'the lake answered first');
  });

  testWidgets('a place without a sea terrain keeps its seascape', (
    tester,
  ) async {
    await open(tester, await seaOverrides(hasGround: false));
    expectSeascape();
    expect(groundReads, 1);
  });

  testWidgets('a pack lake that failed gives way to the sea terrain', (
    tester,
  ) async {
    await open(tester, await seaOverrides(inLake: true));
    report(tester, LakeViewStatus.failed);
    await settle(tester);
    expect(groundOf(tester), ground);
  });

  testWidgets('a pack lake that failed, at a place without a sea terrain, '
      'gives way to the seascape', (tester) async {
    await open(tester, await seaOverrides(inLake: true, hasGround: false));
    report(tester, LakeViewStatus.failed);
    await settle(tester);
    expectSeascape();
  });

  for (final status in [LakeViewStatus.failed, LakeViewStatus.empty]) {
    testWidgets('a sea view that reports ${status.name} gives way to the '
        'seascape and stays there', (tester) async {
      final network = StreamController<NetworkKind>();
      addTearDown(network.close);
      await open(
        tester,
        await seaOverrides(realGround: true, network: network.stream),
      );
      network.add(NetworkKind.offline);
      await settle(tester);
      expect(groundOf(tester), ground);

      report(tester, status);
      await settle(tester);
      expectSeascape();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expectSeascape();

      // The network is back: only a terrain that was out of reach is tried
      // again.
      network.add(NetworkKind.unmetered);
      await settle(tester);
      if (status == LakeViewStatus.failed) {
        expect(groundOf(tester), ground);
      } else {
        expectSeascape();
      }
    });
  }

  testWidgets('while the question is open the pane waits', (tester) async {
    final answer = Completer<SeaGround?>();
    await open(tester, await seaOverrides(groundAnswer: () => answer.future));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(SiteLakeScene), findsNothing);
    expect(find.byType(Dive3dInteractiveViewport), findsNothing);
    answer.complete(ground);
    await settle(tester);
    expect(groundOf(tester), ground);
  });

  group('a device without Flutter GPU', () {
    setUp(withoutFlutterGpu);

    testWidgets('keeps the seascape, and no view starts only to fail', (
      tester,
    ) async {
      await open(tester, await seaOverrides(canDraw: false));
      expectSeascape();
      expect(groundReads, 0, reason: 'known before any view was tried');
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expectSeascape();
    });
  });

  testWidgets('a view that could not start on a device that can draw gives '
      'way to the seascape for this site alone', (tester) async {
    // Any failed start that is not a missing Flutter GPU may work the next
    // time: the lake renderer is not given up for the session.
    withoutFlutterGpu();
    await open(tester, await seaOverrides(realGround: true));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expectSeascape();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Dive3dInteractiveViewport)),
    );
    expect(container.read(lakeRendererUnsupportedProvider), isFalse);
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump();
  }
}
