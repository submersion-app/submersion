import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/database/database.dart' hide Buddy;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/buddies_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/seasons_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_ring_painters.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_ring_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';
import '../../data/repositories/map_test_seed_buddies.dart';
import 'map_layer_harness.dart';
import 'site_anchored_fixtures.dart';

void main() {
  late AppDatabase db;
  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = BuddiesLayer();
  const away = LatLng(12.0, -68.1);

  MapBuddies data(
    Map<String, MapBuddySite> bySite, {
    Map<String, String> labels = const {},
    int textOnly = 0,
    int offMap = 0,
  }) => MapBuddies(
    diverId: null,
    buddies: rankBuddies({
      for (final id in bySite.values.expand((s) => s.byBuddy.keys))
        id: labels[id] ?? id,
    }, bySite.values),
    bySite: bySite,
    textOnlyDives: textOnly,
    offMapDives: offMap,
  );

  const kimAndSam = MapBuddySite(
    byBuddy: {'Sam': 30, 'Kim': 60},
    unnamed: 4,
    noBuddy: 26,
    dives: 120,
  );

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    required MapBuddies buddies,
    List<SiteMapAggregate>? sites,
    String? picked,
    InsightsMapSelection? open,
    Set<String> on = const {kBuddiesLayerId},
    Size size = const Size(900, 1200),
    double textScale = 1,
  }) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: sites ?? [ringSite('a')],
        on: on,
        months: {
          'a': ringMonths({7: 4}),
        },
        buddies: buddies,
      ),
      size: size,
      textScale: textScale,
    );
    if (picked != null) {
      container.read(mapBuddyChoiceProvider.notifier).state = picked;
      await settleMap(tester);
    }
    if (open != null) {
      container.read(selectedMapItemProvider.notifier).state = open;
      await settleMap(tester);
    }
    return container;
  }

  BuddyRingPart? ring(WidgetTester tester, [Finder? of]) =>
      partsOf(tester, of).whereType<BuddyRingPart>().firstOrNull;
  Finder inLegend(String text) => find.descendant(
    of: find.byType(MapLegendBlock),
    matching: find.text(text),
  );
  Finder inCard(String text) => find.descendant(
    of: find.byType(MapRecordCard),
    matching: find.textContaining(text),
  );
  const picker = ValueKey('insights_map_buddies_buddy');
  const notes = ValueKey('insights_map_buddiesNotes');

  group('the ring', () {
    testWidgets('is split by buddy in legend order', (tester) async {
      await pump(tester, buddies: data({'a': kimAndSam}));
      final arcs = ring(tester)!.arcs!;
      expect(
        [for (final a in arcs) (a.kind, a.buddyId, a.count)],
        [
          (MapBuddyArcKind.buddy, 'Kim', 60),
          (MapBuddyArcKind.buddy, 'Sam', 30),
          (MapBuddyArcKind.others, null, 4),
          (MapBuddyArcKind.noBuddy, null, 26),
        ],
      );
      expect(BuddyRingPart.colorOf(arcs[0]), MapDataColors.categorical[0]);
      expect(BuddyRingPart.colorOf(arcs[1]), MapDataColors.categorical[1]);
      expect(BuddyRingPart.colorOf(arcs[2]), MapDataColors.other);
      expect(BuddyRingPart.colorOf(arcs[3]), isNull);
    });

    testWidgets('draws an eighth buddy as Others', (tester) async {
      await pump(
        tester,
        buddies: data({
          'a': MapBuddySite(
            byBuddy: {for (var i = 1; i <= 8; i++) 'B$i': 20 - i},
            dives: 40,
          ),
        }),
      );
      final arcs = ring(tester)!.arcs!;
      expect(arcs, hasLength(8));
      expect(arcs.last.kind, MapBuddyArcKind.others);
      expect(arcs.last.count, 12);
      expect(inLegend('B7'), findsOneWidget);
      expect(inLegend('B8'), findsNothing);
      expect(inLegend('Others'), findsOneWidget);
    });

    testWidgets('of a site with no buddy dives is one pale arc', (
      tester,
    ) async {
      await pump(
        tester,
        buddies: data({'a': const MapBuddySite(noBuddy: 4, dives: 4)}),
      );
      expect(ring(tester)!.arcs!.single.kind, MapBuddyArcKind.noBuddy);
      expect(ring(tester)!.arcs!.single.sweep, 1);
      expect(inLegend('No linked buddy'), findsOneWidget);
    });

    testWidgets('becomes the share of a picked buddy, and sites without '
        'them lose it', (tester) async {
      await pump(
        tester,
        sites: [
          ringSite('a'),
          ringSite('b', at: away),
        ],
        buddies: data({
          'a': kimAndSam,
          'b': const MapBuddySite(byBuddy: {'Kim': 1}, dives: 1),
        }),
        picked: 'Sam',
      );
      final sam = ring(tester, ringMarkOf('a'))!;
      expect(sam.share, 0.25);
      expect(sam.color, MapDataColors.categorical[1]);
      expect(partsOf(tester, ringMarkOf('b')), isEmpty);
      expect(inLegend('Sam'), findsOneWidget);
      expect(inLegend("Share of each site's dives"), findsOneWidget);
      expect(inLegend('Kim'), findsNothing);
    });

    testWidgets("of a buddy with no color takes the layer's own", (
      tester,
    ) async {
      await pump(
        tester,
        buddies: data({
          'a': MapBuddySite(
            byBuddy: {for (var i = 1; i <= 8; i++) 'B$i': 20 - i},
            dives: 40,
          ),
        }),
        picked: 'B8',
      );
      expect(ring(tester)!.color, MapDataColors.buddies);
    });

    testWidgets('moves in when Seasons goes off, and out when it comes on', (
      tester,
    ) async {
      final container = await pumpMapLayer(
        tester,
        layer,
        overrides: ringOverrides(
          sites: [ringSite('a')],
          on: const {kBuddiesLayerId},
          months: {
            'a': ringMonths({7: 4}),
          },
          buddies: data({'a': kimAndSam}),
        ),
        // On the page each layer that is on builds its map layer.
        alsoDrawn: const [SeasonsLayer()],
      );
      expect(ring(tester)!.band, (inner: 8.0, outer: 15.0));
      container.read(enabledInsightsMapLayersProvider.notifier).state = {
        kSeasonsLayerId,
        kBuddiesLayerId,
      };
      await settleMap(tester);
      // One mark carries both rings.
      expect(ringMarks, findsOneWidget);
      expect(ring(tester)!.band, (inner: 17.0, outer: 24.0));
      expect(partsOf(tester).whereType<MonthRingPart>().single.band, (
        inner: 8.0,
        outer: 15.0,
      ));
    });

    testWidgets('and the one inside it each open their own card', (
      tester,
    ) async {
      final container = await pump(
        tester,
        buddies: data({'a': kimAndSam}),
        on: const {kSeasonsLayerId, kBuddiesLayerId},
      );
      // Seasons is the lower of the two, so it draws the marks.
      expect(ringMarks, findsNothing);
      await pumpMapLayer(
        tester,
        layer,
        overrides: ringOverrides(
          sites: [ringSite('a')],
          on: const {kSeasonsLayerId, kBuddiesLayerId},
          months: {
            'a': ringMonths({7: 4}),
          },
          buddies: data({'a': kimAndSam}),
        ),
        alsoDrawn: const [SeasonsLayer()],
      );
      final live = ProviderScope.containerOf(tester.element(ringMarks));
      expect(live, isNot(container));
      final bands = tester.widget<SiteAnchoredMark>(ringMarks).bands;
      for (final (band, id) in [
        (bands.seasons!, kSeasonsLayerId),
        (bands.buddies!, kBuddiesLayerId),
      ]) {
        await tester.tapAt(
          tester.getCenter(ringMarks) +
              Offset((band.inner + band.outer) / 2, 0),
        );
        await settleMap(tester);
        expect(
          live.read(selectedMapItemProvider),
          InsightsMapSelection(id, 'a'),
        );
      }
    });
  });

  group('the picker', () {
    testWidgets('lists buddies most dives first and filters as you type', (
      tester,
    ) async {
      final container = await pump(
        tester,
        buddies: data(
          {'a': kimAndSam},
          labels: {'Kim': 'Kim', 'Sam': 'Sám (Sydney)'},
        ),
      );
      expect(
        find.descendant(
          of: find.byKey(picker),
          matching: find.text('All buddies'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(picker));
      await tester.pumpAndSettle();
      final tiles = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(ListTile),
      );
      expect(tiles, findsNWidgets(3));
      expect(
        tester.getTopLeft(find.text('Kim').last).dy,
        lessThan(tester.getTopLeft(find.text('Sám (Sydney)').last).dy),
      );
      // The accent need not be typed.
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'sam',
      );
      await tester.pumpAndSettle();
      expect(tiles, findsOneWidget);
      await tester.tap(tiles);
      await tester.pumpAndSettle();
      expect(container.read(mapBuddyChoiceProvider), 'Sam');
      expect(
        find.descendant(
          of: find.byKey(picker),
          matching: find.text('Sám (Sydney)'),
        ),
        findsOneWidget,
      );
    });

    testWidgets("is underlined like the panel's other pickers, not a filled "
        'box', (tester) async {
      await pump(tester, buddies: data({'a': kimAndSam}));
      final field = tester.widget<InputDecorator>(
        find.descendant(
          of: find.byKey(picker),
          matching: find.byType(InputDecorator),
        ),
      );
      expect(field.decoration.filled, isFalse);
      // And an arrow of a dropdown's size.
      expect(
        tester.getSize(
          find.descendant(
            of: find.byKey(picker),
            matching: find.byIcon(Icons.arrow_drop_down),
          ),
        ),
        const Size.square(24),
      );
    });

    testWidgets("its line is about as light as a dropdown's, in light and "
        'in dark', (tester) async {
      // The one gray a dropdown draws its line in, whatever the theme.
      final dropdown = Colors.grey.shade400.computeLuminance();
      for (final brightness in Brightness.values) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          testApp(
            locale: const Locale('en'),
            overrides: [
              ...await getBaseOverrides(),
              ...ringOverrides(
                sites: [ringSite('a')],
                on: const {kBuddiesLayerId},
                buddies: data({'a': kimAndSam}),
              ),
            ],
            child: Theme(
              data: ThemeData(brightness: brightness),
              child: Builder(builder: (context) => layer.buildOptions(context)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final side = tester
            .widget<InputDecorator>(
              find.descendant(
                of: find.byKey(picker),
                matching: find.byType(InputDecorator),
              ),
            )
            .decoration
            .enabledBorder!
            .borderSide;
        expect(side.width, 0, reason: '$brightness');
        expect(
          side.color.computeLuminance(),
          closeTo(dropdown, 0.12),
          reason: '$brightness',
        );
      }
    });

    testWidgets('goes back to all buddies', (tester) async {
      final container = await pump(
        tester,
        buddies: data({'a': kimAndSam}),
        picked: 'Kim',
      );
      await tester.tap(find.byKey(picker));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('All buddies'),
        ),
      );
      await tester.pumpAndSettle();
      expect(container.read(mapBuddyChoiceProvider), isNull);
    });

    testWidgets('builds only what shows of 1,500 buddies', (tester) async {
      await pump(
        tester,
        buddies: data({
          'a': MapBuddySite(
            byBuddy: {for (var i = 0; i < 1500; i++) 'Buddy $i': 1500 - i},
            dives: 1500,
          ),
        }),
      );
      await tester.tap(find.byKey(picker));
      await tester.pumpAndSettle();
      expect(find.byType(ListTile).evaluate().length, lessThan(60));
    });

    testWidgets('is disabled and says why with no buddy in the view', (
      tester,
    ) async {
      await pump(
        tester,
        buddies: data({'a': const MapBuddySite(noBuddy: 4, dives: 4)}),
      );
      expect(find.text('No buddies in this view'), findsOneWidget);
      await tester.tap(find.byKey(picker));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('the legend', () {
    testWidgets('lists the colored buddies present, then Others and No '
        'linked buddy', (tester) async {
      await pump(tester, buddies: data({'a': kimAndSam}));
      double y(String text) => tester.getTopLeft(inLegend(text)).dy;
      expect(y('Kim'), lessThan(y('Sam')));
      expect(y('Sam'), lessThan(y('Others')));
      expect(y('Others'), lessThan(y('No linked buddy')));
    });

    testWidgets('notes buddies only in text and off the map, and the switch '
        'repeats them when nothing is drawn', (tester) async {
      await pump(
        tester,
        buddies: data({'a': kimAndSam}, textOnly: 2, offMap: 1),
      );
      const text = '2 dives name a buddy only in text';
      const off = '1 dive with a buddy has no site on the map';
      expect(inLegend(text), findsOneWidget);
      expect(inLegend(off), findsOneWidget);
      expect(find.byKey(notes), findsNothing);

      await pump(tester, sites: const [], buddies: data(const {}, offMap: 1));
      expect(inLegend(off), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(notes), matching: find.text(off)),
        findsOneWidget,
      );
    });

    testWidgets('says None in this view with nothing at all', (tester) async {
      await pump(tester, sites: const [], buddies: data(const {}));
      expect(inLegend('None in this view'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(notes),
          matching: find.text('None in this view'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('offers Retry when the read fails', (tester) async {
      var broken = true;
      await pumpMapLayer(
        tester,
        layer,
        overrides: [
          ...ringOverrides(sites: [ringSite('a')], on: {kBuddiesLayerId}),
          mapBuddiesProvider.overrideWith((ref) async {
            if (broken) throw StateError('no');
            return data(const {});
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
      broken = false;
      await settleMap(tester);
      expect(inLegend("Couldn't load this layer"), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await settleMap(tester);
      expect(find.text('Retry'), findsNothing);
      expect(inLegend('None in this view'), findsOneWidget);
    });
  });

  group('the card', () {
    const open = InsightsMapSelection(kBuddiesLayerId, 'a');

    testWidgets('lists buddies, others and dives with no buddy', (
      tester,
    ) async {
      await pump(tester, buddies: data({'a': kimAndSam}), open: open);
      expect(inCard('120 dives'), findsOneWidget);
      expect(inCard('Kim: 60 dives'), findsOneWidget);
      expect(inCard('Sam: 30 dives'), findsOneWidget);
      expect(inCard('Others: 4 dives'), findsOneWidget);
      expect(inCard('26 dives with no linked buddy'), findsOneWidget);
    });

    testWidgets('scrolls past five buddies rather than covering the map', (
      tester,
    ) async {
      await pump(
        tester,
        buddies: data({
          'a': MapBuddySite(
            byBuddy: {for (var i = 0; i < 40; i++) 'Buddy $i': 100 - i},
            dives: 100,
          ),
        }),
        open: open,
      );
      expect(tester.getSize(find.byType(MapRecordCard)).height, lessThan(320));
      expect(inCard('Buddy 39: 61 dives'), findsNothing);
      await tester.dragUntilVisible(
        inCard('Buddy 39: 61 dives'),
        find.descendant(
          of: find.byType(MapRecordCard),
          matching: find.byType(ListView),
        ),
        const Offset(0, -200),
      );
      expect(inCard('Buddy 39: 61 dives'), findsOneWidget);
    });

    testWidgets('gives the share of a picked buddy', (tester) async {
      await pump(
        tester,
        buddies: data({'a': kimAndSam}),
        picked: 'Sam',
        open: open,
      );
      expect(inCard('30 of 120 dives with Sam'), findsOneWidget);
      expect(inCard('Kim'), findsNothing);
    });

    testWidgets("adds a merged mark's sites", (tester) async {
      await pump(
        tester,
        sites: [ringSite('a'), ringSite('b')],
        buddies: data({
          'a': const MapBuddySite(byBuddy: {'Kim': 2}, dives: 2),
          'b': const MapBuddySite(byBuddy: {'Kim': 3}, noBuddy: 1, dives: 4),
        }),
        open: InsightsMapSelection.group(kBuddiesLayerId, const ['a', 'b']),
      );
      expect(inCard('2 sites'), findsOneWidget);
      expect(inCard('6 dives'), findsOneWidget);
      expect(inCard('Kim: 5 dives'), findsOneWidget);
    });

    testWidgets("of a merged mark gives the picked buddy's share of all its "
        "sites' dives, as the ring does", (tester) async {
      await pump(
        tester,
        sites: [ringSite('a'), ringSite('b')],
        buddies: data({
          'a': const MapBuddySite(byBuddy: {'Kim': 2}, noBuddy: 2, dives: 4),
          'b': const MapBuddySite(noBuddy: 6, dives: 6),
        }),
        picked: 'Kim',
        open: InsightsMapSelection.group(kBuddiesLayerId, const ['a', 'b']),
      );
      expect(ring(tester)!.share, 0.2);
      expect(inCard('2 sites'), findsOneWidget);
      expect(inCard('2 of 10 dives with Kim'), findsOneWidget);
    });

    testWidgets('closes when the filter removes the picked buddy, and the '
        'ring is split again', (tester) async {
      var held = data({'a': kimAndSam});
      final container = await pumpMapLayer(
        tester,
        layer,
        overrides: [
          ...ringOverrides(
            sites: [
              ringSite('a'),
              ringSite('b', at: away),
            ],
            on: {kBuddiesLayerId},
          ),
          mapBuddiesProvider.overrideWith((ref) async => held),
        ],
      );
      container.read(mapBuddyChoiceProvider.notifier).state = 'Sam';
      container.read(selectedMapItemProvider.notifier).state = open;
      await settleMap(tester);
      expect(inCard('30 of 120 dives with Sam'), findsOneWidget);

      held = data({
        'b': const MapBuddySite(byBuddy: {'Kim': 1}, dives: 1),
      });
      container.invalidate(mapBuddiesProvider);
      await settleMap(tester);
      await settleMap(tester);
      expect(find.byType(MapRecordCard), findsNothing);
      expect(container.read(selectedMapItemProvider), isNull);
      expect(ring(tester, ringMarkOf('b'))!.arcs, isNotNull);
      expect(
        find.descendant(
          of: find.byKey(picker),
          matching: find.text('All buddies'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('closes for a site the picked buddy never dived', (
      tester,
    ) async {
      final container = await pump(
        tester,
        sites: [
          ringSite('a'),
          ringSite('b', at: away),
        ],
        buddies: data({
          'a': kimAndSam,
          'b': const MapBuddySite(noBuddy: 1, dives: 1),
        }),
        picked: 'Sam',
        open: const InsightsMapSelection(kBuddiesLayerId, 'b'),
      );
      expect(container.read(selectedMapItemProvider), isNull);
    });

    testWidgets('fits a narrow phone with a long buddy name and large text', (
      tester,
    ) async {
      await pump(
        tester,
        buddies: data(
          {'a': kimAndSam},
          labels: {
            'Kim':
                'Maximiliana Alexandrovna Featherstonehaugh-Cholmondeley '
                '(Port Douglas)',
          },
        ),
        open: open,
        size: const Size(360, 1800),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('View dives', () {
    late String site;
    late String withKim;
    late String alone;
    late String kim;

    Future<void> dives(WidgetTester tester) => tester.runAsync(() async {
      final seed = MapTestSeed(db);
      site = await seed.site();
      kim = await seed.buddy('Kim');
      withKim = await seed.dive(siteId: site);
      alone = await seed.dive(siteId: site);
      await seed.diveBuddy(withKim, kim);
    });

    for (final one in [false, true]) {
      testWidgets(
        one
            ? "opens the picked buddy's dives"
            : 'opens the '
                  "site's dives",
        (tester) async {
          await dives(tester);
          final opened = await openedFromCard(
            tester,
            layer,
            InsightsMapSelection(kBuddiesLayerId, site),
            overrides: [
              ...ringOverrides(
                sites: [ringSite(site)],
                on: {kBuddiesLayerId},
                buddies: data({
                  site: MapBuddySite(byBuddy: {kim: 1}, noBuddy: 1, dives: 2),
                }),
              ),
              if (one) mapBuddyChoiceProvider.overrideWith((ref) => kim),
            ],
          );
          expect(opened, one ? [withKim] : [alone, withKim]);
        },
      );
    }
  });

  testWidgets('frame points follow the picked buddy', (tester) async {
    List<Object> overrides(String? picked) => [
      siteMapAggregatesProvider.overrideWith(
        (ref) async => [ringSite('a'), ringSite('b', at: away)],
      ),
      mapBuddiesShownProvider.overrideWithValue(
        AsyncData(
          data({
            'a': const MapBuddySite(noBuddy: 1, dives: 1),
            'b': const MapBuddySite(byBuddy: {'Kim': 1}, dives: 1),
          }),
        ),
      ),
      mapBuddyPickedProvider.overrideWithValue(picked),
    ];
    expect(await readFramePoints(tester, layer, overrides: overrides(null)), [
      kRingHome,
      away,
    ]);
    expect(await readFramePoints(tester, layer, overrides: overrides('Kim')), [
      away,
    ]);
  });
}
