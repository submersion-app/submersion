import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// Which way out needs the least gas, with its last climb to the surface at
/// the plan's ascent rate, as the profile flies it: a passage dropped down
/// fast is no fast way up.
const _air = GasMix(o2: 21);

PlanSegment _seg(String id, double depth, int seconds) => PlanSegment(
  id: id,
  targetDepth: depth,
  durationSeconds: seconds,
  tankId: 'back',
  gasMix: _air,
);

RouteJunction _t(String after, String label) =>
    RouteJunction(id: '$label-$after', afterSegmentId: after, label: label);

OverheadRoute _route(
  List<PlanSegment> segments,
  RouteEntry entry, {
  double ascentRate = 9,
}) => overheadRouteFor(
  domain.DivePlan(
    id: 'cave',
    name: 'Cave',
    mode: domain.PlanMode.oc,
    tanks: const [
      DiveTank(id: 'back', volume: 24, startPressure: 230, gasMix: _air),
    ],
    segments: [for (final (i, s) in segments.indexed) s.copyWith(order: i)],
    overhead: PlanOverhead(entry: entry),
    createdAt: DateTime.utc(2026, 12, 30),
    updatedAt: DateTime.utc(2026, 12, 30),
  ),
  ascentRate: ascentRate,
)!;

/// The depths each leg of [legs] ends at.
List<double> _ends(List<RouteLeg>? legs) => [for (final l in legs!) l.endDepth];

List<double> _exit(OverheadRoute route) => [
  for (final s in route.generatedAfter['']!) s.targetDepth,
];

void main() {
  /// Two ways between the entrance and T1: [direct] is swum first, then
  /// [around] from the entrance, which closes the loop at T1.
  OverheadRoute twoWays(
    List<PlanSegment> direct,
    List<PlanSegment> around, {
    double ascentRate = 9,
  }) => _route(
    [...direct, ...around],
    RouteEntry(
      junctions: [
        _t('', 'T0'),
        _t(direct.last.id, 'T1'),
        _t(around.last.id, 'T1'),
      ],
      segments: {around.first.id: const SegmentRoute(startsAt: 'T0')},
    ),
    ascentRate: ascentRate,
  );

  test('a way down at 18 m/min is no way up at 18 m/min', () {
    // 30 m to the surface in 200 s, or by 35 m: dropped to it in 117 s, a
    // climb of 234 s at 9 m/min.
    final route = twoWays(
      [_seg('direct', 30, 200)],
      [_seg('drop', 35, 117), _seg('rise', 30, 20)],
    );
    expect(_ends(route.exitLegsAt(route.wayInSeconds)), [0]);
    expect(route.exitLegsAt(route.wayInSeconds)!.single.durationSeconds, 200);
    expect(_exit(route), [0]);
  });

  test('a climb over more than one leg counts as a whole', () {
    // 15 m to the surface in 100 s, or by 3 m in 40 s and 50 s: 80 s of it
    // at 9 m/min for the first leg.
    final route = twoWays(
      [_seg('direct', 15, 100)],
      [_seg('drop', 3, 50), _seg('drop2', 15, 40)],
    );
    expect(_ends(route.exitLegsAt(route.wayInSeconds)), [0]);
    expect(_exit(route), [0]);
    // The check of every point ranks them the same.
    final at = route.wayInSeconds;
    expect(_ends(route.exitLegsAtEach([at])[at]), [0]);
  });

  test('without a rate, or with one fast enough, the quicker way wins', () {
    for (final rate in [0.0, 30.0]) {
      final route = twoWays(
        [_seg('direct', 15, 100)],
        [_seg('drop', 3, 50), _seg('drop2', 15, 40)],
        ascentRate: rate,
      );
      expect(_ends(route.exitLegsAt(route.wayInSeconds)), [3, 0]);
      expect(_exit(route), [3, 0]);
    }
  });

  test('a rise that is not the last climb keeps its time', () {
    // By the drop the team rises fast from 30 m to 10 m, then swims level at
    // 10 m before the surface: only the rise from there is the last climb.
    final route = twoWays(
      [_seg('direct', 30, 400)],
      [_seg('in', 10, 70), _seg('level', 10, 60), _seg('drop', 30, 67)],
    );
    expect(_ends(route.exitLegsAt(route.wayInSeconds)), [10, 10, 0]);
    expect(_exit(route), [10, 10, 0]);
    expect(
      route.exitLegsAt(route.wayInSeconds)!.map((l) => l.durationSeconds),
      [67, 60, 70],
    );
  });

  test('a point inside the climb counts the part it has left', () {
    // Halfway down the drop to 35 m, before the loop is closed, the only way
    // out is back up; once at T1 again, the slow way up wins.
    final route = twoWays(
      [_seg('direct', 30, 200)],
      [_seg('drop', 35, 117), _seg('rise', 30, 20)],
    );
    const halfway = 200 + 200 + 58;
    expect(_ends(route.exitLegsAt(halfway)), [0]);
    expect(route.exitLegsAt(halfway)!.single.durationSeconds, greaterThan(110));
  });
}
