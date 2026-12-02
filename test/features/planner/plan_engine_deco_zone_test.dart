import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

/// Issue #5275: the plan carries the deco zone beside its ceiling.

const _air = GasMix(o2: 21);
const _bottomMix = GasMix(o2: 18, he: 45);

const _airTank = DiveTank(
  id: 'bottom',
  volume: 24,
  startPressure: 232,
  gasMix: _air,
);
const _trimixTanks = [
  DiveTank(id: 'bottom', volume: 24, startPressure: 232, gasMix: _bottomMix),
  DiveTank(
    id: 'ean50',
    volume: 11,
    startPressure: 207,
    gasMix: GasMix(o2: 50),
    role: TankRole.deco,
  ),
  DiveTank(
    id: 'o2',
    volume: 11,
    startPressure: 207,
    gasMix: GasMix(o2: 100),
    role: TankRole.deco,
  ),
];

domain.DivePlan _plan({
  required double depth,
  required int minutes,
  List<DiveTank> tanks = const [_airTank],
  GasMix mix = _air,
  int gfLow = 30,
  int gfHigh = 70,
  domain.PlanMode mode = domain.PlanMode.oc,
}) => domain.DivePlan(
  id: 'plan-1',
  name: 'Deco zone test',
  mode: mode,
  gfLow: gfLow,
  gfHigh: gfHigh,
  tanks: tanks,
  segments: [
    PlanSegment.travel(
      id: 'descent',
      fromDepth: 0,
      targetDepth: depth,
      tankId: tanks.first.id,
      gasMix: mix,
      order: 0,
      ratePerMinute: 18,
    ),
    PlanSegment.hold(
      id: 'bottom-leg',
      depth: depth,
      durationMinutes: minutes,
      tankId: tanks.first.id,
      gasMix: mix,
      order: 1,
    ),
  ],
  createdAt: DateTime(2026, 12, 2),
  updatedAt: DateTime(2026, 12, 2),
);

domain.DivePlan _trimix({int gfLow = 30, int gfHigh = 70}) => _plan(
  depth: 60,
  minutes: 25,
  tanks: _trimixTanks,
  mix: _bottomMix,
  gfLow: gfLow,
  gfHigh: gfHigh,
);

domain.DivePlan _ccr({
  required double depth,
  required int minutes,
  required double setpoint,
}) => _plan(
  depth: depth,
  minutes: minutes,
  mix: _bottomMix,
  mode: domain.PlanMode.ccr,
  tanks: const [
    DiveTank(
      id: 'dil',
      volume: 3,
      startPressure: 200,
      gasMix: _bottomMix,
      role: TankRole.diluent,
    ),
    DiveTank(
      id: 'bo',
      volume: 24,
      startPressure: 232,
      gasMix: GasMix(o2: 18, he: 35),
      role: TankRole.bailout,
    ),
  ],
).copyWith(setpointLow: setpoint, setpointHigh: setpoint);

double _zoneAtBottom(PlanOutcome outcome) =>
    outcome.decoZoneTrace.lastWhere((s) => s.depthMeters == 60).zoneMeters;

