import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/ascent/ascent_gas_plan.dart';
import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/schedule_policy.dart';

/// Issue #5160: a planned stop ends on a whole minute of the dive, not of the
/// ascent, so the leave times a runtime table prints are the real ones.

AscentGasPlan _airEan50() => OptimalOcAscentGas(
  maxPpO2: 1.6,
  gases: const [
    AvailableGas(fN2: 0.79, fHe: 0.0, maxPpO2Mod: 66.0),
    AvailableGas(fN2: 0.5, fHe: 0.0, maxPpO2Mod: 21.86),
  ],
);

BuhlmannAlgorithm _dive() {
  final algo = BuhlmannAlgorithm(gfLow: 0.5, gfHigh: 0.85);
  algo.calculateSegment(depthMeters: 40, durationSeconds: 25 * 60);
  return algo;
}

const _snapping = SchedulePolicy(snapStopsToWholeMinutes: true);

void main() {
  test('the stops end on whole minutes of the dive clock', () {
    // The same ascent, started at 0′00″ and at 2′13″ past a minute. The final
    // leg after the last stop is the same in both, so the surfacing times
    // differ by exactly what lands the last stop's end on the dive's minute.
    final fromMinute = _dive().calculateTts(
      currentDepth: 40,
      ascentGas: _airEan50(),
      policy: _snapping,
    );
    final fromOddSeconds = _dive().calculateTts(
      currentDepth: 40,
      ascentGas: _airEan50(),
      policy: _snapping,
      clockStartSeconds: 133,
    );

    expect(fromOddSeconds, isNot(fromMinute));
    expect((133 + fromOddSeconds - fromMinute) % 60, 0);
  });

  test('a clock start on the minute changes nothing', () {
    List<int> durations(int clockStart) => [
      for (final stop in _dive().calculateDecoSchedule(
        currentDepth: 40,
        ascentGas: _airEan50(),
        policy: _snapping,
        clockStartSeconds: clockStart,
      ))
        stop.durationSeconds,
    ];

    expect(durations(27 * 60), durations(0));
  });

  test('a switch-only stop keeps the switch time', () {
    const policy = SchedulePolicy(
      snapStopsToWholeMinutes: true,
      gasSwitchStopSeconds: 60,
    );

    final stops = _dive().calculateDecoSchedule(
      currentDepth: 40,
      ascentGas: _airEan50(),
      policy: policy,
      clockStartSeconds: 133,
    );

    final switchOnly = stops.where((stop) => stop.isGasSwitchOnly);
    expect(switchOnly, isNotEmpty);
    expect(switchOnly.every((stop) => stop.durationSeconds == 60), isTrue);
  });
}
