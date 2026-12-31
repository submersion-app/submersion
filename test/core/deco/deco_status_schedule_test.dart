import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/ascent/ascent_gas_plan.dart';
import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/constants/buhlmann_coefficients.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/deco/schedule_policy.dart';

/// Counts how often the ascent schedule is worked out.
class _CountingAlgorithm extends BuhlmannAlgorithm {
  _CountingAlgorithm() : super(gfLow: 0.3, gfHigh: 0.7);

  int schedules = 0;

  @override
  List<DecoStop> calculateDecoSchedule({
    required double currentDepth,
    double fN2 = airN2Fraction,
    double fHe = 0.0,
    AscentGasPlan? ascentGas,
    SchedulePolicy? policy,
    int clockStartSeconds = 0,
  }) {
    schedules++;
    return super.calculateDecoSchedule(
      currentDepth: currentDepth,
      fN2: fN2,
      fHe: fHe,
      ascentGas: ascentGas,
      policy: policy,
      clockStartSeconds: clockStartSeconds,
    );
  }
}

/// The schedule is most of the cost of a sample in deco, and a long
/// decompression dive has thousands of them (#6050).
void main() {
  test('a status in deco works the schedule out once', () {
    final algorithm = _CountingAlgorithm()
      ..calculateSegment(depthMeters: 45, durationSeconds: 40 * 60);

    final status = algorithm.getDecoStatus(currentDepth: 45);

    expect(status.decoStops, isNotEmpty);
    expect(algorithm.schedules, 1);
  });

  // The two are read side by side (the planner, the dive details), so they
  // have to agree for every kind of ascent.
  final plans = <String, AscentGasPlan?>{
    'one gas': null,
    'carried deco gases': OptimalOcAscentGas(
      gases: const [
        AvailableGas(fN2: 0.79, fHe: 0, maxPpO2Mod: 66),
        AvailableGas(fN2: 0.5, fHe: 0, maxPpO2Mod: 21),
        AvailableGas(fN2: 0, fHe: 0, maxPpO2Mod: 6),
      ],
      maxPpO2: 1.6,
    ),
  };
  for (final MapEntry(key: name, value: plan) in plans.entries) {
    test('its TTS is the one calculateTts gives ($name)', () {
      final algorithm = BuhlmannAlgorithm(gfLow: 0.3, gfHigh: 0.7)
        ..calculateSegment(depthMeters: 45, durationSeconds: 40 * 60);

      final status = algorithm.getDecoStatus(currentDepth: 45, ascentGas: plan);

      expect(
        status.ttsSeconds,
        algorithm.calculateTts(currentDepth: 45, ascentGas: plan),
      );
      expect(
        status.ttsSeconds,
        greaterThan(
          status.decoStops.fold<int>(0, (sum, s) => sum + s.durationSeconds),
        ),
      );
    });
  }
}
