import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/query/dive_filter_query.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_compare.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_bubble.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_layer.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_compare_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/query/domain/entities/saved_query.dart';
import 'package:submersion/features/query/domain/saved_query_load.dart';
import 'package:submersion/features/query/presentation/providers/saved_query_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';
import 'site_totals_override.dart';

/// Records the filter each View dives asked under, and finds nothing, so no
/// list opens.
class _RecordingRepository extends InsightsRepository {
  _RecordingRepository(this.asked);

  final List<DiveFilterState> asked;

  @override
  Future<List<String>> getSiteMapDiveIds({
    required String siteId,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    asked.add(filter);
    return const [];
  }
}

/// The Sites layer comparing two groups (issue #6431).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  const home = LatLng(12.1, -68.28);
  const east = LatLng(12.1, -68.1);
  const west = LatLng(12.1, -68.45);
  const compare = SiteMapColorCompare();
  const layer = SitesLayer();

  SavedQueryLoad saved(String name) => SavedQueryLoad(
    SavedQuery(
      id: name,
      subject: 'dives',
      name: name,
      queryJson: '{}',
      createdAt: DateTime.utc(2025),
      updatedAt: DateTime.utc(2025),
    ),
    node: const DiveFilterState(minDepth: 30).toQuery(),
  );

  SiteMapAggregate site(String id, LatLng at, int dives) => SiteMapAggregate(
    siteId: id,
    name: 'Site $id',
    latitude: at.latitude,
    longitude: at.longitude,
    values: SiteMapValues(diveCount: dives, runtimeSeconds: dives * 600),
  );
  SiteCompareRow row(String id, LatLng at, SiteCompareCounts counts) =>
      SiteCompareRow(
        siteId: id,
        name: 'Site $id',
        latitude: at.latitude,
        longitude: at.longitude,
        counts: counts,
      );

  /// Home: all the first group. East: even. West: only the second group.
  final rows = [
    row('home', home, const SiteCompareCounts(9, 0, 0)),
    row('east', east, const SiteCompareCounts(2, 2, 1)),
    row('west', west, const SiteCompareCounts(0, 4, 0)),
  ];

  List<Object> overrides({
    List<String> groups = const ['Wrecks'],
    List<SiteCompareRow>? compared,
    int offMap = 0,
    SiteMapColorBy color = compare,
    SiteMapSizeBy size = SiteMapSizeBy.dives,
    Set<String> enabled = const {'sites'},
  }) => [
    siteTotalsOverride((ref) => [site('home', home, 9), site('east', east, 2)]),
    savedQueryLoadsProvider(
      'dives',
    ).overrideWith((ref) async => [for (final g in groups) saved(g)]),
    siteMapCompareReadProvider.overrideWith(
      (ref, key) async => ref.watch(siteMapCompareGroupProvider) == null
          ? null
          : compared ?? rows,
    ),
    siteMapCompareOffMapReadProvider.overrideWith((ref, diver) => offMap),
    siteMapColorByProvider.overrideWith((ref) => color),
    siteMapSizeByProvider.overrideWith((ref) => size),
    enabledInsightsMapLayersProvider.overrideWith((ref) => enabled),
  ];

  SiteBubble bubble(WidgetTester tester, String id) =>
      tester.widget<SiteBubble>(find.byKey(ValueKey('site_bubble_$id')));

