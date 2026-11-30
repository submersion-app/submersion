import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dashboard/presentation/home_trend_rules.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

DistributionSegment _seg(String label, int count, double percentage) =>
    DistributionSegment(label: label, count: count, percentage: percentage);

void main() {
  group('homeCanCompare', () {
    test('needs at least 5 dives on each side', () {
      expect(homeMinDivesPerPeriod, 5);
      expect(homeCanCompare(4, 30), isFalse);
      expect(homeCanCompare(30, 4), isFalse);
      expect(homeCanCompare(5, 5), isTrue);
    });
  });

  group('homeRollingYear', () {
    test('ends at the start of tomorrow and spans 12 months', () {
      final y = homeRollingYear(DateTime(2026, 1, 3, 15));
      expect(y.start, DateTime(2025, 1, 4));
      expect(y.end, DateTime(2026, 1, 4));
    });

    test('shifts back a whole year', () {
      final y = homeRollingYear(DateTime(2026, 1, 3, 15), yearsBack: 1);
      expect(y.start, DateTime(2024, 1, 4));
      expect(y.end, DateTime(2025, 1, 4));
    });
  });

  group('homeBusiestMonth', () {
    test('is null with only one month of dives', () {
      expect(
        homeBusiestMonth(const [
          MonthCount(2026, 1, 0),
          MonthCount(2026, 2, 6),
          MonthCount(2026, 3, 0),
        ]),
        isNull,
      );
    });

    test('takes the most dives, the later month on a tie', () {
      final m = homeBusiestMonth(const [
        MonthCount(2026, 3, 6),
        MonthCount(2026, 5, 2),
        MonthCount(2026, 7, 6),
      ]);
      expect(m?.month, 7);
      expect(m?.count, 6);
    });
  });

  group('homeTopShareShift', () {
    final prior = [_seg('Air', 22, 72), _seg('Nitrox', 8, 28)];

    test('is null with fewer than 5 recent dives', () {
      expect(
        homeTopShareShift([_seg('Nitrox', 3, 75), _seg('Air', 1, 25)], prior),
        isNull,
      );
    });

    test('reports the top segment change in points', () {
      final shift = homeTopShareShift(
        [_seg('Air', 19, 63), _seg('Nitrox', 11, 37)],
        [_seg('Nitrox', 8, 28), _seg('Air', 22, 72)],
      );
      // Air leads the recent period: 63 against 72.
      expect(shift?.label, 'Air');
      expect(shift?.points, -9);
    });

    test('counts a label missing before as up from zero', () {
      final shift = homeTopShareShift([
        _seg('Trimix', 6, 60),
        _seg('Air', 4, 40),
      ], prior);
      expect(shift?.label, 'Trimix');
      expect(shift?.points, 60);
    });

    test('gates on dives, not gas uses, when dive counts are given', () {
      // Four dives each on air and nitrox: eight uses, but four dives.
      final recent = [_seg('Air', 4, 50), _seg('Nitrox', 4, 50)];
      expect(
        homeTopShareShift(recent, prior, recentDives: 4, priorDives: 30),
        isNull,
      );
      expect(
        homeTopShareShift(recent, prior, recentDives: 5, priorDives: 30),
        isNotNull,
      );
    });

    test('is null when the share did not move', () {
      expect(
        homeTopShareShift([
          _seg('Air', 22, 72.2),
          _seg('Nitrox', 8, 27.8),
        ], prior),
        isNull,
      );
    });
  });

  group('homeSparklineMonths', () {
    test('needs at least three months with dives', () {
      expect(homeMinSparklineMonths, 3);
      expect(homeSparklineMonths(const [0, 4, 0, 0, 2, 0]), isFalse);
      expect(homeSparklineMonths(const [0, 4, 1, 0, 2, 0]), isTrue);
    });
  });

  group('homeHalvesChange', () {
    test('is null with 9 points', () {
      expect(homeHalvesChange([for (var i = 0; i < 9; i++) 10.0]), isNull);
    });

    test('is the second half mean less the first at 10 points', () {
      expect(
        homeHalvesChange([10, 10, 10, 10, 10, 12, 12, 12, 12, 12]),
        closeTo(2, 1e-9),
      );
    });

    test('splits 30 points 15 and 15', () {
      final series = [
        for (var i = 0; i < 15; i++) 16.0,
        for (var i = 0; i < 15; i++) 15.0,
      ];
      expect(homeHalvesChange(series), closeTo(-1, 1e-9));
    });
  });
}
