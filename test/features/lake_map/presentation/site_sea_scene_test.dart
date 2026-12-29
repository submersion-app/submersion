import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_feature_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';
import 'package:submersion/features/lake_map/presentation/providers/ground_terrain.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_scene_subject.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_message.dart';
import 'package:submersion/features/lake_map/presentation/widgets/site_lake_scene.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';
import '../domain/terrain/sea/sea_fixtures.dart';
import 'lake_map_fixtures.dart';

class _Settings extends MockSettingsNotifier {
  void exaggerate(double value) => state = state.copyWith(
    seascapeVerticalExaggerationOverrides: {'here': value},
  );
}

const place = GeoPoint(10.013, 20.017);
const ground = SeaGround(place);

/// Whether the session has its loaders (the bathymetry cache is ready).
final _loaders = StateProvider<bool>((ref) => true);

/// A place at sea in the lake scene. The renderer never finishes loading
/// here, so each test plays the view's part and calls what it was given.
void main() {
  setUp(withRendererLoading);

  Future<SeaSquareAnswer> fromGmrt(SeaCell cell) async => SeaSquareAnswer(
    grid(
      south: cell.lat,
      west: cell.lon,
      depth: (_, _) => 12,
      sourceId: 'gmrt',
    ),
    settled: true,
  );

  Future<
    ({
      _Settings settings,
      List<LakeViewStatus> reported,
      List<GroundTerrain> drawn,
    })
  >
  pumpScene(
    WidgetTester tester, {
    ValueNotifier<Set<SceneOverlay>>? visible,
    bool loaders = true,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = _Settings();
    final reported = <LakeViewStatus>[];
    final drawn = <GroundTerrain>[];
    final shown =
        visible ?? ValueNotifier({SceneOverlay.markers, SceneOverlay.features});
    if (visible == null) addTearDown(shown.dispose);
    final scrub = ValueNotifier<double>(0);
    addTearDown(scrub.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: ValueListenableBuilder(
              valueListenable: shown,
              builder: (_, visible, _) => SiteLakeScene(
                subject: const LakeSiteSubject('here'),
                ground: ground,
                visible: visible,
                scrub: scrub,
                onStatus: (status, terrain) {
                  reported.add(status);
                  drawn.add(terrain);
                },
              ),
            ),
          ),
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
          _loaders.overrideWith((ref) => loaders),
          lakeSiteOverlayProvider.overrideWith(
            (ref, request) async => const LakeSiteOverlay(
              center: place,
              paths: [],
              sites: [
                DiveSite(id: 'here', name: 'Wall', location: place),
                DiveSite(
                  id: 'there',
                  name: 'Reef',
                  location: GeoPoint(10.05, 20.05),
                ),
              ],
              features: [],
            ),
          ),
          seaSquareLoaderProvider.overrideWith(
            (ref) => ref.watch(_loaders) ? fromGmrt : null,
          ),
          seaPatchLoaderProvider.overrideWith(
            (ref) => ref.watch(_loaders) ? (_, _) async => dry : null,
          ),
          lakeMeshPoolProvider.overrideWith((ref) async => null),
        ],
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    return (settings: settings, reported: reported, drawn: drawn);
  }

  LakeTerrainView view(WidgetTester tester) =>
      tester.widget<LakeTerrainView>(find.byType(LakeTerrainView));

  testWidgets('a place at sea is drawn by the lake renderer from its sea '
      'terrain', (tester) async {
    await pumpScene(tester);
    final terrain = view(tester).terrain;
    expect(terrain.id, ground.id);
    expect(terrain.waterLevelM, 0);
    expect(view(tester).exaggeration, 1.0, reason: 'true to scale');
    expect(view(tester).focus?.latitude, place.latitude);
    expect(view(tester).focus?.longitude, place.longitude);
    expect(view(tester).tools, isNotNull, reason: 'compass and read-out');
    expect(
      view(tester).markers.map((m) => m.id),
      containsAll(['here', 'there']),
    );
    expect(
      view(tester).markers.where((m) => m.kind == LakeMarkerKind.diver),
      isEmpty,
    );
  });

  testWidgets('a rebuild keeps the view', (tester) async {
    var starts = 0;
    final real = LakeTerrainView.initializeRenderer;
    LakeTerrainView.initializeRenderer = () {
      starts++;
      return real();
    };
    addTearDown(() => LakeTerrainView.initializeRenderer = real);
    final visible = ValueNotifier({SceneOverlay.markers});
    addTearDown(visible.dispose);
    await pumpScene(tester, visible: visible);
    final key = view(tester).key;
    final terrain = view(tester).terrain;
    visible.value = {SceneOverlay.markers, SceneOverlay.contours};
    await tester.pump();
    expect(view(tester).look.contours, isTrue, reason: 'the rebuild landed');
    expect(view(tester).key, key);
    expect(view(tester).terrain, same(terrain), reason: 'resolved once');
    expect(starts, 1);
  });

  testWidgets('a status is reported with what the view was given', (
    tester,
  ) async {
    final scene = await pumpScene(tester);
    view(tester).onStatus!(LakeViewStatus.failed);
    await tester.pump();
    expect(scene.reported, [LakeViewStatus.failed]);
    expect(scene.drawn.single.world.id, ground.id);
    expect(scene.drawn.single.water, isNull);
  });

  testWidgets('the credit names the sources its tiles draw, and opens '
      'them', (tester) async {
    await pumpScene(tester);
    view(tester).onStatus!(LakeViewStatus.ready);
    await tester.pump();
    expect(find.byType(LakeMapAttribution), findsOneWidget);
    expect(find.textContaining('GMRT'), findsNothing, reason: 'nothing yet');

    // The view's part: it opens the terrain's tiles, which ask for the
    // place's own square.
    final tiles = view(tester).terrain.openTiles();
    addTearDown(tiles.close);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('GMRT'), findsOneWidget);

    await tester.tap(find.textContaining('GMRT'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lakeSource_gmrt')), findsOneWidget);
    expect(find.textContaining('CC BY 4.0'), findsOneWidget);
  });

  testWidgets('a site\'s exaggeration override is used at sea as in a '
      'lake', (tester) async {
    final scene = await pumpScene(tester);
    scene.settings.exaggerate(3);
    await tester.pump();
    // The view starts over once the slider has rested.
    await tester.pump(const Duration(seconds: 1));
    expect(view(tester).exaggeration, 3);
  });

  testWidgets('without its loaders the scene says it could not load', (
    tester,
  ) async {
    await pumpScene(tester, loaders: false);
    expect(find.byType(LakeMapMessage), findsOneWidget);
    expect(find.byType(LakeTerrainView), findsNothing);
    // In its own words: there is no lake here.
    expect(
      find.text(
        'The terrain could not be loaded. Check the connection and try '
        'again.',
      ),
      findsOneWidget,
    );
    // A retry while they are still missing ends where it began.
    await tester.tap(find.byType(TextButton));
    await tester.pump();
    await tester.pump();
    expect(find.byType(LakeMapMessage), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SiteLakeScene)),
    );
    container.read(_loaders.notifier).state = true;
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(find.byType(LakeTerrainView), findsOneWidget);
  });

  test('outside every pack lake a site\'s overlay lists the diver\'s sites '
      'nearby', () async {
    final container = ProviderContainer(
      overrides: [
        siteLakeProvider.overrideWith((ref, id) async => null),
        siteProvider.overrideWith(
          (ref, id) async =>
              const DiveSite(id: 'here', name: 'Wall', location: place),
        ),
        sitesProvider.overrideWith(
          (ref) async => const [
            DiveSite(id: 'here', name: 'Wall', location: place),
            DiveSite(
              id: 'near',
              name: 'Reef',
              location: GeoPoint(10.05, 20.05),
            ),
            DiveSite(
              id: 'far',
              name: 'Elsewhere',
              location: GeoPoint(10.5, 20.5),
            ),
          ],
        ),
        siteFeaturesProvider.overrideWith((ref, id) async => const []),
      ],
    );
    addTearDown(container.dispose);
    const request = (siteId: 'here', isolatePaths: true);
    container.listen(lakeSiteOverlayProvider(request), (_, _) {});
    final overlay = (await container.read(
      lakeSiteOverlayProvider(request).future,
    ))!;
    expect(overlay.water, isNull);
    expect(overlay.center, place);
    expect(overlay.sites.map((s) => s.id), ['here', 'near']);
  });
}
