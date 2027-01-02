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
}
