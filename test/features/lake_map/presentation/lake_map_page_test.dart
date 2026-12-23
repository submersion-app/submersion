import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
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
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_controls_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

void main() {
  // No Flutter GPU, at once and in every run, bundled ones included.
  setUp(withoutFlutterGpu);

  const english = Locale('en');

  Future<List<Object>> overrides({
    bool pack = true,
    Future<LakeTileRepository> Function()? repository,
    Future<LakeWater?> Function()? copy,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      lakePackManifestProvider.overrideWith(
        (ref) async => pack ? lakeManifest() : null,
      ),
      lakeLocatorProvider.overrideWith(() => FixedLakeCoverage(null)),
      lakeTileRepositoryProvider.overrideWith(
        (ref) =>
            repository?.call() ??
            Future.value(
              LakeTileRepository(cache: LakeTileCache(Directory.systemTemp)),
            ),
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

  /// With the renderer still loading the page keeps its terrain view, and
  /// each test plays the view's part by calling what the page gave it.
  group('around the terrain view', () {
    setUp(withRendererLoading);

    const sites = [
      DiveSite(id: 'here', name: 'Steilwand', location: GeoPoint(47.05, 9.05)),
      DiveSite(id: 'nowhere', name: 'No position'),
    ];

    Future<void> settle(WidgetTester tester) async {
      // The spinner never settles, so pump the providers through instead.
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
    }

    Future<void> pumpPage(
      WidgetTester tester, {
      String? focusSiteId,
      String overlayWaterId = 'ch-test',
      Future<LakeTileRepository> Function()? repository,
      Future<LakeWater?> Function()? copy,
    }) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) =>
                LakeMapPage(waterId: 'ch-test', focusSiteId: focusSiteId),
          ),
          GoRoute(
            path: '/sites/:id',
            builder: (_, state) =>
                Scaffold(body: Text('site ${state.pathParameters['id']}')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        testAppRouter(
          router: router,
          locale: english,
          overrides: [
            ...await overrides(repository: repository, copy: copy),
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            lakeSitesProvider.overrideWith((ref, id) async => sites),
            lakeSiteOverlayProvider.overrideWith(
              (ref, request) async => LakeSiteOverlay(
                water: lakeWater(id: overlayWaterId),
                center: const GeoPoint(47.05, 9.05),
                paths: const [],
                sites: sites,
                features: const [],
              ),
            ),
          ],
        ),
      );
      await settle(tester);
    }

    LakeTerrainView view(WidgetTester tester) =>
        tester.widget<LakeTerrainView>(find.byType(LakeTerrainView));

    testWidgets('home, legend and credit wait for the terrain', (tester) async {
      await pumpPage(tester);
      final home = find.widgetWithIcon(IconButton, Icons.home_outlined);
      expect(tester.widget<IconButton>(home).onPressed, isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byKey(const ValueKey('lakeMapLegend')), findsOneWidget);
      expect(find.text('Depth data: Survey A, Survey B'), findsOneWidget);

      var asked = 0;
      void count() => asked++;
      final requests = view(tester).homeRequests!..addListener(count);
      await tester.tap(home);
      requests.removeListener(count);
      expect(asked, 1);
    });

    testWidgets('an outdated offline copy is drawn with its own data', (
      tester,
    ) async {
      final copy = lakeWater().copyWith(
        maxZoom: 16,
        waterLevelM: 399,
        asset: LakePackAsset(
          url: Uri.parse('https://example.org/ch-test-old.pmtiles'),
          size: 1,
          sha256: 'b' * 64,
        ),
      );
      final answer = Completer<LakeWater?>();
      await pumpPage(tester, copy: () => answer.future);
      expect(
        find.byType(LakeTerrainView),
        findsNothing,
        reason: 'which archive to read is not known yet',
      );
      answer.complete(copy);
      await settle(tester);
      expect(view(tester).water, copy);
      expect('${view(tester).key}', contains('b' * 64));
    });

    testWidgets('a copy that cannot be looked up leaves the published lake', (
      tester,
    ) async {
      await pumpPage(tester, copy: () async => throw StateError('disk'));
      expect(view(tester).water.asset.sha256, 'a' * 64);
    });

    testWidgets('the legend keeps clear of a notch in landscape', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(852, 393);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(left: 59, right: 59);
      addTearDown(tester.view.reset);
      await pumpPage(tester);
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      final legend = tester.getRect(
        find.byKey(const ValueKey('lakeMapLegend')),
      );
      expect(legend.right, lessThanOrEqualTo(852 - 59));
    });

    testWidgets('a retry after missing terrain starts a new view', (
      tester,
    ) async {
      await pumpPage(tester);
      final before = view(tester).key;
      view(tester).onStatus!(LakeViewStatus.noTerrain);
      await tester.pump();
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(view(tester).key, isNot(before));
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('a site marker opens its site', (tester) async {
      await pumpPage(tester);
      final v = view(tester);
      expect(v.markers.single.id, 'here');
      expect(v.focus, isNull, reason: 'opened for the whole lake');
      final context = tester.element(find.byType(LakeTerrainView));
      final marker = v.markerBuilder(context, v.markers.single);
      final entry = OverlayEntry(builder: (_) => Center(child: marker));
      addTearDown(() {
        entry.remove();
        entry.dispose();
      });
      Overlay.of(context).insert(entry);
      await tester.pump();
      await tester.tap(find.text('Steilwand'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('site here'), findsOneWidget);
    });

    testWidgets('opened from a site it starts there', (tester) async {
      await pumpPage(tester, focusSiteId: 'here');
      expect(view(tester).focus?.latitude, 47.05);
      expect(view(tester).markers.single.highlighted, isTrue);
    });

    testWidgets('a site in another lake opens the whole lake', (tester) async {
      await pumpPage(tester, focusSiteId: 'here', overlayWaterId: 'ch-alpha');
      expect(view(tester).focus, isNull);
    });

    testWidgets('the controls open from the app bar', (tester) async {
      await pumpPage(tester);
      await tester.tap(find.byIcon(Icons.tune));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(LakeMapControlsSheet), findsOneWidget);
    });

    testWidgets('a failed tile store can be retried', (tester) async {
      var fail = true;
      await pumpPage(
        tester,
        repository: () async => fail
            ? throw Exception('disk')
            : LakeTileRepository(cache: LakeTileCache(Directory.systemTemp)),
      );
      expect(find.byType(LakeTerrainView), findsNothing);
      fail = false;
      await tester.tap(find.text('Retry'));
      await settle(tester);
      expect(find.byType(LakeTerrainView), findsOneWidget);
    });
  });
}
