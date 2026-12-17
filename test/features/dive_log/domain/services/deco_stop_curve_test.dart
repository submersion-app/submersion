import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/features/dive_log/domain/services/deco_stop_curve.dart';

void main() {
  group('decoStopCurveFromStatuses', () {
    DecoStatus status(List<DecoStop> stops, {double ceiling = 0}) => DecoStatus(
      compartments: const [],
      ndlSeconds: stops.isEmpty && ceiling == 0 ? 600 : -1,
      ceilingMeters: ceiling,
      ttsSeconds: 0,
      gfLow: 0.5,
      gfHigh: 0.85,
      decoStops: stops,
      currentDepthMeters: 20,
      ambientPressureBar: 3,
    );

    test('is 0 where the ascent plan holds no stop', () {
      expect(decoStopCurveFromStatuses([status(const [])]), [0.0]);
    });

    test('is 0 where a ceiling is cleared on the way up (#5296)', () {
      expect(decoStopCurveFromStatuses([status(const [], ceiling: 1.2)]), [
        0.0,
      ]);
    });

    test('is the deepest stop of the plan', () {
      final curve = decoStopCurveFromStatuses([
        status(const [
          DecoStop(depthMeters: 9, durationSeconds: 60),
          DecoStop(depthMeters: 6, durationSeconds: 120),
          DecoStop(depthMeters: 3, durationSeconds: 300),
        ]),
      ]);
      expect(curve, [9.0]);
    });

    test('skips a stop held only to switch gas', () {
      final curve = decoStopCurveFromStatuses([
        status(const [
          DecoStop(depthMeters: 21, durationSeconds: 60, isGasSwitchOnly: true),
          DecoStop(depthMeters: 6, durationSeconds: 120),
        ]),
        status(const [
          DecoStop(depthMeters: 21, durationSeconds: 60, isGasSwitchOnly: true),
        ]),
      ]);
      expect(curve, [6.0, 0.0]);
    });

    test('returns empty for no statuses', () {
      expect(decoStopCurveFromStatuses(const []), isEmpty);
    });
  });

  group('stepTransitionIndices', () {
    test('returns empty for an empty curve', () {
      expect(stepTransitionIndices([]), isEmpty);
    });

    test('returns only index 0 for a single-element curve', () {
      expect(stepTransitionIndices([3.0]), [0]);
    });

    test('keeps every transition plus the endpoints', () {
      // Value changes at indices 2, 4 and 6.
      final curve = [0.0, 0.0, 3.0, 3.0, 6.0, 6.0, 0.0, 0.0];
      expect(stepTransitionIndices(curve), [0, 2, 4, 6, 7]);
    });

    test('returns first and last index for a constant curve', () {
      expect(stepTransitionIndices([3.0, 3.0, 3.0]), [0, 2]);
    });
  });
}
