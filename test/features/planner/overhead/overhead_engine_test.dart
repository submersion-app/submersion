import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/agent_access/data/writes/families/dive_plan_fields.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/entities/segment_phase.dart';
import 'package:submersion/features/planner/domain/services/contingency_service.dart';
import 'package:submersion/features/planner/domain/services/flown_segment_ends.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_outcome_service.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_sketch.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/segment_chain.dart';

/// The engine on an overhead plan (issue #5534): the team turn replaces the
/// single-diver turn (D12), minimum gas is left out (D5) and the team check
/// raises its own issues.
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

domain.DivePlan _plan({
  required int minutesIn,
  PlanOverhead? overhead = const PlanOverhead(),
  domain.TurnPressureRule rule = domain.TurnPressureRule.thirds,
}) => withOverheadSegments(
  domain.DivePlan(
    id: 'cave',
    name: 'Cave',
    mode: domain.PlanMode.oc,
    turnPressureRule: rule,
    sacBottom: 20,
    sacStressed: 20,
    reservePressure: 50,
    tanks: const [
      DiveTank(
        id: 'back',
        volume: 24,
        startPressure: 230,
        gasMix: _air,
        role: TankRole.backGas,
      ),
    ],
    segments: [_seg('down', 12, 60, 0), _seg('in', 12, minutesIn * 60, 1)],
    overhead: overhead,
    createdAt: DateTime.utc(2026, 12, 8),
    updatedAt: DateTime.utc(2026, 12, 8),
  ),
);

/// A way in with a loop: T1, T2, then a passage that rises and drops
/// deeper than anywhere before and comes back to T2, where the team turns.
/// The exit runs flat at 12 m after the dive's deepest point.
domain.DivePlan _loopPlan() => withOverheadSegments(
  _plan(minutesIn: 20).copyWith(
    segments: [
      _seg('down', 12, 60, 0),
      _seg('main', 12, 480, 1),
      _seg('rise', 10, 300, 2),
      _seg('loopUp', 8, 600, 3),
      _seg('loopDown', 15, 600, 4),
    ],
    overhead: const PlanOverhead(
      markers: [
        RouteMarker(
          id: 'm1',
          afterSegmentId: 'main',
          kind: RouteMarkerKind.junction,
          label: 'T1',
        ),
        RouteMarker(
          id: 'm2',
          afterSegmentId: 'rise',
          kind: RouteMarkerKind.junction,
          label: 'T2',
        ),
        RouteMarker(
          id: 'm3',
          afterSegmentId: 'loopDown',
          kind: RouteMarkerKind.junction,
          label: 'T2',
        ),
      ],
    ),
  ),
);

PlanOutcome _compute(domain.DivePlan plan) => const PlanEngine(
  config: PlanEngineConfig(gasModel: GasModel.ideal),
).compute(plan);

