import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/pages/lake_map_page.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_controls_sheet.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_legend.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_site_marker.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

void main() {
  const english = Locale('en');

  Future<List<Object>> overrides({
    bool pack = true,
    LakeTileRepository Function()? repository,
    Future<LakeWater?> Function()? copy,
    LakePackManifest? manifest,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      lakeScreenManifestProvider.overrideWith(
        (ref) async => pack ? manifest ?? lakeManifest() : null,
      ),
      lakeCoverage(null),
      lakeTileRepositoryProvider.overrideWith(
        (ref) async =>
            repository?.call() ??
            LakeTileRepository(cache: LakeTileCache(Directory.systemTemp)),
      ),
      lakeMeshPoolProvider.overrideWith((ref) async => null),
      // The real offline store would reach the device's cache folder.
      offlineLakeCopyProvider.overrideWith(
        (ref, id) async => await copy?.call(),
      ),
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
    // The renderer's start is cached app-wide: one left pending by a test
    // that ended first (tests share an isolate in CI) would keep this page
    // starting for good. This drops it, and fails the next start as a
    // device without Flutter GPU does; a failed start is not cached.
    Scene.debugFailNextStaticResourcesLoad(
      UnsupportedError('Flutter GPU is not available'),
    );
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

  const near = DiveSite(
    id: 'near',
    name: 'Nordufer',
    location: GeoPoint(47.05, 9.05),
  );
  const far = DiveSite(
    id: 'far',
    name: 'Steilwand',
    location: GeoPoint(47.08, 9.02),
  );
  const unplaced = DiveSite(id: 'unplaced', name: 'Irgendwo');

  LakeTerrainView view(WidgetTester tester) =>
      tester.widget<LakeTerrainView>(find.byType(LakeTerrainView));

  /// Opens the page on a device without Flutter GPU, where the view draws
  /// nothing and the test reports its status in its place.
  Future<void> open(
    WidgetTester tester, {
    List<DiveSite> sites = const [near, far, unplaced],
    List<Object> extra = const [],
    LakeTileRepository Function()? repository,
    String? focusSiteId,
    Future<LakeWater?> Function()? copy,
    LakePackManifest? manifest,
    bool settle = true,
  }) async {
    Scene.debugFailNextStaticResourcesLoad(
      UnsupportedError('Flutter GPU is not available'),
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              LakeMapPage(waterId: 'ch-test', focusSiteId: focusSiteId),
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
          ...await overrides(
            repository: repository,
            copy: copy,
            manifest: manifest,
          ),
          lakeSitesProvider.overrideWith((ref, id) async => sites),
          ...extra,
        ],
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      // A spinner never settles.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> report(WidgetTester tester, LakeViewStatus status) async {
    view(tester).onStatus!(status);
    await tester.pump();
  }

  testWidgets('a drawn lake shows its legend, credit and placed sites', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(LakeMapLegend), findsNothing);
    await report(tester, LakeViewStatus.ready);
    expect(find.byType(LakeMapLegend), findsOneWidget);
    final credit = tester.widget<LakeMapAttribution>(
      find.byType(LakeMapAttribution),
    );
    expect(credit.sources.map((s) => s.id), ['bathy', 'shore']);
    expect(view(tester).markers.map((m) => m.id), ['near', 'far']);
  });

  testWidgets('a long credit stays on a phone\'s screen', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(
      tester,
      manifest: lakeManifest().copyWith(
        sources: [
          lakeSource('bathy', 'Bundesamt für Landestopografie swisstopo'),
          lakeSource('shore', 'Kantonale Verwaltung, Geoinformation'),
        ],
      ),
    );
    await report(tester, LakeViewStatus.ready);
    final credit = tester.getRect(
      find.byKey(const ValueKey('lakeMapAttribution')),
    );
    expect(credit.left, 8);
    expect(credit.right, lessThanOrEqualTo(352));
    expect(credit.bottom, 692);
  });

  testWidgets('a lake downloaded in another release waits for that copy and '
      'opens it', (tester) async {
    final copy = Completer<LakeWater?>();
    await open(tester, copy: () => copy.future, settle: false);
    expect(find.byType(LakeTerrainView), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final older = lakeWater().copyWith(
      asset: lakeWater().asset.copyWith(sha256: 'b' * 64),
    );
    copy.complete(older);
    await tester.pumpAndSettle();
    expect(view(tester).water, older);
  });

  testWidgets('a site picked from the list is flown to and highlighted', (
    tester,
  ) async {
    await open(tester);
    await report(tester, LakeViewStatus.ready);
    await tester.tap(find.byIcon(Icons.place_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Irgendwo'), findsNothing, reason: 'it has no position');
    await tester.tap(find.text('Steilwand'));
    await tester.pumpAndSettle();
    final target = view(tester).flyRequests!.target!;
    expect((target.latitude, target.longitude), (47.08, 9.02));
    expect(view(tester).markers.where((m) => m.highlighted).map((m) => m.id), [
      'far',
    ]);
  });

  testWidgets('the site list and the home view wait for a drawn lake', (
    tester,
  ) async {
    await open(tester);
    IconButton button(IconData icon) =>
        tester.widget<IconButton>(find.widgetWithIcon(IconButton, icon));
    expect(button(Icons.place_outlined).onPressed, isNull);
    expect(button(Icons.home_outlined).onPressed, isNull);
    await report(tester, LakeViewStatus.ready);
    expect(button(Icons.place_outlined).onPressed, isNotNull);
    var homes = 0;
    void onHome() => homes++;
    final requests = view(tester).homeRequests!..addListener(onHome);
    await tester.tap(find.byIcon(Icons.home_outlined));
    requests.removeListener(onHome);
    expect(homes, 1);
  });

  testWidgets('a lake without placed sites offers no site list', (
    tester,
  ) async {
    await open(tester, sites: const [unplaced]);
    await report(tester, LakeViewStatus.ready);
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.place_outlined),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('tapping a marker opens its site', (tester) async {
    await open(tester);
    final terrain = view(tester);
    final marker =
        terrain.markerBuilder(
              tester.element(find.byType(LakeTerrainView)),
              terrain.markers.first,
            )
            as LakeSiteMarker;
    expect(marker.label, 'Nordufer');
    marker.onTap!();
    await tester.pumpAndSettle();
    expect(find.text('site near'), findsOneWidget);
  });

  testWidgets('a lake whose terrain failed starts over on retry', (
    tester,
  ) async {
    await open(tester);
    await report(tester, LakeViewStatus.failed);
    expect(find.textContaining('The lake could not be loaded'), findsOneWidget);
    final before = view(tester).key;
    Scene.debugFailNextStaticResourcesLoad(
      UnsupportedError('Flutter GPU is not available'),
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(view(tester).key, isNot(before), reason: 'a new view');
    expect(find.textContaining('The lake could not be loaded'), findsNothing);
  });

  testWidgets('a tile store that failed is opened again on retry', (
    tester,
  ) async {
    var fails = true;
    await open(
      tester,
      repository: () {
        if (fails) throw const FileSystemException('locked');
        return LakeTileRepository(cache: LakeTileCache(Directory.systemTemp));
      },
    );
    expect(find.byType(LakeTerrainView), findsNothing);
    expect(find.textContaining('The lake could not be loaded'), findsOneWidget);
    fails = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(LakeTerrainView), findsOneWidget);
  });

  for (final inThisLake in [true, false]) {
    testWidgets('opened from a site ${inThisLake ? 'in' : 'outside'} the lake, '
        'the camera starts ${inThisLake ? 'there' : 'over the whole lake'}', (
      tester,
    ) async {
      await open(
        tester,
        focusSiteId: 'near',
        extra: [
          lakeSiteOverlayProvider.overrideWith(
            (ref, request) async => LakeSiteOverlay(
              water: lakeWater(id: inThisLake ? 'ch-test' : 'ch-alpha'),
              center: const GeoPoint(47.05, 9.05),
              paths: const [],
              sites: const [],
              features: const [],
            ),
          ),
        ],
      );
      expect(view(tester).focus?.latitude, inThisLake ? 47.05 : null);
      expect(
        view(tester).markers.singleWhere((m) => m.id == 'near').highlighted,
        isTrue,
      );
    });
  }

  testWidgets('the legend and the credit let touches through', (tester) async {
    await open(tester);
    view(tester).onStatus!(LakeViewStatus.ready);
    await tester.pump();
    for (final key in ['lakeMapLegend', 'lakeMapAttribution']) {
      final overlay = find.byKey(ValueKey(key));
      final hits = tester
          .hitTestOnBinding(tester.getCenter(overlay))
          .path
          .map((entry) => entry.target);
      expect(hits, isNot(contains(tester.renderObject(overlay))), reason: key);
    }
    expect(find.text('Depth data: Survey A, Survey B'), findsOneWidget);
  });

  testWidgets('a short credit is no wider than its text', (tester) async {
    await open(tester);
    view(tester).onStatus!(LakeViewStatus.ready);
    await tester.pump();
    final credit = tester.getSize(
      find.byKey(const ValueKey('lakeMapAttribution')),
    );
    expect(credit.width, lessThan(400));
  });

  testWidgets('the legend keeps clear of a cutout on the right', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(800, 390)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(right: 59)
      ..viewPadding = const FakeViewPadding(right: 59);
    addTearDown(tester.view.reset);
    await open(tester);
    view(tester).onStatus!(LakeViewStatus.ready);
    await tester.pump();
    final legend = tester.getRect(find.byKey(const ValueKey('lakeMapLegend')));
    expect(legend.right, lessThanOrEqualTo(800 - 59));
  });

  testWidgets('the controls button opens the sheet', (tester) async {
    await open(tester);
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    expect(find.byType(LakeMapControlsSheet), findsOneWidget);
    for (final key in ['lakeMapInvertX', 'lakeMapInvertY']) {
      final tile = find.byKey(ValueKey(key));
      final before = tester.widget<SwitchListTile>(tile).value;
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(tile).value, !before);
    }
  });

  /// Lets providers and routes finish. Not pumpAndSettle: the renderer
  /// starts once per process, in the zone of the first test to ask, so in a
  /// later one the page may keep its spinner turning.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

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
          offlineLakeCopyProvider.overrideWith((ref, id) async => null),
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

  testWidgets('retry shows that it is trying', (tester) async {
    var manifests = 0;
    final second = Completer<LakePackManifest?>();
    // Without the manifest the shared overrides set.
    final base = [...await overrides()]..removeAt(1);
    await tester.pumpWidget(
      testApp(
        locale: english,
        overrides: [
          ...base,
          lakeScreenManifestProvider.overrideWith((ref) {
            if (manifests++ == 0) throw Exception('offline');
            return second.future;
          }),
        ],
        child: const LakeMapPage(waterId: 'ch-test'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Retry'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    second.completeError(Exception('still offline'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Retry'), findsOneWidget);
  });
}
