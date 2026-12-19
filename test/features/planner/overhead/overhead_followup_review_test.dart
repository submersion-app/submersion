import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/max_segment_duration.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';

/// Regressions for the seventh review of PR #5536 (issue #5534): the issue's
/// people, a plan with no ascent rate, the longest segment, the profile's
/// exit, the exit search and the stored cache.
const _air = GasMix(o2: 21);

const _config = PlanEngineConfig(gasModel: GasModel.ideal);

PlanSegment _seg(String id, double depth, int seconds, int order) =>
    PlanSegment(
      id: id,
      targetDepth: depth,
      durationSeconds: seconds,
      tankId: 'back',
      gasMix: _air,
      order: order,
    );

RouteMarker _at(String after, String label) => RouteMarker(
  id: 'at-$after',
  afterSegmentId: after,
  kind: RouteMarkerKind.junction,
  label: label,
);

OverheadBuddy _buddy({String name = '', double liters = 24}) => OverheadBuddy(
  id: 'b',
  name: name,
  sacLitersPerMinute: 20,
  cylinderLiters: liters,
  startBar: 230,
  reserveBar: 50,
);

domain.DivePlan _plan(
  List<PlanSegment> segments, {
  List<RouteMarker> markers = const [],
  List<OverheadBuddy> team = const [],
  double volume = 24,
  domain.TurnPressureRule rule = domain.TurnPressureRule.thirds,
}) => domain.DivePlan(
  id: 'cave',
  name: 'Cave',
  mode: domain.PlanMode.oc,
  turnPressureRule: rule,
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

int _generatedSeconds(domain.DivePlan plan) => plan.segments
    .where(isOverheadGeneratedSegment)
    .fold(0, (sum, s) => sum + s.durationSeconds);

bool _passes(PlanCanvasSeries series, double seconds, double depth) =>
    series.profile.any(
      (p) =>
          (p.timeSeconds - seconds).abs() < 1e-6 &&
          (p.depth - depth).abs() < 1e-6,
    );

void main() {
  test('a shortfall names an unnamed buddy by their place on the team', () {
    final outcome = const PlanEngine(config: _config).compute(
      _plan(
        [_seg('down', 30, 120, 0), _seg('in', 30, 20 * 60, 1)],
        volume: 11,
        rule: domain.TurnPressureRule.allUsable,
        team: [_buddy()],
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
        const PlanIssuePerson.buddy(name: '', number: 1),
      ]),
    );
  });

  test('a plan with no ascent rate still computes its exit', () {
    final plan = _plan([
      _seg('down', 20, 120, 0),
      _seg('in', 20, 15 * 60, 1),
    ]).copyWith(ascentRate: 0);
    final outcome = const PlanEngine(config: _config).compute(plan);
    expect(outcome.overhead, isNotNull);
    // The way in and the exit back along the passage, at the least.
    expect(outcome.runtimeSeconds, greaterThanOrEqualTo(120 + 2 * 15 * 60));
  });

  test('the longest segment stops where the team worst case does', () {
    // No turn rule: only the team check, not the reserve, limits the
    // bottom of two divers who each need the other's gas to get out.
    final plan = _plan(
      [_seg('down', 30, 120, 0), _seg('in', 30, 10 * 60, 1)],
      rule: domain.TurnPressureRule.off,
      team: [_buddy()],
    );
    final result = const MaxSegmentDurationSolver(
      config: _config,
    ).solve(plan, segmentId: 'in');
    expect(result.status, MaxSegmentDurationStatus.found);
    expect(result.limit?.limit, SegmentGasLimit.overheadWorstCase);
    final longer = const PlanEngine(
      config: _config,
    ).compute(withSegmentMinutes(plan, 'in', result.maxMinutes! + 1));
    expect(longer.overhead!.shortfall, isNotNull);
  });

  test('the profile climbs the exit passage as the engine flies it', () {
    // In: down to 10 m, on down the passage to 20 m, along at 20 m. Out:
    // back along 20 m, up the passage to 10 m by 1260 s, then up.
    final plan = _plan([
      _seg('down', 10, 60, 0),
      _seg('deeper', 20, 300, 1),
      _seg('in', 20, 300, 2),
    ]);
    final outcome = const PlanEngine(config: _config).compute(plan);
    final series = buildCanvasSeries(
      plan: withOverheadSegments(plan),
      outcome: outcome,
      config: _config,
    );
    expect(_passes(series, 960, 20), isTrue);
    expect(_passes(series, 1260, 10), isTrue);
  });

  test("the profile times the exit at the engine's rates", () {
    // The leg on down to 20 m is split at the diver's 10 m/min: 60 s of
    // travel and 240 s at 20 m, not the 18 m/min the plan falls back to.
    // Its 240 s held on the way out end at 1200 s; the climb back to 10 m
    // then takes 67 s at the 9 m/min ascent rate.
    final plan = _plan([
      _seg('down', 10, 60, 0),
      _seg('deeper', 20, 300, 1).copyWith(splitAtConfiguredRate: true),
      _seg('in', 20, 300, 2),
    ]);
    const config = PlanEngineConfig(gasModel: GasModel.ideal, descentRate: 10);
    final outcome = const PlanEngine(config: config).compute(plan);
    final series = buildCanvasSeries(
      plan: withOverheadSegments(plan),
      outcome: outcome,
      config: config,
    );
    expect(_passes(series, 1200, 20), isTrue);
    expect(_passes(series, 1267, 10), isTrue);
  });

  test('the exit read at any point matches a fresh route', () {
    // A loop from T1 back to T0 opens a shorter exit once swum end to end.
    final plan = _plan(
      [
        _seg('down', 12, 60, 0),
        _seg('main1', 12, 600, 1),
        _seg('main2', 12, 600, 2),
        _seg('loop', 12, 1151, 3),
      ],
      markers: [_at('main1', 'T0'), _at('main2', 'T1'), _at('loop', 'T0')],
    );
    final route = overheadRouteFor(plan)!;
    int seconds(List<RouteLeg>? legs) =>
        legs!.fold(0, (sum, l) => sum + l.durationSeconds);
    // Read together, after the loop opens first, then before it: each point
    // keeps the way out of its own passages.
    final each = route.exitLegsAtEach([2411, 2400, 30, 2410]);
    expect(seconds(each[2400]), greaterThan(seconds(each[2411])));
    for (final t in const [2411, 2400, 30, 2410]) {
      expect(seconds(each[t]), seconds(overheadRouteFor(plan)!.exitLegsAt(t)));
    }
  });

  test('a plan stored for a diver carries the exit at their rates', () {
    final plan = _plan([
      _seg('down', 30, 10 * 60, 0).copyWith(splitAtConfiguredRate: true),
    ]);
    const config = PlanEngineConfig(descentRate: 10);
    final stored = planForStorage(plan, config);
    expect(
      _generatedSeconds(stored),
      _generatedSeconds(
        withOverheadSegments(
          plan,
          descentRate: 10,
          ascentRate: config.ascentRate,
        ),
      ),
    );
    expect(
      _generatedSeconds(stored),
      isNot(_generatedSeconds(withOverheadSegments(plan))),
    );
  });
}
