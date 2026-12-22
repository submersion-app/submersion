import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/presentation/pages/lake_map_page.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_controls_sheet.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_legend.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_message.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_site_marker.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

void main() {
  const english = Locale('en');

  Future<List<Object>> overrides({bool pack = true}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      lakeScreenManifestProvider.overrideWith(
        (ref) async => pack ? lakeManifest() : null,
      ),
      lakeCoverage(null),
      lakeTileRepositoryProvider.overrideWith(
        (ref) async =>
            LakeTileRepository(cache: LakeTileCache(Directory.systemTemp)),
      ),
      lakeMeshPoolProvider.overrideWith((ref) async => null),
    ];
  }

  testWidgets('a lake missing from the pack says so', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: english,
        overrides: await overrides(pack: false),
        child: const LakeMapPage(waterId: 'ch-test'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No lake data is available.'), findsOneWidget);
  });

  testWidgets('without Flutter GPU the page explains instead of going blank', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: english,
        overrides: await overrides(),
        child: const LakeMapPage(waterId: 'ch-test'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Testsee'), findsOneWidget);
    expect(
      find.text('This device cannot draw the 3D lake map.'),
      findsOneWidget,
    );
  });

  /// Lets providers and routes finish. Not pumpAndSettle: the renderer
  /// starts once per process, in the zone of the first test to ask, so in a
  /// later one the page may keep its spinner turning.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  group('with the terrain view reporting', () {
    const site = DiveSite(
      id: 'in',
      name: 'Steilwand',
      location: GeoPoint(47.05, 9.05),
    );

    LakeTerrainView view(WidgetTester tester) =>
        tester.widget<LakeTerrainView>(find.byType(LakeTerrainView));

    /// The page with its terrain view; there is no Flutter GPU here, so the
    /// test reports what the view would on a device.
    Future<void> show(WidgetTester tester) async {
      final base = await overrides();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const LakeMapPage(waterId: 'ch-test'),
          ),
          GoRoute(
            path: '/sites/:id',
            builder: (_, state) => Text('site ${state.pathParameters['id']}'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        testAppRouter(
          locale: english,
          router: router,
          overrides: [
            ...base,
            lakeSitesProvider.overrideWith((ref, id) async => [site]),
          ],
        ),
      );
      await settle(tester);
    }

    testWidgets('shows the legend and the survey once terrain is drawn', (
      tester,
    ) async {
      await show(tester);
      expect(find.byType(LakeMapLegend), findsNothing);
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      expect(find.byType(LakeMapLegend), findsOneWidget);
      expect(find.byType(LakeMapAttribution), findsOneWidget);
      expect(find.byType(LakeMapMessage), findsNothing);
    });

    testWidgets('the home button works only while terrain is drawn', (
      tester,
    ) async {
      await show(tester);
      Finder home() => find.widgetWithIcon(IconButton, Icons.home_outlined);
      expect(tester.widget<IconButton>(home()).onPressed, isNull);
      var asked = 0;
      view(tester).homeRequests!.addListener(() => asked++);
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      await tester.tap(home());
      expect(asked, 1);
    });

    testWidgets('an unreachable archive offers a retry with a new view', (
      tester,
    ) async {
      await show(tester);
      final first = view(tester).key;
      view(tester).onStatus!(LakeViewStatus.failed);
      await tester.pump();
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(view(tester).key, isNot(first));
    });

    testWidgets('a dive site in the lake is a marker that opens the site', (
      tester,
    ) async {
      await show(tester);
      final markers = view(tester).markers;
      expect(markers.single.label, 'Steilwand');
      expect(markers.single.latitude, 47.05);
      final context = tester.element(find.byType(LakeTerrainView));
      final marker =
          view(tester).markerBuilder(context, markers.single) as LakeSiteMarker;
      marker.onTap!();
      await settle(tester);
      expect(find.text('site in'), findsOneWidget);
    });

    testWidgets('the controls button opens the sheet', (tester) async {
      await show(tester);
      await tester.tap(find.byIcon(Icons.tune));
      await settle(tester);
      expect(find.byType(LakeMapControlsSheet), findsOneWidget);
      for (final key in ['lakeMapInvertX', 'lakeMapInvertY']) {
        final tile = find.byKey(ValueKey(key));
        final before = tester.widget<SwitchListTile>(tile).value;
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await settle(tester);
        expect(tester.widget<SwitchListTile>(tile).value, !before);
      }
    });
  });

  testWidgets('retry reloads whichever part failed to load', (tester) async {
    var manifests = 0;
    var repositories = 0;
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      testApp(
        locale: english,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          lakeCoverage(null),
          lakeMeshPoolProvider.overrideWith((ref) async => null),
          lakeScreenManifestProvider.overrideWith((ref) async {
            if (manifests++ == 0) throw Exception('offline');
            return lakeManifest();
          }),
          lakeTileRepositoryProvider.overrideWith((ref) {
            if (repositories++ == 0) throw Exception('no cache folder');
            return LakeTileRepository(
              cache: LakeTileCache(Directory.systemTemp),
            );
          }),
        ],
        child: const LakeMapPage(waterId: 'ch-test'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(manifests, greaterThan(1));
    expect(repositories, greaterThan(1));
    expect(find.byType(LakeTerrainView), findsOneWidget);
  });
}
