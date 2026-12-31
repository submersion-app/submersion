import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/data_quality/domain/detectors/pressure_anomaly_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../helpers/quality_test_helpers.dart';

domain.DiveTank tank({double? start = 200, double? end = 60}) =>
    domain.DiveTank(
      id: 't1',
      volume: 12.0,
      startPressure: start,
      endPressure: end,
      gasMix: const domain.GasMix(o2: 21.0, he: 0),
    );

/// Issue #5609: pressure rises that are no fault of the series.
void main() {
  const det = PressureAnomalyDetector();

  // Issue #5609: rises that are no fault of the series.
  group('rises that are not anomalies', () {
    Iterable<QualityFinding> rises(DiveQualityContext ctx) =>
        det.detect(ctx).where((f) => f.params.containsKey('riseBar'));

    test('a valve opened after a closed-valve reading is no rise', () {
      // The diluent valve stays shut for the first eight minutes: the
      // transmitter reads 6 bar, then the full cylinder.
      final series = [
        for (var t = 0; t <= 470; t += 10)
          QualityPressureSample(t: t, bar: 6.0),
        for (var t = 480; t <= 2400; t += 10)
          QualityPressureSample(t: t, bar: 186.8 - (t - 480) * 0.03),
      ];
      final ctx = makeContext(
        dive: makeTestDive(tanks: [tank(start: 187, end: 129)]),
        samples: flatProfile(depth: 20),
        pressures: {'t1': series},
      );
      expect(rises(ctx), isEmpty);
    });

    test('a rise after surfacing is no rise', () {
      // The oxygen cylinder is bled down after the dive, and the
      // transmitter is then read on another regulator.
      final samples = [
        for (var t = 0; t <= 3000; t += 10)
          QualitySample(t: t, depth: t == 0 || t > 2400 ? 0 : 20),
      ];
      final series = [
        for (var t = 0; t <= 2400; t += 60)
          QualityPressureSample(t: t, bar: 200 - t * 0.02),
        const QualityPressureSample(t: 2600, bar: 1.2),
        const QualityPressureSample(t: 2700, bar: 166.3),
      ];
      final ctx = makeContext(
        dive: makeTestDive(tanks: [tank(start: 200, end: 152)]),
        samples: samples,
        pressures: {'t1': series},
      );
      expect(rises(ctx), isEmpty);
    });

    test('a stale first reading is no rise', () {
      // The transmitter's first reading is ten bar low, then it settles.
      final series = [
        const QualityPressureSample(t: 0, bar: 172.0),
        for (var t = 20; t <= 2400; t += 10)
          QualityPressureSample(t: t, bar: 181.7 - (t - 20) * 0.03),
      ];
      final ctx = makeContext(
        dive: makeTestDive(tanks: [tank(start: 182, end: 110)]),
        pressures: {'t1': series},
      );
      expect(rises(ctx), isEmpty);
    });

    test('a mid-dive jump is still a rise', () {
      final series = [
        for (var t = 0; t <= 1200; t += 10)
          QualityPressureSample(t: t, bar: 200 - t * 0.03),
        for (var t = 1210; t <= 2400; t += 10)
          QualityPressureSample(t: t, bar: 190 - (t - 1210) * 0.03),
      ];
      final ctx = makeContext(
        dive: makeTestDive(tanks: [tank(start: 200, end: 154)]),
        samples: flatProfile(depth: 20),
        pressures: {'t1': series},
      );
      expect(rises(ctx), hasLength(1));
    });
  });
}
