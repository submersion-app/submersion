import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/max_segment_duration.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

// The longest whole-minute duration a segment can take before a gas limit is
// reached (issue #5426).

const _air = GasMix(o2: 21, he: 0);
const _backGas = DiveTank(
  id: 'bg',
  volume: 12.0,
  startPressure: 200,
  gasMix: _air,
  role: TankRole.backGas,
);

domain.DivePlan _ocPlan({
  List<DiveTank> tanks = const [_backGas],
  List<PlanSegment>? segments,
  domain.TurnPressureRule? turnRule,
  int bottomMinutes = 20,
}) => domain.DivePlan(
  id: 'plan-oc',
  name: 'Square',
  mode: domain.PlanMode.oc,
  gfLow: 50,
  gfHigh: 80,
  reservePressure: 50,
  turnPressureRule: turnRule,
  tanks: tanks,
  segments:
      segments ??
      [
        PlanSegment.travel(
          id: 'down',
          fromDepth: 0,
          targetDepth: 20,
          tankId: 'bg',
          gasMix: _air,
          ratePerMinute: 18,
        ),
        PlanSegment.hold(
          id: 'bottom',
          depth: 20,
          durationMinutes: bottomMinutes,
          tankId: 'bg',
          gasMix: _air,
          order: 1,
        ),
      ],
  createdAt: DateTime(2026, 12, 6),
  updatedAt: DateTime(2026, 12, 6),
);

const _solver = MaxSegmentDurationSolver();

/// The engine's own verdict on [plan] with [segmentId] at [minutes].
SegmentGasBreach? _breachAt(
  domain.DivePlan plan,
  String segmentId,
  int minutes,
) {
  final probe = withSegmentMinutes(plan, segmentId, minutes);
  final config = const PlanEngineConfig().resolvedFor(probe);
  return firstGasBreach(
    PlanEngine(config: config).compute(probe),
    planMayHaveBailout(probe)
        ? BailoutSolver(config: config).solve(probe)
        : null,
    reservePressure: config.reservePressure,
  );
}

