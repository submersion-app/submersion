import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_legend.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_panel.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_bubble.dart';
import 'package:submersion/features/insights/presentation/map/site_map_card.dart';
import 'package:submersion/features/insights/presentation/map/time/map_time_bars.dart';
import 'package:submersion/features/insights/presentation/map/time/map_time_strip.dart';
import 'package:submersion/features/insights/presentation/pages/insights_map_page.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/map_attribution.dart';

import '../../../../helpers/fake_hosts.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import '../map/site_totals_override.dart';
import 'insights_map_page_fixtures.dart';

/// Whether the page is open: a diver leaves the map and comes back.
final _pageShown = StateProvider<bool>((ref) => true);

/// The time slider on the page that hosts it (issue #6431).
void main() {
  setUp(() async {
    await setUpTestDatabase();
    serveFakeHost('tile.openstreetmap.org');
  });
  tearDown(tearDownTestDatabase);

  const desktop = Size(1400, 900);
  const phone = Size(390, 844);
  final button = find.byKey(const ValueKey('insights_map_time_button'));
  final strip = find.byType(MapTimeStrip);

  /// Ten years, 2015 to 2024, one dive a year but 2019; the old site until
  /// 2018, the new one from 2020, and a dive a year off the map.
  final years = [2015, 2016, 2017, 2018, 2020, 2021, 2022, 2023, 2024];
  MapTimeRange span(int from, int to) =>
      MapTimeRange(DateTime.utc(from), DateTime.utc(to, 12, 31));

  /// The fixture's log under [filter], as the repository would count it.
  Iterable<int> within(DiveFilterState filter) => years.where(
    (y) =>
        (filter.startDate == null || y >= filter.startDate!.year) &&
        (filter.endDate == null || y <= filter.endDate!.year),
  );
  SiteMapAggregate site(String id, LatLng at, int dives) => SiteMapAggregate(
    siteId: id,
    name: 'Site $id',
    latitude: at.latitude,
    longitude: at.longitude,
    values: SiteMapValues(diveCount: dives, runtimeSeconds: dives * 600),
  );

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<ProviderContainer> pumpPage(
    WidgetTester tester, {
    Size size = desktop,
    Set<String>? enabled,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final base = await mapPageOverrides(withSites: false);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...base,
          siteTotalsOverride(
            track: (ref) => [
              site('old', kMapHome, 4),
              site('new', kMapAway, 5),
            ],
            (ref) async {
              final shown = within(ref.watch(insightsMapFilterProvider));
              final old = shown.where((y) => y < 2019).length;
              final recent = shown.where((y) => y > 2019).length;
              return [
                if (old > 0) site('old', kMapHome, old),
                if (recent > 0) site('new', kMapAway, recent),
              ];
            },
          ),
          offMapDivesOverride(
            (ref) async => [
              for (final y in within(ref.watch(insightsMapFilterProvider)))
                'off-$y',
            ],
          ),
          mapDiveDaysReadProvider.overrideWith(
            (ref, diver) => [
              for (final y in years) MapDiveDay(DateTime.utc(y, 6), 2),
            ],
          ),
          if (enabled != null)
            enabledInsightsMapLayersProvider.overrideWith((ref) => enabled),
        ],
        child: Scaffold(
          body: Consumer(
            builder: (_, ref, _) => ref.watch(_pageShown)
                ? const InsightsMapPage(embedded: true)
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(InsightsMapPage)),
    );
  }

  Future<void> narrow(
    WidgetTester tester,
    ProviderContainer c,
    MapTimeRange? range,
  ) async {
    c.read(insightsMapTimeRangeProvider.notifier).state = range;
    await settle(tester);
  }

  MapCamera camera(WidgetTester tester) =>
      MapCamera.of(tester.element(find.byType(MapAttribution)));
  bool dotted(WidgetTester tester) => tester
      .widget<Badge>(find.descendant(of: button, matching: find.byType(Badge)))
      .isLabelVisible;

  testWidgets('the clock button opens and closes the strip; closing keeps '
      'the range and leaves a dot', (tester) async {
    final c = await pumpPage(tester);
    expect(strip, findsNothing);
    expect(dotted(tester), isFalse);
    await tester.tap(button);
    await settle(tester);
    expect(strip, findsOneWidget);

    await narrow(tester, c, span(2020, 2022));
    expect(dotted(tester), isFalse, reason: 'the open strip says it');
    await tester.tap(button);
    await settle(tester);
    expect(strip, findsNothing);
    expect(c.read(insightsMapTimeRangeProvider), span(2020, 2022));
    expect(dotted(tester), isTrue);
    expect(
      tester.widget<IconButton>(button).tooltip,
      contains('part of your dive history'),
    );
  });

  testWidgets('on a phone the strip and the layers panel take turns', (
    tester,
  ) async {
    await pumpPage(tester, size: phone);
    await tester.tap(button);
    await settle(tester);
    expect(strip, findsOneWidget);
    await tester.tap(find.byIcon(Icons.layers_outlined));
    await settle(tester);
    expect(find.byType(InsightsMapPanel), findsOneWidget);
    expect(strip, findsNothing);
    await tester.tap(button);
    await settle(tester);
    expect(find.byType(InsightsMapPanel), findsNothing);
    expect(strip, findsOneWidget);
  });

  testWidgets('beside the docked panel both are open, and the strip is as '
      'wide as the map', (tester) async {
    await pumpPage(tester);
    await tester.tap(button);
    await settle(tester);
    final panel = tester.getRect(find.byType(InsightsMapPanel));
    expect(tester.getRect(strip).right, panel.left);
    expect(panel.bottom, tester.getRect(strip).bottom);
  });

  testWidgets('the legend and an open card stay above the strip', (
    tester,
  ) async {
    final c = await pumpPage(tester);
    await tester.tap(button);
    await settle(tester);
    final top = tester.getRect(strip).top;
    expect(
      tester.getRect(find.byType(InsightsMapLegend)).bottom,
      lessThan(top),
    );
    c.read(selectedMapItemProvider.notifier).state = const InsightsMapSelection(
      'sites',
      'old',
    );
    await settle(tester);
    expect(tester.getRect(find.byType(SiteMapCard)).bottom, lessThan(top));
  });

  testWidgets('the readout, the bubbles and the chip count the same dives', (
    tester,
  ) async {
    final c = await pumpPage(tester);
    await tester.tap(button);
    await settle(tester);
    for (final (range, old, recent, off, text) in [
      (null, 4, 5, 9, 'All time \u2022 18 dives'),
      (span(2017, 2021), 2, 2, 4, 'Jan 2017 to Dec 2021 \u2022 8 of 18 dives'),
    ]) {
      await narrow(tester, c, range);
      expect(find.text(text), findsOneWidget);
      expect(find.text("$off dives aren't on the map"), findsOneWidget);
      // The sites' dives and the chip's make up the readout's.
      expect(old + recent + off, range == null ? 18 : 8);
      for (final (name, dives) in [('old', old), ('new', recent)]) {
        expect(
          find.bySemanticsLabel(RegExp('Site $name, $dives dives')),
          findsOneWidget,
        );
      }
    }
  });

  testWidgets('the grid and the area totals count the same dives as the '
      'readout too', (tester) async {
    final c = await pumpPage(tester, enabled: {'grid', 'areaTotals'});
    await tester.tap(button);
    await settle(tester);
    await narrow(tester, c, span(2017, 2021));
    // 8 dives in the range, 4 of them on no map.
    expect(find.text('4 dives \u2022 2 sites'), findsOneWidget);
    expect(find.bySemanticsLabel('Grid, 2 dives, 1 site'), findsNWidgets(2));
    expect(find.text("4 dives aren't on the map"), findsNWidgets(2));
  });

  testWidgets('the area totals leave out a site under the phone\'s layers '
      'panel, and count it again when that closes', (tester) async {
    await pumpPage(tester, size: phone, enabled: {'areaTotals'});
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    // Home low on the map, where the panel opens over it; away off it.
    map.mapController!.move(const LatLng(12.7, -68.6), 8);
    await settle(tester);
    expect(find.textContaining('9 dives \u2022 2 sites'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.layers_outlined));
    await settle(tester);
    expect(find.textContaining('5 dives \u2022 1 site'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await settle(tester);
    expect(find.textContaining('9 dives \u2022 2 sites'), findsOneWidget);
  });

  testWidgets('a step with no dives draws an empty map: no empty-state card, '
      'and the camera stays', (tester) async {
    final c = await pumpPage(tester);
    final before = camera(tester);
    await narrow(tester, c, span(2019, 2019));
    expect(find.byType(SiteBubble), findsNothing);
    expect(find.text('No dives on the map yet'), findsNothing);
    expect(find.text('No dives match your filters'), findsNothing);
    expect(camera(tester).center, before.center);
    expect(camera(tester).zoom, before.zoom);
    await narrow(tester, c, span(2020, 2021));
    expect(camera(tester).center, before.center);
    expect(camera(tester).zoom, before.zoom);
  });

  testWidgets('opened while the range is narrowed, the map frames every '
      'site, not the range\'s', (tester) async {
    final c = await pumpPage(tester);
    final whole = camera(tester);
    for (final range in [span(2019, 2019), span(2021, 2022)]) {
      await narrow(tester, c, range);
      // Left and come back to, with the range still set.
      c.read(_pageShown.notifier).state = false;
      await settle(tester);
      expect(find.byType(InsightsMapPage), findsNothing);
      c.read(_pageShown.notifier).state = true;
      await settle(tester);
      expect(camera(tester).zoom, closeTo(whole.zoom, 0.01), reason: '$range');
      expect(
        camera(tester).center.longitude,
        closeTo(whole.center.longitude, 0.01),
      );
    }
  });

  testWidgets('narrowing keeps an open card whose site is still drawn, and '
      'closes one whose site is gone', (tester) async {
    final c = await pumpPage(tester);
    c.read(selectedMapItemProvider.notifier).state = const InsightsMapSelection(
      'sites',
      'old',
    );
    await settle(tester);
    await narrow(tester, c, span(2016, 2021));
    expect(find.byType(SiteMapCard), findsOneWidget);
    await narrow(tester, c, span(2021, 2022));
    expect(find.byType(SiteMapCard), findsNothing);
  });

  testWidgets('a new Insights filter and a new diver each go back to all '
      'time and stop Play', (tester) async {
    final c = await pumpPage(tester);
    await tester.tap(button);
    await settle(tester);
    final play = find.byKey(const ValueKey('insights_map_time_play'));
    Future<void> resets(Future<void> Function() act) async {
      await tester.tap(play);
      await settle(tester);
      expect(c.read(insightsMapTimeRangeProvider), isNotNull);
      await act();
      await settle(tester);
      await tester.pump(const Duration(seconds: 3));
      expect(c.read(insightsMapTimeRangeProvider), isNull);
    }

    await resets(() async {
      c.read(insightsFilterProvider.notifier).state = const DiveFilterState(
        minDepth: 1,
      );
    });
    await resets(
      () => c.read(currentDiverIdProvider.notifier).setCurrentDiver('other'),
    );
  });

  testWidgets('layers that ignore the slider say so while it is narrowed', (
    tester,
  ) async {
    final c = await pumpPage(
      tester,
      size: const Size(1400, 1400),
      enabled: {'sites', 'chambers', 'wishList', 'undived'},
    );
    const note = 'Not affected by the filter';
    expect(find.text(note), findsNothing);
    await narrow(tester, c, span(2020, 2022));
    expect(find.text(note), findsNWidgets(3));
  });

  testWidgets('on a map with little height the strip leaves out its bars, '
      'and nothing overflows', (tester) async {
    await pumpPage(tester, size: const Size(700, 300));
    await tester.tap(button);
    await settle(tester);
    expect(strip, findsOneWidget);
    expect(find.byType(MapTimeBars), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
