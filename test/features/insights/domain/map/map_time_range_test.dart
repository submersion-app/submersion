import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';

DateTime day(int y, int m, int d) => DateTime.utc(y, m, d);

void main() {
  group('narrowFilter', () {
    (int, int, int)? ymd(DateTime? d) =>
        d == null ? null : (d.year, d.month, d.day);

    test('a null range returns the same filter', () {
      const filter = DiveFilterState(tagIds: ['t']);
      expect(identical(narrowFilter(filter, null), filter), isTrue);
    });

    test('a range sets both dates on a filter with none', () {
      final narrowed = narrowFilter(
        const DiveFilterState(),
        MapTimeRange(day(2019, 3, 1), day(2019, 8, 31)),
      );
      expect(ymd(narrowed.startDate), (2019, 3, 1));
      expect(ymd(narrowed.endDate), (2019, 8, 31));
    });

    test("a range is cut by the filter's own dates, read as calendar days", () {
      // The filter sheet builds local dates, with whatever time they carry.
      final filter = DiveFilterState(
        startDate: DateTime(2019, 6, 1, 23),
        endDate: DateTime(2020, 12, 31),
      );
      final narrowed = narrowFilter(
        filter,
        MapTimeRange(day(2019, 1, 1), day(2019, 12, 31)),
      );
      expect(ymd(narrowed.startDate), (2019, 6, 1));
      expect(ymd(narrowed.endDate), (2019, 12, 31));
    });

    test('a range keeps every other axis', () {
      final filter = DiveFilterState(
        tagIds: const ['t'],
        query: TextNode(const ['reef']),
      );
      final narrowed = narrowFilter(
        filter,
        MapTimeRange(day(2019, 1, 1), day(2019, 12, 31)),
      );
      expect(narrowed.tagIds, ['t']);
      expect(narrowed.query, TextNode(const ['reef']));
    });

    test("a range outside the filter's dates gives an empty span, not a "
        'wider one', () {
      final narrowed = narrowFilter(
        DiveFilterState(endDate: day(2018, 12, 31)),
        MapTimeRange(day(2019, 1, 1), day(2019, 12, 31)),
      );
      expect(ymd(narrowed.startDate), (2019, 1, 1));
      expect(ymd(narrowed.endDate), (2018, 12, 31));
    });
  });

  group('MapTimeTrack', () {
    /// One dive on each of [days].
    MapTimeTrack track(Iterable<DateTime> days) =>
        MapTimeTrack.of([for (final d in days) MapDiveDay(d, 1)]);

    test('no days is an empty track', () {
      final t = track(const []);
      expect(t.isEmpty, isTrue);
      expect(t.stepCount, 0);
      expect(t.totalDives, 0);
      expect(t.stepsOf(MapTimeRange(day(2019, 1, 1), day(2019, 2, 1))), isNull);
    });

    test('one day is one step, by day', () {
      final t = track([day(2024, 3, 1)]);
      expect(t.stepSize, MapTimeStepSize.day);
      expect(t.stepCount, 1);
      expect(t.firstDay, day(2024, 3, 1));
      expect(t.lastDay, day(2024, 3, 1));
    });

    test('three weeks step by day, the days without a dive included', () {
      final t = track([day(2024, 3, 1), day(2024, 3, 21)]);
      expect(t.stepSize, MapTimeStepSize.day);
      expect(t.stepCount, 21);
      expect(t.stepDives.first, 1);
      expect(t.stepDives[1], 0);
      expect(t.stepDives.last, 1);
    });

    test('two years step by month, from the first of the first month to the '
        'end of the last', () {
      final t = track([day(2023, 1, 15), day(2024, 12, 20)]);
      expect(t.stepSize, MapTimeStepSize.month);
      expect(t.stepCount, 24);
      expect(t.firstDay, day(2023, 1, 1));
      expect(t.lastDay, day(2024, 12, 31));
      // February of a leap year ends on the 29th.
      expect(t.stepEnd(13), day(2024, 2, 29));
    });

    test('thirty years step by quarter', () {
      final t = track([day(1996, 2, 10), day(2026, 1, 5)]);
      expect(t.stepSize, MapTimeStepSize.quarter);
      expect(t.stepCount, 121);
      expect(t.firstDay, day(1996, 1, 1));
      expect(t.lastDay, day(2026, 3, 31));
    });

    test('a longer log than quarters can hold steps by year', () {
      final t = track([day(1960, 5, 1), day(2026, 1, 5)]);
      expect(t.stepSize, MapTimeStepSize.year);
      expect(t.stepCount, 67);
      expect(t.lastDay, day(2026, 12, 31));
    });

    test('the step is the finest that gives at most 150 steps', () {
      final first = day(2024, 1, 1);
      MapTimeStepSize span(int days) =>
          track([first, first.add(Duration(days: days - 1))]).stepSize;
      expect(span(kMapTimeMaxSteps), MapTimeStepSize.day);
      expect(span(kMapTimeMaxSteps + 1), MapTimeStepSize.month);
    });

    test("a dive late on the last day of a month is inside that month's "
        'step', () {
      // The read gives the dive's own wall clock day.
      final t = MapTimeTrack.of([
        MapDiveDay(day(2024, 1, 31), 2),
        MapDiveDay(day(2024, 2, 1), 1),
        MapDiveDay(day(2024, 12, 1), 1),
      ]);
      expect(t.stepDives.take(2), [2, 1]);
    });

    test('a range becomes the steps it touches', () {
      final t = track([day(2023, 1, 15), day(2024, 12, 20)]);
      expect(t.stepsOf(MapTimeRange(day(2023, 3, 10), day(2023, 5, 2))), (
        first: 2,
        last: 4,
      ));
      // Cut to the track.
      expect(t.stepsOf(MapTimeRange(day(2001, 1, 1), day(2023, 5, 2))), (
        first: 0,
        last: 4,
      ));
    });

    test('the whole track, and a range outside it, are all time', () {
      final t = track([day(2023, 1, 15), day(2024, 12, 20)]);
      for (final range in [
        MapTimeRange(day(2023, 1, 1), day(2024, 12, 31)),
        MapTimeRange(day(2000, 1, 1), day(2030, 1, 1)),
        MapTimeRange(day(2000, 1, 1), day(2001, 1, 1)),
        MapTimeRange(day(2030, 1, 1), day(2031, 1, 1)),
        MapTimeRange(day(2024, 5, 1), day(2023, 5, 1)),
      ]) {
        expect(t.stepsOf(range), isNull, reason: '$range');
      }
      expect(t.stepsOf(null), isNull);
      expect(t.rangeOf(0, 23), isNull);
    });

    test('steps become the days they cover', () {
      final t = track([day(2023, 1, 15), day(2024, 12, 20)]);
      expect(t.rangeOf(1, 1), MapTimeRange(day(2023, 2, 1), day(2023, 2, 28)));
      expect(t.rangeOf(0, 2), MapTimeRange(day(2023, 1, 1), day(2023, 3, 31)));
      // Snapping is stable: a range's steps give it back.
      final range = t.rangeOf(3, 9);
      expect(t.rangeOf(3, 9), range);
      expect(t.stepsOf(range), (first: 3, last: 9));
    });

    test('dives are added up over steps', () {
      final t = MapTimeTrack.of([
        MapDiveDay(day(2023, 1, 1), 3),
        MapDiveDay(day(2023, 1, 20), 2),
        MapDiveDay(day(2023, 3, 1), 4),
        MapDiveDay(day(2024, 12, 1), 1),
      ]);
      expect(t.totalDives, 10);
      expect(t.divesIn(0, 0), 5);
      expect(t.divesIn(1, 1), 0);
      expect(t.divesIn(0, 2), 9);
      expect(t.divesIn(0, t.stepCount - 1), 10);
    });
  });
}
