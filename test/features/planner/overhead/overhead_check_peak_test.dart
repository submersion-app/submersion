import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_calculator.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// The team check between its grid points (issue #5534). On a passage the
/// team swims a second time, both of its ends lead out: the shortest way
/// out runs back until some point along it and onward after, so the exit
/// is longest there, inside the piece. A flat route at 0 m, with RMVs of
/// 60 L/min at 1 bar, makes a litre a second.
const _air = GasMix(o2: 21);
const _env = DiveEnvironment(surfacePressureBar: 1, waterDensityKgM3: 1025);

PlanSegment _flat(String id, int seconds, int order) => PlanSegment(
  id: id,
  targetDepth: 0,
  durationSeconds: seconds,
  tankId: 'back',
  gasMix: _air,
  order: order,
);

RouteMarker _marker(String after, String label, {bool back = false}) =>
    RouteMarker(
      id: '${back ? 'back' : 'at'}-$after',
      afterSegmentId: after,
      kind: back ? RouteMarkerKind.turnBack : RouteMarkerKind.junction,
      label: label,
    );

OverheadDiver _diver(String id) => OverheadDiver(
  buddyId: id,
  name: id,
  volumeLiters: 12,
  startLiters: 9000,
  floorLiters: 9000 - 8318,
  sacLitersPerMinute: 60,
  stressedSacLitersPerMinute: 60,
);

void main() {
  test('the check finds the longest exit inside a passage swum again', () {
    // In to T0 (50 s), T1 (600 s) and T2 (60 s), then a loop from T2 back
    // to T0 (1010 s) and a side passage from T0 (2000 s) with a "back to
    // T2": the return swims the side passage and the loop again. On the
    // loop the way out is back to T0 (50 s out) until 835 s along it, then
    // on to T2 (710 s out): longest, 885 s, at 6555 s, between the grid's
    // 6540 s and 6570 s. Two divers need 2 x 885 L there and hold
    // 8318 - 6555 L: 7 L short, where both grid points have room.
    final segments = [
      _flat('a1', 50, 0),
      _flat('a2', 600, 1),
      _flat('b', 60, 2),
      _flat('c', 1010, 3),
      _flat('d', 2000, 4),
    ];
    final route = OverheadRoute.build(
      segments: segments,
      overhead: PlanOverhead(
        markers: [
          _marker('a1', 'T0'),
          _marker('a2', 'T1'),
          _marker('b', 'T2'),
          _marker('c', 'T0'),
          _marker('d', 'T2', back: true),
        ],
      ),
      plan: domain.DivePlan(
        id: 'cave',
        name: 'Cave',
        mode: domain.PlanMode.oc,
        tanks: const [
          DiveTank(
            id: 'back',
            volume: 12,
            startPressure: 200,
            gasMix: _air,
            role: TankRole.backGas,
          ),
        ],
        segments: segments,
        createdAt: DateTime.utc(2026, 12, 14),
        updatedAt: DateTime.utc(2026, 12, 14),
      ),
      descentRate: 18,
      ascentRate: 9,
    );
    expect(route.ignoredMarkers, isEmpty);
    expect(route.wayInSeconds, 6730);

    final outcome = const OverheadCalculator().compute(
      route: route,
      divers: [_diver('a'), _diver('b')],
      environment: _env,
      fraction: null,
      problemSolvingMinutes: 0,
      stressFactor: 1,
      reserveBar: 50,
    );
    final shortfall = outcome.shortfall;
    expect(shortfall, isNotNull);
    expect(shortfall!.atSeconds, 6555);
    expect(shortfall.needLiters - shortfall.haveLiters, closeTo(7, 1e-6));
  });
}
