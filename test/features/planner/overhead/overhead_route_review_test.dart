import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_calculator.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_outcome_service.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

/// Regressions for the fifth review of PR #5536 (issue #5534): the route's
/// current, its returns and the team check.
const _air = GasMix(o2: 21);

PlanSegment _seg(String id, double depth, int seconds, int order) =>
    PlanSegment(
      id: id,
      targetDepth: depth,
      durationSeconds: seconds,
      tankId: 'back',
      gasMix: _air,
      order: order,
    );

RouteMarker _at(String after, String label, {PassageInfo? next}) => RouteMarker(
  id: 'at-$after',
  afterSegmentId: after,
  kind: RouteMarkerKind.junction,
  label: label,
  next: next ?? PassageInfo.empty,
);

RouteMarker _backTo(String after, String label) => RouteMarker(
  id: 'back-$after',
  afterSegmentId: after,
  kind: RouteMarkerKind.turnBack,
  label: label,
);

domain.DivePlan _plan(
  List<PlanSegment> segments, {
  List<RouteMarker> markers = const [],
  List<OverheadBuddy> team = const [],
  double volume = 24,
  domain.TurnPressureRule rule = domain.TurnPressureRule.thirds,
  double? fraction,
}) => domain.DivePlan(
  id: 'cave',
  name: 'Cave',
  mode: domain.PlanMode.oc,
  turnPressureRule: rule,
  turnPressureFraction: fraction,
  sacBottom: 20,
  sacDeco: 20,
  sacStressed: 20,
  reservePressure: 50,
  tanks: [
    DiveTank(
      id: 'back',
      volume: volume,
      startPressure: 230,
      gasMix: _air,
      role: TankRole.backGas,
    ),
  ],
  segments: segments,
  overhead: PlanOverhead(markers: markers, team: team),
  createdAt: DateTime.utc(2026, 12, 13),
  updatedAt: DateTime.utc(2026, 12, 13),
);

PlanOutcome _compute(domain.DivePlan plan) => const PlanEngine(
  config: PlanEngineConfig(gasModel: GasModel.ideal),
).compute(plan);

