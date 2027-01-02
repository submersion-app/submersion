import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_bubble.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_legend.dart';
import 'package:submersion/features/insights/presentation/map/site_map_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart' show readFramePoints;
import 'site_totals_override.dart';

SiteMapAggregate _site(
  String id,
  double lat,
  double lon, {
  int dives = 1,
  int seconds = 0,
  double? deepest,
  String? name,
}) => SiteMapAggregate(
  siteId: id,
  name: name ?? 'Site $id',
  latitude: lat,
  longitude: lon,
  values: SiteMapValues(
    diveCount: dives,
    runtimeSeconds: seconds,
    deepestMeters: deepest,
  ),
);

/// Answers the map's dive id loaders and keeps what it was asked.
class _MapRepository extends InsightsRepository {
  String? askedSite;
  DiveFilterState? askedFilter;

  @override
  Future<List<String>> getSiteMapDiveIds({
    required String siteId,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    askedSite = siteId;
    askedFilter = filter;
    return const ['d1'];
  }
}

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  List<Object> overrides({
    required List<SiteMapAggregate> sites,
    Map<SiteMapCategory, Map<String, Map<String, int>>> counts = const {},
    SiteMapSizeBy size = SiteMapSizeBy.dives,
    SiteMapColorBy color = const SiteMapColorNone(),
  }) => [
    siteTotalsOverride((ref) async => sites),
    siteMapCategoryCountsProvider.overrideWith(
      (ref, category) async => counts[category] ?? const {},
    ),
    siteMapSizeByProvider.overrideWith((ref) => size),
    siteMapColorByProvider.overrideWith((ref) => color),
  ];