  testWidgets('each site is colored by which group leads and sized by the '
      'dives of either, a site of the second group alone included', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: overrides(size: SiteMapSizeBy.same),
    );
    const colors = MapDataColors.diverging;
    for (final (id, color, either) in [
      ('home', colors[0], 9.0),
      ('east', colors[2], 3.0),
      ('west', colors[4], 4.0),
    ]) {
      expect(bubble(tester, id).color, color, reason: id);
      // Whatever Size by says: here, Same size.
      expect(bubble(tester, id).radius, bubbleRadius(either, 9), reason: id);
      expect(bubble(tester, id).semanticsLabel, contains('${either.toInt()} '));
    }
  });

  testWidgets('with no group to compare with every bubble is grey and the '
      'legend says why', (tester) async {
    await pumpMapLayer(tester, layer, overrides: overrides(groups: const []));
    expect(bubble(tester, 'home').color, MapDataColors.noData);
    expect(find.byKey(const ValueKey('site_bubble_west')), findsNothing);
    expect(find.text('No group to compare with'), findsOneWidget);
  });

  testWidgets('sites merged into one bubble add up both groups', (
    tester,
  ) async {
    await pumpMapLayer(tester, layer, zoom: 5, overrides: overrides());
    final merged = tester.widget<SiteBubble>(find.byType(SiteBubble));
    // 11 against 6: more of the first group.
    expect(merged.color, MapDataColors.diverging[1]);
    expect(merged.siteCount, 3);
  });

  group('the options', () {
    final sizeBy = find.byKey(const ValueKey('insights_map_sizeBy'));
    final groupRow = find.byKey(const ValueKey('insights_map_compareGroup'));
    DropdownButton<SiteMapSizeBy> size(WidgetTester tester) =>
        tester.widget(sizeBy);

    testWidgets('comparing shows the Group row and sets Size by aside, which '
        'comes back afterwards', (tester) async {
      final c = await pumpMapLayer(
        tester,
        layer,
        overrides: overrides(
          color: const SiteMapColorNone(),
          size: SiteMapSizeBy.time,
          groups: const ['Wrecks', 'Reefs'],
        ),
      );
      expect(groupRow, findsNothing);
      c.read(siteMapColorByProvider.notifier).state = compare;
      await settleMap(tester);
      expect(groupRow, findsOneWidget);
      expect(size(tester).onChanged, isNull);
      expect(
        find.descendant(
          of: sizeBy,
          matching: find.text('Dives in either group'),
        ),
        findsOneWidget,
      );

      await tester.tap(groupRow);
      await settleMap(tester);
      await tester.tap(find.text('Reefs').last);
      await settleMap(tester);
      expect(c.read(siteMapCompareGroupProvider)?.id, 'Reefs');

      c.read(siteMapColorByProvider.notifier).state = const SiteMapColorNone();
      await settleMap(tester);
      expect(size(tester).value, SiteMapSizeBy.time);
      expect(size(tester).onChanged, isNotNull);
    });

    testWidgets('with nothing to compare with the choice is listed disabled, '
        'with the reason', (tester) async {
      await pumpMapLayer(
        tester,
        layer,
        overrides: overrides(color: const SiteMapColorNone(), groups: const []),
      );
      final items = tester
          .widget<DropdownButton<SiteMapColorBy>>(
            find.byKey(const ValueKey('insights_map_colorBy')),
          )
          .items!;
      expect(items.singleWhere((i) => i.value == compare).enabled, isFalse);
      await tester.tap(find.byKey(const ValueKey('insights_map_colorBy')));
      await settleMap(tester);
      await tester.scrollUntilVisible(
        find.text('Save a group to compare with'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Against another group'), findsWidgets);
    });

    testWidgets('a long group name is cut, in the row and the legend', (
      tester,
    ) async {
      final long = 'Wreck dives with the whole Thursday club ' * 3;
      await pumpMapLayer(
        tester,
        layer,
        size: const Size(360, 900),
        overrides: overrides(groups: [long], offMap: 2),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('the legend', () {
    testWidgets('names the first group at one end and the second at the '
        'other', (tester) async {
      await pumpMapLayer(tester, layer, overrides: overrides());
      for (final text in [
        'Mostly All dives',
        'More All dives',
        'Even',
        'More Wrecks',
        'Mostly Wrecks',
        'Size: Dives in either group',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
    });

    testWidgets('notes what the colors cannot say, and only what applies', (
      tester,
    ) async {
      await pumpMapLayer(
        tester,
        layer,
        overrides: overrides(offMap: 2, enabled: const {'sites', 'density'}),
      );
      expect(find.text('1 dive is in both groups'), findsOneWidget);
      expect(find.text("Wrecks: 2 dives aren't on the map"), findsOneWidget);
      expect(
        find.text('Only Sites compares. Other layers show All dives.'),
        findsOneWidget,
      );

      await pumpMapLayer(
        tester,
        layer,
        overrides: overrides(compared: [rows.first]),
      );
      expect(find.textContaining('in both groups'), findsNothing);
      expect(find.textContaining("aren't on the map"), findsNothing);
      expect(find.textContaining('Only Sites compares'), findsNothing);
    });
  });

  group('the card', () {
    final first = find.byKey(const ValueKey('insights_map_compare_first'));
    final second = find.byKey(const ValueKey('insights_map_compare_second'));

    Future<ProviderContainer> open(
      WidgetTester tester,
      String id, {
      List<Object> extra = const [],
    }) async {
      final c = await pumpMapLayer(
        tester,
        layer,
        overrides: [...overrides(), ...extra],
      );
      c.read(selectedMapItemProvider.notifier).state = InsightsMapSelection(
        kSitesLayerId,
        id,
      );
      await settleMap(tester);
      return c;
    }

    testWidgets('gives each group\'s dives and a way to each', (tester) async {
      await open(tester, 'east');
      expect(find.text('2 dives'), findsNWidgets(2));
      expect(find.text('1 dive is in both groups'), findsWidgets);
      expect(find.text('View dives: All dives'), findsOneWidget);
      expect(find.text('View dives: Wrecks'), findsOneWidget);
    });

    testWidgets('a group with no dive there has no action', (tester) async {
      await open(tester, 'west');
      expect(first, findsNothing);
      expect(second, findsOneWidget);
      expect(find.text('0 dives'), findsOneWidget);
    });

    testWidgets('each action asks for its own group\'s dives at the site', (
      tester,
    ) async {
      final asked = <DiveFilterState>[];
      final c = await open(
        tester,
        'east',
        extra: [
          insightsRepositoryProvider.overrideWithValue(
            _RecordingRepository(asked),
          ),
        ],
      );
      c.read(insightsFilterProvider.notifier).state = const DiveFilterState(
        minRating: 3,
      );
      await settleMap(tester);
      await tester.tap(first);
      await settleMap(tester);
      // Nothing was found, and the message saying so covers the card.
      ScaffoldMessenger.of(tester.element(first)).removeCurrentSnackBar();
      await settleMap(tester);
      await tester.tap(second);
      await settleMap(tester);
      expect(asked, [
        const DiveFilterState(minRating: 3),
        c.read(siteMapCompareGroupProvider)!.filter,
      ]);
    });
  });

  testWidgets('fit-all frames the sites of both groups', (tester) async {
    final base = await getBaseOverrides();
    expect(
      await readFramePoints(
        tester,
        layer,
        overrides: [...base, ...overrides()],
      ),
      unorderedEquals([home, east, west]),
    );
    expect(
      await readFramePoints(
        tester,
        layer,
        overrides: [
          ...base,
          ...overrides(color: const SiteMapColorNone()),
        ],
      ),
      unorderedEquals([home, east]),
    );
  });
}
