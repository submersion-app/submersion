import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// The route of an overhead plan (issue #5534): the way in with the
/// planner's returns from side passages, and the exit only through passages
/// dived on this dive.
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

domain.DivePlan _plan(List<PlanSegment> segments) => domain.DivePlan(
  id: 'cave',
  name: 'Cave',
  mode: domain.PlanMode.oc,
  tanks: const [
    DiveTank(
      id: 'back',
      volume: 24,
      startPressure: 220,
      gasMix: _air,
      role: TankRole.backGas,
    ),
  ],
  segments: segments,
  createdAt: DateTime(2026, 12, 8),
  updatedAt: DateTime(2026, 12, 8),
);

OverheadRoute _route(
  List<PlanSegment> segments, {
  List<RouteMarker> markers = const [],
  PassageInfo entrance = PassageInfo.empty,
  double? pace,
}) => OverheadRoute.build(
  segments: segments,
  overhead: PlanOverhead(
    markers: markers,
    entrancePassage: entrance,
    teamPaceMetersPerMinute: pace,
  ),
  plan: _plan(segments),
  descentRate: 18,
  ascentRate: 9,
);

RouteMarker _junction(
  String id,
  String after,
  String label, {
  PassageInfo? next,
}) => RouteMarker(
  id: id,
  afterSegmentId: after,
  kind: RouteMarkerKind.junction,
  label: label,
  next: next ?? PassageInfo.empty,
);

RouteMarker _back(String id, String after, String label) => RouteMarker(
  id: id,
  afterSegmentId: after,
  kind: RouteMarkerKind.turnBack,
  label: label,
);

int _seconds(List<RouteLeg> legs) =>
    legs.fold(0, (s, l) => s + l.durationSeconds);

