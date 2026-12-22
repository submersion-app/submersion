import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/data_quality/domain/detectors/crossed_pressure_series.dart';
import 'package:submersion/features/data_quality/domain/detectors/pressure_anomaly_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../helpers/quality_test_helpers.dart';

// Issue #5500: a Shearwater Cloud file imported before the ref router read
// past a transmitter's "no reading" first sample put each sidemount
// cylinder's pressure series on the other cylinder. The recorded start and
// end (from <tankdata>) stayed right, so each series matches the other
// cylinder's record and not its own. The values are the reporter's dive
// 1386.
void main() {
  CylinderEnds ends(
    String id,
    double recordStart,
    double recordEnd,
    double seriesStart,
    double seriesEnd,
  ) => (
    tankId: id,
    recordStart: recordStart,
    recordEnd: recordEnd,
    seriesStart: seriesStart,
    seriesEnd: seriesEnd,
  );

  group('crossedPressureSeriesPairs', () {
    test('finds two cylinders whose series sit on each other', () {
      expect(
        crossedPressureSeriesPairs([
          ends('right', 207.26, 63.16, 200.91, 75.84),
          ends('left', 200.91, 75.84, 207.26, 63.16),
        ]),
        [('right', 'left')],
      );
    });

    test('a pair that fits its own records is not crossed', () {
      expect(
        crossedPressureSeriesPairs([
          ends('right', 207.26, 63.16, 207.26, 63.16),
          ends('left', 200.91, 75.84, 200.91, 75.84),
        ]),
        isEmpty,
      );
    });

    test('twins that fit either way are left alone', () {
      expect(
        crossedPressureSeriesPairs([
          ends('a', 200, 100, 200, 100),
          ends('b', 200, 100, 200, 100),
        ]),
        isEmpty,
      );
    });

    test('a close but unequal fit is not evidence', () {
      // Each series is 3 bar off the other cylinder's record.
      expect(
        crossedPressureSeriesPairs([
          ends('a', 207, 63, 197, 78),
          ends('b', 200, 75, 210, 60),
        ]),
        isEmpty,
      );
    });

    test('an end the series cannot speak to rules a cylinder out', () {
      expect(
        crossedPressureSeriesPairs([
          (
            tankId: 'right',
            recordStart: 207.26,
            recordEnd: 63.16,
            seriesStart: null,
            seriesEnd: 75.84,
          ),
          ends('left', 200.91, 75.84, 207.26, 63.16),
        ]),
        isEmpty,
      );
    });

    test('a cylinder joins one pair at most', () {
      final pairs = crossedPressureSeriesPairs([
        ends('a', 207.26, 63.16, 200.91, 75.84),
        ends('b', 200.91, 75.84, 207.26, 63.16),
        ends('c', 200.91, 75.84, 207.26, 63.16),
      ]);
      expect(pairs, [('a', 'b')]);
    });
  });

  group('the pressure check on a crossed sidemount pair', () {
    const det = PressureAnomalyDetector();

    domain.DiveTank tank(String id, int order, double start, double end) =>
        domain.DiveTank(
          id: id,
          volume: 10,
          startPressure: start,
          endPressure: end,
          gasMix: const domain.GasMix(o2: 21),
          order: order,
        );

    List<QualityPressureSample> fall(double from, double to) => [
      for (var t = 0; t <= 2400; t += 60)
        QualityPressureSample(t: t, bar: from + (to - from) * t / 2400),
    ];

    List<QualityFinding> run({required bool crossed}) => det.detect(
      makeContext(
        dive: makeTestDive(
          tanks: [
            tank('right', 0, 207.26, 63.16),
            tank('left', 1, 200.91, 75.84),
          ],
        ),
        samples: flatProfile(),
        pressures: crossed
            ? {'right': fall(200.91, 75.84), 'left': fall(207.26, 63.16)}
            : {'right': fall(207.26, 63.16), 'left': fall(200.91, 75.84)},
      ),
    );

    test('reports the pair once, with both cylinders', () {
      final out = run(crossed: true);
      final crossed = out.where((f) => f.params.containsKey('crossedTankIdB'));

      expect(crossed, hasLength(1));
      expect(crossed.single.params['tankId'], 'right');
      expect(crossed.single.params['crossedTankIdB'], 'left');
      expect(crossed.single.params['tankPositionA'], 0);
      expect(crossed.single.params['tankPositionB'], 1);
    });

    test('drops the start and end mismatches the crossing explains', () {
      final out = run(crossed: true);
      expect(out.where((f) => f.params.containsKey('recordBar')), isEmpty);
    });

    test('a pair on its own cylinders is not reported', () {
      final out = run(crossed: false);
      expect(out.where((f) => f.params.containsKey('crossedTankIdB')), isEmpty);
    });

    test('is a new check for divers who already scanned', () {
      expect(det.version, greaterThanOrEqualTo(8));
    });
  });
}
