import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/ascent/ascent_gas_plan.dart';
import 'package:submersion/core/deco/entities/profile_gas_segment.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_run.dart';

/// A square dive to [depth] with a slow way up, sampled every [step] seconds.
ProfileAnalysisInput _dive({
  required double depth,
  required int minutes,
  int step = 10,
  DiveMode mode = DiveMode.oc,
  List<ProfileGasSegment>? gasSegments,
  List<AvailableGas>? ascentGases,
}) {
  final bottom = minutes * 60;
  final end = bottom + (depth / 3 * 60).round();
  final timestamps = [for (var t = 0; t <= end; t += step) t];
  return ProfileAnalysisInput(
    gfLow: 0.3,
    gfHigh: 0.7,
    ppO2WarningThreshold: 1.4,
    ppO2CriticalThreshold: 1.6,
    cnsWarningThreshold: 80,
    ascentRateWarning: 9,
    ascentRateCritical: 12,
    lastStopDepth: 3,
    decoStopIncrement: 3,
    diveId: 'd1',
    timestamps: timestamps,
    depths: [
      for (final t in timestamps)
        t < 120
            ? depth * t / 120
            : t <= bottom
            ? depth
            : depth * (end - t) / (end - bottom),
    ],
    o2Fraction: 0.21,
    heFraction: 0,
    startCns: 0,
    diveMode: mode,
    setpointHigh: mode == DiveMode.ccr ? 1.3 : null,
    gasSegments: gasSegments,
    ascentGases: ascentGases,
  );
}

void _expectSame(ProfileAnalysis actual, ProfileAnalysis expected) {
  expect(actual.decoStatuses, expected.decoStatuses);
  expect(actual.ndlCurve, expected.ndlCurve);
  expect(actual.ceilingCurve, expected.ceilingCurve);
  expect(actual.ttsCurve, expected.ttsCurve);
  expect(actual.ppO2Curve, expected.ppO2Curve);
  expect(actual.cnsCurve, expected.cnsCurve);
  expect(actual.tissueLoadingWithheld, expected.tissueLoadingWithheld);
  expect(
    actual.events.map((e) => (e.eventType, e.timestamp)),
    expected.events.map((e) => (e.eventType, e.timestamp)),
  );
}

/// The browser has no isolates, so a long dive analysed in one go froze the
/// page, and the sweep's Skip with it (#6050).
void main() {
  const air = ProfileGasSegment(startTimestamp: 0, fN2: 0.79);
  final dives = <String, ProfileAnalysisInput>{
    'air in deco': _dive(depth: 45, minutes: 40),
    'gas switches': _dive(
      depth: 45,
      minutes: 40,
      gasSegments: const [
        air,
        ProfileGasSegment(startTimestamp: 2700, fN2: 0.5),
      ],
      ascentGases: const [
        AvailableGas(fN2: 0.79, fHe: 0, maxPpO2Mod: 66),
        AvailableGas(fN2: 0.5, fHe: 0, maxPpO2Mod: 21),
      ],
    ),
    'a rebreather': _dive(
      depth: 45,
      minutes: 40,
      mode: DiveMode.ccr,
      gasSegments: const [
        ProfileGasSegment(startTimestamp: 0, fN2: 0.79, setpoint: 1.3),
      ],
    ),
    'a rebreather with no loop data': _dive(
      depth: 45,
      minutes: 40,
      mode: DiveMode.ccr,
    ),
    'a gauge dive': _dive(depth: 45, minutes: 40, mode: DiveMode.gauge),
  };
  for (final MapEntry(key: name, value: input) in dives.entries) {
    test('in slices gives the analysis of one go: $name', () async {
      final expected = runProfileAnalysis(input);
      _expectSame(await profileAnalysisRunFor(isWeb: true)(input), expected);
    });
  }

  test('on an isolate gives the same analysis', () async {
    final input = dives['air in deco']!;
    _expectSame(
      await profileAnalysisRunFor(isWeb: false)(input),
      runProfileAnalysis(input),
    );
  });

  test('in slices lets timers run while a long dive is analysed', () async {
    var done = false;
    final analysis = runProfileAnalysisInSlices(
      _dive(depth: 60, minutes: 120, step: 5),
    ).whenComplete(() => done = true);

    // What Skip and the sweep's own check for it need.
    var turns = 0;
    while (!done) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
      turns++;
    }

    expect((await analysis).ndlCurve.any((ndl) => ndl < 0), isTrue);
    expect(turns, greaterThan(10));
  });
}
