import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/lake_map/presentation/widgets/lake_spot_readout.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_feature.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/ground_terrain.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_scene_subject.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_heading.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_compass.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_site_marker.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_source_sheet.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_tile_activity.dart';
import 'package:submersion/features/lake_map/presentation/widgets/settled_exaggeration.dart';
import 'package:submersion/features/lake_map/presentation/widgets/site_lake_scene.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

class _Settings extends MockSettingsNotifier {
  void exaggerate(double value) => state = state.copyWith(
    seascapeVerticalExaggerationOverrides: {'here': value},
  );
}

/// The scene around the terrain view. The renderer never finishes loading
/// here, so each test plays the view's part and calls what it was given.
void main() {
  setUp(withRendererLoading);

  const wreck = SiteFeature(
    id: 'wreck',
    siteId: 'here',
    typeName: 'wreck',
    name: 'Old barge',
    latitude: 47.051,
    longitude: 9.051,
    depthMeters: 18,
  );
  const buoy = SiteFeature(
    id: 'buoy',
    siteId: 'here',
    typeName: 'mooring',
    name: 'Buoy',
    latitude: 47.052,
    longitude: 9.052,
  );
  final overlay = LakeSiteOverlay(
    water: lakeWater(shoreSourceId: 'shore'),
    center: const GeoPoint(47.05, 9.05),
    paths: const [],
    sites: const [
      DiveSite(id: 'here', name: 'Steilwand', location: GeoPoint(47.05, 9.05)),
      DiveSite(id: 'there', name: 'Hafen', location: GeoPoint(47.06, 9.06)),
      DiveSite(id: 'nowhere', name: 'No position'),
    ],
    features: const [wreck, buoy],
  );

  const playedBack = (
    siteId: 'here',
    pathId: 'dive',
    source: PathOverlaySource.dive,
    isolatePaths: true,
  );

  Future<({_Settings settings, List<LakeViewStatus> reported})> pumpScene(
    WidgetTester tester, {
    Set<SceneOverlay> visible = const {
      SceneOverlay.markers,
      SceneOverlay.features,
    },
    SiteActivePathOverlayRequest? activePath,
    ValueNotifier<double>? scrub,
    Future<LakeSiteOverlay?> Function()? load,
    Future<LakeTileCache?> Function()? openCache,
    LakePackManifest? copy,
    bool insideScrollingPage = false,
    bool chart = false,
    ValueNotifier<LakeWater>? water,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = _Settings();
    final reported = <LakeViewStatus>[];
    final drawn = water ?? ValueNotifier(overlay.water!);
    if (water == null) addTearDown(drawn.dispose);
    final position = scrub ?? ValueNotifier<double>(0);
    if (scrub == null) addTearDown(position.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: ValueListenableBuilder(
              valueListenable: drawn,
              builder: (_, water, _) => SiteLakeScene(
                subject: LakeSiteSubject('here', path: activePath),
                ground: LakeGround(water),
                visible: visible,
                scrub: position,
                onStatus: (status, _) => reported.add(status),
                insideScrollingPage: insideScrollingPage,
                chart: chart,
              ),
            ),
          ),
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
        locale: const Locale('en'),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => settings),
          lakePackManifestProvider.overrideWith((ref) async => lakeManifest()),
          lakeSiteOverlayProvider.overrideWith(
            (ref, request) => load?.call() ?? Future.value(overlay),
          ),
          lakeActivePathProvider.overrideWith(
            (ref, request) async => (
              path: const LakeOverlayPath(
                id: 'dive',
                active: true,
                points: [
                  LakeOverlayPoint(longitude: 9.05, latitude: 47.05),
                  LakeOverlayPoint(
                    longitude: 9.06,
                    latitude: 47.06,
                    depthMeters: 30,
                  ),
                ],
                timesSeconds: [0, 600],
                markers: [
                  (
                    point: LakeOverlayPoint(
                      longitude: 9.06,
                      latitude: 47.06,
                      depthMeters: 30,
                    ),
                    label: '1',
                  ),
                ],
              ),
              provenance: PathProvenance.measured,
              sourceLabel: null,
              hasLinkedRoute: false,
            ),
          ),
          if (openCache == null)
            lakeTileRepositoryProvider.overrideWith(
              (ref) async => LakeTileRepository(
                cache: LakeTileCache(Directory.systemTemp),
              ),
            )
          else ...[
            // The real repository, waiting on the cache and the store.
            lakeTileCacheProvider.overrideWith((ref) => openCache()),
            lakeOfflineStoreProvider.overrideWith((ref) async => null),
          ],
          lakeMeshPoolProvider.overrideWith((ref) async => null),
          offlineLakeCopyProvider.overrideWith((ref, id) async => copy),
        ],
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    return (settings: settings, reported: reported);
  }

  LakeTerrainView view(WidgetTester tester) =>
      tester.widget<LakeTerrainView>(find.byType(LakeTerrainView));

  /// Shows the widget the scene builds for the marker [id].
  Future<void> showMarker(WidgetTester tester, String id) async {
    final v = view(tester);
    final context = tester.element(find.byType(LakeTerrainView));
    final marker = v.markerBuilder(
      context,
      v.markers.singleWhere((m) => m.id == id),
    );
    final entry = OverlayEntry(builder: (_) => Center(child: marker));
    addTearDown(() {
      entry.remove();
      entry.dispose();
    });
    Overlay.of(context).insert(entry);
    await tester.pump();
  }

  testWidgets('starts at the site with its marker set apart', (tester) async {
    await pumpScene(tester);
    final v = view(tester);
    expect(v.focus?.latitude, 47.05);
    expect(v.focus?.longitude, 9.05);
    // The site without a position has no marker.
    expect(v.markers.map((m) => m.id), ['here', 'there', 'wreck', 'buoy']);
    expect(v.markers.where((m) => m.highlighted).single.id, 'here');
    expect(v.markers[2].kind, LakeMarkerKind.feature);
    expect(v.markers[2].depthMeters, 18);
    expect(
      v.markers.last.depthMeters,
      isNull,
      reason: 'no recorded depth: on the bed, not on the surface',
    );
  });

  testWidgets('a corrected level of an unchanged archive is drawn, not the '
      'one kept with the offline copy', (tester) async {
    final kept = overlay.water!.copyWith(waterLevelM: 399);
    await pumpScene(tester, copy: lakeCopy(kept));
    expect(view(tester).terrain.waterLevelM, 400);
  });

  testWidgets('an open view starts over when the level is corrected', (
    tester,
  ) async {
    final water = ValueNotifier(overlay.water!.copyWith(waterLevelM: 399));
    addTearDown(water.dispose);
    await pumpScene(tester, water: water);
    final before = view(tester).key;
    water.value = overlay.water!;
    await tester.pump();
    expect(view(tester).terrain.waterLevelM, 400);
    expect(view(tester).key, isNot(before));
  });

  testWidgets('the view of a replaced archive reports for itself', (
    tester,
  ) async {
    final water = ValueNotifier(overlay.water!);
    addTearDown(water.dispose);
    final scene = await pumpScene(tester, water: water);
    view(tester).onStatus!(LakeViewStatus.empty);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    water.value = overlay.water!.copyWith(
      asset: overlay.water!.asset.copyWith(sha256: 'c' * 64),
    );
    await tester.pump();
    // The new view starts over, and the same answer is news from it.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    view(tester).onStatus!(LakeViewStatus.empty);
    await tester.pump();
    expect(scene.reported, [LakeViewStatus.empty, LakeViewStatus.empty]);
  });

  testWidgets('an outdated offline copy is drawn with its own data', (
    tester,
  ) async {
    final copy = overlay.water!.copyWith(
      minZoom: 11,
      maxZoom: 16,
      waterLevelM: 399,
      asset: overlay.water!.asset.copyWith(sha256: 'b' * 64),
    );
    await pumpScene(tester, copy: lakeCopy(copy, attribution: 'Old survey'));
    expect(view(tester).terrain.revision, LakePackCoverage.revisionOf(copy));
    expect(view(tester).terrain.bounds, copy.bbox);
    expect(view(tester).terrain.rootZoom, copy.minZoom);
    expect(view(tester).terrain.maxZoom, copy.maxZoom);
    expect(view(tester).terrain.waterLevelM, copy.waterLevelM);
    // Its licence asks for its own credit, not the published release's.
    view(tester).onStatus!(LakeViewStatus.ready);
    await tester.pump();
    expect(find.textContaining('Old survey'), findsOneWidget);
    expect(find.textContaining('Survey A'), findsNothing);
  });

  testWidgets('legend and credit keep clear of a notch in landscape, but '
      'not in the card of a page', (tester) async {
    tester.view.physicalSize = const Size(852, 393);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(left: 59, right: 59);
    addTearDown(tester.view.reset);
    Future<Rect> legend({required bool insideScrollingPage}) async {
      await pumpScene(tester, insideScrollingPage: insideScrollingPage);
      view(tester).onStatus!(LakeViewStatus.ready);
      await tester.pump();
      return tester.getRect(find.byKey(const ValueKey('lakeMapLegend')));
    }

    expect(
      (await legend(insideScrollingPage: false)).right,
      lessThanOrEqualTo(852 - 59),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    expect((await legend(insideScrollingPage: true)).right, 852 - 8);
  });

  testWidgets('a reload that fails leaves the drawn lake on screen', (
    tester,
  ) async {
    var fails = false;
    await pumpScene(
      tester,
      load: () async => fails ? throw StateError('query failed') : overlay,
    );
    final terrain = tester.state(find.byType(LakeTerrainView));
    fails = true;
    ProviderScope.containerOf(
      tester.element(find.byType(SiteLakeScene)),
    ).invalidate(
      lakeSiteOverlayProvider((siteId: 'here', isolatePaths: false)),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(find.text('Retry'), findsNothing);
    expect(tester.state(find.byType(LakeTerrainView)), same(terrain));
    // Riverpod keeps asking for a while; take the page down first.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a rebuild hands the view a new terrain and keeps the view', (
    tester,
  ) async {
    // A view that started over in place would keep its state object and
    // lose its camera and every loaded tile: each start prepares the
    // renderer again, so the starts are what is counted.
    var starts = 0;
    final loading = LakeTerrainView.initializeRenderer;
    LakeTerrainView.initializeRenderer = () {
      starts++;
      return loading();
    };
    addTearDown(() => LakeTerrainView.initializeRenderer = loading);
    await pumpScene(tester);
    final state = tester.state(find.byType(LakeTerrainView));
    final before = view(tester).terrain;
    // The lake is resolved anew (a release was read, a copy changed): the
    // view is handed another description of the same terrain.
    ProviderScope.containerOf(
      tester.element(find.byType(SiteLakeScene)),
    ).invalidate(groundTerrainProvider(LakeGround(overlay.water!)));
    await tester.pump();
    expect(view(tester).terrain, isNot(same(before)));
    expect(view(tester).terrain.revision, before.revision);
    expect(tester.state(find.byType(LakeTerrainView)), same(state));
    expect(starts, 1);
  });

  testWidgets('the legend lets touches through, the credit opens its '
      'sources', (tester) async {
    await pumpScene(tester);
    view(tester).onStatus!(LakeViewStatus.ready);
    await tester.pump();
    final legend = find.byKey(const ValueKey('lakeMapLegend'));
    final hits = tester
        .hitTestOnBinding(tester.getCenter(legend))
        .path
        .map((entry) => entry.target);
    expect(hits, isNot(contains(tester.renderObject(legend))));
    await tester.tap(find.textContaining('Depth data:'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LakeSourceSheet), findsOneWidget);
  });

  testWidgets('tiles on their way show a small spinner beside the legend', (
    tester,
  ) async {
    await pumpScene(tester);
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

  testWidgets('the compass turns the view north, but not the chart', (
    tester,
  ) async {
    for (final chart in [false, true]) {
      await pumpScene(tester, chart: chart, insideScrollingPage: chart);
      final view = tester.widget<LakeTerrainView>(find.byType(LakeTerrainView));
      expect(find.byType(LakeCompass), findsNothing);
      view.onStatus!(LakeViewStatus.ready);
      view.tools!.heading.value = const LakeHeading(bearing: 1, tilt: 0.5);
      await tester.pump();
      var asked = 0;
      view.tools!.north.addListener(() => asked++);
      await tester.tap(find.byType(LakeCompass), warnIfMissed: false);
      expect(asked, chart ? 0 : 1);
    }
  });

  testWidgets('the tapped spot outlives a view that starts over', (
    tester,
  ) async {
    const spot = LakeSpot(
      longitude: 9.05,
      latitude: 47.05,
      elevationMeters: -20,
    );
    final scene = await pumpScene(tester);
    LakeTerrainView view() =>
        tester.widget<LakeTerrainView>(find.byType(LakeTerrainView));
    final key = view().key;
    view().tools!.spot.value = spot;
    scene.settings.exaggerate(2);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(view().key, isNot(key));
    expect(view().tools!.spot.value, spot);
  });

  testWidgets('measuring keeps the terrain view and shows its result', (
    tester,
  ) async {
    const spot = LakeSpot(
      longitude: 9.05,
      latitude: 47.05,
      elevationMeters: -20,
    );
    await pumpScene(tester);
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

  testWidgets('switched off overlays leave their markers out', (tester) async {
    await pumpScene(tester, visible: const {});
    expect(view(tester).markers, isEmpty);
    expect(view(tester).showPaths, isFalse);
  });

  testWidgets('legend and credit appear once terrain is drawn', (tester) async {
    final scene = await pumpScene(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byKey(const ValueKey('lakeMapLegend')), findsNothing);

    view(tester).onStatus!(LakeViewStatus.ready);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byKey(const ValueKey('lakeMapLegend')), findsOneWidget);
    expect(find.text('Depth data: Survey A, Survey B'), findsOneWidget);
    // Reported to the host once, not on every repeat.
    view(tester).onStatus!(LakeViewStatus.ready);
    expect(scene.reported, [LakeViewStatus.ready]);
  });

  testWidgets('another site\'s marker opens that site', (tester) async {
    await pumpScene(tester);
    await showMarker(tester, 'there');
    await tester.tap(find.text('Hafen'));
    // The spinner behind never settles, so step through the transition.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('site there'), findsOneWidget);
  });

  testWidgets('the open site\'s own marker leads nowhere', (tester) async {
    await pumpScene(tester);
    await showMarker(tester, 'here');
    final marker = tester.widget<LakeSiteMarker>(find.byType(LakeSiteMarker));
    expect(marker.highlighted, isTrue);
    expect(marker.onTap, isNull);
  });

  testWidgets('a feature marker opens what the diver recorded', (tester) async {
    await pumpScene(tester);
    await showMarker(tester, 'wreck');
    await tester.tap(find.bySemanticsLabel('Old barge'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('siteFeatureInfoSheet')), findsOneWidget);
    expect(find.text('Old barge'), findsOneWidget);
  });

  testWidgets('a tap beside a feature opens it too', (tester) async {
    await pumpScene(tester);
    final v = view(tester);
    v.onFeatureTap!(v.markers.singleWhere((m) => m.id == 'buoy'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('siteFeatureInfoSheet')), findsOneWidget);
    expect(find.text('Buoy'), findsOneWidget);
  });

  testWidgets('markers set along the route stand on it, under the Markers '
      'overlay', (tester) async {
    await pumpScene(tester, activePath: playedBack);
    final marker = view(
      tester,
    ).markers.singleWhere((m) => m.kind == LakeMarkerKind.pathMarker);
    expect(marker.label, '1');
    expect(marker.latitude, 47.06);
    expect(marker.depthMeters, 30);
    await showMarker(tester, marker.id);
    expect(find.bySemanticsLabel('1'), findsOneWidget);
  });

  testWidgets('without the Markers overlay the route has none', (tester) async {
    await pumpScene(tester, visible: const {}, activePath: playedBack);
    expect(view(tester).markers.map((m) => m.kind), [LakeMarkerKind.diver]);
  });

  testWidgets('the diver marker follows the playback', (tester) async {
    final scrub = ValueNotifier<double>(0);
    addTearDown(scrub.dispose);
    await pumpScene(
      tester,
      visible: const {},
      activePath: playedBack,
      scrub: scrub,
    );
    LakeMarker diver() =>
        view(tester).markers.singleWhere((m) => m.kind == LakeMarkerKind.diver);
    expect(diver().depthMeters, 0);
    // The played back path shows even with the paths overlay off.
    expect(view(tester).showPaths, isTrue);
    expect(view(tester).paths.single.active, isTrue);

    scrub.value = 0.5;
    await tester.pump();
    expect(diver().depthMeters, closeTo(15, 1e-9));
    expect(diver().latitude, closeTo(47.055, 1e-9));

    await showMarker(tester, 'diver');
    expect(find.byKey(const ValueKey('lakeDiverMarker')), findsOneWidget);
  });

  testWidgets('the exaggeration rebuilds the view only once it rests', (
    tester,
  ) async {
    final scene = await pumpScene(tester);
    final before = view(tester).exaggeration;
    view(tester).onStatus!(LakeViewStatus.ready);
    await tester.pump();

    scene.settings.exaggerate(before + 0.5);
    await tester.pump();
    await tester.pump(SettledExaggeration.settle * 0.5);
    // A further tick restarts the wait.
    scene.settings.exaggerate(before + 1);
    await tester.pump();
    await tester.pump(SettledExaggeration.settle * 0.75);
    expect(view(tester).exaggeration, before);

    await tester.pump(SettledExaggeration.settle);
    expect(view(tester).exaggeration, before + 1);
    // The new view starts over: no legend until it has drawn.
    expect(find.byKey(const ValueKey('lakeMapLegend')), findsNothing);
  });

  testWidgets('a site that cannot be loaded offers a retry', (tester) async {
    var fail = true;
    await pumpScene(
      tester,
      load: () async => fail ? throw Exception('offline') : overlay,
    );
    expect(find.byType(LakeTerrainView), findsNothing);
    fail = false;
    await tester.tap(find.text('Retry'));
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(find.byType(LakeTerrainView), findsOneWidget);
  });

  testWidgets('a retry opens a tile cache that failed once', (tester) async {
    final temp = Directory.systemTemp.createTempSync('lake_scene_');
    addTearDown(() => temp.deleteSync(recursive: true));
    var fail = true;
    await pumpScene(
      tester,
      // An Error, which Riverpod does not retry on its own: an exception
      // only gets here once its retries have run out.
      openCache: () async =>
          fail ? throw StateError('no cache folder') : LakeTileCache(temp),
    );
    expect(find.byType(LakeTerrainView), findsNothing);
    fail = false;
    await tester.tap(find.text('Retry'));
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(find.byType(LakeTerrainView), findsOneWidget);
  });

  testWidgets('a damaged tile is dropped from the tile cache', (tester) async {
    final temp = Directory.systemTemp.createTempSync('lake_scene_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final water = overlay.water!;
    late final LakeTileCache cache;
    await tester.runAsync(() async {
      cache = LakeTileCache(temp);
      await cache.put(water, 12, 1, 2, Uint8List.fromList([0]));
      expect(await cache.get(water, 12, 1, 2), isNotNull);
    });
    await pumpScene(tester, openCache: () async => cache);
    await tester.runAsync(() async {
      // The one byte kept for it does not decode: the terrain's own tile
      // source drops it, so a retry reads the archive again.
      await expectLater(
        view(tester).terrain.openTiles().decode(const TileId(12, 1, 2)),
        throwsStateError,
      );
      expect(await cache.get(water, 12, 1, 2), isNull);
    });
  });
}
