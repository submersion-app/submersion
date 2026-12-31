import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/ascent/ascent_gas_plan.dart';
import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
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

  // #5929: a stop is rounded once, to the first whole minute of the dive
  // clock at which the ascent clears, not first to a minute from the arrival
  // and then again to the clock's minute.
  group('one rounding', () {
    const fromArrival = SchedulePolicy();

    DecoStop firstStop(SchedulePolicy policy, int clockStart) => _dive()
        .calculateDecoSchedule(
          currentDepth: 40,
          ascentGas: _airEan50(),
          policy: policy,
          clockStartSeconds: clockStart,
        )
        .firstWhere((stop) => !stop.isGasSwitchOnly);

    test('the first stop is never a minute or more over the model', () {
      // Up to the first stop both ascents load the same tissues, so the stop
      // counted in whole minutes from the arrival bounds the model's own
      // requirement from above, less than a minute over it.
      final unsnapped = firstStop(fromArrival, 0).durationSeconds;
      final snapped = [
        for (var start = 0; start < 60; start++)
          firstStop(_snapping, start).durationSeconds,
      ];
      expect(snapped.every((d) => d < unsnapped + 60), isTrue);
      expect(snapped.every((d) => d > unsnapped - 60), isTrue);
      // Rounded twice, a snapped stop was never shorter than the one counted
      // from the arrival; rounded once, it is whenever the clock's minute
      // comes before the arrival's.
      expect(snapped.any((d) => d < unsnapped), isTrue);
    });

    test('every held stop still ends on a whole minute of the dive', () {
      for (final start in [0, 7, 133, 1387]) {
        var clock = start;
        var depth = 40.0;
        // A switch-only stop does not end the working ascent off the bottom.
        var phase = AscentPhase.toFirstStop;
        final stops = _dive().calculateDecoSchedule(
          currentDepth: 40,
          ascentGas: _airEan50(),
          policy: _snapping,
          clockStartSeconds: start,
        );
        for (final stop in stops) {
          clock +=
              _snapping.ascentSeconds(
                fromDepth: depth,
                toDepth: stop.depthMeters,
                phase: phase,
              ) +
              stop.durationSeconds;
          depth = stop.depthMeters;
          phase = phase.afterStop(gasSwitchOnly: stop.isGasSwitchOnly);
          if (!stop.isGasSwitchOnly) {
            expect(
              clock % 60,
              0,
              reason: 'start $start, ${stop.depthMeters} m',
            );
          }
        }
      }
    });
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