void main() {
  group('straight way in', () {
    final segments = [_seg('down', 21, 120, 0), _seg('in', 21, 1200, 1)];

    test('the exit is the way in mirrored', () {
      final route = _route(segments);
      final exit = route.generatedAfter['']!;
      expect(exit.map((s) => (s.targetDepth, s.durationSeconds)), [
        (21.0, 1200),
        (0.0, 120),
      ]);
      expect(exit.every(isOverheadGeneratedSegment), isTrue);
      expect(route.wayInSeconds, 1320);
      expect(route.exitSeconds(), 1320);
    });

    test('the whole dive keeps the diver segments first, numbered', () {
      final all = _route(segments).allSegments;
      // The climb to the surface is left to the engine's ascent.
      expect(all.map((s) => s.id), ['down', 'in', 'overhead-cave-exit-0']);
      expect(all.map((s) => s.order), [0, 1, 2]);
    });

    test('the engine flies the whole final climb, with its stops', () {
      // Down in two legs: the exit climbs 30 to 6 m, then 6 m to the surface.
      final all = _route([
        _seg('shaft', 6, 20, 0),
        _seg('down', 30, 80, 1),
        _seg('in', 30, 1800, 2),
      ]).allSegments;
      expect(all.map((s) => s.id), [
        'shaft',
        'down',
        'in',
        'overhead-cave-exit-0',
      ]);
      expect(all.last.targetDepth, 30);
    });

    test('an exit that only climbs is left to the engine', () {
      final all = _route([_seg('down', 30, 100, 0)]).allSegments;
      expect(all.map((s) => s.id), ['down']);
    });

    test('generated ids carry the plan id, so two plans never share one', () {
      final other = OverheadRoute.build(
        segments: segments,
        overhead: const PlanOverhead(),
        plan: _plan(segments).copyWith(id: 'other'),
        descentRate: 18,
        ascentRate: 9,
      );
      final mine = _route(segments).generatedAfter['']!.map((s) => s.id);
      final theirs = other.generatedAfter['']!.map((s) => s.id);
      expect(mine.toSet().intersection(theirs.toSet()), isEmpty);
      expect(theirs.every((id) => id.startsWith('overhead-other-')), isTrue);
    });

    test('generated segments from a saved plan are ignored', () {
      final saved = _route(segments).allSegments;
      expect(_route(saved).allSegments, saved);
    });

    test('halfway in, the exit is the way back from there', () {
      final legs = _route(segments).exitLegsAt(120 + 600)!;
      expect(_seconds(legs), 720);
      expect(legs.first.startDepth, 21);
      expect(legs.last.endDepth, 0);
    });
  });

  group('side passages (sketch 1)', () {
    // Entrance - T1 - side passage and back - on to the end.
    final segments = [
      _seg('main1', 20, 600, 0),
      _seg('side', 20, 300, 1),
      _seg('main2', 20, 400, 2),
    ];
    final markers = [_junction('m1', 'main1', 'T1'), _back('m2', 'side', 'T1')];

    test('the planner swims the side passage back to T1', () {
      final route = _route(segments, markers: markers);
      final back = route.generatedAfter['side']!;
      expect(back.single.durationSeconds, 300);
      expect(back.single.id, startsWith('overhead-cave-back-m2'));
      expect(route.wayInSeconds, 600 + 300 + 300 + 400);
    });

    test('the exit skips the side passage', () {
      final route = _route(segments, markers: markers);
      expect(route.exitSeconds(), 400 + 600);
    });

    test('at the end of the side passage the exit runs back through it', () {
      final route = _route(segments, markers: markers);
      expect(_seconds(route.exitLegsAt(900)!), 300 + 600);
      expect(_seconds(route.exitLegsAt(750)!), 150 + 600);
    });

    test('halfway back from a side passage with current, half is left', () {
      // Current in the side passage, so its return is not its way in.
      final route = _route(
        segments,
        markers: [
          _junction(
            'm1',
            'main1',
            'T1',
            next: const PassageInfo(currentMetersPerMinute: 5),
          ),
          _back('m2', 'side', 'T1'),
        ],
        pace: 15,
      );
      final back = route.generatedAfter['side']!.single.durationSeconds;
      expect(back, isNot(300));
      final legs = route.exitLegsAt(600 + 300 + back ~/ 2)!;
      expect(_seconds(legs), closeTo(back - back ~/ 2 + 600, 1));
    });

    test('a turn back to a junction not reached is ignored', () {
      final route = _route(segments, markers: [_back('m', 'side', 'T9')]);
      expect(route.ignoredMarkers.single.id, 'm');
    });
  });

  group('loops (sketch 2)', () {
    test('a passage never dived is no exit', () {
      // Entrance - T1 - T2 - T3 - T4 - end; T4 to T1 is never dived.
      final segments = [
        _seg('a', 20, 300, 0),
        _seg('b', 20, 300, 1),
        _seg('c', 20, 300, 2),
        _seg('d', 20, 300, 3),
        _seg('e', 20, 300, 4),
      ];
      final route = _route(
        segments,
        markers: [
          _junction('1', 'a', 'T1'),
          _junction('2', 'b', 'T2'),
          _junction('3', 'c', 'T3'),
          _junction('4', 'd', 'T4'),
        ],
      );
      expect(route.exitSeconds(), 1500);
    });

    test('a circuit dived end to end is used as an exit', () {
      // Entrance - T1 - T2 - back at T1 by another passage - on to the end.
      final segments = [
        _seg('a', 20, 300, 0),
        _seg('b', 20, 300, 1),
        _seg('c', 20, 300, 2),
        _seg('d', 20, 200, 3),
      ];
      final route = _route(
        segments,
        markers: [
          _junction('1', 'a', 'T1'),
          _junction('2', 'b', 'T2'),
          _junction('3', 'c', 'T1'),
        ],
      );
      expect(route.exitSeconds(), 200 + 300);
    });
  });

  group('current', () {
    final segments = [_seg('down', 20, 60, 0), _seg('in', 20, 1200, 1)];

    test('current into the cave slows the exit', () {
      // Pace 15 m/min, 5 m/min flowing away from the entrance: in at 20,
      // out at 10, so the exit takes twice as long.
      final route = _route(
        segments,
        entrance: const PassageInfo(currentMetersPerMinute: -5),
        pace: 15,
      );
      expect(route.exitSeconds(), 2 * 1260);
      expect(route.exitSeconds(withCurrent: false), 1260);
    });

    test('a current the team cannot swim against blocks the route', () {
      final route = _route(
        segments,
        entrance: const PassageInfo(currentMetersPerMinute: -20),
        pace: 15,
      );
      expect(route.blockedByCurrent, isTrue);
    });
  });
}
