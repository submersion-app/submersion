import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/seasons_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_ring_painters.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_ring_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';
import 'map_layer_harness.dart';
import 'site_anchored_fixtures.dart';
import 'site_totals_override.dart';

void main() {
  late AppDatabase db;
  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = SeasonsLayer();

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    List<SiteMapAggregate>? sites,
    required Map<String, List<int>> months,
    InsightsMapSelection? open,
    Size size = const Size(900, 1200),
    double textScale = 1,
    Locale locale = const Locale('en'),
  }) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: sites ?? [ringSite('a')],
        on: {kSeasonsLayerId},
        months: months,
      ),
      size: size,
      textScale: textScale,
      locale: locale,
    );
    if (open != null) {
      container.read(selectedMapItemProvider.notifier).state = open;
      await settleMap(tester);
    }
    return container;
  }

  Finder inLegend(String text) => find.descendant(
    of: find.byType(MapLegendBlock),
    matching: find.text(text),
  );
  Finder inCard(String text) => find.descendant(
    of: find.byType(MapRecordCard),
    matching: find.textContaining(text),
  );
  const notes = ValueKey('insights_map_seasonsNotes');

  testWidgets('the legend shows the ring and the strength strip', (
    tester,
  ) async {
    await pump(
      tester,
      months: {
        'a': ringMonths({7: 4}),
      },
    );
    expect(inLegend('Seasons'), findsOneWidget);
    expect(inLegend('January at the top, clockwise'), findsOneWidget);
    expect(
      inLegend("Fewer to more dives, of each site's busiest month"),
      findsOneWidget,
    );
    // Nothing to explain while it draws.
    expect(find.byKey(notes), findsNothing);
  });

  testWidgets('with nothing to draw the legend and the switch both say so', (
    tester,
  ) async {
    await pump(tester, sites: const [], months: const {});
    expect(inLegend('None in this view'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(notes),
        matching: find.text('None in this view'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the card gives the summary, the busiest month and twelve '
      'months', (tester) async {
    await pump(
      tester,
      months: {
        'a': ringMonths({3: 2, 7: 22, 12: 1}),
      },
      open: const InsightsMapSelection(kSeasonsLayerId, 'a'),
    );
    expect(inCard('Site a'), findsOneWidget);
    expect(inCard('25 dives in 3 months'), findsOneWidget);
    expect(inCard('Busiest: July, 22 dives'), findsOneWidget);
    expect(inCard('January: 0'), findsOneWidget);
    expect(inCard('March: 2'), findsOneWidget);
    expect(inCard('December: 1'), findsOneWidget);
    expect(find.text('Open site'), findsOneWidget);
    expect(find.text('View dives'), findsOneWidget);
  });

  testWidgets("a group card adds the sites' months", (tester) async {
    await pump(
      tester,
      sites: [ringSite('a'), ringSite('b')],
      months: {
        'a': ringMonths({7: 2}),
        'b': ringMonths({7: 3, 8: 1}),
      },
      open: InsightsMapSelection.group(kSeasonsLayerId, const ['a', 'b']),
    );
    expect(inCard('2 sites'), findsOneWidget);
    expect(inCard('6 dives in 2 months'), findsOneWidget);
    expect(inCard('July: 5'), findsOneWidget);
    expect(find.text('Open site'), findsNothing);
    expect(find.text('View dives'), findsOneWidget);
  });

  testWidgets('the card of a site that left the data closes', (tester) async {
    final container = await pump(
      tester,
      months: {
        'a': ringMonths({7: 2}),
      },
      open: const InsightsMapSelection(kSeasonsLayerId, 'gone'),
    );
    expect(find.byType(MapRecordCard), findsNothing);
    expect(container.read(selectedMapItemProvider), isNull);
  });

  testWidgets('the legend offers Retry when the read fails', (tester) async {
    var reads = 0;
    await pumpMapLayer(
      tester,
      layer,
      overrides: [
        ...ringOverrides(sites: [ringSite('a')], on: {kSeasonsLayerId}),
        mapSeasonsProvider.overrideWith((ref) async {
          reads++;
          throw StateError('no');
        }),
      ],
    );
    expect(inLegend("Couldn't load this layer"), findsOneWidget);
    // A phone's legend starts closed, so the switch says it too.
    expect(
      find.descendant(
        of: find.byKey(notes),
        matching: find.text("Couldn't load this layer"),
      ),
      findsOneWidget,
    );
    final before = reads;
    await tester.tap(find.text('Retry'));
    await settleMap(tester);
    expect(reads, greaterThan(before));
  });

  testWidgets('View dives opens every dive at the site', (tester) async {
    late String site;
    late List<String> dives;
    await tester.runAsync(() async {
      final seed = MapTestSeed(db);
      site = await seed.site();
      dives = [for (var i = 0; i < 3; i++) await seed.dive(siteId: site)];
      await seed.dive(siteId: await seed.site());
    });
    expect(
      await openedFromCard(
        tester,
        layer,
        InsightsMapSelection(kSeasonsLayerId, site),
        overrides: ringOverrides(
          sites: [ringSite(site)],
          on: {kSeasonsLayerId},
          months: {
            site: ringMonths({1: 3}),
          },
        ),
      ),
      dives.reversed,
    );
  });

  testWidgets('frame points are the sites with months', (tester) async {
    const away = LatLng(12.6, -68.9);
    expect(
      await readFramePoints(
        tester,
        layer,
        overrides: [
          ...await getBaseOverrides(),
          siteTotalsOverride(
            (ref) async => [ringSite('a'), ringSite('b', at: away)],
          ),
          mapSeasonsShownProvider.overrideWithValue(
            AsyncData(
              MapSeasons(
                diverId: null,
                bySite: {
                  'b': ringMonths({1: 1}),
                },
              ),
            ),
          ),
        ],
      ),
      [away],
    );
  });

  testWidgets('one site with one dive draws one full-strength segment', (
    tester,
  ) async {
    await pump(
      tester,
      sites: [ringSite('a', dives: 1)],
      months: {
        'a': ringMonths({2: 1}),
      },
    );
    final ring = partsOf(tester).whereType<MonthRingPart>().single;
    expect([for (final n in ring.months) monthStep(n, 1)], ringMonths({2: 4}));
  });

  testWidgets('a long site name and large text fit a narrow phone', (
    tester,
  ) async {
    await pump(
      tester,
      sites: [
        ringSite(
          'a',
          name:
              'The Extraordinarily Long Name Of A Wreck Off The Northern '
              'Coast, Second Mooring',
        ),
      ],
      months: {
        'a': ringMonths({7: 1200, 9: 3}),
      },
      open: const InsightsMapSelection(kSeasonsLayerId, 'a'),
      size: const Size(360, 1600),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    final title = tester.widget<Text>(
      find.byKey(const ValueKey('map_record_card_title')),
    );
    expect(title.maxLines, 1);
  });

  testWidgets('a right-to-left locale names the months and draws the same '
      'ring', (tester) async {
    final months = {
      'a': ringMonths({7: 4}),
    };
    await pump(tester, months: months);
    final ltr = partsOf(tester);
    await pump(
      tester,
      months: months,
      locale: const Locale('ar'),
      open: const InsightsMapSelection(kSeasonsLayerId, 'a'),
    );
    expect(partsOf(tester), ltr);
    expect(inCard('July'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