void main() {
  test('the check looks just before a loop opens a shorter exit', () {
    // In along the main line to T0 and T1, then a loop from T1 back to T0
    // that ends at 2411 s, off the check's 30 s grid. Until the loop is
    // swum end to end the exit runs back round it; at 2411 s it opens.
    final outcome = _compute(
      _plan(
        [
          _seg('down', 12, 60, 0),
          _seg('main1', 12, 600, 1),
          _seg('main2', 12, 600, 2),
          _seg('loop', 12, 1151, 3),
        ],
        markers: [_at('main1', 'T0'), _at('main2', 'T1'), _at('loop', 'T0')],
        volume: 11,
        rule: domain.TurnPressureRule.allUsable,
      ),
    );
    final shortfall = outcome.overhead!.shortfall!;
    expect(shortfall.atSeconds, 2410);
  });

  test('a team shortfall names its donor and partner', () {
    final outcome = _compute(
      _plan(
        [_seg('down', 30, 120, 0), _seg('in', 30, 20 * 60, 1)],
        volume: 11,
        rule: domain.TurnPressureRule.allUsable,
        team: const [
          OverheadBuddy(
            id: 'b',
            name: 'Ben',
            sacLitersPerMinute: 20,
            cylinderLiters: 24,
            startBar: 230,
            reserveBar: 50,
          ),
        ],
      ),
    );
    final issue = outcome.issues.singleWhere(
      (i) => i.type == PlanIssueType.overheadShortfall,
    );
    expect(issue.people, hasLength(2));
    expect(
      issue.people,
      containsAll([
        const PlanIssuePerson.planDiver(),
        const PlanIssuePerson.buddy(name: 'Ben', number: 1),
      ]),
    );
  });

  test('an air break on back gas counts in the ascent check', () {
    final outcome = _compute(
      _plan([_seg('down', 30, 120, 0), _seg('in', 30, 15 * 60, 1)]),
    );
    final end = outcome.runtimeSeconds + 1000;
    // A stop on a deco cylinder with five minutes of its ten on back gas.
    final withBreak = outcome.copyWith(
      schedule: [
        PlanScheduleRow(
          kind: PlanScheduleRowKind.stop,
          depthMeters: 6,
          durationSeconds: 600,
          runtimeSeconds: end,
          gasFO2: 0.5,
          gasFHe: 0,
          tankId: 'deco',
          airBreakSeconds: 300,
          airBreakTankId: 'back',
        ),
      ],
    );
    final liters = overheadAscentLitersShared(
      withBreak.overhead!,
      withBreak,
      const DiveEnvironment(),
    );
    expect(
      liters,
      closeTo(20 * const DiveEnvironment().pressureAtDepth(6) * 5, 1e-6),
    );
  });

  test('a stop on back gas charges none of its break on another', () {
    final outcome = _compute(
      _plan([_seg('down', 30, 120, 0), _seg('in', 30, 15 * 60, 1)]),
    );
    final end = outcome.runtimeSeconds + 1000;
    final withBreak = outcome.copyWith(
      schedule: [
        PlanScheduleRow(
          kind: PlanScheduleRowKind.stop,
          depthMeters: 6,
          durationSeconds: 600,
          runtimeSeconds: end,
          gasFO2: 0.21,
          gasFHe: 0,
          tankId: 'back',
          airBreakSeconds: 120,
          airBreakTankId: 'deco',
        ),
      ],
    );
    final liters = overheadAscentLitersShared(
      withBreak.overhead!,
      withBreak,
      const DiveEnvironment(),
    );
    expect(
      liters,
      closeTo(20 * const DiveEnvironment().pressureAtDepth(6) * 8, 1e-6),
    );
  });

  test('a current flowing out helps a loop swum towards the entrance', () {
    // The loop from T1 runs back to T0, nearer the entrance: a current
    // that flows out is with the team on it and against them going back.
    final route = overheadRouteFor(
      _plan(
        [
          _seg('down', 12, 60, 0),
          _seg('main1', 12, 600, 1),
          _seg('main2', 12, 600, 2),
          _seg('loop', 12, 600, 3),
        ],
        markers: [
          _at('main1', 'T0'),
          _at(
            'main2',
            'T1',
            next: const PassageInfo(currentMetersPerMinute: 10),
          ),
          _at('loop', 'T0'),
        ],
      ),
    )!;
    final loop = route.passages.singleWhere(
      (p) => p.fromNode == 'T1' && p.toNode == 'T0',
    );
    // Team pace 15 m/min: with the current at 25, against it at 5.
    expect(loop.backwardFactor(15), closeTo(25 / 5, 1e-9));
    expect(loop.forwardBlocked(15), isFalse);
  });

  test('the way back to a junction is the one that needs the least gas', () {
    // A short way round to T2 by T3, back to T1 that way, then the long
    // passage from T1 to T2 and a side passage from T2. Back to T1 from
    // there takes the shortcut by T3, not the long passage just swum: at one
    // depth the shorter swim needs less gas (issue #6156).
    final route = overheadRouteFor(
      _plan(
        [
          _seg('down', 12, 60, 0),
          _seg('main', 12, 600, 1),
          _seg('p2', 12, 120, 2),
          _seg('p3', 12, 120, 3),
          _seg('p3b', 12, 60, 4),
          _seg('p1', 12, 900, 5),
          _seg('p4', 12, 300, 6),
        ],
        markers: [
          _at('main', 'T1'),
          _at('p2', 'T3'),
          _at('p3', 'T2'),
          _backTo('p3b', 'T1'),
          _at('p1', 'T2'),
          _backTo('p4', 'T1'),
        ],
      ),
    )!;
    final back = route.generatedAfter['p4']!;
    expect(back.fold(0, (sum, s) => sum + s.durationSeconds), 300 + 120 + 120);
  });

  test('the team check charges no exit climb above the first stop', () {
    // 40 m for half an hour owes stops: the engine ends the exit's climb at
    // the first, and the ascent check charges the rest.
    final plan = _plan([_seg('down', 40, 120, 0), _seg('in', 40, 30 * 60, 1)]);
    final engine = _compute(plan).overhead!;
    final untrimmed = const OverheadCalculator().compute(
      route: engine.route,
      divers: [for (final d in engine.divers) d.diver],
      environment: PlanEngine.environmentFor(plan),
      fraction: engine.fraction,
      problemSolvingMinutes: engine.problemSolvingMinutes,
      stressFactor: engine.stressFactor,
      reserveBar: engine.reserveBar,
    );
    expect(
      engine.divers.single.needLiters,
      lessThan(untrimmed.divers.single.needLiters),
    );
  });

  test('an exit current blocks raises no ascent warning', () {
    final plan = _plan([_seg('down', 30, 120, 0), _seg('in', 30, 15 * 60, 1)]);
    final outcome = _compute(
      plan.copyWith(
        overhead: const PlanOverhead(
          entrancePassage: PassageInfo(currentMetersPerMinute: -20),
        ),
      ),
    );
    final types = outcome.issues.map((i) => i.type);
    expect(types, contains(PlanIssueType.overheadBlockedByCurrent));
    expect(types, isNot(contains(PlanIssueType.overheadAscentNotCovered)));
  });

  test('a stored plan carries the exit at the rates the engine flies', () {
    // A descent split at the configured rate: at 10 m/min, not the 18 the
    // plan would fall back to, it leaves less time on the bottom.
    final plan = _plan([
      _seg('down', 30, 10 * 60, 0).copyWith(splitAtConfiguredRate: true),
    ]);
    const config = PlanEngineConfig(descentRate: 10);
    final stored = divePlanForStorage(stateFromDivePlan(plan), config);
    int generated(domain.DivePlan p) => p.segments
        .where(isOverheadGeneratedSegment)
        .fold(0, (sum, s) => sum + s.durationSeconds);
    expect(
      generated(stored),
      generated(
        withOverheadSegments(
          plan,
          descentRate: 10,
          ascentRate: config.ascentRate,
        ),
      ),
    );
    expect(generated(stored), isNot(generated(withOverheadSegments(plan))));
  });
}
