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
    final plan = _ccr(depth: 40, minutes: 25, setpoint: 1.4);
    final bailout = const BailoutSolver().solve(plan)!;
    final owes = bailout.ceilingTrace.any((c) => c.$2 > 0.05);
    expect(bailout.decoZoneTrace.isNotEmpty, owes);
    expect(owes, isTrue, reason: 'the case needs a bailout that owes deco');
  });
}
