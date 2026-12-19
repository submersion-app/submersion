import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';

List<double> _d(List<int> xs) => [for (final x in xs) x.toDouble()];

void main() {
  group('quantileBreaks', () {
    test('ten spread values make five classes', () {
      final b = quantileBreaks(_d([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]));
      expect(b, [3, 5, 7, 9]);
      expect(quantileClass(1, b), 0);
      expect(quantileClass(3, b), 1);
      expect(quantileClass(10, b), 4);
    });

    test('the order values arrive in does not matter', () {
      expect(quantileBreaks(_d([10, 1, 9, 2, 8, 3, 7, 4, 6, 5])), [3, 5, 7, 9]);
    });

    test('three distinct values make three classes', () {
      final b = quantileBreaks(_d([5, 5, 5, 20, 20, 40]));
      expect(b, [20, 40]);
      expect(quantileClass(5, b), 0);
      expect(quantileClass(20, b), 1);
      expect(quantileClass(40, b), 2);
    });

    test('one value, or none, makes one class', () {
      expect(quantileBreaks(const [12]), isEmpty);
      expect(quantileBreaks(const []), isEmpty);
      expect(quantileBreaks(const [7, 7, 7]), isEmpty);
      expect(quantileClass(7, const []), 0);
    });

    test('non-finite values are ignored', () {
      expect(quantileBreaks([double.nan, 4, 4]), isEmpty);
    });
  });

  group('bubbleRadius', () {
    test('area is proportional to the value between the bounds', () {
      expect(bubbleRadius(100, 100), kSiteBubbleMaxRadius);
      // A quarter of the value, a quarter of the area: half the radius.
      expect(bubbleRadius(25, 100), kSiteBubbleMaxRadius * 0.5);
      final r25 = bubbleRadius(25, 100);
      final r100 = bubbleRadius(100, 100);
      expect((r25 * r25) / (r100 * r100), closeTo(0.25, 1e-9));
      expect(bubbleRadius(0, 100), kSiteBubbleMinRadius);
    });

    test('the minimum only holds up a value too small to see', () {
      // 1% of the maximum would be 2.8 px; it is held at the minimum.
      expect(bubbleRadius(1, 100), kSiteBubbleMinRadius);
    });

    test('a zero or missing maximum gives the minimum radius', () {
      expect(bubbleRadius(0, 0), kSiteBubbleMinRadius);
      expect(bubbleRadius(5, 0), kSiteBubbleMinRadius);
      expect(bubbleRadius(double.nan, 10), kSiteBubbleMinRadius);
      expect(bubbleRadius(5, double.nan), kSiteBubbleMinRadius);
    });

    test('a merged bubble may pass the site maximum up to the cap', () {
      expect(bubbleRadius(400, 100), kMergedBubbleMaxRadius);
      expect(bubbleRadius(110, 100), greaterThan(kSiteBubbleMaxRadius));
    });
  });

  group('dominantKey', () {
    test('no value never wins while a dive has one', () {
      expect(dominantKey({kSiteMapNoValueKey: 37, 'shore': 3}), 'shore');
      expect(dominantKey({kSiteMapNoValueKey: 9}), isNull);
      expect(dominantKey(const {}), isNull);
    });

    test('the most dives wins', () {
      expect(dominantKey({'boat': 2, 'shore': 5}), 'shore');
    });

    test('a tie goes to the smaller key whatever the insertion order', () {
      expect(dominantKey({'shore': 4, 'boat': 4}), 'boat');
      expect(dominantKey({'boat': 4, 'shore': 4}), 'boat');
    });
  });

  group('rankedKeys', () {
    test('take the top seven and leave out no value', () {
      final keys = rankedKeys([
        {'a': 1, 'b': 9, kSiteMapNoValueKey: 50},
        {'c': 5, 'd': 4, 'e': 3, 'f': 2, 'g': 2, 'h': 1, 'a': 1},
      ]);
      expect(keys, ['b', 'c', 'd', 'e', 'a', 'f', 'g']);
    });

    test('honor a smaller limit', () {
      expect(
        rankedKeys([
          {'x': 3, 'y': 2, 'z': 1},
        ], limit: 2),
        ['x', 'y'],
      );
    });
  });

  test('combineKeyCounts adds counts per key', () {
    expect(
      combineKeyCounts([
        {'a': 1, 'b': 2},
        {'a': 3},
      ]),
      {'a': 4, 'b': 2},
    );
    expect(combineKeyCounts(const []), isEmpty);
  });

  group('two-sided classes', () {
    test('divergingSplit is the rounded-up median of the non-zero sizes', () {
      expect(divergingSplit([1, -3, 4, 0, -6]), 4);
    });

    test('divergingSplit is at least 2, and 2 with nothing to measure', () {
      expect(divergingSplit([]), 2);
      expect(divergingSplit([1, -1]), 2);
      expect(divergingSplit([0, 0]), 2);
    });

    test('divergingClass puts fewer, none and more either side of 2', () {
      expect(
        [
          for (final v in [-5.0, -1.0, 0.0, 1.0, 5.0]) divergingClass(v, 4),
        ],
        [0, 1, 2, 3, 4],
      );
      expect(divergingClass(-4, 4), 0);
      expect(divergingClass(4, 4), 4);
    });
  });
}