void main() {
  const engine = PlanEngine();

  test('a deco plan traces the zone at every ceiling sample', () {
    final outcome = engine.compute(_trimix());
    expect(
      outcome.decoZoneTrace.map((s) => s.seconds),
      outcome.ceilingTrace.map((c) => c.$1),
    );
    expect(outcome.decoZoneEntryMeters, closeTo(45, 1.5));
    expect(
      outcome.decoZoneEntryMeters,
      greaterThan(outcome.stops.first.depthMeters),
    );
  });

  test('the diver is in the zone at the first stop', () {
    final outcome = engine.compute(_trimix());
    final atStop = outcome.decoZoneTrace.firstWhere(
      (s) => s.seconds >= outcome.stops.first.arrivalRuntimeSeconds,
    );
    expect(atStop.depthMeters, lessThan(atStop.zoneMeters));
    expect(
      outcome.decoZoneEntry!.seconds,
      lessThan(outcome.stops.first.arrivalRuntimeSeconds),
    );
  });

  test('a no-deco plan has no trace and no entry', () {
    final outcome = engine.compute(_plan(depth: 12, minutes: 40));
    expect(outcome.decoZoneTrace, isEmpty);
    expect(outcome.decoZoneEntryMeters, isNull);
  });

  test('withIssues keeps the trace', () {
    final outcome = engine.compute(_trimix());
    final more = outcome.withIssues([
      const PlanIssue(
        type: PlanIssueType.ceilingViolated,
        severity: PlanIssueSeverity.critical,
        message: 'x',
      ),
    ]);
    expect(more.decoZoneTrace, outcome.decoZoneTrace);
  });

  test('gradient factors leave the bottom and the entry alone', () {
    final low = engine.compute(_trimix(gfLow: 20, gfHigh: 60));
    final high = engine.compute(_trimix(gfLow: 60, gfHigh: 90));
    expect(_zoneAtBottom(low), closeTo(_zoneAtBottom(high), 1e-9));
    expect(low.decoZoneEntryMeters, closeTo(high.decoZoneEntryMeters!, 0.3));
  });

  test('a CCR plan loads the zone from the loop', () {
    double bottom(double setpoint) => _zoneAtBottom(
      engine.compute(_ccr(depth: 60, minutes: 25, setpoint: setpoint)),
    );
    expect(bottom(1.3), lessThan(bottom(0.7)));
  });

  test('a bailout traces its own zone to the surface', () {
    final bailout = const BailoutSolver().solve(
      _ccr(depth: 60, minutes: 25, setpoint: 1.3),
    )!;
    expect(
      bailout.decoZoneTrace.map((s) => s.seconds),
      bailout.ceilingTrace.map((c) => c.$1),
    );
    expect(bailout.decoZoneEntryMeters, inInclusiveRange(30, 60));
    expect(bailout.decoZoneTrace.last.depthMeters, 0);
  });

  test('a bailout that owes nothing has no zone', () {
    final bailout = const BailoutSolver().solve(
      _ccr(depth: 25, minutes: 6, setpoint: 1.3),
    )!;
    expect(bailout.ceilingTrace.every((c) => c.$2 <= 0.05), isTrue);
    expect(bailout.decoZoneTrace, isEmpty);
    expect(bailout.decoZoneEntryMeters, isNull);
  });

  test('a bailout is gated by its own ceiling, not by the loop plan', () {
    final plan = _ccr(
      depth: 30,
      minutes: 10,
      setpoint: 1.4,
    ).copyWith(gfLow: 30, gfHigh: 70);
    expect(engine.compute(plan).decoZoneTrace, isEmpty);
    final bailout = const BailoutSolver().solve(plan)!;
    expect(bailout.ceilingTrace.any((c) => c.$2 > 0.05), isTrue);
    expect(bailout.decoZoneTrace, isNotEmpty);
  });

  test('a 100 m trimix plan enters the zone far below its first stop', () {
    const mix = GasMix(o2: 12, he: 60);
    final outcome = engine.compute(
      _plan(
        depth: 100,
        minutes: 20,
        mix: mix,
        tanks: [
          _trimixTanks.first.copyWith(gasMix: mix),
          ..._trimixTanks.skip(1),
        ],
      ),
    );
    expect(outcome.stops.first.depthMeters, greaterThan(50));
    expect(outcome.decoZoneEntryMeters, inInclusiveRange(75, 92));
  });

  test('a long stop minimum does not move the entry', () {
    const tanks = [
      _airTank,
      DiveTank(
        id: 'ean50',
        volume: 24,
        startPressure: 300,
        gasMix: GasMix(o2: 50),
        role: TankRole.deco,
      ),
    ];
    final plan = _plan(depth: 40, minutes: 40, tanks: tanks);
    final base = engine.compute(plan).decoZoneEntryMeters!;
    expect(base, closeTo(29.5, 0.5));
    for (final minutes in [10, 20, 40]) {
      final held = engine.compute(
        plan.copyWith(stopMinimums: {18: minutes * 60}),
      );
      expect(held.decoZoneEntryMeters, closeTo(base, 0.01), reason: '$minutes');
    }
  });

  group('with the stops entered by hand', () {
    /// 60 m for 22 min on trimix, then every stop as its own segment.
    domain.DivePlan byHand({
      required int oxygenMinutes,
      domain.PlanMode mode = domain.PlanMode.oc,
    }) {
      const ean50 = GasMix(o2: 50);
      const oxygen = GasMix(o2: 100);
      final segments = <PlanSegment>[];
      var depth = 0.0;
      void go(double to, int minutes, String tank, GasMix mix) {
        segments
          ..add(
            PlanSegment.travel(
              id: 'to-$to',
              fromDepth: depth,
              targetDepth: to,
              tankId: tank,
              gasMix: mix,
              order: segments.length,
              ratePerMinute: to > depth ? 18 : 9,
            ),
          )
          ..add(
            PlanSegment.hold(
              id: 'at-$to',
              depth: to,
              durationMinutes: minutes,
              tankId: tank,
              gasMix: mix,
              order: segments.length + 1,
            ),
          );
        depth = to;
      }

      go(60, 22, 'bottom', _bottomMix);
      go(24, 1, 'bottom', _bottomMix);
      for (final (stop, minutes) in [(21.0, 3), (18.0, 3), (15.0, 4)]) {
        go(stop, minutes, 'ean50', ean50);
      }
      go(12, 6, 'ean50', ean50);
      go(9, 9, 'ean50', ean50);
      go(6, oxygenMinutes, 'o2', oxygen);
      return domain.DivePlan(
        id: 'by-hand',
        name: 'By hand',
        mode: mode,
        gfLow: 30,
        gfHigh: 70,
        tanks: _trimixTanks,
        segments: segments,
        createdAt: DateTime(2026, 12, 3),
        updatedAt: DateTime(2026, 12, 3),
      );
    }

    for (final minutes in [10, 15, 20, 25]) {
      test('$minutes min of oxygen at 6 m does not move the entry', () {
        expect(
          engine.compute(byHand(oxygenMinutes: minutes)).decoZoneEntryMeters,
          closeTo(45.3, 0.5),
        );
      });
    }
  });

  test('a deep second level is still bottom', () {
    final plan = _plan(
      depth: 60,
      minutes: 15,
      tanks: _trimixTanks,
      mix: _bottomMix,
    );
    final twoLevels = plan.copyWith(
      segments: [
        ...plan.segments,
        PlanSegment.travel(
          id: 'up',
          fromDepth: 60,
          targetDepth: 30,
          tankId: 'bottom',
          gasMix: _bottomMix,
          order: 2,
          ratePerMinute: 9,
        ),
        PlanSegment.hold(
          id: 'second',
          depth: 30,
          durationMinutes: 30,
          tankId: 'bottom',
          gasMix: _bottomMix,
          order: 3,
        ),
      ],
    );
    expect(
      engine.compute(twoLevels).decoZoneEntryMeters,
      inInclusiveRange(20, 30),
    );
  });

  test(
    'a bailout worst case on a hand-entered stop keeps the bottom entry',
    () {
      final plan = _ccr(depth: 40, minutes: 25, setpoint: 1.3);
      final withStop = plan.copyWith(
        segments: [
          ...plan.segments,
          PlanSegment.travel(
            id: 'up',
            fromDepth: 40,
            targetDepth: 12,
            tankId: 'dil',
            gasMix: _bottomMix,
            order: 2,
            ratePerMinute: 9,
          ),
          PlanSegment.hold(
            id: 'stop',
            depth: 12,
            durationMinutes: 90,
            tankId: 'dil',
            gasMix: _bottomMix,
            order: 3,
          ),
        ],
      );
      final bottomEnd = engine.compute(plan).ascentStartSeconds!;
      final bailout = const BailoutSolver().solve(withStop)!;
      expect(bailout.ascentStartSeconds, lessThanOrEqualTo(bottomEnd));
      // Where the loop left the bottom, not where it left the stop.
      expect(engine.compute(withStop).ascentStartSeconds, bottomEnd);
    },
  );
}
