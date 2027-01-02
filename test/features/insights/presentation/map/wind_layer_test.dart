import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/domain/map/map_arrow_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/current_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_arrow_painters.dart';
import 'package:submersion/features/insights/presentation/map/layers/wind_layer.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_arrow_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';
import 'map_layer_harness.dart';
import 'site_anchored_fixtures.dart';

void main() {
  late AppDatabase db;
  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = WindLayer();

  MapHeadingTally blowing(int dives, double speed) =>
      MapHeadingTally(dives: dives, speedSum: dives * speed, speedDives: dives);

  Future<void> pump(
    WidgetTester tester,
    MapArrowTally tally, {
    bool open = false,
    MapArrowTally offMap = const MapArrowTally(),
    AppSettings settings = const AppSettings(),
  }) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [ringSite('a')],
        on: {kWindLayerId},
        winds: MapArrows(diverId: null, bySite: {'a': tally}, offMap: offMap),
      ),
      size: const Size(900, 1400),
      settings: settings,
    );
    if (open) {
      container.read(selectedMapItemProvider.notifier).state =
          const InsightsMapSelection(kWindLayerId, 'a');
      await settleMap(tester);
    }
  }

  Finder inLegend(String text) => find.descendant(
    of: find.byType(MapLegendBlock),
    matching: find.text(text),
  );
  Finder inCard(String text) => find.descendant(
    of: find.byType(MapRecordCard),
    matching: find.textContaining(text),
  );

  testWidgets('a north wind draws an arrow pointing south', (tester) async {
    await pump(
      tester,
      MapArrowTally(headings: {CurrentDirection.north: blowing(3, 4)}),
    );
    final part = partsOf(tester).whereType<ArrowsPart>().single;
    expect(part.arrows, [(bearing: 180.0, step: 0)]);
    expect(part.style, SiteArrowStyle.wind);
    expect(part.color, MapDataColors.wind);
    const points =
        'Arrows point the way the wind blows. A north wind points south.';
    expect(inLegend(points), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('insights_map_windNotes')),
        matching: find.text(points),
      ),
      findsOneWidget,
    );
  });

  testWidgets('thickness steps with the mean speed', (tester) async {
    await pump(
      tester,
      MapArrowTally(
        headings: {
          CurrentDirection.north: blowing(5, 12),
          CurrentDirection.east: blowing(4, 6),
        },
      ),
    );
    final part = partsOf(tester).whereType<ArrowsPart>().single;
    expect([for (final a in part.arrows) a.step], [2, 1]);
  });

  test('a wind logged at a bound the legend names is as thick as the legend '
      'says', () {
    // Whole numbers in the diver's unit, and the bounds themselves in m/s.
    for (final (speed, step) in [
      (19 / 3.6, 0),
      (20 / 3.6, 1),
      (38 / 3.6, 1),
      (39 / 3.6, 2),
      (10 / 1.94384, 0),
      (11 / 1.94384, 1),
      (20 / 1.94384, 1),
      (21 / 1.94384, 2),
      (5.5, 1),
      (10.8, 2),
    ]) {
      expect(windStep(speed), step, reason: '$speed m/s');
    }
  });

  testWidgets("the legend gives the bounds in the diver's unit", (
    tester,
  ) async {
    final tally = MapArrowTally(
      headings: {CurrentDirection.north: blowing(3, 4)},
    );
    await pump(tester, tally);
    expect(inLegend('Below 20 km/h'), findsOneWidget);
    expect(inLegend('20 km/h to below 39 km/h'), findsOneWidget);
    expect(inLegend('39 km/h or more'), findsOneWidget);

    await pump(
      tester,
      tally,
      settings: const AppSettings(depthUnit: DepthUnit.feet),
    );
    expect(inLegend('Below 20 km/h'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(MapLegendBlock),
        matching: find.textContaining('Below 11 '),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the legend counts what was not recorded and what is off the '
      'map', (tester) async {
    await pump(
      tester,
      MapArrowTally(
        headings: {CurrentDirection.north: blowing(3, 4)},
        notRecorded: 2,
      ),
      offMap: const MapArrowTally(none: 1),
    );
    expect(
      inLegend('2 dives in this view have no wind recorded'),
      findsOneWidget,
    );
    expect(
      inLegend("Wind on 1 dive with no site on the map isn't drawn"),
      findsOneWidget,
    );
  });

  testWidgets('a legend arrow repaints only for another thickness', (
    tester,
  ) async {
    await pump(
      tester,
      MapArrowTally(headings: {CurrentDirection.north: blowing(3, 4)}),
    );
    // The arrow that says which way one points, then light, middle, strong
    // and the round mark. The first is drawn at the middle thickness.
    final painters = [
      for (final paint in tester.widgetList<CustomPaint>(
        find.descendant(
          of: find.byType(MapLegendBlock),
          matching: find.byType(CustomPaint),
        ),
      ))
        ?paint.painter,
    ];
    expect(painters, hasLength(5));
    final [points, light, middle, _, round] = painters;
    expect(middle.shouldRepaint(points), isFalse);
    expect(middle.shouldRepaint(light), isTrue);
    expect(middle.shouldRepaint(round), isTrue);
  });

  testWidgets('the card names a wind by where it comes from, then the rest', (
    tester,
  ) async {
    await pump(
      tester,
      MapArrowTally(
        headings: {
          CurrentDirection.north: blowing(31, 4),
          CurrentDirection.east: const MapHeadingTally(dives: 2),
        },
        none: 5,
        variable: 1,
        magnitudeOnly: 3,
        notRecorded: 8,
      ),
      open: true,
    );
    expect(inCard('Wind recorded on 42 of 50 dives'), findsOneWidget);
    expect(inCard('North: 31 dives, 14 km/h on average'), findsOneWidget);
    expect(inCard('East: 2 dives, speed not recorded'), findsOneWidget);
    expect(inCard('Calm: 5 dives'), findsOneWidget);
    expect(inCard('Variable: 1 dive'), findsOneWidget);
    expect(inCard('Speed only: 3 dives'), findsOneWidget);
  });

  testWidgets('the card says on how many dives the speed was recorded, when '
      'not on all', (tester) async {
    await pump(
      tester,
      const MapArrowTally(
        headings: {
          CurrentDirection.north: MapHeadingTally(
            dives: 10,
            speedSum: 4,
            speedDives: 1,
          ),
        },
      ),
      open: true,
    );
    expect(
      inCard('North: 10 dives, 14 km/h on average (speed recorded on 1)'),
      findsOneWidget,
    );
  });

  testWidgets("a merged mark's card adds up its sites", (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [ringSite('a'), ringSite('b')],
        on: {kWindLayerId},
        winds: MapArrows(
          diverId: null,
          bySite: {
            'a': MapArrowTally(
              headings: {CurrentDirection.north: blowing(3, 4)},
            ),
            'b': MapArrowTally(
              headings: {CurrentDirection.north: blowing(1, 8)},
              notRecorded: 2,
            ),
          },
        ),
      ),
      size: const Size(900, 1400),
    );
    container.read(selectedMapItemProvider.notifier).state =
        InsightsMapSelection.group(kWindLayerId, const ['a', 'b']);
    await settleMap(tester);
    expect(inCard('2 sites'), findsOneWidget);
    expect(inCard('Wind recorded on 4 of 6 dives'), findsOneWidget);
    // (3 x 4 + 8) / 4 = 5 m/s.
    expect(inCard('North: 4 dives, 18 km/h on average'), findsOneWidget);
  });

  testWidgets('Retry reads the wind again', (tester) async {
    var broken = true;
    await pumpMapLayer(
      tester,
      layer,
      overrides: [
        ...ringOverrides(sites: [ringSite('a')], on: {kWindLayerId}),
        mapWindsProvider.overrideWith((ref) async {
          if (broken) throw StateError('no');
          return const MapArrows(
            diverId: null,
            bySite: {'a': MapArrowTally(none: 1)},
          );
        }),
      ],
    );
    expect(inLegend("Couldn't load this layer"), findsOneWidget);
    broken = false;
    await settleMap(tester);
    expect(partsOf(tester), isEmpty);
    await tester.tap(find.text('Retry'));
    await settleMap(tester);
    expect(find.text('Retry'), findsNothing);
    expect(partsOf(tester).whereType<RoundMarkPart>(), hasLength(1));
  });

  testWidgets('with Current also on, one mark carries both, in separate '
      'lanes', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [ringSite('a')],
        on: {kCurrentLayerId, kWindLayerId},
        // Water and wind both going south.
        currents: const MapArrows(
          diverId: null,
          bySite: {
            'a': MapArrowTally(
              headings: {CurrentDirection.south: MapHeadingTally(dives: 1)},
            ),
          },
        ),
        winds: const MapArrows(
          diverId: null,
          bySite: {
            'a': MapArrowTally(
              headings: {CurrentDirection.north: MapHeadingTally(dives: 1)},
            ),
          },
        ),
      ),
      alsoDrawn: const [CurrentLayer()],
    );
    expect(ringMarks, findsOneWidget);
    final [current, wind] = partsOf(tester).whereType<ArrowsPart>().toList();
    expect(current.arrows.single.bearing, wind.arrows.single.bearing);
    // Going south, left is east on the screen.
    final down = current.start + kSiteArrowLength / 2;
    for (final (x, id) in [
      (kSiteArrowLane, kCurrentLayerId),
      (-kSiteArrowLane, kWindLayerId),
    ]) {
      await tester.tapAt(tester.getCenter(ringMarks) + Offset(x, down));
      await settleMap(tester);
      expect(
        container.read(selectedMapItemProvider),
        InsightsMapSelection(id, 'a'),
      );
    }
  });

  testWidgets('View dives opens the dives with a reading', (tester) async {
    late String site;
    late String logged;
    await tester.runAsync(() async {
      final seed = MapTestSeed(db);
      site = await seed.site();
      logged = await seed.dive(siteId: site, windSpeed: 3);
      await seed.dive(siteId: site);
    });
    expect(
      await openedFromCard(
        tester,
        layer,
        InsightsMapSelection(kWindLayerId, site),
        overrides: ringOverrides(
          sites: [ringSite(site)],
          on: {kWindLayerId},
          winds: MapArrows(
            diverId: null,
            bySite: {
              site: const MapArrowTally(magnitudeOnly: 1, notRecorded: 1),
            },
          ),
        ),
      ),
      [logged],
    );
  });
}
