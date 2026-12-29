import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/agent_access/data/documents/plan_documents.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/entities/plan_series.dart';
import 'package:submersion/features/planner/domain/entities/segment_phase.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/max_segment_duration.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_outcome_service.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_sketch.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/plan_series_edits.dart';
import 'package:submersion/features/planner/domain/services/segment_chain.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_returns_in_profile.dart';

/// Regressions for the review of PR #5536 (issue #5534).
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
  List<PlanSegment>? segments,
  PlanOverhead overhead = const PlanOverhead(),
  double sacBottom = 20,
  double sacDeco = 20,
}) => withOverheadSegments(
  domain.DivePlan(
    id: 'cave',
    name: 'Cave',
    mode: domain.PlanMode.oc,
    turnPressureRule: domain.TurnPressureRule.thirds,
    sacBottom: sacBottom,
    sacDeco: sacDeco,
    sacStressed: sacBottom,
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
    segments: segments ?? [_seg('down', 12, 60, 0), _seg('in', 12, 15 * 60, 1)],
    overhead: overhead,
    createdAt: DateTime.utc(2026, 12, 8),
    updatedAt: DateTime.utc(2026, 12, 8),
  ),
);

PlanOutcome _compute(domain.DivePlan plan) => const PlanEngine(
  config: PlanEngineConfig(gasModel: GasModel.ideal),
).compute(plan);

const _sidePassage = [
  RouteMarker(
    id: 't1',
    afterSegmentId: 'main',
    kind: RouteMarkerKind.junction,
    label: 'T1',
    next: PassageInfo(headingDeg: 0),
  ),
  RouteMarker(
    id: 'back',
    afterSegmentId: 'side',
    kind: RouteMarkerKind.turnBack,
    label: 'T1',
  ),
];

List<PlanSegment> get _sideSegments => [
  _seg('down', 12, 60, 0),
  _seg('main', 12, 600, 1),
  _seg('side', 12, 300, 2),
];

