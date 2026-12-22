import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/data/services/gas_analysis_service.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/dive_gas_drawdowns.dart';

/// Issue #5308: every breakdown splits the cylinders' logged drops, so the
/// parts add up to the Cylinders card and their mean is the dive's rate.
void main() {
  // Example A: 55 minutes, a 3.5-minute surface interval mid-dive, and a
  // transmitter that stopped after six minutes.
  final profile = [
    const DiveProfilePoint(timestamp: 0, depth: 0),
    for (var t = 10; t <= 300; t += 10)
      DiveProfilePoint(timestamp: t, depth: t < 60 ? t / 10 : 6),
    for (var t = 320; t <= 530; t += 10)
      DiveProfilePoint(timestamp: t, depth: 0.5),
    for (var t = 540; t <= 3300; t += 10)
      DiveProfilePoint(timestamp: t, depth: t < 3200 ? 7 : 4),
    const DiveProfilePoint(timestamp: 3330, depth: 0),
  ];
  const tank = DiveTank(
    id: 't',
    volume: 11.1,
    startPressure: 204,
    endPressure: 81,
  );
  final dive = Dive(
    id: 'd',
    dateTime: DateTime(2024, 11, 3),
    runtime: const Duration(seconds: 3330),
    avgDepth: 5.7,
    tanks: const [tank],
    profile: profile,
  );
  final pressures = {
    't': [
      for (var t = 10; t <= 370; t += 5)
        TankPressurePoint(
          tankId: 't',
          timestamp: t,
          pressure: 204.5 - 18.6 * (t - 10) / 360,
        ),
    ],
  };

  double liters(List<SacSegment> segments) =>
      segments.fold(0.0, (sum, s) => sum + s.gasLiters!);
  double rmv(List<SacSegment> segments) =>
      liters(segments) /
      segments.fold(0.0, (sum, s) => sum + s.exposureBarMinutes!);

  for (final model in GasModel.values) {
    final service = GasAnalysisService(gasModel: model);
    final cylinder = service
        .calculateCylinderSac(
          dive: dive,
          profile: profile,
          tankPressures: pressures,
        )
        .single;

    test('time columns add up to the cylinder and its rate ($model)', () {
      final segments = service.calculateTimeSegments(
        profile: profile,
        tanks: dive.tanks,
        tankPressures: pressures,
      )!;
      expect(liters(segments), closeTo(cylinder.gasUsedLiters!, 1e-6));
      expect(rmv(segments), closeTo(dive.rmvFor(model)!, 1e-9));
      expect(rmv(segments), closeTo(cylinder.rmv!, 1e-9));
      // No column holds the mid-dive surface interval's minutes.
      final minutes = segments.fold(0, (sum, s) => sum + s.breathingSeconds!);
      expect(minutes, dive.gasUse!.seconds);
      expect(dive.gasUse!.seconds, lessThan(3330 - 200));
      // No column runs away: the rate past the series' end is no less real.
      for (final s in segments) {
        expect(s.rmvRate, lessThan(4 * cylinder.rmv!));
      }
    });

    test('phase rows add up to the cylinder and its rate ($model)', () {
      final segments = service.calculatePhaseSegments(
        profile: profile,
        tanks: dive.tanks,
        tankPressures: pressures,
      )!;
      expect(liters(segments), closeTo(cylinder.gasUsedLiters!, 1e-6));
      expect(rmv(segments), closeTo(dive.rmvFor(model)!, 1e-9));
    });
  }

  test('the pressure lane adds up to the dive SAC', () {
    final segments = const GasAnalysisService().calculateTimeSegments(
      profile: profile,
      tanks: dive.tanks,
      tankPressures: pressures,
    )!;
    final bar = segments.fold(0.0, (sum, s) => sum + s.gasConsumed);
    final exposure = segments.fold(
      0.0,
      (sum, s) => sum + s.exposureBarMinutes!,
    );
    expect(bar, closeTo(123, 1e-9));
    expect(bar / exposure, closeTo(dive.sac!, 1e-9));
  });

  test('time columns are five minutes of underwater time each', () {
    // The surface interval sits inside the second five recorded minutes.
    // Counting recorded time would leave that column short and shift every
    // column after it (PR review).
    final segments = const GasAnalysisService().calculateTimeSegments(
      profile: profile,
      tanks: dive.tanks,
      tankPressures: pressures,
    )!;
    final intervals = DiveGasDrawdowns.of(
      profile: profile,
      tanks: dive.tanks,
      gasSwitches: null,
      tankPressures: pressures,
      environment: DiveEnvironment.standard,
      gasModel: GasModel.ideal,
    ).intervals;
    expect(intervals.length, greaterThan(1));
    for (final s in segments.take(segments.length - 1)) {
      expect(s.breathingSeconds, 300);
    }
    // No column starts or ends inside the surface interval.
    for (final s in segments) {
      for (final edge in [s.startTimestamp, s.endTimestamp]) {
        expect(
          intervals.any((i) => edge >= i.start && edge <= i.end),
          isTrue,
          reason: 'edge $edge falls outside the underwater time',
        );
      }
    }
  });

  test('no pressures give no time columns', () {
    expect(
      const GasAnalysisService().calculateTimeSegments(
        profile: profile,
        tanks: const [DiveTank(id: 't', volume: 11.1)],
      ),
      isNull,
    );
  });

  test('a stage no switch places still adds up in the phase rows', () {
    // Back gas and a stage with logged pressures but no switch: the dive's
    // RMV counts the stage's gas, so the phases must too.
    const tanks = [
      DiveTank(id: 'back', volume: 12, startPressure: 200, endPressure: 100),
      DiveTank(
        id: 'stage',
        volume: 7,
        startPressure: 200,
        endPressure: 150,
        role: TankRole.stage,
        order: 1,
      ),
    ];
    final d = dive.copyWith(tanks: tanks);
    final segments = const GasAnalysisService(
      gasModel: GasModel.ideal,
    ).calculatePhaseSegments(profile: profile, tanks: tanks)!;
    final total = segments.fold(0.0, (sum, s) => sum + s.gasLiters!);
    expect(total, closeTo(100 * 12 + 50 * 7, 1e-6));
    expect(rmv(segments), closeTo(d.rmvFor(GasModel.ideal)!, 1e-9));
  });

  test('a runtime shortened by hand caps the columns as it caps the SAC', () {
    final short = dive.copyWith(runtime: const Duration(minutes: 40));
    final segments = const GasAnalysisService().calculateTimeSegments(
      profile: profile,
      tanks: short.tanks,
      tankPressures: pressures,
      runtimeSeconds: short.measuredRuntime!.inSeconds,
    )!;
    final bar = segments.fold(0.0, (sum, s) => sum + s.gasConsumed);
    final exposure = segments.fold(
      0.0,
      (sum, s) => sum + s.exposureBarMinutes!,
    );
    // The runtime is a length of underwater time, as the dive's SAC reads
    // it, and the columns hold all of the gas within it.
    final seconds = segments.fold(0, (sum, s) => sum + s.breathingSeconds!);
    expect(seconds, 40 * 60);
    expect(bar, closeTo(123, 1e-9));
    // The same time and depth as the Cylinders card's row (whose bar/min is
    // in litres per cylinder volume, so ideal gas compares bar with bar).
    final row = const GasAnalysisService(gasModel: GasModel.ideal)
        .calculateCylinderSac(
          dive: short,
          profile: profile,
          tankPressures: pressures,
        )
        .single;
    expect(row.usageDuration, const Duration(minutes: 40));
    expect(bar / exposure, closeTo(row.sacRate!, 1e-9));
  });

  test('a runtime shortened by hand caps every breakdown\'s bounds', () {
    // The gas already stops at the runtime; a segment's span must too, or
    // its duration and time range would hold the discarded tail (PR review).
    final runtime = const Duration(minutes: 40).inSeconds;
    const service = GasAnalysisService();
    final columns = service.calculateTimeSegments(
      profile: profile,
      tanks: dive.tanks,
      tankPressures: pressures,
      runtimeSeconds: runtime,
    )!;
    final cap = columns.last.endTimestamp;
    expect(cap, lessThan(profile.last.timestamp));
    final phases = service.calculatePhaseSegments(
      profile: profile,
      tanks: dive.tanks,
      tankPressures: pressures,
      runtimeSeconds: runtime,
    )!;
    final switches = service.calculateGasSwitchSegments(
      profile: profile,
      tanks: dive.tanks,
      gasSwitches: [
        GasSwitchWithTank(
          gasSwitch: GasSwitch(
            id: 'gs',
            diveId: 'd',
            timestamp: 0,
            tankId: 't',
            createdAt: DateTime(2026),
          ),
          tankName: 't',
          gasMix: 'air',
          o2Fraction: 0.21,
        ),
      ],
      tankPressures: pressures,
      runtimeSeconds: runtime,
    )!;
    for (final s in [...phases, ...switches]) {
      expect(s.endTimestamp, lessThanOrEqualTo(cap));
    }
    expect(phases.last.endTimestamp, cap);
    expect(switches.last.endTimestamp, cap);
  });

  test('a steady breather reads steady columns under real gas', () {
    // No transmitter, a flat 20 m profile: every column breathed alike, so
    // every column's RMV is the same under the real gas model, with no
    // climb from the compressibility of a draining cylinder (PR review).
    final flat = [
      for (var t = 0; t <= 3600; t += 30)
        DiveProfilePoint(timestamp: t, depth: 20),
    ];
    const tank = DiveTank(
      id: 't',
      volume: 11.1,
      startPressure: 230,
      endPressure: 50,
    );
    final segments = const GasAnalysisService().calculateTimeSegments(
      profile: flat,
      tanks: const [tank],
    )!;
    final first = segments.first.rmvRate!;
    for (final s in segments) {
      expect(s.rmvRate, closeTo(first, 1e-9));
    }
    final rows = const GasAnalysisService().calculateCylinderSac(
      dive: Dive(
        id: 'flat',
        dateTime: DateTime(2026),
        runtime: const Duration(hours: 1),
        avgDepth: 20,
        tanks: const [tank],
        profile: flat,
      ),
      profile: flat,
    );
    expect(liters(segments), closeTo(rows.single.gasUsedLiters!, 1e-6));
  });

  group('SacSegment.rmvRate without a recorded exposure', () {
    SacSegment segment({
      required double sacRate,
      required double gasConsumed,
      required double? gasLiters,
    }) => SacSegment(
      startTimestamp: 0,
      endTimestamp: 600,
      avgDepth: 10,
      minDepth: 10,
      maxDepth: 10,
      sacRate: sacRate,
      gasConsumed: gasConsumed,
      gasLiters: gasLiters,
    );

    test('scales the bar rate by the segment\'s litres per bar', () {
      final s = segment(sacRate: 0.5, gasConsumed: 10, gasLiters: 120);
      expect(s.rmvRate, closeTo(6, 1e-9));
    });

    test('is zero where no gas was used and unknown without litres', () {
      expect(segment(sacRate: 0, gasConsumed: 0, gasLiters: 0).rmvRate, 0);
      expect(segment(sacRate: 0, gasConsumed: 0, gasLiters: 5).rmvRate, isNull);
      expect(
        segment(sacRate: 0.5, gasConsumed: 10, gasLiters: null).rmvRate,
        isNull,
      );
    });
  });
}
