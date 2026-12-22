import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/o2_exposure.dart';

void main() {
  group('EsotCalculator (DMAC 35 Rev. 1)', () {
    test('matches the Table 3 worked values', () {
      expect(EsotCalculator.esotForSegment(1.4, 120 * 60), closeTo(259, 1));
      expect(EsotCalculator.esotForSegment(2.2, 30 * 60), closeTo(182, 1));
      expect(EsotCalculator.esotForSegment(0.5, 180 * 60), closeTo(37, 1));
    });

    test('uses the 2.285 exponent, giving k = 2.16 at 1.4 bar', () {
      expect(EsotCalculator.exponent, 2.285);
      expect(math.pow(1.4, EsotCalculator.exponent), closeTo(2.16, 0.01));
      expect(EsotCalculator.esotForSegment(1.4, 60), closeTo(2.16, 0.01));
    });

    test('has no pO2 threshold below which it stops counting', () {
      expect(EsotCalculator.esotForSegment(0.3, 600), greaterThan(0));
    });

    test('is zero for no pO2 or no time', () {
      expect(EsotCalculator.esotForSegment(0, 600), 0);
      expect(EsotCalculator.esotForSegment(-0.1, 600), 0);
      expect(EsotCalculator.esotForSegment(1.4, 0), 0);
      expect(EsotCalculator.esotForSegment(1.4, -5), 0);
    });
  });
}
