import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/map/map_compare.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';

void main() {
  group('SiteCompareCounts', () {
    test('a dive in both groups is one dive of either', () {
      expect(const SiteCompareCounts(5, 4, 2).either, 7);
    });

    test('the balance runs from all the first group to all the second', () {
      double? balance(int first, int second) =>
          SiteCompareCounts(first, second, 0).balance;
      expect(balance(4, 0), -1);
      expect(balance(3, 1), -0.5);
      expect(balance(2, 2), 0);
      expect(balance(0, 4), 1);
      expect(balance(0, 0), isNull);
    });

    test('merged sites add their counts, and the balance is worked out '
        'again', () {
      // Mostly the first group here, a little the second there: together
      // the first still leads, which averaging the two would lose.
      final merged = SiteMapValues.combine(const [
        SiteMapValues(
          diveCount: 30,
          runtimeSeconds: 0,
          compare: SiteCompareCounts(30, 2, 1),
        ),
        SiteMapValues(
          diveCount: 0,
          runtimeSeconds: 0,
          compare: SiteCompareCounts(0, 3, 0),
        ),
      ]).compare!;
      expect(merged, const SiteCompareCounts(30, 5, 1));
      expect(compareClass(merged.balance!), 0);
    });

    test('sites that were not compared merge to none', () {
      expect(
        SiteMapValues.combine(const [
          SiteMapValues(diveCount: 1, runtimeSeconds: 0),
        ]).compare,
        isNull,
      );
    });
  });

  test('the classes, with a balance on a break in the milder one', () {
    for (final (balance, want) in [
      (-1.0, 0),
      (-0.61, 0),
      (-0.6, 1),
      (-0.21, 1),
      (-0.2, 2),
      (0.0, 2),
      (0.2, 2),
      (0.21, 3),
      (0.6, 3),
      (0.61, 4),
      (1.0, 4),
    ]) {
      expect(compareClass(balance), want, reason: '$balance');
    }
  });

  test('a count that is exactly on a break is not pushed off it by '
      'rounding', () {
    // 4 against 1 is -0.6 and 2 against 3 is 0.2, neither exact in binary.
    expect(compareClass(const SiteCompareCounts(4, 1, 0).balance!), 1);
    expect(compareClass(const SiteCompareCounts(1, 4, 0).balance!), 3);
    expect(compareClass(const SiteCompareCounts(2, 3, 0).balance!), 2);
    expect(compareClass(const SiteCompareCounts(3, 2, 0).balance!), 2);
    expect(compareClass(const SiteCompareCounts(24, 6, 0).balance!), 1);
  });
}