void main() {
  test('a current that blocks the exit raises no endless shortfall', () {
    final outcome = _compute(
      _plan(
        overhead: const PlanOverhead(
          entrancePassage: PassageInfo(currentMetersPerMinute: -20),
        ),
      ),
    );
    final types = outcome.issues.map((i) => i.type);
    expect(types, contains(PlanIssueType.overheadBlockedByCurrent));
    expect(types, isNot(contains(PlanIssueType.overheadShortfall)));
    final me = outcome.overhead!.divers.single;
    expect(me.covered, isFalse);
  });

  test('a generated exit leg that rises is breathed at the working rate', () {
    const config = PlanEngineConfig(sacBottom: 20, sacDeco: 12);
    const leg = ResolvedLeg(
      segment: PlanSegment(
        id: '${overheadSegmentIdPrefix}cave-exit-3',
        targetDepth: 5,
        durationSeconds: 300,
        tankId: 'back',
        gasMix: _air,
      ),
      startDepth: 20,
      phase: SegmentPhase.ascent,
      runtimeSeconds: 1200,
    );
    expect(config.sacForLeg(leg), 20);
    const own = ResolvedLeg(
      segment: PlanSegment(
        id: 'up',
        targetDepth: 5,
        durationSeconds: 300,
        tankId: 'back',
        gasMix: _air,
      ),
      startDepth: 20,
      phase: SegmentPhase.ascent,
      runtimeSeconds: 1200,
    );
    expect(config.sacForLeg(own), 12);
  });

  test('the turn on a leg that rises matches the gas used by then', () {
    // 40 m, then a long passage rising to 10 m: the share runs out on it.
    final outcome = _compute(
      _plan(segments: [_seg('down', 40, 120, 0), _seg('rise', 10, 40 * 60, 1)]),
    );
    final me = outcome.overhead!.divers.single;
    expect(outcome.overhead!.turnedByRule, isTrue);
    // Within a second's gas of the turn pressure by rule, not bar below it.
    expect(me.pressureAtTurnBar, closeTo(me.turnByRuleBar!, 0.2));
  });

  test('the shared ascent charges the partner at their own rate', () {
    OverheadBuddy buddy(double sac) => OverheadBuddy(
      id: 'b',
      name: 'B',
      sacLitersPerMinute: sac,
      cylinderLiters: 24,
      startBar: 230,
      reserveBar: 50,
    );
    double shared(double buddySac) {
      final outcome = _compute(
        _plan(
          segments: [_seg('down', 30, 120, 0), _seg('in', 30, 15 * 60, 1)],
          overhead: PlanOverhead(team: [buddy(buddySac)]),
        ),
      );
      return overheadAscentLitersShared(
        outcome.overhead!,
        outcome,
        const DiveEnvironment(),
      )!;
    }

    // Active 20 L/min: 20 + 20 against 20 + 40.
    expect(shared(40) / shared(20), closeTo(60 / 40, 1e-9));
  });

  test('a route ending on "back to" keeps no empty passage', () {
    final route = overheadRouteFor(
      _plan(
        segments: _sideSegments,
        overhead: const PlanOverhead(
          entrancePassage: PassageInfo(headingDeg: 90),
          markers: _sidePassage,
        ),
      ),
    )!;
    expect(route.passages, hasLength(2));
    expect(route.passages.every((p) => p.legs.isNotEmpty), isTrue);
    expect(route.exitSeconds(), isNotNull);
    expect(OverheadSketch.layout(route).toScale, isTrue);
  });

  test('max segment duration reads no turn breach from the exit', () {
    final outcome = _compute(_plan());
    expect(outcome.overhead!.pastTurn, isFalse);
    final breach = firstGasBreach(outcome, null, reservePressure: 50);
    expect(breach?.limit, isNot(SegmentGasLimit.turnPressure));
  });

  test('an appended series dive keeps its markers on its own segments', () {
    final state = stateFromDivePlan(
      _plan(
        segments: _sideSegments,
        overhead: const PlanOverhead(markers: _sidePassage),
      ),
    );
    var n = 0;
    final series = appendDive(
      PlanSeries.single(state),
      newId: () => 'id${n++}',
    );
    final added = series.dives.last.state;
    final ids = {for (final s in added.segments) s.id};
    expect(added.overhead!.markers, hasLength(2));
    expect(
      added.overhead!.markers.every((m) => ids.contains(m.afterSegmentId)),
      isTrue,
    );
  });

  test("the agent's plan document lists only the diver's segments", () {
    final plan = _plan();
    expect(plan.segments.any(isOverheadGeneratedSegment), isTrue);
    final document = divePlanDocument(plan, logged: const {});
    expect(document['segments'], hasLength(2));
  });

  test('a plan file import carries the generated exit', () {
    final plan = _plan();
    final imported = subplanFromJson(planToSubplanJson(plan));
    expect(imported.segments.any(isOverheadGeneratedSegment), isTrue);
    expect(
      withoutOverheadSegments(imported.segments),
      hasLength(withoutOverheadSegments(plan.segments).length),
    );
  });

  test('removing a segment can take the "back to" markers with it', () {
    final notifier = DivePlanNotifier();
    addTearDown(notifier.dispose);
    notifier.loadPlan(
      stateFromDivePlan(
        _plan(
          segments: [..._sideSegments, _seg('on', 12, 300, 3)],
          overhead: const PlanOverhead(markers: _sidePassage),
        ),
      ),
    );
    notifier.removeSegment('main', alsoRemoveMarkerIds: const {'back'});
    expect(notifier.state.overhead!.markers, isEmpty);
  });

  test('a current on the passage after a final marker keeps the exit', () {
    // The team pace is 15 m/min; the passage after "back to" is never swum.
    final outcome = _compute(
      _plan(
        segments: _sideSegments,
        overhead: const PlanOverhead(
          markers: [
            RouteMarker(
              id: 't1',
              afterSegmentId: 'main',
              kind: RouteMarkerKind.junction,
              label: 'T1',
            ),
            RouteMarker(
              id: 'back',
              afterSegmentId: 'side',
              kind: RouteMarkerKind.turnBack,
              label: 'T1',
              next: PassageInfo(currentMetersPerMinute: 20),
            ),
          ],
        ),
      ),
    );
    final route = outcome.overhead!.route;
    expect(route.exitSteps, isNotEmpty);
    expect(route.generatedAfter[''], isNotEmpty);
    expect(
      outcome.issues.map((i) => i.type),
      isNot(contains(PlanIssueType.overheadBlockedByCurrent)),
    );
  });

  test('splitting a segment keeps its marker at the end of it', () {
    final notifier = DivePlanNotifier();
    addTearDown(notifier.dispose);
    notifier.loadPlan(
      stateFromDivePlan(
        _plan(
          segments: _sideSegments,
          overhead: const PlanOverhead(markers: [..._sidePassage]),
        ),
      ),
    );
    notifier.replaceSegment('main', [
      _seg('main', 12, 300, 1),
      _seg('main2', 12, 300, 2),
    ]);
    final t1 = notifier.state.overhead!.markers.firstWhere((m) => m.id == 't1');
    expect(t1.afterSegmentId, 'main2');
  });

  test('a quick plan takes the markers of the profile it replaces', () {
    final notifier = DivePlanNotifier();
    addTearDown(notifier.dispose);
    notifier.loadPlan(
      stateFromDivePlan(
        _plan(
          segments: _sideSegments,
          overhead: const PlanOverhead(markers: _sidePassage),
        ),
      ),
    );
    expect(notifier.state.overheadReturnsInProfile, isTrue);
    notifier.addSimplePlan(maxDepth: 20, bottomTimeMinutes: 30);
    expect(notifier.state.overhead!.markers, isEmpty);
    expect(notifier.state.overheadReturnsInProfile, isFalse);
  });

  test('a "back to" on no segment puts no returns in the profile', () {
    final state = stateFromDivePlan(
      _plan(
        overhead: const PlanOverhead(
          markers: [
            RouteMarker(
              id: 'gone',
              afterSegmentId: 'deleted',
              kind: RouteMarkerKind.turnBack,
              label: 'T1',
            ),
          ],
        ),
      ),
    );
    expect(state.overheadReturnsInProfile, isFalse);
  });

  test('a "back to" no junction leads to puts no returns in the profile', () {
    // The junction was removed and its "back to" kept: the route ignores it,
    // so the profile holds no return and its waypoints stay editable.
    final state = stateFromDivePlan(
      _plan(
        segments: _sideSegments,
        overhead: PlanOverhead(
          markers: [
            for (final m in _sidePassage)
              if (m.kind == RouteMarkerKind.turnBack) m,
          ],
        ),
      ),
    );
    expect(state.overheadReturnsInProfile, isFalse);
  });

  test('the ascent check charges no part of the exit swim', () {
    // Entered at 9 m, deepest at the far end: the exit swims 30 min back
    // at 9 m, which the team check already holds.
    final outcome = _compute(
      _plan(
        segments: [
          _seg('down', 9, 60, 0),
          _seg('shallow', 9, 30 * 60, 1),
          _seg('drop', 40, 120, 2),
          _seg('deep', 40, 10 * 60, 3),
        ],
      ),
    );
    const env = DiveEnvironment();
    final liters = overheadAscentLitersShared(outcome.overhead!, outcome, env);
    // The exit's 30 min at 9 m alone, at the stressed 20 L/min.
    final exitSwim = 20 * env.pressureAtDepth(9) * 30;
    expect(liters ?? 0, lessThan(exitSwim));
  });

  test('every leg of an overhead plan is breathed at the working rate', () {
    const config = PlanEngineConfig(sacBottom: 20, sacDeco: 12);
    const own = ResolvedLeg(
      segment: PlanSegment(
        id: 'up',
        targetDepth: 9,
        durationSeconds: 1800,
        tankId: 'back',
        gasMix: _air,
      ),
      startDepth: 9,
      phase: SegmentPhase.stop,
      runtimeSeconds: 3000,
    );
    expect(config.sacForLeg(own, overhead: true), 20);
    expect(config.sacForLeg(own), 12);

    // A way in that rises after its deepest point, with no stop owed: the
    // gas plan holds no leg at the deco rate.
    double used(double sacDeco) {
      final outcome = _compute(
        _plan(
          segments: [
            _seg('down', 18, 60, 0),
            _seg('deep', 18, 10 * 60, 1),
            _seg('rise', 9, 60, 2),
            _seg('shallow', 9, 20 * 60, 3),
          ],
          sacDeco: sacDeco,
        ),
      );
      expect(outcome.ttsAtBottom, 0);
      return outcome.tankUsages.single.litersUsed;
    }

    expect(used(12), closeTo(used(20), 1e-6));
  });

  test('the worst case climbs out no faster than the ascent rate', () {
    // In at 18 m/min, out at the plan's 9 m/min: the climb takes 200 s.
    final route = overheadRouteFor(
      _plan(segments: [_seg('down', 30, 100, 0), _seg('in', 30, 15 * 60, 1)]),
    )!;
    final legs = route.exitLegsAt(route.wayInSeconds)!;
    expect(legs.last.endDepth, 0);
    expect(legs.last.durationSeconds, greaterThanOrEqualTo(200));
    // The level part of the exit keeps its time.
    expect(legs.first.durationSeconds, 15 * 60);
  });

  test('an unswum passage between two markers keeps the sketch to scale', () {
    final route = overheadRouteFor(
      _plan(
        overhead: const PlanOverhead(
          entrancePassage: PassageInfo(headingDeg: 0),
          markers: [
            RouteMarker(
              id: 'j',
              afterSegmentId: 'down',
              kind: RouteMarkerKind.junction,
              label: 'T1',
              next: PassageInfo(headingDeg: 90),
            ),
            RouteMarker(
              id: 'b',
              afterSegmentId: 'down',
              kind: RouteMarkerKind.bend,
              label: '',
              next: PassageInfo(headingDeg: 180),
            ),
          ],
        ),
      ),
    )!;
    expect(route.passages.any((p) => p.legs.isEmpty), isTrue);
    expect(OverheadSketch.layout(route).toScale, isTrue);
  });
}