void main() {
  group('square OC profile', () {
    test('finds the last minute that keeps every gas limit', () {
      final plan = _ocPlan();
      final result = _solver.solve(plan, segmentId: 'bottom');
      expect(result.status, MaxSegmentDurationStatus.found);
      final max = result.maxMinutes!;
      expect(max, greaterThan(20));
      expect(_breachAt(plan, 'bottom', max), isNull);
      final breach = _breachAt(plan, 'bottom', max + 1);
      expect(breach, isNotNull);
      expect(result.limit, breach);
    });

    test('names the reserve when no turn rule is set', () {
      final result = _solver.solve(_ocPlan(), segmentId: 'bottom');
      // Minimum gas or the reserve; with no turn rule, never the turn.
      expect(result.limit!.limit, isNot(SegmentGasLimit.turnPressure));
      expect(result.limit!.tankId, 'bg');
    });

    test('a thirds turn rule shortens the maximum and names the turn', () {
      // A short bottom: thirds of a single 12 L turn early.
      final free = _solver.solve(
        _ocPlan(bottomMinutes: 5),
        segmentId: 'bottom',
      );
      final thirds = _solver.solve(
        _ocPlan(bottomMinutes: 5, turnRule: domain.TurnPressureRule.thirds),
        segmentId: 'bottom',
      );
      expect(thirds.status, MaxSegmentDurationStatus.found);
      expect(thirds.maxMinutes, lessThan(free.maxMinutes!));
      expect(thirds.limit!.limit, SegmentGasLimit.turnPressure);
    });
  });

  group('states', () {
    test('a segment already too long finds the shorter maximum', () {
      // 60 minutes at 20 m is past every limit of a single 12 L.
      final plan = _ocPlan(bottomMinutes: 60);
      expect(_breachAt(plan, 'bottom', 60), isNotNull);
      final result = _solver.solve(plan, segmentId: 'bottom');
      expect(result.status, MaxSegmentDurationStatus.found);
      final max = result.maxMinutes!;
      expect(max, lessThan(60));
      expect(_breachAt(plan, 'bottom', max), isNull);
      expect(result.limit, _breachAt(plan, 'bottom', max + 1));
      // The same answer as from a duration within the limit.
      expect(_solver.solve(_ocPlan(), segmentId: 'bottom').maxMinutes, max);
    });

    test('a limit broken even at one minute reports it instead of a '
        'maximum', () {
      // Filled below the reserve: any breathing breaks it.
      final plan = _ocPlan(
        tanks: [_backGas.copyWith(volume: 3.0, startPressure: 40)],
      );
      expect(_breachAt(plan, 'bottom', 1), isNotNull);
      final result = _solver.solve(plan, segmentId: 'bottom');
      expect(result.status, MaxSegmentDurationStatus.alreadyExceeded);
      expect(result.maxMinutes, isNull);
      expect(result.limit, isNotNull);
    });

    test('a leg stretched across a depth change is not applicable', () {
      final result = _solver.solve(_ocPlan(), segmentId: 'down');
      expect(result.status, MaxSegmentDurationStatus.notApplicable);
    });

    test('an unknown segment is not applicable', () {
      final result = _solver.solve(_ocPlan(), segmentId: 'nope');
      expect(result.status, MaxSegmentDurationStatus.notApplicable);
    });

    test('cylinders without a start pressure leave it unknown', () {
      final plan = _ocPlan(
        tanks: const [
          DiveTank(
            id: 'bg',
            volume: 12.0,
            gasMix: _air,
            role: TankRole.backGas,
          ),
        ],
      );
      final result = _solver.solve(plan, segmentId: 'bottom');
      expect(result.status, MaxSegmentDurationStatus.unknown);
    });

    test('no limit within the cap reads as no limit', () {
      final plan = _ocPlan(
        tanks: [_backGas.copyWith(volume: 200.0, startPressure: 300)],
      );
      final result = const MaxSegmentDurationSolver(
        capMinutes: 30,
      ).solve(plan, segmentId: 'bottom');
      expect(result.status, MaxSegmentDurationStatus.noLimit);
      expect(result.maxMinutes, 30);
    });

    test('a segment already past the cap reads no limit up to its own '
        'duration, never below it', () {
      final plan = _ocPlan(
        tanks: [_backGas.copyWith(volume: 200.0, startPressure: 300)],
        bottomMinutes: 40,
      );
      final result = const MaxSegmentDurationSolver(
        capMinutes: 30,
      ).solve(plan, segmentId: 'bottom');
      expect(result.status, MaxSegmentDurationStatus.noLimit);
      expect(result.maxMinutes, 40);
    });
  });

  group('multi-level', () {
    List<PlanSegment> twoLevels({required bool withSecond}) => [
      PlanSegment.travel(
        id: 'down',
        fromDepth: 0,
        targetDepth: 25,
        tankId: 'bg',
        gasMix: _air,
        ratePerMinute: 18,
      ),
      PlanSegment.hold(
        id: 'deep',
        depth: 25,
        durationMinutes: 10,
        tankId: 'bg',
        gasMix: _air,
        order: 1,
      ),
      if (withSecond) ...[
        PlanSegment.travel(
          id: 'up',
          fromDepth: 25,
          targetDepth: 15,
          tankId: 'bg',
          gasMix: _air,
          ratePerMinute: 9,
          order: 2,
        ),
        PlanSegment.hold(
          id: 'shallow',
          depth: 15,
          durationMinutes: 15,
          tankId: 'bg',
          gasMix: _air,
          order: 3,
        ),
      ],
    ];

    test('the gas of the following segments counts', () {
      final alone = _solver.solve(
        _ocPlan(segments: twoLevels(withSecond: false)),
        segmentId: 'deep',
      );
      final followed = _solver.solve(
        _ocPlan(segments: twoLevels(withSecond: true)),
        segmentId: 'deep',
      );
      expect(followed.maxMinutes, lessThan(alone.maxMinutes!));
    });

    test('a later level segment can be extended on its own', () {
      final plan = _ocPlan(segments: twoLevels(withSecond: true));
      final result = _solver.solve(plan, segmentId: 'shallow');
      expect(result.status, MaxSegmentDurationStatus.found);
      expect(result.maxMinutes, greaterThan(15));
      // Only the open segment changes.
      final probe = withSegmentMinutes(plan, 'shallow', result.maxMinutes!);
      final deep = probe.segments.firstWhere((s) => s.id == 'deep');
      expect(deep.durationSeconds, 10 * 60);
    });
  });

  group('loop plan', () {
    const diluent = GasMix(o2: 18, he: 45);
    const bailoutGas = GasMix(o2: 18, he: 35);
    domain.DivePlan ccr(double bailoutVolume) => domain.DivePlan(
      id: 'plan-ccr',
      name: 'Loop',
      mode: domain.PlanMode.ccr,
      gfLow: 50,
      gfHigh: 80,
      reservePressure: 50,
      tanks: [
        const DiveTank(
          id: 'dil',
          volume: 3.0,
          startPressure: 200,
          gasMix: diluent,
          role: TankRole.diluent,
        ),
        DiveTank(
          id: 'bo',
          volume: bailoutVolume,
          startPressure: 230,
          gasMix: bailoutGas,
          role: TankRole.bailout,
        ),
      ],
      segments: [
        PlanSegment.travel(
          id: 'down',
          fromDepth: 0,
          targetDepth: 50,
          tankId: 'dil',
          gasMix: diluent,
          ratePerMinute: 18,
        ),
        PlanSegment.hold(
          id: 'bottom',
          depth: 50,
          durationMinutes: 5,
          tankId: 'dil',
          gasMix: diluent,
          order: 1,
        ),
      ],
      createdAt: DateTime(2026, 12, 6),
      updatedAt: DateTime(2026, 12, 6),
    );

    test('the bailout reserve is the limit', () {
      final result = _solver.solve(ccr(24), segmentId: 'bottom');
      expect(result.status, MaxSegmentDurationStatus.found);
      expect(result.limit!.limit, SegmentGasLimit.bailoutReserve);
      expect(result.limit!.tankId, 'bo');
    });

    test('more bailout gas allows a longer segment', () {
      final small = _solver.solve(ccr(24), segmentId: 'bottom');
      final large = _solver.solve(ccr(36), segmentId: 'bottom');
      expect(large.maxMinutes, greaterThan(small.maxMinutes!));
    });
  });

  group('notes', () {
    test('a decompression obligation at the maximum is a note', () {
      // 20 min at 20 m on air is inside the NDL; a big cylinder carries the
      // dive well past it.
      final plan = _ocPlan(
        tanks: [_backGas.copyWith(volume: 50.0, startPressure: 300)],
      );
      final result = _solver.solve(plan, segmentId: 'bottom');
      expect(result.status, MaxSegmentDurationStatus.found);
      expect(result.notes, contains(MaxDurationNote.decompression));
    });

    test('CNS over its limit at the maximum is a note, not a limit', () {
      const nitrox = GasMix(o2: 50, he: 0);
      final plan = _ocPlan(
        tanks: const [
          DiveTank(
            id: 'bg',
            volume: 50.0,
            startPressure: 300,
            gasMix: nitrox,
            role: TankRole.backGas,
          ),
        ],
        segments: [
          PlanSegment.travel(
            id: 'down',
            fromDepth: 0,
            targetDepth: 21,
            tankId: 'bg',
            gasMix: nitrox,
            ratePerMinute: 18,
          ),
          PlanSegment.hold(
            id: 'bottom',
            depth: 21,
            durationMinutes: 10,
            tankId: 'bg',
            gasMix: nitrox,
            order: 1,
          ),
        ],
      );
      final result = _solver.solve(plan, segmentId: 'bottom');
      expect(result.status, MaxSegmentDurationStatus.found);
      expect(result.maxMinutes, greaterThan(60));
      expect(result.notes, contains(MaxDurationNote.cnsCritical));
      expect(result.notes, isNot(contains(MaxDurationNote.cnsHigh)));
    });
  });
}
