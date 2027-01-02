import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/insights/domain/map/map_arrow_records.dart';

void main() {
  const none = (kind: MapReadingKind.none, point: null);
  const variable = (kind: MapReadingKind.variable, point: null);
  const magnitudeOnly = (kind: MapReadingKind.magnitudeOnly, point: null);
  const notRecorded = (kind: MapReadingKind.notRecorded, point: null);

  MapArrowTally headings(Map<CurrentDirection, int> dives) => MapArrowTally(
    headings: {
      for (final MapEntry(:key, :value) in dives.entries)
        key: MapHeadingTally(dives: value),
    },
  );

  group('readings', () {
    test('each current reading', () {
      expect(classifyCurrent('northEast', 'moderate'), (
        kind: MapReadingKind.heading,
        point: CurrentDirection.northEast,
      ));
      expect(classifyCurrent('none', null), none);
      expect(classifyCurrent(null, 'none'), none);
      expect(classifyCurrent('variable', 'strong'), variable);
      expect(classifyCurrent(null, 'light'), magnitudeOnly);
      expect(classifyCurrent(null, null), notRecorded);
    });

    test('a direction this build does not know is no heading', () {
      expect(classifyCurrent('upwelling', null), notRecorded);
      expect(classifyCurrent('NorthEast', null), notRecorded);
      expect(classifyWind('upwelling', hasSpeed: false), notRecorded);
    });

    test('an unknown direction with a strength is strength only', () {
      expect(classifyCurrent('upwelling', 'strong'), magnitudeOnly);
      expect(classifyWind('upwelling', hasSpeed: true), magnitudeOnly);
      expect(classifyCurrent(null, 'violent'), notRecorded);
    });

    test('each wind reading', () {
      expect(classifyWind('north', hasSpeed: false), (
        kind: MapReadingKind.heading,
        point: CurrentDirection.north,
      ));
      expect(classifyWind('none', hasSpeed: true), none);
      expect(classifyWind('variable', hasSpeed: true), variable);
      expect(classifyWind(null, hasSpeed: true), magnitudeOnly);
      expect(classifyWind(null, hasSpeed: false), notRecorded);
    });

    test('a wind speed of 0 is calm, whatever the direction', () {
      for (final direction in [
        'north',
        'variable',
        'none',
        'upwelling',
        null,
      ]) {
        expect(classifyWind(direction, hasSpeed: true, still: true), none);
      }
    });

    test('a wind row keeps its calm dives out of the heading and its mean', () {
      final tally =
          (MapArrowTallyBuilder()..addWind(
                'north',
                dives: 9,
                speedSum: 12,
                speedDives: 6,
                stillDives: 4,
              ))
              .build();
      final north = tally.headings[CurrentDirection.north]!;
      expect(north.dives, 5);
      expect(north.speedDives, 2);
      expect(meanSpeed(north), 6);
      expect(tally.none, 4);
      expect(tally.dives, 9);
    });

    test('a wind row splits speed only from not recorded', () {
      final tally =
          (MapArrowTallyBuilder()
                ..addWind(null, dives: 5, speedSum: 12, speedDives: 2))
              .build();
      expect(tally.magnitudeOnly, 2);
      expect(tally.notRecorded, 3);
      expect(tally.recorded, 2);
      expect(tally.dives, 5);
    });

    test('current rows of one heading add, strength by strength', () {
      final tally =
          (MapArrowTallyBuilder()
                ..addCurrent('east', 'light', 2)
                ..addCurrent('east', 'strong', 1)
                ..addCurrent('east', null, 4)
                ..addCurrent('east', 'none', 1)
                ..addCurrent('none', null, 3))
              .build();
      final east = tally.headings[CurrentDirection.east]!;
      expect(east.dives, 8);
      expect(east.strengths, {
        CurrentStrength.light: 2,
        CurrentStrength.strong: 1,
      });
      expect(tally.none, 3);
      expect(tally.recorded, 11);
    });
  });

  group('arrows', () {
    test('one heading draws one arrow', () {
      expect(arrowHeadings(headings({CurrentDirection.west: 1})), [
        CurrentDirection.west,
      ]);
      expect(arrowHeadings(const MapArrowTally(variable: 4)), isEmpty);
    });

    test('the second arrow needs a quarter of the dives with a heading', () {
      expect(
        arrowHeadings(
          headings({CurrentDirection.east: 10, CurrentDirection.north: 30}),
        ),
        [CurrentDirection.north, CurrentDirection.east],
      );
      expect(
        arrowHeadings(
          headings({CurrentDirection.east: 10, CurrentDirection.north: 31}),
        ),
        [CurrentDirection.north],
      );
    });

    test('a tie goes clockwise from north', () {
      expect(
        arrowHeadings(
          headings({CurrentDirection.south: 5, CurrentDirection.northEast: 5}),
        ),
        [CurrentDirection.northEast, CurrentDirection.south],
      );
      expect(
        arrowHeadings(
          headings({
            CurrentDirection.west: 2,
            CurrentDirection.east: 2,
            CurrentDirection.north: 2,
          }),
        ),
        [CurrentDirection.north, CurrentDirection.east],
      );
    });

    test('merged sites keep both headings', () {
      final merged = MapArrowTally.combine([
        headings({CurrentDirection.south: 4}),
        headings({CurrentDirection.north: 4}),
      ]);
      expect(arrowHeadings(merged), [
        CurrentDirection.north,
        CurrentDirection.south,
      ]);
      expect(merged.headings[CurrentDirection.north]!.dives, 4);
      expect(merged.headings[CurrentDirection.south]!.dives, 4);
    });

    test('the downwind turn', () {
      expect(downwindBearing(0), 180);
      expect(downwindBearing(270), 90);
      expect(downwindBearing(315), 135);
      expect(compassBearing(CurrentDirection.north), 0);
      expect(compassBearing(CurrentDirection.southWest), 225);
    });

    test('the round mark', () {
      const unsure = MapArrowTally(none: 2, variable: 1);
      expect(unsure.hasRoundMark, isTrue);
      expect(unsure.drawsMark, isTrue);
      final withHeading = MapArrowTally.combine([
        unsure,
        headings({CurrentDirection.east: 1}),
      ]);
      expect(withHeading.hasRoundMark, isFalse);
      expect(withHeading.drawsMark, isTrue);
      const silent = MapArrowTally(notRecorded: 9);
      expect(silent.hasRoundMark, isFalse);
      expect(silent.drawsMark, isFalse);
    });
  });

  group('thickness', () {
    test('typical strength ties go to the stronger', () {
      expect(
        typicalStrength(
          const MapHeadingTally(
            dives: 4,
            strengths: {CurrentStrength.light: 2, CurrentStrength.strong: 2},
          ),
        ),
        CurrentStrength.strong,
      );
      expect(typicalStrength(const MapHeadingTally(dives: 4)), isNull);
      expect(strengthStep(null), 0);
      expect(strengthStep(CurrentStrength.light), 0);
      expect(strengthStep(CurrentStrength.moderate), 1);
      expect(strengthStep(CurrentStrength.strong), 2);
    });

    test('mean speed over merged sites weighs by dives', () {
      final merged = MapArrowTally.combine(const [
        MapArrowTally(
          headings: {
            CurrentDirection.north: MapHeadingTally(
              dives: 2,
              speedSum: 10,
              speedDives: 2,
            ),
          },
        ),
        MapArrowTally(
          headings: {
            CurrentDirection.north: MapHeadingTally(
              dives: 4,
              speedSum: 50,
              speedDives: 3,
            ),
          },
        ),
      ]);
      final north = merged.headings[CurrentDirection.north]!;
      expect(north.dives, 6);
      expect(meanSpeed(north), 12.0);
      expect(meanSpeed(const MapHeadingTally(dives: 1)), isNull);
    });

    test('wind steps at the Beaufort bounds', () {
      expect(windStep(null), 0);
      expect(windStep(5.4), 0);
      expect(windStep(5.5), 1);
      expect(windStep(10.7), 1);
      expect(windStep(10.8), 2);
    });
  });

  test('what was not recorded adds up over the whole view, on the map or '
      'off it', () {
    const arrows = MapArrows(
      diverId: 'me',
      bySite: {
        'a': MapArrowTally(notRecorded: 3),
        'b': MapArrowTally(notRecorded: 4, none: 1),
      },
      offMap: MapArrowTally(notRecorded: 2, variable: 1),
    );
    expect(arrows.notRecorded, 9);
  });
}
