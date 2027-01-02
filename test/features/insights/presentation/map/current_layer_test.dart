import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/domain/map/map_arrow_records.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/current_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_arrow_painters.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_layer.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_arrow_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';

import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';
import 'map_layer_harness.dart';
import 'site_anchored_fixtures.dart';

void main() {
  late AppDatabase db;
  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = CurrentLayer();
  const open = InsightsMapSelection(kCurrentLayerId, 'a');
  const points = 'Arrows point the way the water flows';
  const notes = ValueKey('insights_map_currentNotes');

  MapHeadingTally heading(int dives, [CurrentStrength? strength]) =>
      MapHeadingTally(dives: dives, strengths: {?strength: dives});

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Map<String, MapArrowTally> bySite, {
    List<SiteMapAggregate>? sites,
    MapArrowTally offMap = const MapArrowTally(),
    InsightsMapSelection? selection,
    Size size = const Size(900, 1400),
    double textScale = 1,
    double zoom = 11,
  }) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: sites ?? [for (final id in bySite.keys) ringSite(id)],
        on: {kCurrentLayerId},
        currents: MapArrows(diverId: null, bySite: bySite, offMap: offMap),
      ),
      size: size,
      textScale: textScale,
      zoom: zoom,
    );
    if (selection != null) {
      container.read(selectedMapItemProvider.notifier).state = selection;
      await settleMap(tester);
    }
    return container;
  }

  ArrowsPart arrows(WidgetTester tester) =>
      partsOf(tester).whereType<ArrowsPart>().single;
  Finder inLegend(String text) => find.descendant(
    of: find.byType(MapLegendBlock),
    matching: find.text(text),
  );
  Finder inNotes(String text) =>
      find.descendant(of: find.byKey(notes), matching: find.text(text));
  Finder inCard(String text) => find.descendant(
    of: find.byType(MapRecordCard),
    matching: find.textContaining(text),
  );

  group('the mark', () {
    testWidgets('is an arrow at the most common heading, the way the water '
        'flows', (tester) async {
      await pump(tester, {
        'a': MapArrowTally(
          headings: {
            CurrentDirection.northEast: heading(9),
            CurrentDirection.west: heading(1),
          },
        ),
      });
      expect(arrows(tester).arrows, [(bearing: 45.0, step: 0)]);
      expect(arrows(tester).style, SiteArrowStyle.current);
      expect(arrows(tester).color, MapDataColors.current);
    });

    testWidgets('has a second arrow for a quarter of the dives', (
      tester,
    ) async {
      await pump(tester, {
        'a': MapArrowTally(
          headings: {
            CurrentDirection.northEast: heading(3),
            CurrentDirection.west: heading(1),
          },
        ),
      });
      expect([for (final a in arrows(tester).arrows) a.bearing], [45.0, 270.0]);
    });

    testWidgets('thickens with the typical strength', (tester) async {
      await pump(tester, {
        'a': MapArrowTally(
          headings: {
            CurrentDirection.north: heading(4, CurrentStrength.strong),
            CurrentDirection.east: heading(3, CurrentStrength.moderate),
          },
        ),
      });
      expect([for (final a in arrows(tester).arrows) a.step], [2, 1]);
    });

    testWidgets('is round where nothing recorded has a heading', (
      tester,
    ) async {
      final container = await pump(tester, {
        'a': const MapArrowTally(none: 2, variable: 1),
      });
      final mark = partsOf(tester).whereType<RoundMarkPart>().single;
      // And it still opens the site's card.
      await tester.tapAt(tester.getCenter(ringMarks) + mark.centreFrom(0));
      await settleMap(tester);
      expect(container.read(selectedMapItemProvider), open);
    });

    testWidgets('is not there where nothing was recorded', (tester) async {
      await pump(tester, {'a': const MapArrowTally(notRecorded: 7)});
      expect(partsOf(tester), isEmpty);
    });

    testWidgets("adds a merged mark's headings", (tester) async {
      await pump(tester, {
        'a': MapArrowTally(headings: {CurrentDirection.south: heading(4)}),
        'b': MapArrowTally(headings: {CurrentDirection.north: heading(4)}),
      });
      expect(ringMarks, findsOneWidget);
      expect([for (final a in arrows(tester).arrows) a.bearing], [0.0, 180.0]);
    });
  });

  for (final first in [true, false]) {
    testWidgets('an arrow reaching towards merged sites with nothing recorded '
        'still opens its card (${first ? 'under' : 'over'} them)', (
      tester,
    ) async {
      const east = LatLng(12.1, -68.2455);
      final near = ringSite('near', at: east, dives: 1);
      final quiet = [
        ringSite('a', dives: 90),
        ringSite('b', at: const LatLng(12.1005, -68.28), dives: 90),
      ];
      final container = await pumpMapLayer(
        tester,
        const SitesLayer(),
        overrides: ringOverrides(
          sites: first ? [near, ...quiet] : [...quiet, near],
          on: {'sites', kCurrentLayerId},
          currents: MapArrows(
            diverId: null,
            bySite: {
              'a': const MapArrowTally(notRecorded: 90),
              'b': const MapArrowTally(notRecorded: 90),
              'near': MapArrowTally(
                headings: {CurrentDirection.west: heading(1)},
              ),
            },
          ),
        ),
        alsoDrawn: const [layer],
      );
      final mark = ringMarkOf('near');
      final start = tester.widget<SiteAnchoredMark>(mark).bands.arrowStart;
      await tester.tapAt(
        tester.getCenter(mark) + Offset(-start - 2, kSiteArrowLane),
      );
      await settleMap(tester);
      expect(
        container.read(selectedMapItemProvider),
        const InsightsMapSelection(kCurrentLayerId, 'near'),
      );
    });
  }

  group('the legend', () {
    testWidgets('says which way an arrow points, and the switch repeats it', (
      tester,
    ) async {
      await pump(tester, {
        'a': MapArrowTally(headings: {CurrentDirection.south: heading(4)}),
      });
      expect(inLegend(points), findsOneWidget);
      for (final text in [
        'Light',
        'Moderate',
        'Strong',
        'No single direction',
        'Up to two directions per site. Tap an arrow for all of them.',
      ]) {
        expect(inLegend(text), findsOneWidget, reason: text);
      }
      expect(inNotes(points), findsOneWidget);
    });

    testWidgets('counts what was not recorded and what is off the map', (
      tester,
    ) async {
      await pump(tester, {
        'a': MapArrowTally(
          headings: {CurrentDirection.south: heading(4)},
          notRecorded: 2,
        ),
      }, offMap: const MapArrowTally(none: 1, notRecorded: 1));
      expect(
        inLegend('3 dives in this view have no current recorded'),
        findsOneWidget,
      );
      const off = "Current on 1 dive with no site on the map isn't drawn";
      expect(inLegend(off), findsOneWidget);
      // A layer that draws needs no excuse at its switch.
      expect(inNotes(off), findsNothing);
    });

    testWidgets('and the switch say why nothing is drawn', (tester) async {
      await pump(tester, {'a': const MapArrowTally(notRecorded: 2)});
      const why = '2 dives in this view have no current recorded';
      expect(inLegend(why), findsOneWidget);
      expect(inNotes(why), findsOneWidget);
      expect(inNotes(points), findsOneWidget);
    });

    testWidgets('and the switch say None in this view with no dives', (
      tester,
    ) async {
      await pump(tester, const {}, sites: const []);
      expect(inLegend('None in this view'), findsOneWidget);
      expect(inNotes('None in this view'), findsOneWidget);
      expect(inLegend(points), findsOneWidget);
    });

    testWidgets('offers Retry when the read fails', (tester) async {
      var broken = true;
      await pumpMapLayer(
        tester,
        layer,
        overrides: [
          ...ringOverrides(sites: [ringSite('a')], on: {kCurrentLayerId}),
          mapCurrentsProvider.overrideWith((ref) async {
            if (broken) throw StateError('no');
            return const MapArrows(
              diverId: null,
              bySite: {'a': MapArrowTally(none: 1)},
            );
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
      expect(partsOf(tester), isEmpty);
      await tester.tap(find.text('Retry'));
      await settleMap(tester);
      expect(find.text('Retry'), findsNothing);
      expect(partsOf(tester).whereType<RoundMarkPart>(), hasLength(1));
    });
  });

  group('the card', () {
    final full = MapArrowTally(
      headings: {
        CurrentDirection.west: heading(10),
        CurrentDirection.northEast: heading(40, CurrentStrength.moderate),
      },
      none: 20,
      variable: 3,
      magnitudeOnly: 2,
      notRecorded: 45,
    );

    testWidgets('lists headings with their strength, then the rest', (
      tester,
    ) async {
      await pump(tester, {'a': full}, selection: open);
      expect(inCard('Current recorded on 75 of 120 dives'), findsOneWidget);
      final rows = [
        'North-East: 40 dives, mostly moderate',
        'West: 10 dives, strength not recorded',
        'None: 20 dives',
        'Variable: 3 dives',
        'Strength only: 2 dives',
      ];
      double? above;
      for (final row in rows) {
        expect(inCard(row), findsOneWidget, reason: row);
        final y = tester.getTopLeft(inCard(row)).dy;
        if (above != null) expect(y, greaterThan(above), reason: row);
        above = y;
      }
      expect(find.text('Open site'), findsOneWidget);
    });

    testWidgets('names each strength a heading mostly had', (tester) async {
      await pump(tester, {
        'a': MapArrowTally(
          headings: {
            CurrentDirection.north: heading(5, CurrentStrength.light),
            CurrentDirection.south: heading(4, CurrentStrength.strong),
          },
        ),
      }, selection: open);
      expect(inCard('North: 5 dives, mostly light'), findsOneWidget);
      expect(inCard('South: 4 dives, mostly strong'), findsOneWidget);
    });

    testWidgets('says on how many dives the strength was recorded, when not '
        'on all', (tester) async {
      await pump(tester, {
        'a': const MapArrowTally(
          headings: {
            CurrentDirection.north: MapHeadingTally(
              dives: 10,
              strengths: {CurrentStrength.strong: 1},
            ),
          },
        ),
      }, selection: open);
      expect(
        inCard('North: 10 dives, mostly strong (strength recorded on 1)'),
        findsOneWidget,
      );
    });

    testWidgets('opens its site', (tester) async {
      await pumpRoutedCard(
        tester,
        layer,
        open,
        overrides: ringOverrides(
          sites: [ringSite('a'), ringSite('b')],
          on: {kCurrentLayerId},
          currents: MapArrows(diverId: null, bySite: {'a': full}),
        ),
      );
      await tester.tap(find.text('Open site'));
      await settleMap(tester);
      expect(find.text('page of a'), findsOneWidget);
    });

    testWidgets('fits a narrow phone with large text', (tester) async {
      await pump(
        tester,
        {'a': full},
        selection: open,
        size: const Size(360, 2200),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('closes for a site with nothing recorded', (tester) async {
      final container = await pump(tester, {
        'a': const MapArrowTally(notRecorded: 2),
      }, selection: open);
      expect(container.read(selectedMapItemProvider), isNull);
    });

    testWidgets('of a merged mark closes once none of its sites has a '
        'reading', (tester) async {
      final container = await pump(
        tester,
        const {
          'a': MapArrowTally(notRecorded: 2),
          'b': MapArrowTally(notRecorded: 3),
        },
        selection: InsightsMapSelection.group(kCurrentLayerId, const [
          'a',
          'b',
        ]),
      );
      expect(container.read(selectedMapItemProvider), isNull);
    });

    testWidgets('opens the dives with a reading', (tester) async {
      late String site;
      late String logged;
      await tester.runAsync(() async {
        final seed = MapTestSeed(db);
        site = await seed.site();
        logged = await seed.dive(siteId: site, currentDirection: 'east');
        await seed.dive(siteId: site);
      });
      expect(
        await openedFromCard(
          tester,
          layer,
          InsightsMapSelection(kCurrentLayerId, site),
          overrides: ringOverrides(
            sites: [ringSite(site)],
            on: {kCurrentLayerId},
            currents: MapArrows(
              diverId: null,
              bySite: {
                site: MapArrowTally(
                  headings: {CurrentDirection.east: heading(1)},
                  notRecorded: 1,
                ),
              },
            ),
          ),
        ),
        [logged],
      );
    });
  });

  testWidgets('frame points are the sites with a mark', (tester) async {
    const away = LatLng(12.6, -68.9);
    expect(
      await readFramePoints(
        tester,
        layer,
        overrides: [
          siteMapAggregatesProvider.overrideWith(
            (ref) async => [ringSite('a'), ringSite('b', at: away)],
          ),
          mapCurrentsShownProvider.overrideWithValue(
            const AsyncData(
              MapArrows(
                diverId: null,
                bySite: {
                  'a': MapArrowTally(notRecorded: 1),
                  'b': MapArrowTally(none: 1),
                },
              ),
            ),
          ),
        ],
      ),
      [away],
    );
  });
}
