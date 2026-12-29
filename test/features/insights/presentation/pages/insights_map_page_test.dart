import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_panel.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_bubble.dart';
import 'package:submersion/features/insights/presentation/map/site_map_card.dart';
import 'package:submersion/features/insights/presentation/pages/insights_map_page.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/insights_filter_action.dart';
import 'package:submersion/features/maps/presentation/widgets/basemap_radio_list.dart';
import 'package:submersion/features/maps/presentation/widgets/chart_overlay_switches.dart';
import 'package:submersion/features/maps/presentation/widgets/heat_map_layer.dart';
import 'package:submersion/features/maps/presentation/widgets/map_attribution.dart';
import 'package:submersion/features/maps/presentation/widgets/map_layers_button.dart';

import '../../../../helpers/fake_hosts.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

SiteMapAggregate _site(String id, double lat, double lon, {String? name}) =>
    SiteMapAggregate(
      siteId: id,
      name: name ?? 'Site $id',
      latitude: lat,
      longitude: lon,
      values: const SiteMapValues(diveCount: 2, runtimeSeconds: 600),
    );

/// Answers the off-map loader and keeps that it was asked.
class _MapRepository extends InsightsRepository {
  var askedOffMap = false;

  @override
  Future<List<String>> getOffMapDiveIds({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    askedOffMap = true;
    return const ['d1'];
  }
}

void main() {
  setUp(() async {
    await setUpTestDatabase();
    serveFakeHost('tile.openstreetmap.org');
  });
  tearDown(tearDownTestDatabase);

  final sites = [_site('a', 0, 0), _site('b', 10, 60), _site('c', -20, -60)];

  Future<List<Object>> overrides({
    List<SiteMapAggregate>? data,
    List<String> offMap = const [],
    InsightsRepository? repository,
    bool withSites = true,
    Object? countsError,
  }) async => [
    ...await getBaseOverrides(),
    if (withSites)
      siteMapAggregatesProvider.overrideWith((ref) async => data ?? sites),
    offMapDiveIdsProvider.overrideWith((ref) async => offMap),
    siteJourneyPairsProvider.overrideWith((ref) async => const []),
    siteMapCategoryCountsProvider.overrideWith((ref, c) async {
      if (countsError != null) throw countsError;
      return const {};
    }),
    if (repository != null)
      insightsRepositoryProvider.overrideWithValue(repository),
  ];

  Future<void> settle(WidgetTester tester) async {
    // Never pumpAndSettle: the map's tile layer animates indefinitely.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<ProviderContainer> pumpAt(
    WidgetTester tester,
    Size size, {
    bool embedded = false,
    List<SiteMapAggregate>? data,
    List<String> offMap = const [],
    Object? countsError,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: await overrides(
          data: data,
          offMap: offMap,
          countsError: countsError,
        ),
        child: embedded
            ? const Scaffold(body: InsightsMapPage(embedded: true))
            : const InsightsMapPage(),
      ),
    );
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(InsightsMapPage)),
    );
  }

  const desktop = Size(1400, 900);
  const tallDesktop = Size(1400, 2200);
  const phone = Size(390, 844);

  testWidgets('on a wide pane the panel is open beside the map, and the '
      'Layers button hides and shows it', (tester) async {
    await pumpAt(tester, desktop, embedded: true);
    expect(find.byType(InsightsMapPanel), findsOneWidget);

    // The map's own Layers button; the panel's close button says the same.
    await tester.tap(find.byTooltip('Hide layers').first);
    await settle(tester);
    expect(find.byType(InsightsMapPanel), findsNothing);

    await tester.tap(find.byTooltip('Show layers'));
    await settle(tester);
    expect(find.byType(InsightsMapPanel), findsOneWidget);
  });

  testWidgets('on a phone the panel starts closed and opens over the map', (
    tester,
  ) async {
    await pumpAt(tester, phone);
    expect(find.text('Map'), findsOneWidget);
    expect(find.byType(InsightsFilterAction), findsOneWidget);
    expect(find.byType(InsightsMapPanel), findsNothing);

    await tester.tap(find.byTooltip('Show layers'));
    await settle(tester);
    expect(find.byType(InsightsMapPanel), findsOneWidget);
    final panel = tester.getRect(find.byType(InsightsMapPanel));
    expect(panel.bottom, phone.height);
    expect(panel.height, lessThanOrEqualTo(360));

    await tester.tap(
      find.descendant(
        of: find.byType(InsightsMapPanel),
        matching: find.byTooltip('Hide layers'),
      ),
    );
    await settle(tester);
    expect(find.byType(InsightsMapPanel), findsNothing);
  });

  group('framing', () {
    // Two sites close enough to merge until zoomed in, and one far away so
    // the opening view is zoomed out.
    final clustered = [
      _site('a', 0, 0),
      _site('b', 0, 0.5),
      _site('c', 40, 100),
    ];

    /// The on-screen copies of [id]'s bubble (the layer repeats per world).
    List<Rect> bubbles(WidgetTester tester, String id) {
      final map = tester.getRect(find.byType(FlutterMap));
      return [
        for (final e in find.byKey(ValueKey('site_bubble_$id')).evaluate())
          if (tester.getRect(find.byWidget(e.widget)).overlaps(map))
            tester.getRect(find.byWidget(e.widget)),
      ];
    }

    Future<void> tapCluster(WidgetTester tester) async {
      final map = tester.getRect(find.byType(FlutterMap));
      final cluster = find
          .byWidgetPredicate((w) => w is SiteBubble && w.siteCount == 2)
          .evaluate()
          .map((e) => tester.getRect(find.byWidget(e.widget)))
          .firstWhere((r) => map.contains(r.center));
      await tester.tapAt(cluster.center);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    testWidgets('a tapped cluster frames its sites clear of the map edges', (
      tester,
    ) async {
      await pumpAt(tester, desktop, embedded: true, data: clustered);
      await tapCluster(tester);

      final map = tester.getRect(find.byType(FlutterMap));
      for (final id in ['a', 'b']) {
        final onScreen = bubbles(tester, id);
        expect(onScreen, isNotEmpty, reason: 'site $id is on screen');
        for (final r in onScreen) {
          expect(map.deflate(100).contains(r.center), isTrue, reason: id);
        }
      }
    });

    testWidgets('on a phone with the layers panel open, fit all and a '
        'tapped cluster keep the sites above the panel', (tester) async {
      await pumpAt(tester, phone, data: clustered);
      await tester.tap(find.byTooltip('Show layers'));
      await settle(tester);
      final panelTop = tester.getRect(find.byType(InsightsMapPanel)).top;

      await tester.tap(find.byTooltip('Fit All Sites'));
      await settle(tester);
      // Every bubble on screen, merged ones included.
      final map = tester.getRect(find.byType(FlutterMap));
      final onScreen = [
        for (final e in find.byType(SiteBubble).evaluate())
          if (tester.getRect(find.byWidget(e.widget)).overlaps(map))
            tester.getRect(find.byWidget(e.widget)),
      ];
      expect(onScreen, hasLength(2));
      for (final r in onScreen) {
        expect(r.bottom, lessThanOrEqualTo(panelTop));
      }

      await tapCluster(tester);
      for (final id in ['a', 'b']) {
        final onScreen = bubbles(tester, id);
        expect(onScreen, isNotEmpty, reason: 'site $id is on screen');
        for (final r in onScreen) {
          expect(r.bottom, lessThanOrEqualTo(panelTop), reason: id);
        }
      }
    });

    testWidgets('on a short map with the layers panel open, a tapped cluster '
        'zooms in, never out', (tester) async {
      // A landscape phone: too narrow to dock, so short that a fixed margin
      // on every side plus the panel would leave the map no room at all.
      // The pair differs in latitude too, so its bounds have a height.
      await pumpAt(
        tester,
        const Size(800, 360),
        data: [_site('a', 0, 0), _site('b', 0.3, 0.4), _site('c', 40, 100)],
      );
      await tester.tap(find.byTooltip('Show layers'));
      await settle(tester);
      await tester.tap(find.byTooltip('Fit All Sites'));
      await settle(tester);
      final camera = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!;
      final before = camera.camera.zoom;

      final map = tester.getRect(find.byType(FlutterMap));
      final panelTop = tester.getRect(find.byType(InsightsMapPanel)).top;
      final cluster = find
          .byWidgetPredicate((w) => w is SiteBubble && w.siteCount == 2)
          .evaluate()
          .map((e) => tester.getRect(find.byWidget(e.widget)))
          .firstWhere((r) => map.contains(r.center) && r.center.dy < panelTop);
      await tester.tapAt(cluster.center);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(camera.camera.zoom, greaterThan(before + 2));
    });

    testWidgets('resizing across the dock width keeps where the map is '
        'looking, even when it opened on sites already loaded', (tester) async {
      tester.view.physicalSize = desktop;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      // Load the sites before the page opens, as a return visit does, so
      // the map is built with an opening fit it could apply again.
      final show = ValueNotifier(false);
      addTearDown(show.dispose);
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: await overrides(data: clustered),
          child: ValueListenableBuilder<bool>(
            valueListenable: show,
            builder: (context, on, _) => on
                ? const Scaffold(body: InsightsMapPage(embedded: true))
                : Consumer(
                    builder: (context, ref, _) {
                      ref.watch(siteMapAggregatesProvider);
                      return const SizedBox.shrink();
                    },
                  ),
          ),
        ),
      );
      await settle(tester);
      show.value = true;
      await settle(tester);

      final controller = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!;
      controller.move(const LatLng(12.1, -68.3), 9);
      await settle(tester);

      tester.view.physicalSize = const Size(800, 900);
      await settle(tester);
      final camera = controller.camera;
      expect(camera.zoom, closeTo(9, 0.01));
      expect(camera.center.latitude, closeTo(12.1, 0.01));
      expect(camera.center.longitude, closeTo(-68.3, 0.01));
    });

    testWidgets('a cluster that can be zoomed into zooms without fanning '
        'its sites out first', (tester) async {
      await pumpAt(tester, desktop, embedded: true, data: clustered);
      final map = tester.getRect(find.byType(FlutterMap));
      final cluster = find
          .byWidgetPredicate((w) => w is SiteBubble && w.siteCount == 2)
          .evaluate()
          .map((e) => tester.getRect(find.byWidget(e.widget)))
          .firstWhere((r) => map.contains(r.center));
      await tester.tapAt(cluster.center);
      // The frames right after the tap: the camera has barely moved, so the
      // pair is still one bubble unless the plugin fanned it out.
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byKey(const ValueKey('site_bubble_a')), findsNothing);
        expect(find.byKey(const ValueKey('site_bubble_b')), findsNothing);
      }
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    });

    testWidgets('a cluster that still holds at high zoom opens where it is '
        'instead of zooming out', (tester) async {
      // About 33 m apart: still one bubble at zoom 16, past the zoom a
      // tapped cluster frames to.
      await pumpAt(
        tester,
        desktop,
        embedded: true,
        data: [_site('a', 0, 0), _site('b', 0, 0.0003), _site('c', 40, 100)],
      );
      final controller = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!;
      controller.move(const LatLng(0, 0.00015), 16);
      await settle(tester);

      await tapCluster(tester);
      expect(controller.camera.zoom, closeTo(16, 0.01));
    });
  });

  testWidgets('a single site fit stays above the open panel on a short map', (
    tester,
  ) async {
    await pumpAt(tester, const Size(800, 360), data: [_site('a', 12.1, -68.3)]);
    await tester.tap(find.byTooltip('Show layers'));
    await settle(tester);
    await tester.tap(find.byTooltip('Fit All Sites'));
    await settle(tester);
    final panelTop = tester.getRect(find.byType(InsightsMapPanel)).top;
    final map = tester.getRect(find.byType(FlutterMap));
    final onScreen = [
      for (final e in find.byKey(const ValueKey('site_bubble_a')).evaluate())
        if (tester.getRect(find.byWidget(e.widget)).overlaps(map))
          tester.getRect(find.byWidget(e.widget)),
    ];
    expect(onScreen, isNotEmpty);
    for (final r in onScreen) {
      expect(r.bottom, lessThanOrEqualTo(panelTop));
    }
  });

  testWidgets('fit-all frames the sites when only Dive density is on', (
    tester,
  ) async {
    final container = await pumpAt(tester, desktop, embedded: true);
    container.read(enabledInsightsMapLayersProvider.notifier).state = {
      'density',
    };
    await settle(tester);
    final controller = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;
    controller.move(const LatLng(70, 170), 6);
    await settle(tester);
    expect(
      controller.camera.visibleBounds.contains(const LatLng(0, 0)),
      isFalse,
    );

    await tester.tap(find.byTooltip('Fit All Sites'));
    await settle(tester);
    for (final site in sites) {
      expect(
        controller.camera.visibleBounds.contains(
          LatLng(site.latitude, site.longitude),
        ),
        isTrue,
        reason: site.siteId,
      );
    }
  });

  testWidgets('switching Sites off closes the site card and keeps it closed', (
    tester,
  ) async {
    final container = await pumpAt(tester, desktop, embedded: true);
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection('sites', 'a');
    await settle(tester);
    expect(find.byType(SiteMapCard), findsOneWidget);

    container.read(enabledInsightsMapLayersProvider.notifier).state = {
      'density',
    };
    await settle(tester);
    expect(find.byType(SiteMapCard), findsNothing);
    expect(find.text('Fewer dives'), findsOneWidget);

    container.read(enabledInsightsMapLayersProvider.notifier).state = {'sites'};
    await settle(tester);
    expect(find.byType(SiteMapCard), findsNothing);
  });

  testWidgets('the off-map chip cannot open a list while its count reloads', (
    tester,
  ) async {
    tester.view.physicalSize = desktop;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    var calls = 0;
    final pending = Completer<List<String>>();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          siteMapAggregatesProvider.overrideWith((ref) async => sites),
          siteJourneyPairsProvider.overrideWith((ref) async => const []),
          siteMapCategoryCountsProvider.overrideWith(
            (ref, c) async => const {},
          ),
          offMapDiveIdsProvider.overrideWith((ref) {
            ref.watch(insightsFilterProvider);
            calls++;
            return calls == 1 ? Future.value(const ['d1']) : pending.future;
          }),
        ],
        child: const Scaffold(body: InsightsMapPage(embedded: true)),
      ),
    );
    await settle(tester);
    ActionChip chip() => tester.widget<ActionChip>(find.byType(ActionChip));
    expect(chip().onPressed, isNotNull);

    ProviderScope.containerOf(
      tester.element(find.byType(InsightsMapPage)),
    ).read(insightsFilterProvider.notifier).state = const DiveFilterState(
      minDepth: 20,
    );
    await settle(tester);
    expect(find.byType(ActionChip), findsOneWidget);
    expect(chip().onPressed, isNull);
    pending.complete(const []);
  });

  group('the legend', () {
    final legend = find.byKey(const ValueKey('insights_map_legend'));

    testWidgets('on a phone it starts as a button that opens and closes it', (
      tester,
    ) async {
      await pumpAt(tester, phone);
      expect(legend, findsNothing);

      await tester.tap(find.byTooltip('Show legend'));
      await settle(tester);
      expect(legend, findsOneWidget);
      expect(find.byTooltip('Show legend'), findsNothing);

      await tester.tap(find.byTooltip('Hide legend'));
      await settle(tester);
      expect(legend, findsNothing);
      expect(find.byTooltip('Show legend'), findsOneWidget);
    });

    testWidgets('on a phone it stays open while a site card comes and goes', (
      tester,
    ) async {
      final container = await pumpAt(tester, phone);
      await tester.tap(find.byTooltip('Show legend'));
      await settle(tester);

      container.read(selectedMapItemProvider.notifier).state =
          const InsightsMapSelection('sites', 'a');
      await settle(tester);
      expect(find.byType(SiteMapCard), findsOneWidget);
      expect(legend, findsNothing);

      container.read(selectedMapItemProvider.notifier).state = null;
      await settle(tester);
      expect(legend, findsOneWidget);
    });

    testWidgets('on a phone no button shows when no layer has a legend', (
      tester,
    ) async {
      final container = await pumpAt(tester, phone);
      container.read(enabledInsightsMapLayersProvider.notifier).state = {};
      await settle(tester);
      expect(find.byTooltip('Show legend'), findsNothing);
    });

    testWidgets('on a wide pane it shows with nothing to collapse it', (
      tester,
    ) async {
      await pumpAt(tester, desktop, embedded: true);
      expect(legend, findsOneWidget);
      expect(find.byTooltip('Hide legend'), findsNothing);
      expect(find.byTooltip('Show legend'), findsNothing);
    });

    testWidgets('with one color and the same size, it still says what the '
        'bubbles are', (tester) async {
      final container = await pumpAt(tester, desktop, embedded: true);
      container.read(siteMapColorByProvider.notifier).state =
          const SiteMapColorNone();
      container.read(siteMapSizeByProvider.notifier).state = SiteMapSizeBy.same;
      await settle(tester);
      expect(
        find.descendant(of: legend, matching: find.text('Sites')),
        findsOneWidget,
      );
    });

    testWidgets('when a category fails to load, it says so', (tester) async {
      final container = await pumpAt(
        tester,
        desktop,
        embedded: true,
        countsError: StateError('boom'),
      );
      container.read(siteMapColorByProvider.notifier).state =
          const SiteMapColorCategory(SiteMapCategory.diveType);
      await settle(tester);
      expect(
        find.descendant(of: legend, matching: find.textContaining('boom')),
        findsOneWidget,
      );
    });
  });

  testWidgets('the card shows the selected site\'s species seen from the '
      'enriched sites', (tester) async {
    tester.view.physicalSize = desktop;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await overrides(),
          siteMapSpeciesProvider.overrideWith(
            (ref) async => {
              'a': {'x', 'y', 'z'},
            },
          ),
          siteMapColorByProvider.overrideWith(
            (ref) => const SiteMapColorMeasure(SiteMapMeasure.species),
          ),
          selectedMapItemProvider.overrideWith(
            (ref) => const InsightsMapSelection('sites', 'a'),
          ),
        ],
        child: const Scaffold(body: InsightsMapPage(embedded: true)),
      ),
    );
    await settle(tester);
    expect(
      find.descendant(
        of: find.byType(SiteMapCard),
        matching: find.text('3 species'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the panel lists the layers with Sites on, and a switch adds '
      'or removes a layer and its legend', (tester) async {
    await pumpAt(tester, desktop, embedded: true);
    expect(find.text('Sites'), findsWidgets);
    expect(find.text('Dive density'), findsOneWidget);
    expect(find.text('Journey lines'), findsOneWidget);
    expect(find.byType(SiteBubble), findsWidgets);
    expect(find.byType(HeatMapLayer), findsNothing);

    await tester.tap(find.byKey(const ValueKey('insights_map_layer_density')));
    await settle(tester);
    expect(find.byType(HeatMapLayer), findsOneWidget);
    expect(find.text('Fewer dives'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('insights_map_layer_sites')));
    await settle(tester);
    expect(find.byType(SiteBubble), findsNothing);
    expect(find.byKey(const ValueKey('insights_map_sizeBy')), findsNothing);
  });

  testWidgets('Size by and Color by show while Sites is on, and a color '
      'choice changes the legend', (tester) async {
    await pumpAt(tester, desktop, embedded: true);
    expect(find.byKey(const ValueKey('insights_map_sizeBy')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('insights_map_colorBy')));
    await settle(tester);
    await tester.tap(find.text('Deepest depth').last);
    await settle(tester);
    expect(find.text('Deepest depth'), findsWidgets);
  });

  testWidgets('the panel keeps a type scale: no heading or label is smaller '
      'than the rows under it, and the pickers are compact', (tester) async {
    // Tall enough to lay out the whole panel: with the record layers
    // (issue #6086) the basemap section is below the fold on a short pane.
    await pumpAt(tester, tallDesktop, embedded: true);
    double size(Finder f) =>
        tester.renderObject<RenderParagraph>(f).text.style!.fontSize!;
    final dives = find.descendant(
      of: find.byKey(const ValueKey('insights_map_sizeBy')),
      matching: find.text('Dives'),
    );
    // The panel's row, not the legend's swatch of the same name.
    final sitesRow = find.descendant(
      of: find.byType(InsightsMapPanel),
      matching: find.text('Sites'),
    );

    expect(size(find.text('Your dives')), greaterThanOrEqualTo(size(sitesRow)));
    expect(
      size(find.text('Basemap')),
      greaterThanOrEqualTo(size(find.text('Street Map'))),
    );
    expect(size(find.text('Size by')), greaterThanOrEqualTo(size(dives)));
    expect(size(sitesRow), size(dives));
    expect(
      tester.getSize(find.byKey(const ValueKey('insights_map_sizeBy'))).height,
      lessThanOrEqualTo(40),
    );
  });

  testWidgets('the panel holds the basemap and chart overlays, and the map '
      'shows no separate layers menu', (tester) async {
    await pumpAt(tester, tallDesktop, embedded: true);
    expect(find.byType(BasemapRadioList), findsOneWidget);
    expect(find.byType(ChartOverlaySwitches), findsOneWidget);
    expect(find.byType(MapLayersButton), findsNothing);
  });

  testWidgets('the not-on-map chip counts the dives and opens them', (
    tester,
  ) async {
    final repository = _MapRepository();
    tester.view.physicalSize = desktop;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const InsightsMapPage()),
        GoRoute(path: '/dives', builder: (_, _) => const Text('dive list')),
      ],
    );
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: await overrides(
          offMap: const ['d1', 'd2', 'd3'],
          repository: repository,
        ),
      ),
    );
    await settle(tester);

    expect(find.text("3 dives aren't on the map"), findsOneWidget);
    await tester.tap(find.text("3 dives aren't on the map"));
    await settle(tester);
    expect(repository.askedOffMap, isTrue);
    expect(find.text('dive list'), findsOneWidget);
  });

  testWidgets('no chip when every dive is on the map', (tester) async {
    await pumpAt(tester, desktop, embedded: true);
    expect(find.textContaining('on the map'), findsNothing);
  });

  testWidgets('with no site on the map, the empty state shows, and the chip '
      'still does', (tester) async {
    await pumpAt(
      tester,
      desktop,
      embedded: true,
      data: const [],
      offMap: const ['d1'],
    );
    expect(find.text('No dives on the map yet'), findsOneWidget);
    expect(
      find.text('Dives appear here once their sites have coordinates.'),
      findsOneWidget,
    );
    expect(find.text("1 dive isn't on the map"), findsOneWidget);
  });

  testWidgets('a selected site shows its card; changing the filter closes '
      'it', (tester) async {
    final container = await pumpAt(tester, desktop, embedded: true);
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection('sites', 'a');
    await settle(tester);
    expect(find.byType(SiteMapCard), findsOneWidget);

    container.read(insightsFilterProvider.notifier).state =
        const DiveFilterState(minDepth: 5);
    await settle(tester);
    expect(find.byType(SiteMapCard), findsNothing);
    expect(container.read(selectedMapItemProvider), isNull);
  });

  testWidgets('a pane taller than the world at its widest zoom rebuilds '
      'without a camera assertion', (tester) async {
    final container = await pumpAt(
      tester,
      const Size(1400, 1400),
      embedded: true,
    );
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection('sites', 'a');
    await settle(tester);
    container.read(selectedMapItemProvider.notifier).state = null;
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with a filter that matches nothing, the empty state says so', (
    tester,
  ) async {
    tester.view.physicalSize = desktop;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await overrides(data: const []),
          insightsFilterProvider.overrideWith(
            (ref) => const DiveFilterState(minDepth: 200),
          ),
        ],
        child: const Scaffold(body: InsightsMapPage(embedded: true)),
      ),
    );
    await settle(tester);
    expect(find.text('No dives match your filters'), findsOneWidget);
    expect(
      find.text('Dives appear here once their sites have coordinates.'),
      findsNothing,
    );
  });

  testWidgets('with a filter whose dives are all off the map, the empty '
      'state says they need coordinates, not that nothing matched', (
    tester,
  ) async {
    tester.view.physicalSize = desktop;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await overrides(data: const [], offMap: const ['d1']),
          insightsFilterProvider.overrideWith(
            (ref) => const DiveFilterState(minDepth: 200),
          ),
        ],
        child: const Scaffold(body: InsightsMapPage(embedded: true)),
      ),
    );
    await settle(tester);
    expect(find.text('No dives match your filters'), findsNothing);
    expect(find.text('No dives on the map yet'), findsOneWidget);
  });

  testWidgets('no empty state while the sites are still loading', (
    tester,
  ) async {
    final never = Completer<List<SiteMapAggregate>>();
    tester.view.physicalSize = desktop;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await overrides(withSites: false),
          siteMapAggregatesProvider.overrideWith((ref) => never.future),
        ],
        child: const Scaffold(body: InsightsMapPage(embedded: true)),
      ),
    );
    await settle(tester);
    expect(find.text('No dives on the map yet'), findsNothing);
  });

  testWidgets('the not-on-map chip never covers the Layers button on a '
      'narrow phone in a long language', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('de'),
        overrides: await overrides(
          offMap: [for (var i = 0; i < 12345; i++) 'd$i'],
        ),
        child: const InsightsMapPage(),
      ),
    );
    await settle(tester);
    final chip = tester.getRect(find.byType(ActionChip));
    final layers = tester.getRect(find.byTooltip('Ebenen einblenden'));
    expect(chip.right, lessThanOrEqualTo(layers.left));
    expect(tester.takeException(), isNull);
  });

  testWidgets('coming back after the filter changed elsewhere frames the new '
      'sites', (tester) async {
    final caribbean = [_site('c1', 12, -68), _site('c2', 12.2, -68.3)];
    final redSea = [_site('r1', 27.8, 33.9), _site('r2', 27.7, 34.3)];
    var calls = 0;
    final second = Completer<void>();
    final show = ValueNotifier(true);
    addTearDown(show.dispose);
    tester.view.physicalSize = desktop;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await overrides(withSites: false),
          siteMapAggregatesProvider.overrideWith((ref) async {
            ref.keepAlive();
            final filter = ref.watch(insightsFilterProvider);
            if (calls++ > 0) await second.future;
            return filter.minDepth == null ? caribbean : redSea;
          }),
        ],
        child: ValueListenableBuilder<bool>(
          valueListenable: show,
          builder: (_, visible, _) => visible
              ? const Scaffold(body: InsightsMapPage(embedded: true))
              : const Text('elsewhere'),
        ),
      ),
    );
    await settle(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(InsightsMapPage)),
    );

    show.value = false;
    await settle(tester);
    container.read(insightsFilterProvider.notifier).state =
        const DiveFilterState(minDepth: 20);
    await tester.pump();
    show.value = true;
    await settle(tester);
    second.complete();
    await settle(tester);

    final camera = MapCamera.of(tester.element(find.byType(MapAttribution)));
    expect(camera.center.longitude, greaterThan(20));
  });

  testWidgets('a failed load says so and offers a retry', (tester) async {
    var calls = 0;
    tester.view.physicalSize = desktop;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await overrides(withSites: false),
          siteMapAggregatesProvider.overrideWith((ref) async {
            calls++;
            throw StateError('disk on fire');
          }),
        ],
        child: const Scaffold(body: InsightsMapPage(embedded: true)),
      ),
    );
    await settle(tester);
    expect(find.textContaining('disk on fire'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(calls, greaterThan(1));
  });

  testWidgets('switching diver closes the card and frames the new diver\'s '
      'sites', (tester) async {
    final caribbean = [_site('c1', 12, -68), _site('c2', 12.2, -68.3)];
    final redSea = [_site('r1', 27.8, 33.9), _site('r2', 27.7, 34.3)];
    tester.view.physicalSize = desktop;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await overrides(withSites: false),
          siteMapAggregatesProvider.overrideWith((ref) async {
            final diver = ref.watch(currentDiverIdProvider);
            return diver == null ? caribbean : redSea;
          }),
        ],
        child: const Scaffold(body: InsightsMapPage(embedded: true)),
      ),
    );
    await settle(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(InsightsMapPage)),
    );
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection('sites', 'c1');
    await settle(tester);

    await container
        .read(currentDiverIdProvider.notifier)
        .setCurrentDiver('diver-2');
    await settle(tester);

    expect(container.read(selectedMapItemProvider), isNull);
    final camera = MapCamera.of(tester.element(find.byType(MapAttribution)));
    expect(camera.center.longitude, greaterThan(20));
  });

  testWidgets('two thousand sites merge into far fewer bubbles at world '
      'zoom', (tester) async {
    final random = math.Random(7);
    final many = [
      for (var i = 0; i < 2000; i++)
        _site(
          's$i',
          random.nextDouble() * 120 - 60,
          random.nextDouble() * 340 - 170,
        ),
    ];
    await pumpAt(tester, desktop, embedded: true, data: many);
    expect(tester.takeException(), isNull);
    expect(find.byType(SiteBubble).evaluate().length, lessThan(300));
  });

  testWidgets('a long site name does not overflow the card on a phone', (
    tester,
  ) async {
    final long = 'Reef ' * 24;
    final container = await pumpAt(
      tester,
      phone,
      data: [_site('a', 0, 0, name: long)],
    );
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection('sites', 'a');
    await settle(tester);
    final card = tester.getRect(find.byType(SiteMapCard));
    final title = tester.getRect(
      find.byKey(const ValueKey('site_map_card_title')),
    );
    expect(title.right, lessThanOrEqualTo(card.right));
    expect(card.width, lessThanOrEqualTo(phone.width));
  });
}
