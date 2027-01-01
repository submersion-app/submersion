import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/o2_toxicity_calculator.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';

void main() {
  group('O2ToxicityCalculator', () {
    late O2ToxicityCalculator calculator;

    setUp(() {
      calculator = const O2ToxicityCalculator();
    });

    group('calculatePpO2', () {
      test('should return O2 fraction at surface', () {
        // At surface (0m), ppO2 = 1.0 * fO2
        expect(
          O2ToxicityCalculator.calculatePpO2(0, 0.21),
          closeTo(0.21, 0.001),
        );
        expect(
          O2ToxicityCalculator.calculatePpO2(0, 0.32),
          closeTo(0.32, 0.001),
        );
        expect(O2ToxicityCalculator.calculatePpO2(0, 1.0), closeTo(1.0, 0.001));
      });

      test('should calculate ppO2 at 10m correctly', () {
        // At 10m, ambient pressure = 2.0 bar
        // ppO2 = 2.0 * fO2
        expect(
          O2ToxicityCalculator.calculatePpO2(10, 0.21),
          closeTo(0.42, 0.001),
        );
        expect(
          O2ToxicityCalculator.calculatePpO2(10, 0.32),
          closeTo(0.64, 0.001),
        );
      });

      test('should calculate ppO2 at 30m correctly', () {
        // At 30m, ambient pressure = 4.0 bar
        expect(
          O2ToxicityCalculator.calculatePpO2(30, 0.21),
          closeTo(0.84, 0.001),
        );
        expect(
          O2ToxicityCalculator.calculatePpO2(30, 0.32),
          closeTo(1.28, 0.001),
        );
      });

      test('should reach 1.4 ppO2 at MOD for nitrox 32', () {
        // MOD for EAN32 at 1.4 ppO2 is 33.75m
        final ppO2 = O2ToxicityCalculator.calculatePpO2(33.75, 0.32);
        expect(ppO2, closeTo(1.4, 0.01));
      });

      test('should calculate ppO2 for pure O2', () {
        // Pure O2 at 6m (1.6 bar ambient)
        expect(O2ToxicityCalculator.calculatePpO2(6, 1.0), closeTo(1.6, 0.001));
      });
    });

    group('calculateMod', () {
      test('should calculate MOD for air at 1.4 ppO2', () {
        // MOD = ((1.4 / 0.21) - 1) * 10 = 56.67m
        final mod = O2ToxicityCalculator.calculateMod(0.21);
        expect(mod, closeTo(56.67, 0.1));
      });

      test('should calculate MOD for nitrox 32 at 1.4 ppO2', () {
        // MOD = ((1.4 / 0.32) - 1) * 10 = 33.75m
        final mod = O2ToxicityCalculator.calculateMod(0.32);
        expect(mod, closeTo(33.75, 0.1));
      });

      test('should calculate MOD for nitrox 36 at 1.4 ppO2', () {
        // MOD = ((1.4 / 0.36) - 1) * 10 = 28.89m
        final mod = O2ToxicityCalculator.calculateMod(0.36);
        expect(mod, closeTo(28.89, 0.1));
      });

      test('should calculate MOD at 1.6 ppO2 for deco', () {
        // MOD for EAN50 at 1.6 = ((1.6 / 0.5) - 1) * 10 = 22m
        final mod = O2ToxicityCalculator.calculateMod(0.50, maxPpO2: 1.6);
        expect(mod, closeTo(22.0, 0.1));
      });

      test('should calculate MOD for pure O2 at 1.6 ppO2', () {
        // MOD = ((1.6 / 1.0) - 1) * 10 = 6m
        final mod = O2ToxicityCalculator.calculateMod(1.0, maxPpO2: 1.6);
        expect(mod, closeTo(6.0, 0.1));
      });

      test('should return 0 for invalid O2 fraction', () {
        expect(O2ToxicityCalculator.calculateMod(0), equals(0));
        expect(O2ToxicityCalculator.calculateMod(-0.1), equals(0));
      });
    });

    group('getCnsPerMinute', () {
      test('should return 0 for ppO2 <= 0.5', () {
        expect(calculator.getCnsPerMinute(0.0), equals(0.0));
        expect(calculator.getCnsPerMinute(0.3), equals(0.0));
        expect(calculator.getCnsPerMinute(0.5), equals(0.0));
      });

      test('should return increasing rates for higher ppO2', () {
        final rate06 = calculator.getCnsPerMinute(0.6);
        final rate10 = calculator.getCnsPerMinute(1.0);
        final rate14 = calculator.getCnsPerMinute(1.4);
        final rate16 = calculator.getCnsPerMinute(1.6);

        expect(rate06, greaterThan(0));
        expect(rate10, greaterThan(rate06));
        expect(rate14, greaterThan(rate10));
        expect(rate16, greaterThan(rate14));
      });

      test('should match NOAA limits at 1.4 ppO2', () {
        // At 1.4 ppO2, 150 minutes to 100% CNS
        // Rate = 100% / 150 min = 0.667%/min
        final rate = calculator.getCnsPerMinute(1.4);
        expect(rate, closeTo(100.0 / 150.0, 0.01));
      });

      test('should match NOAA limits at 1.6 ppO2', () {
        // At 1.6 ppO2, 45 minutes to 100% CNS
        // Rate = 100% / 45 min = 2.22%/min
        final rate = calculator.getCnsPerMinute(1.6);
        expect(rate, closeTo(100.0 / 45.0, 0.01));
      });

      test('should return high rate above 1.6 ppO2', () {
        final rate = calculator.getCnsPerMinute(1.8);
        expect(rate, greaterThan(calculator.getCnsPerMinute(1.6)));
      });
    });

    group('calculateCnsForSegment', () {
      test('should return 0 for low ppO2', () {
        expect(calculator.calculateCnsForSegment(0.5, 3600), equals(0.0));
      });

      test('should accumulate CNS for segment at 1.4 ppO2', () {
        // 10 minutes at 1.4 ppO2 should be about 6.67% CNS
        final cns = calculator.calculateCnsForSegment(1.4, 10 * 60);
        expect(cns, closeTo(6.67, 0.5));
      });

      test('should reach 100% CNS at limit time', () {
        // 150 minutes at 1.4 ppO2 should be 100% CNS
        final cns = calculator.calculateCnsForSegment(1.4, 150 * 60);
        expect(cns, closeTo(100.0, 0.5));
      });

      test('should accumulate faster at higher ppO2', () {
        final cns14 = calculator.calculateCnsForSegment(1.4, 10 * 60);
        final cns16 = calculator.calculateCnsForSegment(1.6, 10 * 60);
        expect(cns16, greaterThan(cns14));
      });
    });

    group('calculateOtuForSegment', () {
      test('should return 0 for ppO2 <= 0.5', () {
        expect(calculator.calculateOtuForSegment(0.5, 3600), equals(0.0));
        expect(calculator.calculateOtuForSegment(0.3, 3600), equals(0.0));
      });

      test('should calculate OTU for typical recreational dive', () {
        // 40 minutes at ppO2 1.0 (20m on air)
        // OTU = 40 * ((1.0 - 0.5) / 0.5)^0.833 = 40 * 1.0 = 40 OTU
        final otu = calculator.calculateOtuForSegment(1.0, 40 * 60);
        expect(otu, closeTo(40.0, 1.0));
      });

      test('should accumulate more OTU at higher ppO2', () {
        final otu10 = calculator.calculateOtuForSegment(1.0, 30 * 60);
        final otu14 = calculator.calculateOtuForSegment(1.4, 30 * 60);
        expect(otu14, greaterThan(otu10));
      });

      test('stays well below the one-day REPEX limit for a recreational '
          'dive', () {
        final otu = calculator.calculateOtuForSegment(1.4, 60 * 60);
        expect(otu, lessThan(OtuRun.limitForDays(1) / 5));
      });
    });

    group('calculateDiveExposure', () {
      test('should handle empty profile', () {
        final exposure = calculator.calculateDiveExposure(
          depths: [],
          timestamps: [],
          o2Fraction: 0.21,
        );
        expect(exposure.cnsEnd, equals(0.0));
        expect(exposure.otu, equals(0.0));
      });

      test('should handle mismatched arrays', () {
        final exposure = calculator.calculateDiveExposure(
          depths: [0, 10, 20],
          timestamps: [0, 60],
          o2Fraction: 0.21,
        );
        expect(exposure.cnsEnd, equals(0.0));
      });

      test('should calculate exposure for simple dive profile', () {
        // Simple square profile: 30 minutes at 20m on air
        final depths = [0.0, 20.0, 20.0, 0.0];
        final timestamps = [
          0,
          120,
          1800 + 120,
          1800 + 240,
        ]; // descent, bottom, ascent

        final exposure = calculator.calculateDiveExposure(
          depths: depths,
          timestamps: timestamps,
          o2Fraction: 0.21,
        );

        expect(exposure.cnsStart, equals(0.0));
        expect(exposure.cnsEnd, greaterThan(0.0));
        expect(exposure.otu, greaterThan(0.0));
        expect(exposure.maxPpO2, greaterThan(0.0));
        expect(exposure.maxPpO2, lessThanOrEqualTo(0.63)); // ~3 bar * 0.21
      });

      test('stamps the calculator thresholds onto the exposure', () {
        const custom = O2ToxicityCalculator(
          ppO2WarningThreshold: 1.5,
          ppO2CriticalThreshold: 1.6,
        );
        // EAN32 to 40 m: ppO2 = 0.32 * 5 = 1.6.
        final exposure = custom.calculateDiveExposure(
          depths: [0.0, 40.0, 40.0, 0.0],
          timestamps: [0, 120, 900, 1020],
          o2Fraction: 0.32,
        );
        expect(exposure.warningThreshold, 1.5);
        expect(exposure.criticalThreshold, 1.6);
        // The 1.6 bar peak exceeds both the default (1.4) and this raised
        // (1.5) warning threshold, but it only equals the raised critical
        // limit, so it stays out of the red.
        expect(exposure.ppO2Warning, isTrue); // 1.6 > 1.5
        expect(exposure.ppO2Critical, isFalse); // not > 1.6
      });

      test('should track max ppO2 at max depth', () {
        final depths = [0.0, 10.0, 30.0, 30.0, 10.0, 0.0];
        final timestamps = [0, 60, 180, 1800, 1920, 2040];

        final exposure = calculator.calculateDiveExposure(
          depths: depths,
          timestamps: timestamps,
          o2Fraction: 0.21,
        );

        // Max ppO2 should occur at or near 30m
        expect(exposure.maxPpO2Depth, closeTo(30, 5));
        expect(exposure.maxPpO2, closeTo(0.84, 0.05)); // 4 bar * 0.21
      });

      test('keeps a peak that interval averaging would flatten', () {
        // Issue #3959: both intervals average 35 m (1.53 bar), but the diver
        // reached 40 m (1.70 bar), past the 1.6 bar limit.
        final exposure = calculator.calculateDiveExposure(
          depths: [30.0, 40.0, 30.0],
          timestamps: [0, 120, 240],
          o2Fraction: 0.34,
        );

        expect(exposure.maxPpO2, closeTo(1.70, 1e-9));
        expect(exposure.maxPpO2Depth, 40.0);
        expect(exposure.ppO2Critical, isTrue);
      });

      test('reads the peak of a single sample', () {
        final exposure = calculator.calculateDiveExposure(
          depths: [40.0],
          timestamps: [0],
          o2Fraction: 0.34,
        );

        expect(exposure.maxPpO2, closeTo(1.70, 1e-9));
        expect(exposure.maxPpO2Depth, 40.0);
      });

      test('should start from existing CNS', () {
        final depths = [0.0, 20.0, 20.0, 0.0];
        final timestamps = [0, 60, 1860, 1920];

        final exposure = calculator.calculateDiveExposure(
          depths: depths,
          timestamps: timestamps,
          o2Fraction: 0.21,
          startCns: 50.0,
        );

        expect(exposure.cnsStart, equals(50.0));
        expect(exposure.cnsEnd, greaterThan(50.0));
      });

      test('should track time above warning threshold', () {
        // Deep dive on EAN36 that exceeds 1.4 ppO2
        final depths = [0.0, 30.0, 30.0, 0.0];
        final timestamps = [0, 180, 1800, 1980];

        final exposure = calculator.calculateDiveExposure(
          depths: depths,
          timestamps: timestamps,
          o2Fraction: 0.36,
        );

        // At 30m, ppO2 = 4.0 * 0.36 = 1.44 > 1.4
        expect(exposure.timeAboveWarning, greaterThan(0));
      });

      test('should track time above critical threshold', () {
        // Very deep dive exceeding 1.6 ppO2
        final depths = [0.0, 40.0, 40.0, 0.0];
        final timestamps = [0, 240, 1800, 2040];

        final exposure = calculator.calculateDiveExposure(
          depths: depths,
          timestamps: timestamps,
          o2Fraction: 0.36,
        );

        // At 40m, ppO2 = 5.0 * 0.36 = 1.8 > 1.6
        expect(exposure.timeAboveCritical, greaterThan(0));
      });
    });

    group('peakPpO2', () {
      test('returns the highest reading and the depth it was reached at', () {
        final peak = O2ToxicityCalculator.peakPpO2(
          [1.2, 1.8, 1.3],
          [10.0, 25.0, 40.0],
        );

        expect(peak.ppO2, 1.8);
        expect(peak.depth, 25.0);
      });

      test('reports the deepest depth of a repeated peak', () {
        final peak = O2ToxicityCalculator.peakPpO2(
          [1.3, 1.3, 1.3, 1.3],
          [0.0, 30.0, 20.0, 0.0],
        );

        expect(peak.ppO2, 1.3);
        expect(peak.depth, 30.0);
      });

      test('a higher reading replaces a deeper one', () {
        final peak = O2ToxicityCalculator.peakPpO2(
          [1.2, 1.2, 1.4],
          [40.0, 30.0, 6.0],
        );

        expect(peak.ppO2, 1.4);
        expect(peak.depth, 6.0);
      });

      test('reports no depth when no reading is above zero', () {
        final peak = O2ToxicityCalculator.peakPpO2([0.0, 0.0], [10.0, 30.0]);

        expect(peak.ppO2, 0.0);
        expect(peak.depth, 0.0);
      });

      test('reports nothing for no readings', () {
        final peak = O2ToxicityCalculator.peakPpO2([], []);

        expect(peak.ppO2, 0.0);
        expect(peak.depth, 0.0);
      });
    });

    group('calculatePpO2Curve', () {
      test('should return curve matching depth points', () {
        final depths = [0.0, 10.0, 20.0, 30.0, 20.0, 10.0, 0.0];

        final curve = calculator.calculatePpO2Curve(depths, 0.21);

        expect(curve.length, equals(depths.length));
        expect(curve[0], closeTo(0.21, 0.001)); // Surface
        expect(curve[3], closeTo(0.84, 0.001)); // 30m max
      });

      test('should scale with O2 fraction', () {
        final depths = [0.0, 30.0, 0.0];

        final airCurve = calculator.calculatePpO2Curve(depths, 0.21);
        final nitroxCurve = calculator.calculatePpO2Curve(depths, 0.32);

        expect(nitroxCurve[1], greaterThan(airCurve[1]));
        expect(nitroxCurve[1] / airCurve[1], closeTo(0.32 / 0.21, 0.01));
      });
    });

    group('in a selected environment (issue #3958)', () {
      final environment = DiveEnvironment.forConditions(
        altitudeMeters: 3000,
        waterType: WaterType.fresh,
      );
      final atSite = O2ToxicityCalculator(environment: environment);
      final ambient = environment.pressureAtDepth(35);

      test('the ppO2 curve reads the environment', () {
        expect(
          atSite.calculatePpO2Curve([35.0], 0.36).single,
          closeTo(ambient * 0.36, 1e-9),
        );
      });

      test('dive exposure reads the environment', () {
        final exposure = atSite.calculateDiveExposure(
          depths: [35.0, 35.0],
          timestamps: [0, 600],
          o2Fraction: 0.36,
        );

        expect(exposure.maxPpO2, closeTo(ambient * 0.36, 1e-9));
        expect(
          exposure.otu,
          closeTo(atSite.calculateOtuForSegment(ambient * 0.36, 600), 1e-9),
        );
      });

      test('the SCR curve reads the environment', () {
        final flat = calculator.calculatePpO2CurveSCR(
          [20.0],
          injectionRateLpm: 10,
          supplyO2Percent: 40,
        );
        final site = atSite.calculatePpO2CurveSCR(
          [20.0],
          injectionRateLpm: 10,
          supplyO2Percent: 40,
        );

        expect(
          site.single,
          closeTo(environment.pressureAtDepth(20) * flat.single / 3.0, 1e-6),
        );
      });

      test('the static ppO2 stays on the flat model', () {
        expect(
          O2ToxicityCalculator.calculatePpO2(35, 0.36),
          closeTo(1.62, 1e-9),
        );
      });
    });
  });

  group('CnsTable', () {
    test('should have valid rates for all ppO2 ranges', () {
      // Test each bracket from NOAA table. These verify the classic step-table
      // band semantics, so opt into the classic method explicitly.
      const m = CnsCalculationMethod.classic;
      expect(
        CnsTable.cnsPerMinute(0.55, method: m),
        closeTo(100.0 / 720.0, 0.01),
      );
      expect(
        CnsTable.cnsPerMinute(0.65, method: m),
        closeTo(100.0 / 570.0, 0.01),
      );
      expect(
        CnsTable.cnsPerMinute(0.75, method: m),
        closeTo(100.0 / 450.0, 0.01),
      );
      expect(
        CnsTable.cnsPerMinute(0.85, method: m),
        closeTo(100.0 / 360.0, 0.01),
      );
      expect(
        CnsTable.cnsPerMinute(0.95, method: m),
        closeTo(100.0 / 300.0, 0.01),
      );
      expect(
        CnsTable.cnsPerMinute(1.05, method: m),
        closeTo(100.0 / 240.0, 0.01),
      );
      expect(
        CnsTable.cnsPerMinute(1.15, method: m),
        closeTo(100.0 / 210.0, 0.01),
      );
      expect(
        CnsTable.cnsPerMinute(1.25, method: m),
        closeTo(100.0 / 180.0, 0.01),
      );
      expect(
        CnsTable.cnsPerMinute(1.35, method: m),
        closeTo(100.0 / 150.0, 0.01),
      );
      expect(
        CnsTable.cnsPerMinute(1.45, method: m),
        closeTo(100.0 / 120.0, 0.01),
      );
      expect(
        CnsTable.cnsPerMinute(1.55, method: m),
        closeTo(100.0 / 45.0, 0.01),
      );
    });

    test('should calculate CNS for segment correctly', () {
      // 60 minutes at ppO2 1.0 should give ~20% CNS (300 min limit)
      final cns = CnsTable.cnsForSegment(1.0, 60 * 60);
      expect(cns, closeTo(20.0, 0.5));
    });

    test('should have 90 minute half-time for recovery', () {
      expect(CnsTable.cnsHalfTimeMinutes, equals(90.0));
    });
  });

  group('O2Exposure entity', () {
    test('should calculate cnsDelta correctly', () {
      const exposure = O2Exposure(cnsStart: 20, cnsEnd: 45);
      expect(exposure.cnsDelta, equals(25));
    });

    test('should flag cnsWarning at 80%', () {
      expect(const O2Exposure(cnsEnd: 79).cnsWarning, isFalse);
      expect(const O2Exposure(cnsEnd: 80).cnsWarning, isTrue);
      expect(const O2Exposure(cnsEnd: 100).cnsWarning, isTrue);
    });

    test('should flag cnsCritical at 100%', () {
      expect(const O2Exposure(cnsEnd: 99).cnsCritical, isFalse);
      expect(const O2Exposure(cnsEnd: 100).cnsCritical, isTrue);
    });

    test('should flag ppO2Warning above 1.4', () {
      expect(const O2Exposure(maxPpO2: 1.4).ppO2Warning, isFalse);
      expect(const O2Exposure(maxPpO2: 1.41).ppO2Warning, isTrue);
    });

    test('should flag ppO2Critical above 1.6', () {
      expect(const O2Exposure(maxPpO2: 1.6).ppO2Critical, isFalse);
      expect(const O2Exposure(maxPpO2: 1.61).ppO2Critical, isTrue);
    });

    test('should format values correctly', () {
      const exposure = O2Exposure(cnsEnd: 45.6, otu: 123.4, maxPpO2: 1.38);
      expect(exposure.cnsFormatted, equals('46%'));
      expect(exposure.otuFormatted, equals('123 OTU'));
      expect(exposure.maxPpO2Formatted, equals('1.38 bar'));
    });

    test('should create zero exposure', () {
      final zero = O2Exposure.zero();
      expect(zero.cnsStart, equals(0.0));
      expect(zero.cnsEnd, equals(0.0));
      expect(zero.otu, equals(0.0));
    });

    test('should copyWith correctly', () {
      const original = O2Exposure(cnsEnd: 50, otu: 100);
      final modified = original.copyWith(cnsEnd: 60);

      expect(modified.cnsEnd, equals(60));
      expect(modified.otu, equals(100));
      expect(original.cnsEnd, equals(50)); // Original unchanged
    });
  });

  group('PpO2Status', () {
    test('should have correct display names', () {
      expect(PpO2Status.low.displayName, contains('Hypoxia'));
      expect(PpO2Status.safe.displayName, equals('Safe'));
      expect(PpO2Status.warning.displayName, equals('Warning'));
      expect(PpO2Status.critical.displayName, contains('CNS Risk'));
    });
  });

  group('CnsStatus', () {
    test('should have correct display names', () {
      expect(CnsStatus.safe.displayName, equals('Safe'));
      expect(CnsStatus.warning.displayName, equals('Warning'));
      expect(CnsStatus.critical.displayName, equals('Critical'));
    });
  });

  group('CNS method selection', () {
    test('default method is Shearwater-style interpolation', () {
      const calc = O2ToxicityCalculator();
      expect(calc.getCnsPerMinute(1.25), closeTo(100 / 195, 1e-9));
    });
    test('classic method reproduces the step table', () {
      const calc = O2ToxicityCalculator(
        cnsMethod: CnsCalculationMethod.classic,
      );
      expect(calc.getCnsPerMinute(1.25), closeTo(100 / 180, 1e-9));
    });
    test('subsurface method uses the exponential fit', () {
      const calc = O2ToxicityCalculator(
        cnsMethod: CnsCalculationMethod.subsurface,
      );
      expect(calc.getCnsPerMinute(1.25), closeTo(0.51563, 5e-4));
    });
  });
}
