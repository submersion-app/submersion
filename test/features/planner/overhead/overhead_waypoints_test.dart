import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

const _air = GasMix(o2: 21);

PlanSegment _seg(String id, int order, double depth, int seconds) =>
    PlanSegment(
      id: id,
      targetDepth: depth,
      durationSeconds: seconds,
      tankId: 't',
      gasMix: _air,
      order: order,
    );

RouteMarker _marker(
  String id,
  String after,
  RouteMarkerKind kind,
  String label,
) => RouteMarker(id: id, afterSegmentId: after, kind: kind, label: label);

OverheadRoute _route(List<RouteMarker> markers) {
  final segments = [
    _seg('in', 0, 20, 120),
    _seg('main', 1, 20, 600),
    _seg('side', 2, 20, 300),
    _seg('on', 3, 20, 300),
  ];
  final overhead = PlanOverhead(markers: markers);
  return OverheadRoute.build(
    segments: segments,
    overhead: overhead,
    plan: domain.DivePlan(
      id: 'p',
      name: 'Cave',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      tanks: const [
        DiveTank(
          id: 't',
          volume: 24,
          startPressure: 220,
          gasMix: _air,
          role: TankRole.backGas,
        ),
      ],
      segments: segments,
      overhead: overhead,
    ),
    descentRate: 18,
    ascentRate: 9,
  );
}

void main() {
  test('two markers on one segment each mark where the team passes', () {
    // A plan file can put "back to T1" and "at T2" after one segment: the
    // return ends at T1 and the next passage leaves from T2, joined by a
    // passage with nothing swum in it. The team passes both.
    final route = _route([
      _marker('j1', 'main', RouteMarkerKind.junction, 'T1'),
      _marker('b', 'side', RouteMarkerKind.turnBack, 'T1'),
      _marker('j2', 'side', RouteMarkerKind.junction, 'T2'),
    ]);

    final wayIn = [
      for (final w in route.waypoints)
        if (!w.onExit) w,
    ];
    expect(wayIn.map((w) => w.label), ['T1', 'T1', 'T2']);
    // T1 and T2 are passed at the same moment, where the return ends.
    expect(wayIn[2].seconds, wayIn[1].seconds);
  });

  test('one marker per segment marks each junction once', () {
    final route = _route([
      _marker('j1', 'main', RouteMarkerKind.junction, 'T1'),
      _marker('j2', 'side', RouteMarkerKind.junction, 'T2'),
    ]);

    expect(
      [
        for (final w in route.waypoints)
          if (!w.onExit) w.label,
      ],
      ['T1', 'T2'],
    );
  });
}