  Future<ProviderContainer> pumpMap(
    WidgetTester tester, {
    List<Object> extra = const [],
    required List<SiteMapAggregate> sites,
    Map<SiteMapCategory, Map<String, Map<String, int>>> counts = const {},
    SiteMapSizeBy size = SiteMapSizeBy.dives,
    SiteMapColorBy color = const SiteMapColorNone(),
    AppSettings settings = const AppSettings(),
  }) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(
            settingsNotifier: MockSettingsNotifier(settings),
          ),
          ...overrides(sites: sites, counts: counts, size: size, color: color),
          ...extra,
        ],
        child: Builder(
          builder: (context) => FlutterMap(
            options: const MapOptions(
              initialCenter: LatLng(10, 0),
              initialZoom: 3,
            ),
            children: [const SitesLayer().buildMapLayer(context)],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    return ProviderScope.containerOf(tester.element(find.byType(FlutterMap)));
  }

  SiteBubble bubble(WidgetTester tester, String id) =>
      tester.widget<SiteBubble>(find.byKey(ValueKey('site_bubble_$id')));

  double width(WidgetTester tester, String id) =>
      tester.getSize(find.byKey(ValueKey('site_bubble_$id'))).width;

  final spread = [
    _site('a', 0, 0, dives: 9, deepest: 40),
    _site('b', 0, 60, dives: 1, deepest: 12),
    _site('c', 40, -60, dives: 3),
  ];

  group('SitesLayer', () {
    testWidgets('draws one bubble per site with a screen reader label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await pumpMap(tester, sites: spread);
        expect(find.byType(SiteBubble), findsNWidgets(3));
        expect(
          find.bySemanticsLabel(RegExp('Site a, 9 dives')),
          findsOneWidget,
        );
      } finally {
        handle.dispose();
      }
    });

    testWidgets('size by dives makes the busier site bigger', (tester) async {
      await pumpMap(tester, sites: spread);
      expect(width(tester, 'a'), greaterThan(width(tester, 'b')));
    });

    testWidgets('same size draws every bubble alike', (tester) async {
      await pumpMap(tester, sites: spread, size: SiteMapSizeBy.same);
      expect(width(tester, 'a'), width(tester, 'b'));
      expect(width(tester, 'b'), width(tester, 'c'));
    });

    testWidgets('size by time with no runtime draws every bubble small', (
      tester,
    ) async {
      await pumpMap(tester, sites: spread, size: SiteMapSizeBy.time);
      for (final id in ['a', 'b', 'c']) {
        expect(bubble(tester, id).radius, kSiteBubbleMinRadius);
      }
    });

    testWidgets('a measure colors by class; a site without it is No data', (
      tester,
    ) async {
      await pumpMap(
        tester,
        sites: spread,
        color: const SiteMapColorMeasure(SiteMapMeasure.deepest),
      );
      final a = bubble(tester, 'a').color;
      final b = bubble(tester, 'b').color;
      expect(a, isNot(b));
      expect(MapDataColors.sequential, containsAll([a, b]));
      expect(bubble(tester, 'c').color, MapDataColors.noData);
    });

    testWidgets('a category colors by the most common recorded value', (
      tester,
    ) async {
      await pumpMap(
        tester,
        sites: spread,
        color: const SiteMapColorCategory(SiteMapCategory.entry),
        counts: {
          SiteMapCategory.entry: {
            'a': {kSiteMapNoValueKey: 37, 'shore': 3},
            'b': {'boat': 1},
          },
        },
      );
      // Shore (3 dives) outranks boat (1), so it takes the first color.
      expect(bubble(tester, 'a').color, MapDataColors.categorical[0]);
      expect(bubble(tester, 'b').color, MapDataColors.categorical[1]);
      expect(bubble(tester, 'c').color, MapDataColors.noData);
    });

    testWidgets('year change colours two-sided', (tester) async {
      await pumpMap(
        tester,
        sites: spread,
        color: const SiteMapColorMeasure(SiteMapMeasure.yearChange),
        extra: [
          siteMapYearChangeProvider.overrideWith(
            (ref) async => {
              'a': (recent: 1, prior: 6),
              'b': (recent: 2, prior: 2),
              'c': (recent: 6, prior: 1),
            },
          ),
        ],
      );
      expect(bubble(tester, 'a').color, MapDataColors.diverging[0]);
      expect(bubble(tester, 'b').color, MapDataColors.diverging[2]);
      expect(bubble(tester, 'c').color, MapDataColors.diverging[4]);
    });

    testWidgets('a merged bubble stays big enough to show past its count '
        'badge, even when its value is nothing', (tester) async {
      // Size by time with no runtime: each site alone is the smallest bubble.
      await pumpMap(
        tester,
        sites: [_site('x', 5, 5), _site('y', 5, 5)],
        size: SiteMapSizeBy.time,
      );
      final merged = tester.widget<SiteBubble>(
        find.byWidgetPredicate((w) => w is SiteBubble && w.siteCount == 2),
      );
      expect(merged.radius, greaterThanOrEqualTo(kMergedBubbleMinRadius));
      expect(kMergedBubbleMinRadius, greaterThan(kSiteBubbleMinRadius));
    });

    testWidgets('two sites at one spot merge into one bubble of both', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await pumpMap(
          tester,
          sites: [
            _site('x', 5, 5, dives: 2, name: 'Twin one'),
            _site('y', 5, 5, dives: 3, name: 'Twin two'),
          ],
        );
        final merged = tester.widget<SiteBubble>(
          find.byWidgetPredicate((w) => w is SiteBubble && w.siteCount == 2),
        );
        expect(merged.siteCount, 2);
        expect(
          find.bySemanticsLabel(RegExp('2 sites, 5 dives')),
          findsOneWidget,
        );
      } finally {
        handle.dispose();
      }
    });

    testWidgets('selecting a site keeps the same marker list, so the map '
        'does not re-cluster', (tester) async {
      final container = await pumpMap(tester, sites: spread);
      List<Marker> markers() => tester
          .widgetList<MarkerClusterLayer>(find.byType(MarkerClusterLayer))
          .first
          .options
          .markers;
      final before = markers();

      container.read(selectedMapItemProvider.notifier).state =
          const InsightsMapSelection('sites', 'a');
      await tester.pump();

      expect(identical(markers(), before), isTrue);
      expect(bubble(tester, 'a').selected, isTrue);
      expect(bubble(tester, 'b').selected, isFalse);
    });

    testWidgets('zooming across the spread-in-place zoom keeps the same '
        'marker list, so the map does not re-cluster', (tester) async {
      await pumpMap(tester, sites: spread);
      MarkerClusterLayer layer() => tester
          .widgetList<MarkerClusterLayer>(find.byType(MarkerClusterLayer))
          .first;
      final before = layer().options.markers;
      expect(layer().options.spiderfyCluster, isFalse);

      MapController.of(
        tester.element(find.byType(MarkerClusterLayer).first),
      ).move(const LatLng(10, 0), 15);
      await tester.pump();

      expect(layer().options.spiderfyCluster, isTrue);
      expect(identical(layer().options.markers, before), isTrue);
    });

    testWidgets('a bubble takes taps on its circle and not in the corners of '
        'its box', (tester) async {
      final container = await pumpMap(tester, sites: spread);
      final box = tester.getRect(find.byKey(const ValueKey('site_bubble_a')));
      final radius = bubble(tester, 'a').radius;

      await tester.tapAt(box.topLeft + const Offset(1, 1));
      await tester.pump(const Duration(milliseconds: 400));
      expect(container.read(selectedMapItemProvider), isNull);

      // Just outside the circle itself: a small bubble needs the room.
      await tester.tapAt(box.center + Offset(radius + 2, 0));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        container.read(selectedMapItemProvider),
        const InsightsMapSelection(kSitesLayerId, 'a'),
      );
    });

    testWidgets('tapping a bubble selects its site, and again clears it', (
      tester,
    ) async {
      final container = await pumpMap(tester, sites: spread);
      await tester.tap(find.byKey(const ValueKey('site_bubble_a')));
      await tester.pump();
      expect(
        container.read(selectedMapItemProvider),
        const InsightsMapSelection('sites', 'a'),
      );
      await tester.tap(find.byKey(const ValueKey('site_bubble_a')));
      await tester.pump();
      expect(container.read(selectedMapItemProvider), isNull);
    });
  });

  group('SitesLegend', () {
    Future<void> pumpLegend(
      WidgetTester tester, {
      List<Object> extra = const [],
      required List<SiteMapAggregate> sites,
      SiteMapSizeBy size = SiteMapSizeBy.dives,
      SiteMapColorBy color = const SiteMapColorNone(),
      Map<SiteMapCategory, Map<String, Map<String, int>>> counts = const {},
      AppSettings settings = const AppSettings(),
    }) async {
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            ...await getBaseOverrides(
              settingsNotifier: MockSettingsNotifier(settings),
            ),
            ...overrides(
              sites: sites,
              size: size,
              color: color,
              counts: counts,
            ),
            ...extra,
          ],
          child: const SingleChildScrollView(child: SitesLegend()),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('a measure names itself and its classes in the diver\'s '
        'units', (tester) async {
      await pumpLegend(
        tester,
        sites: spread,
        color: const SiteMapColorMeasure(SiteMapMeasure.deepest),
        settings: const AppSettings().copyWith(depthUnit: DepthUnit.feet),
      );
      expect(find.text('Deepest depth'), findsOneWidget);
      expect(find.textContaining('ft'), findsWidgets);
      expect(find.text('No data'), findsOneWidget);
    });

    testWidgets('a category lists its values', (tester) async {
      await pumpLegend(
        tester,
        sites: spread,
        color: const SiteMapColorCategory(SiteMapCategory.gas),
        counts: {
          SiteMapCategory.gas: {
            'a': {'nitrox': 4},
            'b': {'air': 1},
            'c': {'air': 2},
          },
        },
      );
      expect(find.text('Gas'), findsOneWidget);
      expect(find.text('Nitrox'), findsOneWidget);
      expect(find.text('Air'), findsOneWidget);
    });

    testWidgets('a value that only colors a merged bubble is in the legend '
        'too', (tester) async {
      // No site's own most common entry is c, but at world zoom the three
      // merge into a bubble colored as c (6 dives against 3 each).
      await pumpLegend(
        tester,
        sites: spread,
        color: const SiteMapColorCategory(SiteMapCategory.entry),
        counts: {
          SiteMapCategory.entry: {
            'a': {'a-key': 3, 'c-key': 2},
            'b': {'b-key': 3, 'c-key': 2},
            'c': {'d-key': 3, 'c-key': 2},
          },
        },
      );
      expect(find.text('c-key'), findsOneWidget);
    });

    testWidgets('one color has no color section, same size no size section', (
      tester,
    ) async {
      await pumpLegend(tester, sites: spread, size: SiteMapSizeBy.same);
      expect(find.byType(SitesLegend), findsOneWidget);
      expect(find.textContaining('Size'), findsNothing);
      expect(find.text('No data'), findsNothing);
    });

    testWidgets('the legend lists the two-sided rows', (tester) async {
      await pumpLegend(
        tester,
        sites: [...spread, _site('d', 20, 20)],
        size: SiteMapSizeBy.same,
        color: const SiteMapColorMeasure(SiteMapMeasure.yearChange),
        extra: [
          siteMapYearChangeProvider.overrideWith(
            (ref) async => {
              'a': (recent: 1, prior: 6),
              'b': (recent: 2, prior: 2),
              'c': (recent: 6, prior: 1),
            },
          ),
        ],
      );
      expect(find.text('Last 12 months vs the 12 before'), findsOneWidget);
      expect(find.text('At least 5 fewer dives'), findsOneWidget);
      expect(find.text('Fewer dives'), findsOneWidget);
      expect(find.text('Same number of dives'), findsOneWidget);
      expect(find.text('More dives'), findsOneWidget);
      expect(find.text('At least 5 more dives'), findsOneWidget);
      expect(find.text('No dives in either period'), findsOneWidget);
      expect(find.text('Ignores the date range'), findsNothing);
    });

    testWidgets('the legend notes the ignored date range', (tester) async {
      await pumpLegend(
        tester,
        sites: spread,
        size: SiteMapSizeBy.same,
        color: const SiteMapColorMeasure(SiteMapMeasure.yearChange),
        extra: [
          siteMapYearChangeProvider.overrideWith((ref) async => const {}),
          insightsFilterProvider.overrideWith(
            (ref) => DiveFilterState(startDate: DateTime.utc(2026)),
          ),
        ],
      );
      expect(find.text('Ignores the date range'), findsOneWidget);
    });

    testWidgets('money legend names the currency', (tester) async {
      await pumpLegend(
        tester,
        sites: spread,
        size: SiteMapSizeBy.same,
        color: const SiteMapColorMeasure(SiteMapMeasure.spentPerDive),
        extra: [
          siteMapMoneyByCurrencyProvider.overrideWith(
            (ref) async => {
              'EUR': {'a': const SumCount(300, 2), 'b': const SumCount(90, 1)},
            },
          ),
        ],
      );
      expect(find.text('Spent per dive (EUR)'), findsOneWidget);
      expect(find.text('No money in EUR'), findsOneWidget);
    });

    testWidgets('the legend reads no money unless a money choice is made', (
      tester,
    ) async {
      await pumpLegend(
        tester,
        sites: spread,
        color: const SiteMapColorMeasure(SiteMapMeasure.deepest),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SitesLegend)),
      );
      expect(container.exists(siteMapMoneyByCurrencyProvider), isFalse);
      expect(container.exists(siteMapCurrencyProvider), isFalse);
    });

    testWidgets('gear used names the item in its title', (tester) async {
      await pumpLegend(
        tester,
        sites: spread,
        size: SiteMapSizeBy.same,
        color: const SiteMapColorMeasure(SiteMapMeasure.gearShare),
        extra: [
          siteMapGearItemsProvider.overrideWith(
            (ref) async => [(id: 'g1', name: 'Fins', dives: 9)],
          ),
          siteMapGearDivesProvider.overrideWith((ref) async => {'a': 9}),
        ],
      );
      expect(find.text('Gear used: Fins'), findsOneWidget);
    });

    testWidgets('custom field names the field in its title', (tester) async {
      await pumpLegend(
        tester,
        sites: spread,
        size: SiteMapSizeBy.same,
        color: const SiteMapColorCategory(SiteMapCategory.customField),
        counts: {
          SiteMapCategory.customField: {
            'a': {'Nautilus': 3},
          },
        },
        extra: [
          siteMapCustomFieldKeysProvider.overrideWith(
            (ref) async => [(key: 'Boat', dives: 3)],
          ),
        ],
      );
      expect(find.text('Custom field: Boat'), findsOneWidget);
    });

    testWidgets('size by money names the currency', (tester) async {
      await pumpLegend(
        tester,
        sites: spread,
        size: SiteMapSizeBy.money,
        extra: [
          siteMapMoneyByCurrencyProvider.overrideWith(
            (ref) async => {
              'EUR': {'a': const SumCount(300, 2)},
            },
          ),
        ],
      );
      expect(find.text('Size: Money spent (EUR)'), findsOneWidget);
    });

    testWidgets('a single money value draws one size row, at its own amount', (
      tester,
    ) async {
      await pumpLegend(
        tester,
        sites: [_site('a', 0, 0)],
        size: SiteMapSizeBy.money,
        extra: [
          defaultCurrencyProvider.overrideWithValue('USD'),
          siteMapMoneyByCurrencyProvider.overrideWith(
            (ref) async => {
              'USD': {'a': const SumCount(7.75, 1)},
            },
          ),
        ],
      );
      expect(find.text('\$7.75'), findsOneWidget);
      expect(find.text('\$8.00'), findsNothing);
    });

    testWidgets('the size rows never repeat a label', (tester) async {
      await pumpLegend(
        tester,
        sites: [_site('a', 0, 0, dives: 3), _site('b', 10, 10, dives: 2)],
      );
      expect(find.text('3 dives'), findsOneWidget);
      expect(find.text('2 dives'), findsOneWidget);
    });

    testWidgets('size by dives shows reference sizes', (tester) async {
      await pumpLegend(tester, sites: spread);
      expect(find.text('Size: Dives'), findsOneWidget);
      expect(find.text('9 dives'), findsOneWidget);
      expect(find.text('1 dive'), findsOneWidget);
    });

    testWidgets('a measure nobody recorded shows only No data', (tester) async {
      await pumpLegend(
        tester,
        sites: [_site('c', 0, 0)],
        color: const SiteMapColorMeasure(SiteMapMeasure.rating),
      );
      expect(find.text('Rating'), findsOneWidget);
      expect(find.text('No data'), findsOneWidget);
    });
  });

  group('SiteMapCard', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      List<Object> extra = const [],
      required SiteMapAggregate site,
      required SiteMapColorBy color,
      Map<SiteMapCategory, Map<String, Map<String, int>>> counts = const {},
    }) async {
      const settings = AppSettings();
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            ...await getBaseOverrides(
              settingsNotifier: MockSettingsNotifier(settings),
            ),
            ...overrides(sites: [site], color: color, counts: counts),
            ...extra,
          ],
          child: Scaffold(body: SiteMapCard(site: site)),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('a category lists the site\'s most common values with their '
        'dives', (tester) async {
      await pumpCard(
        tester,
        site: _site('a', 0, 0, dives: 7),
        color: const SiteMapColorCategory(SiteMapCategory.gas),
        counts: {
          SiteMapCategory.gas: {
            'a': {'nitrox': 4, 'air': 2, 'trimix': 1, kSiteMapNoValueKey: 0},
          },
        },
      );
      expect(find.text('Gas'), findsNothing);
      expect(find.text('Nitrox'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('Air'), findsOneWidget);
      expect(find.text('Trimix'), findsOneWidget);
    });

    testWidgets('the card names the no-value bucket in the category\'s words', (
      tester,
    ) async {
      await pumpCard(
        tester,
        site: _site('a', 0, 0, dives: 11),
        color: const SiteMapColorCategory(SiteMapCategory.course),
        counts: {
          SiteMapCategory.course: {
            'a': {kSiteMapNoValueKey: 9, 'Open Water': 2},
          },
        },
      );
      expect(find.text('No course dives'), findsOneWidget);
      expect(find.text('No data'), findsNothing);
    });

    testWidgets('the card shows species seen', (tester) async {
      await pumpCard(
        tester,
        site: const SiteMapAggregate(
          siteId: 'a',
          name: 'Site a',
          latitude: 0,
          longitude: 0,
          values: SiteMapValues(
            diveCount: 3,
            runtimeSeconds: 0,
            speciesIds: {'x', 'y'},
          ),
        ),
        color: const SiteMapColorMeasure(SiteMapMeasure.species),
      );
      expect(find.text('Species seen'), findsOneWidget);
      expect(find.text('2 species'), findsOneWidget);
    });

    testWidgets('a measure the site never recorded reads No data', (
      tester,
    ) async {
      await pumpCard(
        tester,
        site: _site('a', 0, 0, dives: 3),
        color: const SiteMapColorMeasure(SiteMapMeasure.waterTemperature),
      );
      expect(find.text('Water temp'), findsOneWidget);
      expect(find.text('No data'), findsOneWidget);
    });

    testWidgets('one color shows only the dives, with no time when none was '
        'measured', (tester) async {
      await pumpCard(
        tester,
        site: _site('a', 0, 0, dives: 3),
        color: const SiteMapColorNone(),
      );
      expect(find.text('3 dives'), findsOneWidget);
    });

    testWidgets('names the site, its dives and its value, and opens exactly '
        'its dives', (tester) async {
      const settings = AppSettings();
      final repository = _MapRepository();
      final site = _site('a', 0, 0, dives: 9, seconds: 3900, deepest: 40);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(body: SiteMapCard(site: site)),
          ),
          GoRoute(path: '/dives', builder: (_, _) => const Text('dive list')),
        ],
      );
      await tester.pumpWidget(
        testAppRouter(
          router: router,
          locale: const Locale('en'),
          overrides: [
            ...await getBaseOverrides(
              settingsNotifier: MockSettingsNotifier(settings),
            ),
            ...overrides(
              sites: [site],
              color: const SiteMapColorMeasure(SiteMapMeasure.deepest),
            ),
            insightsRepositoryProvider.overrideWithValue(repository),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Site a'), findsOneWidget);
      expect(find.textContaining('9 dives'), findsOneWidget);
      expect(find.textContaining('1h 5m'), findsOneWidget);
      expect(find.textContaining('40'), findsOneWidget);

      await tester.tap(find.text('View dives'));
      await tester.pumpAndSettle();
      expect(repository.askedSite, 'a');
      expect(find.text('dive list'), findsOneWidget);
    });
  });

  testWidgets('a failed site load reports no frame points, not a load '
      'still in progress', (tester) async {
    // Null would hold fit-all back from the marks other layers have drawn.
    expect(
      await readFramePoints(
        tester,
        const SitesLayer(),
        overrides: [
          ...await getBaseOverrides(),
          siteTotalsOverride((ref) async => throw StateError('unreadable')),
        ],
      ),
      isEmpty,
    );
  });
}
