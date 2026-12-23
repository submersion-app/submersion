import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/dive_3d_interactive_viewport.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/terrain_appearance_sheet.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_feature_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/site_lake_scene.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_dock.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_pane.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../lake_map/presentation/lake_map_fixtures.dart';
import 'site_terrain_pane_test_support.dart';

void main() {
  // The renderer's start is cached app-wide, and files share an isolate in
  // CI. Each test here gets one that never ends, so the lake view reports
  // nothing on its own while the test reports in its place: the start runs
  // in a zone whose clock nobody turns.
  setUp(() {
    final noGpu = UnsupportedError('Flutter GPU is not available');
    Scene.debugFailNextStaticResourcesLoad(noGpu);
    FakeAsync().run((_) => Scene.initializeStaticResources().ignore());
  });

  // Drops that start, and the error that dropping it sets up, for the tests
  // that come after.
  tearDown(() async {
    final noGpu = UnsupportedError('Flutter GPU is not available');
    Scene.debugFailNextStaticResourcesLoad(noGpu);
    try {
      await Scene.initializeStaticResources();
    } on UnsupportedError {
      // The error set up above.
    }
  });

  Future<List<Override>> lakeOverrides({
    required bool inLake,
    Future<LakeSiteOverlay?> Function()? overlay,
    void Function()? onRepository,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final water = lakeWater();
    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      lakeMapOfferedProvider.overrideWithValue(true),
      siteLakeProvider.overrideWith((ref, id) async => inLake ? water : null),
      lakeSiteOverlayProvider.overrideWith(
        (ref, request) async => overlay != null
            ? await overlay()
            : LakeSiteOverlay(
                water: water,
                center: const GeoPoint(47.05, 9.05),
                paths: const [],
                sites: const [],
                features: const [],
              ),
      ),
      lakeScreenManifestProvider.overrideWith((ref) async => lakeManifest()),
      lakeTileRepositoryProvider.overrideWith((ref) async {
        onRepository?.call();
        return LakeTileRepository(cache: LakeTileCache(Directory.systemTemp));
      }),
      lakeMeshPoolProvider.overrideWith((ref) async => null),
      // The real offline store would reach the device's cache folder.
      offlineLakeCopyProvider.overrideWith((ref, id) async => null),
    ];
  }

  testWidgets('a site in a pack lake opens in the lake renderer, and a '
      'device without Flutter GPU falls back to the seascape', (tester) async {
    // In place of the start that never ends: one that fails as on such a
    // device.
    Scene.debugFailNextStaticResourcesLoad(
      UnsupportedError('Flutter GPU is not available'),
    );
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

  testWidgets('retrying a failed overlay reloads the overlay and leaves the '
      'shared tile repository alone', (tester) async {
    var overlayBuilds = 0;
    var repositoryBuilds = 0;
    await tester.pumpWidget(
      page(
        readyState(),
        extraOverrides: await lakeOverrides(
          inLake: true,
          overlay: () async {
            overlayBuilds++;
            throw StateError('overlay unreadable');
          },
          onRepository: () => repositoryBuilds++,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Retry'), findsOneWidget);
    final overlaysBefore = overlayBuilds;
    expect(repositoryBuilds, 1);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(overlayBuilds, greaterThan(overlaysBefore));
    expect(
      repositoryBuilds,
      1,
      reason: 'other views and the depth source read through it',
    );
  });

  testWidgets('a lake whose terrain cannot be read hands over to a seascape '
      'that has terrain, the lake map one tap away', (tester) async {
    await tester.pumpWidget(
      page(readyState(), extraOverrides: await lakeOverrides(inLake: true)),
    );
    await tester.pump();
    await tester.pump();
    // As the view reports it when no root tile of the archive can be read.
    tester.widget<SiteLakeScene>(find.byType(SiteLakeScene)).onStatus!(
      LakeViewStatus.failed,
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(SiteLakeScene), findsNothing);
    expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
    expect(find.byKey(const ValueKey('seascapeOpenLakeMap')), findsOneWidget);
  });

  testWidgets('the appearance sheet starts at the exaggeration of what is '
      'drawn: true to scale for the lake, the seascape\'s own when it stands '
      'in', (tester) async {
    Future<double?> offered() async {
      await tester.tap(find.byKey(const ValueKey('seascapeAppearanceButton')));
      await tester.pumpAndSettle();
      final sheet = find.byType(TerrainAppearanceSheet);
      final offered = tester
          .widget<TerrainAppearanceSheet>(sheet)
          .automaticExaggeration;
      Navigator.of(tester.element(sheet)).pop();
      await tester.pumpAndSettle();
      return offered;
    }

    await tester.pumpWidget(
      page(readyState(), extraOverrides: await lakeOverrides(inLake: true)),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(SiteLakeScene), findsOneWidget);
    // Before the view finds no Flutter GPU here and gives the lake up.
    final scene = tester.widget<SiteLakeScene>(find.byType(SiteLakeScene));
    tester.widget<SiteTerrainDock>(find.byType(SiteTerrainDock)).onAppearance();
    await tester.pump();
    expect(
      tester
          .widget<TerrainAppearanceSheet>(find.byType(TerrainAppearanceSheet))
          .automaticExaggeration,
      1.0,
    );
    Navigator.of(tester.element(find.byType(TerrainAppearanceSheet))).pop();
    scene.onStatus!(LakeViewStatus.failed);
    await tester.pumpAndSettle();
    expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
    expect(await offered(), isNull);
  });

  testWidgets('a lake that draws again before the handover is kept, and the '
      'host hears both', (tester) async {
    final reports = <bool>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => TestSettingsNotifier(const AppSettings()),
          ),
          siteSeascapeProvider.overrideWith((ref, id) async => readyState()),
          siteFeaturesProvider('site-1').overrideWith((ref) async => []),
          ...await lakeOverrides(inLake: true),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SiteTerrainPane(siteId: 'site-1', onLakeFailed: reports.add),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final scene = tester.widget<SiteLakeScene>(find.byType(SiteLakeScene));
    // The view keeps retrying: a tile arrives before the pane rebuilds.
    scene.onStatus!(LakeViewStatus.failed);
    scene.onStatus!(LakeViewStatus.ready);
    await tester.pump();
    await tester.pump();
    expect(find.byType(SiteLakeScene), findsOneWidget);
    expect(find.byType(Dive3dInteractiveViewport), findsNothing);
    expect(reports, [true, false]);
  });

  testWidgets('without seascape terrain a failed lake keeps its own message', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(
        const SiteSeascapeNoData(),
        extraOverrides: await lakeOverrides(inLake: true),
      ),
    );
    await tester.pump();
    await tester.pump();
    tester.widget<SiteLakeScene>(find.byType(SiteLakeScene)).onStatus!(
      LakeViewStatus.failed,
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(SiteLakeScene), findsOneWidget);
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

  for (final (provenance, sourceLabel, caption) in [
    (null, null, 'Not enough data to reconstruct the dive path'),
    (PathProvenance.deadReckoned, null, 'Estimated path (dead reckoning)'),
    (PathProvenance.measured, 'Seacraft ENC', 'Recorded track (Seacraft ENC)'),
  ]) {
    testWidgets('a dive played back in a lake on a phone is captioned clear '
        'of the controls: $caption', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 520));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        page(
          readyState(),
          playbackContext: const DivePlaybackContext('d1'),
          extraOverrides: [
            ...await lakeOverrides(inLake: true),
            lakeActivePathProvider.overrideWith(
              (ref, request) async => provenance == null
                  ? null
                  : LakeActivePath(
                      path: const LakeOverlayPath(id: 'd1', points: []),
                      provenance: provenance,
                      sourceLabel: sourceLabel,
                    ),
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.byType(SiteLakeScene), findsOneWidget);
      final text = tester.getRect(find.text(caption));
      final dock = tester.getRect(find.byType(SiteTerrainDock));
      expect(text.overlaps(dock), isFalse, reason: '$text under $dock');
      expect(text.right, lessThanOrEqualTo(360));
    });
  }

  testWidgets('a dive whose path cannot be read says that it has none', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(
        readyState(),
        playbackContext: const DivePlaybackContext('d1'),
        extraOverrides: [
          ...await lakeOverrides(inLake: true),
          lakeActivePathProvider.overrideWith(
            (ref, request) async => throw StateError('profile unreadable'),
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.byType(SiteLakeScene), findsOneWidget);
    expect(
      find.text('Not enough data to reconstruct the dive path'),
      findsOneWidget,
    );
  });

  testWidgets('chart mode in a lake shows the seascape chart', (tester) async {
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
