import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/domain/ranges/metre_range.dart';
import 'package:submersion/core/domain/swell/swell_band.dart';

/// Wave height bands after the Douglas sea scale (issue #5197).
void main() {
  group('band ranges', () {
    test('cover the sea-state edges, low inclusive, high exclusive', () {
      expect(SwellBand.none.range, const MetreRange(maxM: 0.1));
      expect(SwellBand.small.range, const MetreRange(minM: 0.1, maxM: 0.5));
      expect(SwellBand.medium.range, const MetreRange(minM: 0.5, maxM: 1.25));
      expect(SwellBand.high.range, const MetreRange(minM: 1.25));
    });
  });

  group('swellBandForShown in metres', () {
    const m = DepthUnit.meters;
    final cases = <double, SwellBand>{
      0: SwellBand.none,
      0.04: SwellBand.none,
      // Shown as 0.1 m, so Small, the band whose caption starts at 0.1 m.
      0.05: SwellBand.small,
      0.44: SwellBand.small,
      0.5: SwellBand.medium,
      1.2: SwellBand.medium,
      1.25: SwellBand.high,
      3: SwellBand.high,
    };
    cases.forEach((meters, band) {
      test('$meters m is ${band.name}', () {
        expect(swellBandForShown(meters, m), band);
      });
    });
  });

  test('a binary tie is banded as the display rounds it', () {
    // Displayed "0.4 m" (toStringAsFixed), though x * 10 rounds to 5.
    expect(
      swellBandForShown(0.44999999999999996, DepthUnit.meters),
      SwellBand.small,
    );
  });

  test('a height that is not a finite number never throws', () {
    // An imported "Infinity" must not take the dive page down.
    expect(
      swellBandForShown(double.infinity, DepthUnit.meters),
      SwellBand.high,
    );
    expect(swellBandForShown(double.nan, DepthUnit.feet), SwellBand.none);
  });

  group('readableSwellHeight', () {
    test('keeps a finite height of zero or more', () {
      expect(readableSwellHeight(0), 0);
      expect(readableSwellHeight(0.8), 0.8);
      expect(readableSwellHeight(null), isNull);
    });
    test('drops a negative or non-finite one', () {
      expect(readableSwellHeight(-0.5), isNull);
      expect(readableSwellHeight(double.infinity), isNull);
      expect(readableSwellHeight(double.nan), isNull);
    });
  });

  group('swellBandForShown in feet', () {
    const ft = DepthUnit.feet;
    test('4.1 ft is High, as the High chip reads "4.1 ft+"', () {
      expect(swellBandForShown(1.2497, ft), SwellBand.high);
    });
    test('1.6 ft is Medium, as Medium reads "1.6-4.1 ft"', () {
      expect(swellBandForShown(0.488, ft), SwellBand.medium);
    });
    test('0.1 ft is None', () {
      expect(swellBandForShown(0.03, ft), SwellBand.none);
    });
  });

  group('swellBandForRange', () {
    test('a range inside one band is that band', () {
      expect(
        swellBandForRange(const MetreRange(minM: 0.6, maxM: 1.0)),
        SwellBand.medium,
      );
      expect(swellBandForRange(const MetreRange(minM: 2)), SwellBand.high);
      expect(swellBandForRange(SwellBand.none.range), SwellBand.none);
    });
    test('a range crossing an edge is no band', () {
      expect(swellBandForRange(const MetreRange(minM: 0.3, maxM: 0.8)), isNull);
      expect(swellBandForRange(const MetreRange(maxM: 0.8)), isNull);
      expect(swellBandForRange(const MetreRange(minM: 1)), isNull);
    });
  });

  group('swellBandMatching', () {
    test('only a band range exactly', () {
      for (final band in SwellBand.values) {
        expect(swellBandMatching(band.range), band);
      }
      expect(swellBandMatching(const MetreRange(minM: 0.6, maxM: 1.0)), isNull);
    });
  });
}
