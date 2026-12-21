import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/dive_3d/presentation/widgets/dive_3d_interactive_viewport.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/site_lake_scene.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../lake_map/presentation/lake_map_fixtures.dart';
import 'site_terrain_pane_test_support.dart';

void main() {
  // No Flutter GPU, at once and in every run, bundled ones included.
  setUp(withoutFlutterGpu);

  Future<List<Override>> lakeOverrides({required bool inLake}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final water = lakeWater();
    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      lakeMapOfferedProvider.overrideWithValue(true),
      siteLakeProvider.overrideWith((ref, id) async => inLake ? water : null),
      lakeSiteOverlayProvider.overrideWith(
        (ref, request) async => LakeSiteOverlay(
          water: water,
          center: const GeoPoint(47.05, 9.05),
          paths: const [],
          sites: const [],
          features: const [],
        ),
      ),
      lakePackManifestProvider.overrideWith((ref) async => lakeManifest()),
      lakeTileRepositoryProvider.overrideWith(
        (ref) async =>
            LakeTileRepository(cache: LakeTileCache(Directory.systemTemp)),
      ),
      lakeMeshPoolProvider.overrideWith((ref) async => null),
    ];
  }

  testWidgets('a site in a pack lake opens in the lake renderer, and a '
      'device without Flutter GPU falls back to the seascape', (tester) async {
    await tester.pumpWidget(
      page(readyState(), extraOverrides: await lakeOverrides(inLake: true)),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(SiteLakeScene), findsOneWidget);
    expect(find.byType(Dive3dInteractiveViewport), findsNothing);
    expect(
      find.byKey(const ValueKey('seascapeOpenLakeMap')),
      findsOneWidget,
      reason: 'the way into the full-screen lake map',
    );

    // The test device has no Flutter GPU: the lake view reports it and the
    // pane keeps the seascape from then on.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(SiteLakeScene), findsNothing);
    expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
  });

  testWidgets('a lake whose terrain could not be loaded keeps the seascape, '
      'without the way into the lake map', (tester) async {
    await tester.pumpWidget(
      page(
        readyState(),
        extraOverrides: [
          ...await lakeOverrides(inLake: true),
          lakeTerrainUnavailableProvider.overrideWith((ref, id) => true),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(SiteLakeScene), findsNothing);
    expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
    expect(find.byKey(const ValueKey('seascapeOpenLakeMap')), findsNothing);
  });

  testWidgets('a site in no pack lake keeps the seascape', (tester) async {
    await tester.pumpWidget(
      page(readyState(), extraOverrides: await lakeOverrides(inLake: false)),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(SiteLakeScene), findsNothing);
    expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
    expect(find.byKey(const ValueKey('seascapeOpenLakeMap')), findsNothing);
  });

  testWidgets('chart mode in a lake shows the seascape chart', (tester) async {
    // A renderer still preparing: the lake map is offered until it is
    // known not to draw.
    withRendererLoading();
    await tester.pumpWidget(
      page(readyState(), extraOverrides: await lakeOverrides(inLake: true)),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('seascapeChartToggle')));
    await tester.pump();
    await tester.pump();
    final viewport = tester.widget<Dive3dInteractiveViewport>(
      find.byType(Dive3dInteractiveViewport),
    );
    expect(viewport.chartMode, isTrue);
    // The lake map stays one tap away.
    expect(find.byKey(const ValueKey('seascapeOpenLakeMap')), findsOneWidget);
  });
}
