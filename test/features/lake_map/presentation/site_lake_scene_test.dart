import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_feature.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_terrain_look.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_legend.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_site_marker.dart';
import 'package:submersion/features/lake_map/presentation/widgets/site_lake_scene.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';
import '../../site_scape/presentation/site_terrain_pane_test_support.dart';
import 'lake_map_fixtures.dart';

/// The default gestures, without the device's preferences.
class _Controls extends LakeMapControlsNotifier {
  @override
  LakeMapControls build() => const LakeMapControls();
}

/// Watched by the overlay in a test to make it reload, as a sync would.
final _reloads = StateProvider<int>((ref) => 0);

/// The scene of a site in a pack lake, on a device without Flutter GPU: the
/// view draws nothing, and the test reports its status in its place.
void main() {
  const here = DiveSite(
    id: 'site-1',
    name: 'Nordufer',
    location: GeoPoint(47.05, 9.05),
  );
  const other = DiveSite(
    id: 'other',
    name: 'Steilwand',
    location: GeoPoint(47.08, 9.02),
  );
  const unplaced = DiveSite(id: 'unplaced', name: 'Irgendwo');
  const wreck = SiteFeature(
    id: 'wreck',
    siteId: 'site-1',
    typeName: 'wreck',
    name: 'Altes Boot',
    latitude: 47.051,
    longitude: 9.051,
    depthMeters: 18,
  );

  void withoutGpu() => Scene.debugFailNextStaticResourcesLoad(
    UnsupportedError('Flutter GPU is not available'),
  );

  LakeTerrainView view(WidgetTester tester) =>
      tester.widget<LakeTerrainView>(find.byType(LakeTerrainView));

  Widget built(WidgetTester tester, LakeMarkerKind kind, {String? id}) {
    final terrain = view(tester);
    return terrain.markerBuilder(
      tester.element(find.byType(LakeTerrainView)),
      terrain.markers.firstWhere(
        (m) => m.kind == kind && (id == null || m.id == id),
      ),
    );
  }

  Future<TestSettingsNotifier> open(
    WidgetTester tester, {
    Set<SceneOverlay> visible = const {
      SceneOverlay.markers,
      SceneOverlay.features,
    },
    ValueNotifier<double>? scrub,
    SiteActivePathOverlayRequest? activePath,
    LakeOverlayPath? path,
    ValueChanged<LakeViewStatus>? onStatus,
    Future<LakeWater?> Function()? copy,
    LakePackManifest? manifest,
    void Function(int reload)? onOverlay,
    bool settle = true,
  }) async {
    withoutGpu();
    final settings = TestSettingsNotifier();
    final position = scrub ?? ValueNotifier<double>(0);
    if (scrub == null) addTearDown(position.dispose);
    final water = lakeWater(shoreSourceId: 'shore');
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: SiteLakeScene(
              siteId: 'site-1',
              water: water,
              visible: visible,
              scrub: position,
              activePath: activePath,
              onStatus: onStatus,
            ),
          ),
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
        locale: const Locale('en'),
        router: router,
        overrides: [
          settingsProvider.overrideWith((ref) => settings),
          lakeSiteOverlayProvider.overrideWith((ref, request) async {
            onOverlay?.call(ref.watch(_reloads));
            return LakeSiteOverlay(
              water: water,
              center: const GeoPoint(47.05, 9.05),
              paths: const [],
              sites: const [here, other, unplaced],
              features: const [wreck],
            );
          }),
          lakeActivePathProvider.overrideWith(
            (ref, request) async => path == null
                ? null
                : LakeActivePath(
                    path: path,
                    provenance: PathProvenance.deadReckoned,
                  ),
          ),
          lakeScreenManifestProvider.overrideWith(
            (ref) async => manifest ?? lakeManifest(),
          ),
          lakeTileRepositoryProvider.overrideWith(
            (ref) async =>
                LakeTileRepository(cache: LakeTileCache(Directory.systemTemp)),
          ),
          lakeMeshPoolProvider.overrideWith((ref) async => null),
          // The real offline store would reach the device's cache folder.
          offlineLakeCopyProvider.overrideWith(
            (ref, id) async => await copy?.call(),
          ),
          lakeMapControlsNotifierProvider.overrideWith(_Controls.new),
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
    return settings;
  }

  testWidgets('shows the placed sites and features that are switched on', (
    tester,
  ) async {
    await open(tester);
    expect(view(tester).markers.map((m) => m.id), ['site-1', 'other', 'wreck']);
    expect(view(tester).markers.last.depthMeters, 18);
    expect(view(tester).focus?.latitude, 47.05);
  });

  testWidgets('leaves out the overlays that are switched off', (tester) async {
    await open(tester, visible: const {});
    expect(view(tester).markers, isEmpty);
    expect(view(tester).showPaths, isFalse);
  });

  testWidgets('another site opens from its marker, the shown one does not', (
    tester,
  ) async {
    await open(tester);
    final shown =
        built(tester, LakeMarkerKind.site, id: 'site-1') as LakeSiteMarker;
    expect(shown.highlighted, isTrue);
    expect(shown.onTap, isNull, reason: 'it is already open');
    (built(tester, LakeMarkerKind.site, id: 'other') as LakeSiteMarker)
        .onTap!();
    await tester.pumpAndSettle();
    expect(find.text('site other'), findsOneWidget);
  });

  testWidgets('a feature opens its details', (tester) async {
    await open(tester);
    final feature = built(tester, LakeMarkerKind.feature) as Semantics;
    (feature.child! as GestureDetector).onTap!();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('siteFeatureInfoSheet')), findsOneWidget);
    expect(find.text('Altes Boot'), findsOneWidget);
  });

  testWidgets('the diver follows the playback along the path', (tester) async {
    final scrub = ValueNotifier<double>(0);
    addTearDown(scrub.dispose);
    await open(
      tester,
      visible: const {},
      scrub: scrub,
      activePath: (
        siteId: 'site-1',
        pathId: 'dive-1',
        source: PathOverlaySource.dive,
        isolatePaths: true,
      ),
      path: const LakeOverlayPath(
        id: 'dive-1',
        active: true,
        timesSeconds: [0, 100],
        points: [
          LakeOverlayPoint(longitude: 9.05, latitude: 47.05),
          LakeOverlayPoint(longitude: 9.05, latitude: 47.06, depthMeters: 20),
        ],
      ),
    );
    LakeMarker diver() =>
        view(tester).markers.singleWhere((m) => m.kind == LakeMarkerKind.diver);
    expect(diver().depthMeters, 0);
    expect(view(tester).paths.map((p) => p.id), ['dive-1']);
    expect(
      view(tester).showPaths,
      isTrue,
      reason: 'a played back path shows with the paths overlay off',
    );
    scrub.value = 0.5;
    await tester.pump();
    expect(diver().depthMeters, 10);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: built(tester, LakeMarkerKind.diver))),
    );
    expect(find.byKey(const ValueKey('lakeDiverMarker')), findsOneWidget);
  });

  testWidgets('a drawn scene shows the legend and the data credit', (
    tester,
  ) async {
    final reports = <LakeViewStatus>[];
    final settings = await open(tester, onStatus: reports.add);
    expect(find.byType(LakeMapLegend), findsNothing);
    view(tester).onStatus!(LakeViewStatus.ready);
    await tester.pump();
    LakeMapLegend legend() =>
        tester.widget<LakeMapLegend>(find.byType(LakeMapLegend));
    expect(legend().bands, 0);
    settings.publish(
      settings.state.copyWith(
        seascapeAppearance: const SeascapeAppearance(rampBanded: true),
      ),
    );
    await tester.pump();
    expect(legend().bands, LakeTerrainLook.bandCount);
    expect(
      tester
          .widget<LakeMapAttribution>(find.byType(LakeMapAttribution))
          .sources
          .map((s) => s.id),
      ['bathy', 'shore'],
    );
    expect(reports.last, LakeViewStatus.ready);
  });

  testWidgets('the numbered markers of a recorded route are drawn with the '
      'markers overlay', (tester) async {
    const route = LakeOverlayPath(
      id: 'route-1',
      active: true,
      timesSeconds: [0, 100],
      points: [
        LakeOverlayPoint(longitude: 9.05, latitude: 47.05),
        LakeOverlayPoint(longitude: 9.05, latitude: 47.06, depthMeters: 20),
      ],
      marks: [
        LakePathMark(
          label: '7',
          point: LakeOverlayPoint(
            longitude: 9.05,
            latitude: 47.06,
            depthMeters: 20,
          ),
        ),
      ],
    );
    const request = (
      siteId: 'site-1',
      pathId: 'route-1',
      source: PathOverlaySource.navTrack,
      isolatePaths: true,
    );
    await open(tester, activePath: request, path: route);
    final mark = view(
      tester,
    ).markers.singleWhere((m) => m.kind == LakeMarkerKind.pathMark);
    expect((mark.label, mark.latitude, mark.depthMeters), ('7', 47.06, 20));
    final dot = built(tester, LakeMarkerKind.pathMark);
    await open(
      tester,
      visible: const {SceneOverlay.paths},
      activePath: request,
      path: route,
    );
    expect(view(tester).markers.map((m) => m.kind), [LakeMarkerKind.diver]);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: dot)));
    expect(find.text('7'), findsOneWidget);
  });

  testWidgets('a lake downloaded in another release waits for that copy and '
      'opens it', (tester) async {
    // Started on the published release, the view would fail offline and hand
    // the site over before the copy is known.
    final copy = Completer<LakeWater?>();
    await open(tester, copy: () => copy.future, settle: false);
    expect(find.byType(LakeTerrainView), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final older = lakeWater().copyWith(
      maxZoom: 15,
      asset: lakeWater().asset.copyWith(sha256: 'b' * 64),
    );
    copy.complete(older);
    await tester.pumpAndSettle();
    expect(view(tester).water, older);
  });

  testWidgets('offline copies that cannot be listed leave the published '
      'release', (tester) async {
    await open(
      tester,
      copy: () async => throw const FileSystemException('denied'),
      settle: false,
    );
    expect(view(tester).water.asset.sha256, 'a' * 64);
    // Riverpod keeps asking for a while; take the page down first.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a reload that fails leaves the drawn lake on screen', (
    tester,
  ) async {
    await open(
      tester,
      onOverlay: (reload) {
        if (reload > 0) throw StateError('query failed');
      },
    );
    final terrain = tester.state(find.byType(LakeTerrainView));
    ProviderScope.containerOf(
      tester.element(find.byType(SiteLakeScene)),
    ).read(_reloads.notifier).state++;
    await tester.pump();
    await tester.pump();
    expect(find.text('Retry'), findsNothing);
    expect(tester.state(find.byType(LakeTerrainView)), same(terrain));
    // Riverpod keeps asking for a while; take the page down first.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a long credit wraps beside the legend on a phone', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(360, 440)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(
      tester,
      manifest: lakeManifest().copyWith(
        sources: [
          lakeSource('bathy', 'Bundesamt für Landestopografie swisstopo'),
          lakeSource('shore', 'Kantonale Verwaltung, Amt für Geoinformation'),
        ],
      ),
    );
    view(tester).onStatus!(LakeViewStatus.ready);
    await tester.pump();
    final credit = tester.getRect(
      find.byKey(const ValueKey('lakeMapAttribution')),
    );
    final legend = tester.getRect(find.byType(LakeMapLegend));
    expect(credit.left, 8);
    expect(credit.right, lessThanOrEqualTo(legend.left));
    expect(legend.right, 352);
    expect(credit.bottom, legend.bottom);
  });

  testWidgets('terrain that failed starts over on retry', (tester) async {
    await open(tester);
    view(tester).onStatus!(LakeViewStatus.failed);
    await tester.pump();
    final before = view(tester).key;
    withoutGpu();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(view(tester).key, isNot(before), reason: 'a new view');
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('the terrain is rebuilt once the exaggeration rests', (
    tester,
  ) async {
    final settings = await open(tester);
    AppSettings at(double factor) => settings.state.copyWith(
      seascapeVerticalExaggerationOverrides: {'site-1': factor},
    );
    settings.publish(at(2));
    await tester.pump();
    await tester.pump(SiteLakeScene.exaggerationSettle ~/ 2);
    settings.publish(at(3));
    await tester.pump();
    await tester.pump(SiteLakeScene.exaggerationSettle ~/ 2);
    expect(view(tester).exaggeration, 1, reason: 'the slider still moves');
    withoutGpu();
    await tester.pump(SiteLakeScene.exaggerationSettle);
    await tester.pumpAndSettle();
    expect(view(tester).exaggeration, 3);
  });
}