void main() {
  test('a plan without overhead is computed as before', () {
    final outcome = _compute(_plan(minutesIn: 20, overhead: null));
    expect(outcome.overhead, isNull);
    final back = outcome.tankUsages.single;
    expect(back.minGasBar, isNotNull);
  });

  test('the back gas shows the team turn and no minimum gas', () {
    final outcome = _compute(_plan(minutesIn: 20));
    final overhead = outcome.overhead!;
    final back = outcome.tankUsages.single;
    // Thirds of 230 - 50 bar: turn at 170 bar.
    expect(back.turnPressureBar, closeTo(170, 1e-9));
    expect(overhead.turnByCylinder['back'], back.turnPressureBar);
    expect(back.minGasBar, isNull);
    expect(
      outcome.issues.map((i) => i.type),
      isNot(contains(PlanIssueType.minGasViolation)),
    );
  });

  test('the whole dive is computed: way in, exit and ascent', () {
    final outcome = _compute(_plan(minutesIn: 20));
    // 21 min in, 20 min out at 12 m, then the engine's own ascent.
    expect(outcome.runtimeSeconds, greaterThan(41 * 60));
  });

  test('a way in past the turn raises a critical issue', () {
    // 24 L x 60 bar = 1,440 L for the way in; at 20 L/min x 2.2 bar that is
    // about 33 minutes.
    final outcome = _compute(_plan(minutesIn: 60));
    final past = outcome.issues.firstWhere(
      (i) => i.type == PlanIssueType.overheadPastTurn,
    );
    expect(past.severity, PlanIssueSeverity.critical);
    expect(past.threshold, lessThan(past.value!));
  });

  test('a team member short of gas raises the worst-case issue', () {
    final outcome = _compute(
      _plan(
        minutesIn: 20,
        overhead: const PlanOverhead(
          team: [
            OverheadBuddy(
              id: 'b',
              name: 'B',
              sacLitersPerMinute: 30,
              cylinderLiters: 7,
              startBar: 200,
              reserveBar: 50,
            ),
          ],
        ),
      ),
    );
    final shortfall = outcome.issues.firstWhere(
      (i) => i.type == PlanIssueType.overheadShortfall,
    );
    expect(shortfall.severity, PlanIssueSeverity.critical);
    expect(shortfall.threshold, greaterThan(shortfall.value!));
  });

  test('the RMV and stress factor come from the settings when the plan '
      'sets none', () {
    final plan = _plan(
      minutesIn: 20,
    ).copyWith(clearSacBottom: true, clearSacStressed: true);
    final outcome = const PlanEngine(
      config: PlanEngineConfig(
        gasModel: GasModel.ideal,
        sacBottom: 12,
        sacStressedFactor: 1.5,
      ),
    ).compute(plan);
    final me = outcome.overhead!.divers.single.diver;
    expect(me.sacLitersPerMinute, 12);
    expect(me.stressedSacLitersPerMinute, closeTo(18, 1e-9));
    expect(outcome.overhead!.stressFactor, closeTo(1.5, 1e-9));
  });

  test('a current the team cannot swim against is critical', () {
    final outcome = _compute(
      _plan(
        minutesIn: 20,
        overhead: const PlanOverhead(
          entrancePassage: PassageInfo(currentMetersPerMinute: -20),
        ),
      ),
    );
    expect(
      outcome.issues.map((i) => i.type),
      contains(PlanIssueType.overheadBlockedByCurrent),
    );
  });

  group('route sketch', () {
    OverheadRoute route(List<RouteMarker> markers, {PassageInfo? entrance}) =>
        overheadRouteFor(
          _plan(
            minutesIn: 20,
            overhead: PlanOverhead(
              markers: markers,
              entrancePassage: entrance ?? PassageInfo.empty,
            ),
          ),
        )!;

    test('a straight way in runs straight down from the entrance', () {
      final sketch = OverheadSketch.layout(route(const []));
      expect(sketch.passages, hasLength(1));
      final p = sketch.passages.single;
      expect(p.from, (x: 0.0, y: 0.0));
      expect(p.to.x, closeTo(0, 1e-9));
      expect(p.to.y, lessThan(0));
      expect(p.onExit, isTrue);
      expect(sketch.toScale, isFalse);
    });

    test('a passage swum in and out is one stretch of run time (#5540)', () {
      final r = route(const []);
      final spans = r.passageSpans;
      expect(spans.keys, [r.passages.single.index]);
      final stretch = spans.values.single.single;
      expect(stretch.start, 0);
      expect(stretch.end, greaterThan(r.wayInSeconds));
    });

    test('a side passage turns off the main line', () {
      final plan = withOverheadSegments(
        _plan(minutesIn: 20).copyWith(
          segments: [
            _seg('down', 12, 60, 0),
            _seg('main', 12, 600, 1),
            _seg('side', 12, 300, 2),
            _seg('on', 12, 300, 3),
          ],
          overhead: const PlanOverhead(
            markers: [
              RouteMarker(
                id: 'm1',
                afterSegmentId: 'main',
                kind: RouteMarkerKind.junction,
                label: 'T1',
              ),
              RouteMarker(
                id: 'm2',
                afterSegmentId: 'side',
                kind: RouteMarkerKind.turnBack,
                label: 'T1',
              ),
            ],
          ),
        ),
      );
      final sketch = OverheadSketch.layout(overheadRouteFor(plan)!);
      final side = sketch.passages.firstWhere((p) => !p.onExit);
      expect(side.to.x, isNot(closeTo(side.from.x, 1e-6)));
      final main = sketch.passages.where((p) => p.onExit);
      expect(main.every((p) => p.to.x.abs() < 1e-6), isTrue);

      // The side passage is swum only on the way in, the main line on the
      // way in and again on the exit (#5540).
      final route = overheadRouteFor(plan)!;
      final spans = route.passageSpans;
      final sideSpans = spans[side.index]!;
      expect(sideSpans.every((s) => s.end <= route.wayInSeconds), isTrue);
      final first = main.first.index;
      expect(spans[first]!.first.start, 0);
      expect(spans[first]!.last.end, greaterThan(route.wayInSeconds));
    });

    test('the deco schedule learns every junction and bend passed (#5540)', () {
      final plan = withOverheadSegments(
        _plan(minutesIn: 20).copyWith(
          segments: [
            _seg('down', 12, 60, 0),
            _seg('main', 12, 600, 1),
            _seg('side', 12, 300, 2),
            _seg('on', 12, 300, 3),
          ],
          overhead: const PlanOverhead(
            markers: [
              RouteMarker(
                id: 'k',
                afterSegmentId: 'down',
                kind: RouteMarkerKind.bend,
                label: '',
                next: PassageInfo(headingDeg: 90),
              ),
              RouteMarker(
                id: 'm1',
                afterSegmentId: 'main',
                kind: RouteMarkerKind.junction,
                label: 'T1',
              ),
              RouteMarker(
                id: 'm2',
                afterSegmentId: 'side',
                kind: RouteMarkerKind.turnBack,
                label: 'T1',
              ),
            ],
          ),
        ),
      );
      final route = overheadRouteFor(plan)!;
      final points = route.waypoints;
      expect(points.map((w) => w.kind), [
        RouteWaypointKind.bend,
        RouteWaypointKind.junction,
        RouteWaypointKind.junction,
        RouteWaypointKind.junction,
        RouteWaypointKind.bend,
      ]);
      expect(points.map((w) => w.onExit), [false, false, false, true, true]);
      // In at the bend after the descent, taking its heading; at T1 after
      // the main line; at T1 again back from the side passage.
      expect(points[0].seconds, 60);
      expect(points[0].headingDeg, 90);
      expect(points[1].seconds, 660);
      expect(points[1].label, 'T1');
      expect(points[2].seconds, greaterThan(960));
      expect(points[2].seconds, lessThan(route.wayInSeconds));
      // Out past T1 and the bend, never back at the entrance or at the end
      // of the side passage.
      expect(points[3].seconds, greaterThan(route.wayInSeconds));
      expect(points[4].seconds, greaterThan(points[3].seconds));
      expect(points[4].headingDeg, isNull);

      // Timed as the engine flew the exit, the exit's points move with it.
      final flown = [
        for (var i = 0; i < route.exitSteps.length; i++)
          route.wayInSeconds + 1000 * (i + 1),
      ];
      final shifted = route.withFlownExit(flown).waypoints;
      expect(shifted[3].seconds, flown[0]);
      expect(shifted[4].seconds, flown[1]);
      expect(shifted.take(3).map((w) => w.seconds), [
        for (final w in points.take(3)) w.seconds,
      ]);
      // A list that does not fit the exit is ignored.
      expect(route.withFlownExit([1]).flownExitEnds, isNull);
    });

    test('a heading is drawn as entered', () {
      final sketch = OverheadSketch.layout(
        route(const [], entrance: const PassageInfo(headingDeg: 90)),
      );
      final p = sketch.passages.single;
      expect(p.to.x, greaterThan(0));
      expect(p.to.y, closeTo(0, 1e-6));
      expect(sketch.toScale, isTrue);
    });

    test('the turn point lies on the way in', () {
      final r = route(const []);
      final sketch = OverheadSketch.layout(r, turnSeconds: r.wayInSeconds ~/ 2);
      final end = sketch.passages.single.to;
      expect(sketch.turnPoint!.y, closeTo(end.y / 2, end.y.abs() * 0.01));
    });

    test('a bend turns the drawing to its heading, unnamed', () {
      final plan = withOverheadSegments(
        _plan(minutesIn: 1).copyWith(
          segments: [
            _seg('down', 12, 60, 0),
            _seg('in', 12, 600, 1),
            _seg('on', 12, 600, 2),
          ],
          overhead: const PlanOverhead(
            entrancePassage: PassageInfo(headingDeg: 0),
            markers: [
              RouteMarker(
                id: 'b',
                afterSegmentId: 'in',
                kind: RouteMarkerKind.bend,
                label: '',
                next: PassageInfo(headingDeg: 90),
              ),
            ],
          ),
        ),
      );
      final sketch = OverheadSketch.layout(overheadRouteFor(plan)!);
      expect(sketch.toScale, isTrue);
      final after = sketch.passages.last;
      expect(after.to.x, greaterThan(after.from.x));
      expect(after.to.y, closeTo(after.from.y, 1e-6));
      // The bend is a corner, not a junction with a name to print.
      expect(sketch.nodes.keys.where((n) => !n.startsWith('\u0000')), [
        overheadEntranceNode,
      ]);
    });

    test('a passage back to the junction it left is drawn as a loop', () {
      final r = overheadRouteFor(_loopPlan())!;
      final sketch = OverheadSketch.layout(r);
      final loop = sketch.passages.singleWhere((p) => p.from == p.to);
      expect(loop.via, hasLength(2));
      for (final corner in loop.via) {
        expect(
          (corner.x - loop.from.x).abs() + (corner.y - loop.from.y).abs(),
          greaterThan(1),
        );
      }
      // The team turns back at the junction, where the loop ends.
      expect(sketch.turnPoint!.x, closeTo(loop.to.x, 1e-6));
      expect(sketch.turnPoint!.y, closeTo(loop.to.y, 1e-6));
      // Halfway round the loop the team is away from the junction.
      final loopStart = r.wayIn
          .firstWhere((p) => p.step.passage.index == loop.index)
          .startSeconds;
      final halfway = OverheadSketch.layout(
        r,
        turnSeconds: (loopStart + r.wayInSeconds) ~/ 2,
      ).turnPoint!;
      expect(halfway, isNot(loop.from));
    });
  });

  group('the final climb follows the passage (D25)', () {
    domain.DivePlan climbPlan(List<PlanSegment> segments) =>
        withOverheadSegments(_plan(minutesIn: 1).copyWith(segments: segments));

    test('without a stop owed, the exit swims the slope out', () {
      // A passage sloping to 3 m over three minutes, ten minutes along it.
      final plan = climbPlan([_seg('slope', 3, 180, 0), _seg('in', 3, 600, 1)]);
      final outcome = _compute(plan);
      final last = outcome.segmentOutcomes.last;
      expect(last.segmentId, startsWith(overheadSegmentIdPrefix));
      // 3 + 10 in, 10 + 3 out: the climb takes the three minutes it did in.
      expect(last.endRuntime, 26 * 60);
      expect(outcome.runtimeSeconds, 26 * 60);
    });

    test('with a stop owed, the climb ends at the first stop', () {
      final plan = climbPlan([
        _seg('down', 40, 120, 0),
        _seg('in', 40, 1800, 1),
      ]);
      final probePlan = withOverheadSegments(
        plan,
        climbFloorMeters: double.infinity,
      );
      final stop = PlanEngine.firstAscentStopMeters(
        _compute(probePlan),
        probePlan,
        descentRate: 18,
        ascentRate: 9,
        gasSwitchStopSeconds: 0,
      );
      expect(stop, isNotNull);
      final outcome = _compute(plan);
      final climbed = withOverheadSegments(plan, climbFloorMeters: stop!);
      expect(climbed.segments.last.targetDepth, stop);
      expect(outcome.segmentOutcomes.map((s) => s.segmentId), [
        for (final s in climbed.segments) s.id,
      ]);
      // The engine still flies the stops from there.
      expect(
        PlanEngine.firstAscentStopMeters(
          outcome,
          climbed,
          descentRate: 18,
          ascentRate: 9,
          gasSwitchStopSeconds: 0,
        ),
        isNotNull,
      );
    });

    test('a stored plan ends its exit at the foot of the climb', () {
      // Whether the climb is swum or a stop cuts it is the engine's call:
      // a stored plan never climbs through a ceiling it does not know.
      final plan = climbPlan([_seg('slope', 3, 180, 0), _seg('in', 3, 600, 1)]);
      expect(plan.segments.last.targetDepth, 3);
    });

    test('the climb keeps to the ascent rate the engine flies with', () {
      // 10 m in thirty seconds on the way in; out at no more than 3 m/min.
      final plan = climbPlan([
        _seg('slope', 10, 30, 0),
        _seg('in', 10, 600, 1),
      ]);
      final outcome = const PlanEngine(
        config: PlanEngineConfig(gasModel: GasModel.ideal, ascentRate: 3),
      ).compute(plan);
      final last = outcome.segmentOutcomes.last;
      expect(last.segmentId, startsWith(overheadSegmentIdPrefix));
      expect(
        last.endRuntime -
            outcome.segmentOutcomes.reversed.skip(1).first.endRuntime,
        greaterThanOrEqualTo(200),
      );
      // The exit's moments are timed as flown: the last passage ends with
      // the dive.
      final route = outcome.overhead!.route;
      expect(route.flownExitEnds, isNotNull);
      expect(route.flownExitEnds!.last, outcome.runtimeSeconds);
      final spans = route.passageSpans.values.expand((l) => l);
      expect(
        spans.map((s) => s.end).reduce((a, b) => a > b ? a : b),
        outcome.runtimeSeconds,
      );
    });

    test('a stop the segments hold is no ascent stop', () {
      // A rate-split descent stretched to the descent rate ends later than
      // its own duration: a stop row before that end is not on the ascent.
      final plan = climbPlan([_seg('down', 40, 60, 0), _seg('in', 40, 60, 1)]);
      final probePlan = withOverheadSegments(plan);
      final outcome = _compute(probePlan);
      final sumOfDurations = probePlan.segments.fold<int>(
        0,
        (sum, s) => sum + s.durationSeconds,
      );
      final flownEnd = flownSegmentEnds(
        probePlan,
        descentRate: 18,
        ascentRate: 9,
        gasSwitchStopSeconds: 0,
      ).values.reduce((a, b) => a > b ? a : b);
      expect(flownEnd, greaterThanOrEqualTo(sumOfDurations));
      expect(
        PlanEngine.firstAscentStopMeters(
          outcome,
          probePlan,
          descentRate: 18,
          ascentRate: 9,
          gasSwitchStopSeconds: 0,
        ),
        outcome.schedule
            .where(
              (r) =>
                  r.kind == PlanScheduleRowKind.stop &&
                  r.runtimeSeconds > flownEnd,
            )
            .map((r) => r.depthMeters)
            .fold<double?>(null, (m, d) => m == null || d > m ? d : m),
      );
    });
  });

  test('a flat leg of the generated exit is not a deco stop', () {
    final plan = _loopPlan();
    final legs = const SegmentChain().resolve(plan.segments);
    final generated = legs.where((l) => isOverheadGeneratedSegment(l.segment));
    expect(generated.where((l) => l.phase == SegmentPhase.level), isNotEmpty);
    expect(generated.map((l) => l.phase), isNot(contains(SegmentPhase.stop)));
    final outcome = _compute(plan);
    final exitEnd = legs.lastWhere(
      (l) => isOverheadGeneratedSegment(l.segment),
    );
    expect(
      outcome.schedule.where(
        (r) =>
            r.kind == PlanScheduleRowKind.stop &&
            r.runtimeSeconds <= exitEnd.runtimeSeconds,
      ),
      isEmpty,
    );
  });

  group('a changed way in', () {
    test('a stale exit is rebuilt before the computation', () {
      final stale = _plan(minutesIn: 20);
      final longer = stale.copyWith(
        segments: [
          for (final s in stale.segments)
            s.id == 'in' ? s.copyWith(durationSeconds: 40 * 60) : s,
        ],
      );
      expect(
        _compute(longer).runtimeSeconds,
        _compute(_plan(minutesIn: 40)).runtimeSeconds,
      );
    });

    test('a contingency lengthens the way in, never the exit', () {
      final plan = _plan(minutesIn: 20);
      final longer = deviatePlan(plan, descentRate: 18, timeDeltaMinutes: 3);
      final own = {
        for (final s in longer.segments)
          if (!isOverheadGeneratedSegment(s)) s.id: s.durationSeconds,
      };
      expect(own['in'], 23 * 60);
      expect(longer.segments, _plan(minutesIn: 23).segments);
    });

    test('an agent write keeps its segments the diver\'s own', () {
      final plan = _plan(minutesIn: 20);
      final written = applyPlanValues(plan, {
        'segments': jsonEncode([
          for (final minutes in [1, 10, 10])
            {'target_depth_m': 12, 'duration_s': minutes * 60, 'tank': 0},
        ]),
      });
      final own = [
        for (final s in written.segments)
          if (!isOverheadGeneratedSegment(s)) s,
      ];
      expect(own.map((s) => s.durationSeconds), [60, 600, 600]);
      expect(written.segments, withOverheadSegments(written).segments);
    });
  });

  group('review follow-ups', () {
    test('the ascent counts the travel folded between stops', () {
      final outcome = _compute(_plan(minutesIn: 20));
      final start = outcome.ascentStartSeconds!;
      const env = DiveEnvironment(
        surfacePressureBar: 1,
        waterDensityKgM3: 1025,
      );
      PlanScheduleRow row(
        PlanScheduleRowKind kind,
        double depth,
        int seconds,
        int runtime, {
        List<PlanFoldedTravel> travel = const [],
      }) => PlanScheduleRow(
        kind: kind,
        depthMeters: depth,
        durationSeconds: seconds,
        runtimeSeconds: runtime,
        gasFO2: 0.21,
        gasFHe: 0,
        tankId: 'back',
        foldedTravel: travel,
      );
      final folded = outcome.copyWith(
        schedule: [
          row(PlanScheduleRowKind.level, 12, start, start),
          row(
            PlanScheduleRowKind.stop,
            3,
            180,
            start + 120 + 180,
            travel: const [
              PlanFoldedTravel(
                fromDepthMeters: 12,
                toDepthMeters: 3,
                seconds: 120,
                tankId: 'back',
              ),
            ],
          ),
        ],
      );
      final liters = overheadAscentLitersShared(
        outcome.overhead!,
        folded,
        env,
      )!;
      // Solo at the stressed 20 L/min: 2 min at 7.5 m and 3 min at 3 m.
      final expected =
          20 * (2 * env.pressureAtDepth(7.5) + 3 * env.pressureAtDepth(3));
      expect(liters, closeTo(expected, 1e-6));
    });

    test('without a cylinder of the diver, no usable gas is still said', () {
      final plan = _plan(minutesIn: 20);
      final noVolume = plan.copyWith(
        tanks: [plan.tanks.single.copyWith(volume: 0)],
        overhead: const PlanOverhead(
          team: [
            OverheadBuddy(
              id: 'b',
              name: 'Kim',
              sacLitersPerMinute: 15,
              cylinderLiters: 24,
              startBar: 220,
              reserveBar: 50,
            ),
          ],
        ),
      );
      final plain = _compute(noVolume.copyWith(clearOverhead: true));
      final withIssue = plain.copyWith(
        issues: [
          const PlanIssue(
            type: PlanIssueType.noUsableGas,
            severity: PlanIssueSeverity.critical,
            message: '',
          ),
          ...plain.issues,
        ],
      );
      final applied = applyOverhead(
        plan: noVolume,
        outcome: withIssue,
        environment: const DiveEnvironment(
          surfacePressureBar: 1,
          waterDensityKgM3: 1025,
        ),
        rule: domain.TurnPressureRule.thirds,
        customFraction: null,
        reserveBar: 50,
        problemSolvingMinutes: 0,
        sacLitersPerMinute: 20,
        stressedSacLitersPerMinute: 20,
      );
      expect(applied.overhead, isNotNull);
      expect(
        applied.issues.map((i) => i.type),
        contains(PlanIssueType.noUsableGas),
      );
    });
  });
}
