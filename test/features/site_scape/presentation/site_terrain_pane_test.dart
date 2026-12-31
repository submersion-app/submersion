import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/dive_3d/domain/spatial/bathymetry_terrain_builder.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/dive_3d/domain/spatial/site_seascape_geometry_service.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/dive_3d_interactive_viewport.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_3d/domain/geometry/marker_layout.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_feature.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_feature_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_pane.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'site_terrain_pane_test_support.dart';

void main() {
  testWidgets('ready state renders viewport and provenance caption', (
    tester,
  ) async {
    await tester.pumpWidget(page(readyState()));
    await tester.pump(); // resolve the future
    await tester.pump();
    expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
    expect(find.textContaining('GMRT'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    // Distance/depth axes are always-on chrome.
    final viewport = tester.widget<Dive3dInteractiveViewport>(
      find.byType(Dive3dInteractiveViewport),
    );
    expect(viewport.axisFrame, isNotNull);
    expect(viewport.axisLabels, isNotNull);
    expect(viewport.chromeStyle, isNotNull);
    // Hover inspection: pick lattice + notifier wired, tissue chrome not.
    // _PatchAwareHoverPicker (private to site_terrain_pane.dart) wraps the
    // base GridHoverPicker so a finer LOD patch can take priority when one
    // is showing -- there is none here, but the wiring is always present.
    expect(viewport.picker, isNotNull);
    expect(viewport.hoverPick, isNotNull);
    expect(viewport.chromeMode, SceneChromeMode.axesOnly);
  });

  testWidgets('contours default on, chip toggles them off', (tester) async {
    await tester.pumpWidget(page(readyState()));
    await tester.pump();
    await tester.pump();
    Dive3dInteractiveViewport viewport() =>
        tester.widget<Dive3dInteractiveViewport>(
          find.byType(Dive3dInteractiveViewport),
        );
    expect(viewport().visibleOverlays, contains(SceneOverlay.contours));
    expect(viewport().visibleOverlays, contains(SceneOverlay.water));
    expect(viewport().chartMode, isFalse);
    await tester.tap(find.text('Contours'));
    await tester.pump();
    expect(viewport().visibleOverlays, isNot(contains(SceneOverlay.contours)));
    // Walls chip exists and defaults off.
    expect(find.text('Steep walls'), findsOneWidget);
    expect(
      viewport().visibleOverlays,
      isNot(contains(SceneOverlay.steepWalls)),
    );
  });

  // Issue #6202: the choice used to live in the pane and end with it.
  testWidgets('the overlay choice outlives the pane', (tester) async {
    Set<SceneOverlay> shown() => tester
        .widget<Dive3dInteractiveViewport>(
          find.byType(Dive3dInteractiveViewport),
        )
        .visibleOverlays;
    await tester.pumpWidget(page(readyState()));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Steep walls'));
    await tester.tap(find.text('Contours'));
    await tester.pump();
    expect(shown(), contains(SceneOverlay.steepWalls));
    expect(shown(), isNot(contains(SceneOverlay.contours)));

    final saved = ProviderScope.containerOf(
      tester.element(find.byType(SiteTerrainPane)),
    ).read(settingsProvider);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(page(readyState(), settings: saved));
    await tester.pump();
    await tester.pump();
    expect(shown(), contains(SceneOverlay.steepWalls));
    expect(shown(), isNot(contains(SceneOverlay.contours)));
    FilterChip chip(String label) =>
        tester.widget<FilterChip>(find.widgetWithText(FilterChip, label));
    expect(chip('Steep walls').selected, isTrue);
    expect(chip('Contours').selected, isFalse);
  });

  testWidgets('chart toggle enters chart mode and hides the water plane', (
    tester,
  ) async {
    await tester.pumpWidget(page(readyState()));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('seascapeChartButton')));
    await tester.pump();
    final viewport = tester.widget<Dive3dInteractiveViewport>(
      find.byType(Dive3dInteractiveViewport),
    );
    expect(viewport.chartMode, isTrue);
    expect(viewport.visibleOverlays, isNot(contains(SceneOverlay.water)));
  });

  testWidgets('legend renders on the ready state', (tester) async {
    await tester.pumpWidget(page(readyState()));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('seascapeDepthLegend')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('seascapeAppearanceButton')),
      findsOneWidget,
    );
  });

  // Issue #1188: on a phone-sized pane the legend and the viewport's zoom
  // column both hugged the right edge, and the legend covered the +/-
  // buttons outright.
  testWidgets('the legend never overlaps the zoom controls', (tester) async {
    for (final surface in const [Size(360, 640), Size(360, 380)]) {
      await tester.binding.setSurfaceSize(surface);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(page(readyState()));
      await tester.pump();
      await tester.pump();
      final legend = tester.getRect(
        find.byKey(const ValueKey('seascapeDepthLegend')),
      );
      final zoom = tester.getRect(
        find.byKey(const ValueKey('dive3dZoomControls')),
      );
      expect(
        legend.overlaps(zoom),
        isFalse,
        reason: 'legend $legend overlaps zoom controls $zoom at $surface',
      );
    }
  });

  // Issue #2141 follow-up: the slider itself now lives in the terrain-
  // appearance sheet (persisted per site); the pane only shows a compact,
  // read-only readout of whatever value is currently in effect.
  testWidgets('shows a compact vertical-exaggeration readout, not a slider', (
    tester,
  ) async {
    await tester.pumpWidget(page(readyState()));
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey('seascapeExaggerationSlider')),
      findsNothing,
    );
    expect(find.textContaining('1.0×'), findsOneWidget);
  });

  testWidgets('imagery reaches the viewport and shows attribution', (
    tester,
  ) async {
    final imagery = await testImagery();
    addTearDown(imagery.image.dispose);
    await tester.pumpWidget(
      page(
        readyState(imagery: imagery),
        settings: const AppSettings(
          mapStyle: MapStyle.esriSatellite,
          seascapeAppearance: SeascapeAppearance(
            surfaceMode: SeascapeSurfaceMode.imagery,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final viewport = tester.widget<Dive3dInteractiveViewport>(
      find.byType(Dive3dInteractiveViewport),
    );
    expect(viewport.terrainImagery, isNotNull);
    expect(viewport.imageryWhiteTexel, (u: 0.5, v: 0.9));
    // Esri attribution rides the chrome; the legend hides in imagery mode.
    expect(find.textContaining('Esri'), findsOneWidget);
    expect(find.byKey(const ValueKey('seascapeDepthLegend')), findsNothing);
  });

  testWidgets('depth mode keeps the legend and skips attribution', (
    tester,
  ) async {
    await tester.pumpWidget(page(readyState()));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('seascapeDepthLegend')), findsOneWidget);
    expect(find.textContaining('Esri'), findsNothing);
  });

  testWidgets('the Features chip is on by default and toggles the overlay', (
    tester,
  ) async {
    await tester.pumpWidget(page(readyState()));
    await tester.pump();
    await tester.pump();
    Dive3dInteractiveViewport viewport() =>
        tester.widget<Dive3dInteractiveViewport>(
          find.byType(Dive3dInteractiveViewport),
        );
    expect(viewport().visibleOverlays, contains(SceneOverlay.features));
    await tester.tap(find.text('Features'));
    await tester.pump();
    expect(viewport().visibleOverlays, isNot(contains(SceneOverlay.features)));
  });

  testWidgets('tapping a feature marker shows a read-only info sheet', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(
        readyState(),
        features: const [
          SiteFeature(
            id: 'f-1',
            siteId: 'site-1',
            typeName: 'wreck',
            name: 'Hilma Hooker',
            latitude: 12.151,
            longitude: -68.299,
            depthMeters: 30,
            bearingDeg: 135,
            notes: 'Bow points north',
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();

    // Drive the viewport's marker callback the way a 24px hit test would.
    final viewport = tester.widget<Dive3dInteractiveViewport>(
      find.byType(Dive3dInteractiveViewport),
    );
    viewport.onMarkerTap!(
      const SceneMarker(
        kind: SceneMarkerKind.siteFeature,
        refId: 'f-1',
        label: 'Hilma Hooker',
        x: 0,
        y: 0,
        timestampSeconds: 0,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Hilma Hooker'), findsOneWidget);
    expect(find.text('Wreck'), findsWidgets);
    expect(find.textContaining('30.0'), findsOneWidget);
    expect(find.textContaining('135'), findsOneWidget);
    expect(find.text('Bow points north'), findsOneWidget);
    // Read-only: no save or delete affordance in 3D.
    expect(find.byKey(const ValueKey('siteFeatureSaveButton')), findsNothing);
  });

  testWidgets('an unnamed feature falls back to its type label in 3D', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(
        readyState(),
        features: const [
          SiteFeature(
            id: 'f-2',
            siteId: 'site-1',
            typeName: 'mooring',
            latitude: 12.151,
            longitude: -68.299,
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();

    final viewport = tester.widget<Dive3dInteractiveViewport>(
      find.byType(Dive3dInteractiveViewport),
    );
    viewport.onMarkerTap!(
      const SceneMarker(
        kind: SceneMarkerKind.siteFeature,
        refId: 'f-2',
        label: '',
        x: 0,
        y: 0,
        timestampSeconds: 0,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Mooring'), findsWidgets);
  });

  testWidgets('non-feature markers and unknown ids open nothing', (
    tester,
  ) async {
    await tester.pumpWidget(page(readyState()));
    await tester.pump();
    await tester.pump();

    final viewport = tester.widget<Dive3dInteractiveViewport>(
      find.byType(Dive3dInteractiveViewport),
    );
    // The site pin is not a feature.
    viewport.onMarkerTap!(
      const SceneMarker(
        kind: SceneMarkerKind.site,
        refId: null,
        label: 'Salt Pier',
        x: 0,
        y: 0,
        timestampSeconds: 0,
      ),
    );
    // A feature id with no matching row (deleted mid-frame).
    viewport.onMarkerTap!(
      const SceneMarker(
        kind: SceneMarkerKind.siteFeature,
        refId: 'gone',
        label: 'gone',
        x: 0,
        y: 0,
        timestampSeconds: 0,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('no-coordinates state shows the message, not a spinner', (
    tester,
  ) async {
    await tester.pumpWidget(page(const SiteSeascapeNoCoordinates()));
    await tester.pump();
    await tester.pump();
    expect(find.text('This site has no GPS coordinates'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('no-data state shows the message, not a spinner', (tester) async {
    await tester.pumpWidget(page(const SiteSeascapeNoData()));
    await tester.pump();
    await tester.pump();
    expect(
      find.text('No bathymetry available for this location'),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('the lake pack note also shows while it is not yet known '
      'what the site stands on', (tester) async {
    // On a device that draws the lake renderer the pane first asks for the
    // site's sea terrain, which waits for the very grid the seascape waits
    // for: the note must not wait for that answer.
    final ground = Completer<SeaGround?>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          noLake,
          defaultDrag,
          settingsProvider.overrideWith((ref) => TestSettingsNotifier()),
          lakeRendererAvailableProvider.overrideWithValue(true),
          siteSeaGroundProvider.overrideWith((ref, id) => ground.future),
          siteSeascapeProvider.overrideWith(
            (ref, id) => Completer<SiteSeascapeState>().future,
          ),
          lakePackPendingProvider.overrideWithValue(LakePackCheck.running),
          siteFeaturesProvider(
            'site-1',
          ).overrideWith((ref) async => const <SiteFeature>[]),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SiteTerrainPane(siteId: 'site-1')),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Loading lake data…'), findsOneWidget);
    // No sea terrain: the seascape's own loading state carries it on.
    ground.complete(null);
    await tester.pump();
    await tester.pump();
    expect(find.text('Loading lake data…'), findsOneWidget);
  });

  testWidgets('the lake pack note shows while the grid still loads, a failed '
      'pack only once the grid is missing', (tester) async {
    for (final lakePack in [LakePackCheck.running, LakePackCheck.failed]) {
      final running = lakePack == LakePackCheck.running;
      final grid = Completer<SiteSeascapeState>();
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(lakePack),
          overrides: [
            noLake,
            defaultDrag,
            settingsProvider.overrideWith((ref) => TestSettingsNotifier()),
            siteSeascapeProvider.overrideWith((ref, id) => grid.future),
            lakePackPendingProvider.overrideWithValue(lakePack),
            siteFeaturesProvider(
              'site-1',
            ).overrideWith((ref) async => const <SiteFeature>[]),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SiteTerrainPane(siteId: 'site-1')),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.text('Loading lake data…'),
        running ? findsOneWidget : findsNothing,
      );
      expect(
        find.byType(CircularProgressIndicator),
        running ? findsNothing : findsOneWidget,
      );
      expect(find.text('Retry'), findsNothing);
      grid.complete(const SiteSeascapeNoData());
      await tester.pump();
      await tester.pump();
      expect(find.text('Retry'), running ? findsNothing : findsOneWidget);
    }
  });

  testWidgets('no data while the lake pack loads says it is loading', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(const SiteSeascapeNoData(), lakePack: LakePackCheck.running),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Loading lake data…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(
      find.text('No bathymetry available for this location'),
      findsNothing,
    );
  });

  testWidgets('no data after the lake pack failed keeps it, with a retry', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(const SiteSeascapeNoData(), lakePack: LakePackCheck.failed),
    );
    await tester.pump();
    await tester.pump();
    expect(
      find.text(
        'The lake data could not be loaded. Check the connection and try '
        'again.',
      ),
      findsOneWidget,
    );
    // Without the pack nothing says the site is in a lake.
    expect(
      find.text('No bathymetry available for this location'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
  });

  // Bug 7: navigating from one dive site's 3D view to another's, within the
  // same app session, was reported to keep showing the FIRST site's
  // bathymetry. siteSeascapeProvider is a Riverpod family keyed by siteId
  // and SiteTerrainPane re-watches it with the new widget.siteId on every
  // build, so this should already resolve correctly -- this test proves it
  // end to end (per-site provider override + real widget swap), not just at
  // the geometry-utility level the last two sessions already covered.
  testWidgets(
    'switching the pane siteId in place fetches the new site, not the previous one',
    (tester) async {
      SiteSeascapeReady stateFor(String sourceId, double resolutionMeters) {
        final grid = BathymetryGrid(
          originLat: 12.15,
          originLon: -68.30,
          cellSizeLatDeg: 0.001,
          cellSizeLonDeg: 0.001,
          rows: 2,
          cols: 2,
          depthsMeters: const [20, 30, 25, 35],
          sourceId: sourceId,
          resolutionMeters: resolutionMeters,
          fetchedAt: DateTime.utc(2026, 7, 28),
        );
        const center = GeoPoint(12.151, -68.299);
        final scene = const SiteSeascapeGeometryService().build(
          SiteSeascapeInput(
            grid: grid,
            center: center,
            siteName: sourceId,
            siteMaxDepth: 30,
            divePaths: const [],
            nearbySites: const [],
          ),
        );
        final box = BathymetryTerrainBuilder.enuBounds(grid, center);
        return SiteSeascapeReady(
          scene: scene,
          sourceId: sourceId,
          resolutionMeters: resolutionMeters,
          grid: grid,
          axisInputs: (
            minEast: box.minEast,
            maxEast: box.maxEast,
            minNorth: box.minNorth,
            maxNorth: box.maxNorth,
            maxDepth: 35,
            verticalExaggeration: 1.0,
          ),
        );
      }

      final stateA = stateFor('gmrt', 61);
      final stateB = stateFor('swissbathy3d', 2);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            noLake,
            defaultDrag,
            settingsProvider.overrideWith(
              (ref) => TestSettingsNotifier(const AppSettings()),
            ),
            siteSeascapeProvider.overrideWith(
              (ref, request) async =>
                  request.siteId == 'site-a' ? stateA : stateB,
            ),
            siteFeaturesProvider(
              'site-a',
            ).overrideWith((ref) async => const []),
            siteFeaturesProvider(
              'site-b',
            ).overrideWith((ref) async => const []),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SiteSwitchHost(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('GMRT'), findsOneWidget);
      expect(find.textContaining('swissBATHY3D (© swisstopo)'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('switchSiteButton')));
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('swissBATHY3D (© swisstopo)'), findsOneWidget);
      expect(find.textContaining('GMRT'), findsNothing);
    },
  );
}
