import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_spot_readout.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/terrain_appearance_sheet.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/pages/lake_map_page.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_heading.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_compass.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_legend.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_message.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_site_marker.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_source_sheet.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_tile_activity.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

/// Settings with the terrain drawn in one surface mode.
class _Surface extends MockSettingsNotifier {
  _Surface(SeascapeSurfaceMode mode) {
    state = state.copyWith(
      seascapeAppearance: state.seascapeAppearance.copyWith(surfaceMode: mode),
    );
  }
}

/// What the page shares with the other lake views about the renderer.
bool rendererUnsupported(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(LakeMapPage)),
).read(lakeRendererUnsupportedProvider);

void main() {
  // No Flutter GPU, at once and in every run, bundled ones included.
  setUp(withoutFlutterGpu);

  const english = Locale('en');

  Future<List<Object>> overrides({
    bool pack = true,
    LakePackManifest? manifest,
    Future<LakeTileRepository> Function()? repository,
    Future<LakePackManifest?> Function()? copy,
    bool ownSettings = false,
    bool ownManifest = false,
    bool canDraw = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      if (!ownManifest)
        lakeScreenManifestProvider.overrideWith(
          (ref) async => pack ? manifest ?? lakeManifest() : null,
        ),
      lakeCoverage(null),
      lakeRendererAvailableProvider.overrideWithValue(canDraw),
      lakeTileRepositoryProvider.overrideWith(
        (ref) =>
            repository?.call() ??
            Future.value(
              LakeTileRepository(cache: LakeTileCache(Directory.systemTemp)),
            ),
      ),
      lakeMeshPoolProvider.overrideWith((ref) async => null),
      if (!ownSettings)
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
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
    // The site, dive and track views read this and keep their seascape
    // instead of starting the lake renderer again (issue #6005).
    expect(rendererUnsupported(tester), isTrue);
  });

  /// With the renderer still loading the page keeps its terrain view, and
  /// each test plays the view's part by calling what the page gave it.
  group('around the terrain view', () {
    setUp(withRendererLoading);

    const placed = [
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
      List<DiveSite> sites = placed,
      SeascapeSurfaceMode surface = SeascapeSurfaceMode.depth,
      Future<LakeTileRepository> Function()? repository,
      Future<LakePackManifest?> Function()? copy,
      LakePackManifest Function()? manifest,
    }) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const LakeMapPage(waterId: 'ch-test'),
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
            ...await overrides(
              repository: repository,
              copy: copy,
              ownSettings: true,
              ownManifest: manifest != null,
            ),
            if (manifest != null)
              lakeScreenManifestProvider.overrideWith(
                (ref) async => manifest(),
              ),
            settingsProvider.overrideWith((ref) => _Surface(surface)),
            lakeSitesProvider.overrideWith((ref, id) async => sites),
          ],
        ),
      );
      await settle(tester);
    }

    LakeTerrainView view(WidgetTester tester) =>
        tester.widget<LakeTerrainView>(find.byType(LakeTerrainView));

    testWidgets('a corrected level of an unchanged archive is drawn, not the '
        'one kept with the offline copy', (tester) async {
      final kept = lakeWater(shoreSourceId: 'shore').copyWith(waterLevelM: 399);
      await pumpPage(tester, copy: () async => lakeCopy(kept));
      expect(view(tester).terrain.waterLevelM, 400);
    });

    testWidgets('an open view starts over when the level is corrected', (
      tester,
    ) async {
      var level = 399.0;
      await pumpPage(
        tester,
        manifest: () =>
            lakeManifest(waters: [lakeWater().copyWith(waterLevelM: level)]),
      );
      final before = view(tester).key;
      level = 400;
      ProviderScope.containerOf(
        tester.element(find.byType(LakeTerrainView)),
      ).invalidate(lakeScreenManifestProvider);
      await settle(tester);
      expect(view(tester).terrain.waterLevelM, 400);
      expect(view(tester).key, isNot(before));
    });

    testWidgets('an outdated offline copy is drawn with its own data', (
      tester,
    ) async {
      final copy = lakeWater().copyWith(
        minZoom: 11,
        maxZoom: 16,
        waterLevelM: 399,
        asset: LakePackAsset(
          url: Uri.parse('https://example.org/ch-test-old.pmtiles'),
          size: 1,
          sha256: 'b' * 64,
        ),
      );
      final answer = Completer<LakePackManifest?>();
      await pumpPage(tester, copy: () => answer.future);
      expect(
        find.byType(LakeTerrainView),
        findsNothing,
        reason: 'which archive to read is not known yet',
      );
      answer.complete(lakeCopy(copy, attribution: 'Old survey'));
      await settle(tester);
      expect(view(tester).terrain.revision, LakePackCoverage.revisionOf(copy));
      expect(view(tester).terrain.bounds, copy.bbox);
      expect(view(tester).terrain.rootZoom, copy.minZoom);
      expect(view(tester).terrain.maxZoom, copy.maxZoom);
      expect(view(tester).terrain.waterLevelM, copy.waterLevelM);
      expect('${view(tester).key}', contains('b' * 12));
      // Its licence asks for its own credit, not the published release's.
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      expect(find.textContaining('Old survey'), findsOneWidget);
      expect(find.textContaining('Survey A'), findsNothing);
    });

    testWidgets('a copy that cannot be looked up leaves the published lake', (
      tester,
    ) async {
      await pumpPage(tester, copy: () async => throw StateError('disk'));
      expect(view(tester).terrain.revision, startsWith('a' * 12));
    });

    IconButton button(WidgetTester tester, IconData icon) =>
        tester.widget<IconButton>(find.widgetWithIcon(IconButton, icon));

    testWidgets('a site picked from the list is flown to and highlighted', (
      tester,
    ) async {
      await pumpPage(tester);
      expect(view(tester).markers.single.highlighted, isFalse);
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.place_outlined));
      await tester.pumpAndSettle();
      expect(
        find.text('No position'),
        findsNothing,
        reason: 'there is nowhere to fly to',
      );
      await tester.tap(find.text('Steilwand'));
      await tester.pumpAndSettle();
      final target = view(tester).flyRequests!.target!;
      expect((target.latitude, target.longitude), (47.05, 9.05));
      expect(view(tester).markers.single.highlighted, isTrue);
    });

    testWidgets('a picked site is marked with the markers switched off too', (
      tester,
    ) async {
      await pumpPage(tester);
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      await tester.tap(find.widgetWithText(FilterChip, 'Markers'));
      await settle(tester);
      expect(view(tester).markers, isEmpty);
      await tester.tap(find.byIcon(Icons.place_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Steilwand'));
      await tester.pumpAndSettle();
      expect(view(tester).markers.single.highlighted, isTrue);
    });

    testWidgets('the site list waits for a drawn lake', (tester) async {
      await pumpPage(tester);
      expect(button(tester, Icons.place_outlined).onPressed, isNull);
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      expect(button(tester, Icons.place_outlined).onPressed, isNotNull);
    });

    testWidgets('a lake without placed sites offers no site list', (
      tester,
    ) async {
      await pumpPage(
        tester,
        sites: const [DiveSite(id: 'nowhere', name: 'No position')],
      );
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      expect(button(tester, Icons.place_outlined).onPressed, isNull);
    });

    testWidgets('the imagery surface drapes the map and credits it', (
      tester,
    ) async {
      await pumpPage(tester, surface: SeascapeSurfaceMode.imagery);
      expect(view(tester).look.wantsImagery, isTrue);
      expect(view(tester).imagery, isNotNull);
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      expect(
        tester
            .widget<LakeMapAttribution>(find.byType(LakeMapAttribution))
            .imageryCredit,
        isNotEmpty,
      );
    });

    Finder chip(String label) => find.widgetWithText(FilterChip, label);

    testWidgets('its overlay switches work on the map; paths and features '
        'belong to a site and are not offered', (tester) async {
      await pumpPage(tester);
      expect(chip('Dive paths'), findsNothing);
      expect(chip('Features'), findsNothing);
      expect(view(tester).paths, isEmpty);
      expect(view(tester).markers.map((m) => m.id), ['here']);
      expect(view(tester).look.contours, isTrue);
      expect(view(tester).look.wallAngleDeg, 0);

      Future<void> tap(String label) async {
        await tester.tap(chip(label));
        await settle(tester);
      }

      await tap('Contours');
      expect(view(tester).look.contours, isFalse);
      await tap('Steep walls');
      expect(view(tester).look.wallAngleDeg, greaterThan(0));
      await tap('Markers');
      expect(view(tester).markers, isEmpty);
    });

    testWidgets('a lake that cannot be drawn has nothing to switch', (
      tester,
    ) async {
      await pumpPage(tester);
      view(tester).onStatus!(LakeViewStatus.failed);
      await tester.pump();
      expect(find.byType(FilterChip), findsNothing);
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

  /// Lets providers and routes finish. Not pumpAndSettle: while the renderer
  /// loads, the page keeps its spinner turning.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  group('with the terrain view reporting', () {
    setUp(withRendererLoading);

    const site = DiveSite(
      id: 'in',
      name: 'Steilwand',
      location: GeoPoint(47.05, 9.05),
    );

    LakeTerrainView view(WidgetTester tester) =>
        tester.widget<LakeTerrainView>(find.byType(LakeTerrainView));

    /// The page with its terrain view; there is no Flutter GPU here, so the
    /// test reports what the view would on a device.
    Future<void> show(
      WidgetTester tester, {
      LakePackManifest? manifest,
      bool canDraw = false,
    }) async {
      final base = await overrides(manifest: manifest, canDraw: canDraw);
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

    testWidgets('tiles on their way show a small spinner beside the legend', (
      tester,
    ) async {
      await show(tester);
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      Finder spinner() => find.descendant(
        of: find.byType(LakeTileActivity),
        matching: find.byType(CircularProgressIndicator),
      );
      expect(spinner(), findsNothing);
      view(tester).tilesLoading!.value = true;
      await tester.pump();
      expect(spinner(), findsOneWidget);
      view(tester).tilesLoading!.value = false;
      await tester.pump(const Duration(seconds: 1));
      expect(spinner(), findsNothing);
    });

    testWidgets('has a compass, clear of the legend on a narrow phone', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(320, 480)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await show(tester);
      view(tester).onStatus!(LakeViewStatus.ready);
      view(tester).tools!.heading.value = const LakeHeading(
        bearing: 1,
        tilt: 0.5,
      );
      await tester.pump();
      final compass = find.byType(LakeCompass);
      final legend = find.byKey(const ValueKey('lakeMapLegend'));
      expect(tester.getRect(compass).overlaps(tester.getRect(legend)), isFalse);
      var asked = 0;
      view(tester).tools!.north.addListener(() => asked++);
      await tester.tap(compass);
      expect(asked, 1);
      expect(view(tester).tools, isNotNull);
    });

    testWidgets('measuring keeps the terrain view and shows its result', (
      tester,
    ) async {
      const spot = LakeSpot(
        longitude: 9.05,
        latitude: 47.05,
        elevationMeters: -20,
      );
      await show(tester);
      final before = tester.state(find.byType(LakeTerrainView));
      final tools = view(tester).tools!;
      final readout =
          view(tester).spotBuilder!(
                tester.element(find.byType(LakeTerrainView)),
                spot,
                () {},
              )
              as LakeSpotReadout;
      readout.onMeasure!();
      await tester.pump();
      expect(find.byKey(const ValueKey('lakeMeasurePanel')), findsOneWidget);
      expect(tester.state(find.byType(LakeTerrainView)), same(before));
      tools.stopMeasuring();
      await tester.pump();
      expect(find.byKey(const ValueKey('lakeMeasurePanel')), findsNothing);
      // The one under the mouse pointer offers nothing to press.
      final hovered =
          view(tester).spotBuilder!(
                tester.element(find.byType(LakeTerrainView)),
                spot,
                null,
              )
              as LakeSpotReadout;
      expect(hovered.onMeasure, isNull);
    });

    testWidgets('a long credit wraps on a narrow phone', (tester) async {
      tester.view
        ..physicalSize = const Size(360, 760)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final base = lakeManifest();
      await show(
        tester,
        manifest: LakePackManifest(
          schemaVersion: base.schemaVersion,
          release: base.release,
          prototype: base.prototype,
          sources: [
            lakeSource('bathy', 'Federal Office for Topography of the Land'),
            lakeSource('shore', 'Cantonal Office for Water and Geoinformation'),
          ],
          waters: base.waters,
        ),
      );
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      final credit = tester.getRect(
        find.byKey(const ValueKey('lakeMapAttribution')),
      );
      expect(credit.left, greaterThanOrEqualTo(0));
      expect(credit.right, lessThanOrEqualTo(360));
      expect(credit.bottom, lessThanOrEqualTo(760));
    });

    testWidgets('the legend lets touches through, the credit opens its '
        'sources', (tester) async {
      await show(tester);
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      final legend = find.byKey(const ValueKey('lakeMapLegend'));
      final hits = tester
          .hitTestOnBinding(tester.getCenter(legend))
          .path
          .map((entry) => entry.target);
      expect(hits, isNot(contains(tester.renderObject(legend))));
      await tester.tap(find.text('Depth data: Survey A, Survey B'));
      await settle(tester);
      expect(find.byType(LakeSourceSheet), findsOneWidget);
    });

    testWidgets('a short credit is no wider than its text', (tester) async {
      await show(tester);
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
      await show(tester);
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      final legend = tester.getRect(
        find.byKey(const ValueKey('lakeMapLegend')),
      );
      expect(legend.right, lessThanOrEqualTo(800 - 59));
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

    testWidgets('a lake with nothing to draw says so, without a retry', (
      tester,
    ) async {
      await show(tester);
      view(tester).onStatus!(LakeViewStatus.empty);
      await tester.pump();
      expect(find.text('No lake data is available.'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(find.byType(LakeMapLegend), findsNothing);
      // The view stays underneath: terrain that turns up takes over.
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      expect(find.text('No lake data is available.'), findsNothing);
    });

    testWidgets('only a missing renderer counts as unsupported', (
      tester,
    ) async {
      await show(tester);
      for (final status in LakeViewStatus.values) {
        if (status == LakeViewStatus.unsupported) continue;
        view(tester).onStatus!(status);
        await tester.pump();
        expect(rendererUnsupported(tester), isFalse, reason: status.name);
      }
      view(tester).onStatus!(LakeViewStatus.unsupported);
      await tester.pump();
      expect(rendererUnsupported(tester), isTrue);
    });

    testWidgets('a renderer that failed on a device with Flutter GPU is not '
        'remembered', (tester) async {
      await show(tester, canDraw: true);
      view(tester).onStatus!(LakeViewStatus.unsupported);
      await tester.pump();
      expect(
        find.text('This device cannot draw the 3D lake map.'),
        findsOneWidget,
      );
      // The load may work the next time, so the lakes stay on offer.
      expect(rendererUnsupported(tester), isFalse);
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
      expect(view(tester).focus, isNull, reason: 'opened for the whole lake');
      final context = tester.element(find.byType(LakeTerrainView));
      final entry = OverlayEntry(
        builder: (_) =>
            Center(child: view(tester).markerBuilder(context, markers.single)),
      );
      Overlay.of(context).insert(entry);
      await tester.pump();
      tester.widget<LakeSiteMarker>(find.byType(LakeSiteMarker)).onTap!();
      entry.remove();
      entry.dispose();
      await settle(tester);
      expect(find.text('site in'), findsOneWidget);
    });

    testWidgets(
      'the settings button opens the shared appearance and controls',
      (tester) async {
        await show(tester);
        await tester.tap(find.byIcon(Icons.tune));
        await settle(tester);
        expect(find.byType(TerrainAppearanceSheet), findsOneWidget);
        for (final key in ['lakeMapInvertX', 'lakeMapInvertY']) {
          final tile = find.byKey(ValueKey(key));
          final before = tester.widget<SwitchListTile>(tile).value;
          await tester.ensureVisible(tile);
          await tester.tap(tile);
          await settle(tester);
          expect(tester.widget<SwitchListTile>(tile).value, !before);
        }
      },
    );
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
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          offlineLakeCopyProvider.overrideWith((ref, id) async => null),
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

  testWidgets('while the lake pack loads the page says so', (tester) async {
    // Without the manifest the shared overrides set.
    final base = [...await overrides()]..removeAt(1);
    await tester.pumpWidget(
      testApp(
        locale: english,
        overrides: [
          ...base,
          lakeScreenManifestProvider.overrideWith(
            (ref) => Completer<LakePackManifest?>().future,
          ),
          lakePackPendingProvider.overrideWithValue(LakePackCheck.running),
        ],
        child: const LakeMapPage(waterId: 'ch-test'),
      ),
    );
    await tester.pump();
    expect(find.text('Loading lake data…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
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
