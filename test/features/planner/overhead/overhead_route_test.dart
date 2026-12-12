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
  test('a return segment names its "back to" marker (#5540)', () {
    PlanSegment seg(String id) => _seg(id, 10, 60, 0);
    expect(
      overheadReturnMarkerId(seg('overhead-p1-back-m-1-a-3'), 'p1'),
      'm-1-a',
    );
    expect(overheadReturnMarkerId(seg('overhead-p1-exit-0'), 'p1'), isNull);
    expect(overheadReturnMarkerId(seg('overhead-p2-back-m-0'), 'p1'), isNull);
    expect(overheadReturnMarkerId(seg('down'), 'p1'), isNull);
  });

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
      expect(all.map((s) => s.id), [
        'down',
        'in',
        'overhead-cave-exit-0',
        'overhead-cave-exit-1',
      ]);
      expect(all.map((s) => s.order), [0, 1, 2, 3]);
    });

    group('the final climb (D25)', () {
      // Down in two legs: the exit climbs 30 to 6 m, then 6 m to the surface.
      final shaft = [
        _seg('shaft', 6, 20, 0),
        _seg('down', 30, 80, 1),
        _seg('in', 30, 1800, 2),
      ];

      test('follows the passage out, never faster than the ascent rate', () {
        final route = _route(shaft);
        expect(route.endsWithClimb, isTrue);
        final all = route.allSegments;
        expect(all.last.targetDepth, 0);
        // 24 m at 9 m/min is 160 s, slower than the 80 s swum down; the
        // last 6 m took 20 s down and 40 s at the ascent rate.
        expect(all.skip(4).map((s) => (s.targetDepth, s.durationSeconds)), [
          (6.0, 160),
          (0.0, 40),
        ]);
      });

      test('a slow passage up takes as long as it did on the way in', () {
        final all = _route([
          _seg('slope', 3, 180, 0),
          _seg('in', 3, 600, 1),
        ]).allSegments;
        expect(all.last.targetDepth, 0);
        expect(all.last.durationSeconds, 180);
      });

      test('ends at a deco stop, the leg across it cut short', () {
        final all = _route(shaft).segmentsClimbingTo(9);
        expect(all.map((s) => s.id).last, 'overhead-cave-exit-1');
        expect(all.last.targetDepth, 9);
        // 21 m of the 24 m climb: 70 s of the 80 s, 140 s at 9 m/min.
        expect(all.last.durationSeconds, 140);
      });

      test('a stop at the bottom of the climb leaves it all to the engine', () {
        final all = _route(shaft).segmentsClimbingTo(30);
        expect(all.map((s) => s.id), [
          'shaft',
          'down',
          'in',
          'overhead-cave-exit-0',
        ]);
      });
    });

    test('an exit that only climbs follows the climb', () {
      final route = _route([_seg('down', 30, 100, 0)]);
      expect(route.allSegments.map((s) => (s.targetDepth, s.durationSeconds)), [
        (30.0, 100),
        (0.0, 200),
      ]);
      expect(route.segmentsClimbingTo(30).map((s) => s.id), ['down']);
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
      // 600 s back along the passage, then the climb from 21 m at the
      // 9 m/min ascent rate: 140 s, not the 120 s the descent took.
      expect(_seconds(legs), 600 + 140);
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

    test('a loop around a passage the team cannot swim back is no way out '
        'while the team is still in that passage', () {
      // Entrance - T1 - T2 - back at T1 through a passage whose current
      // carries the team along but cannot be swum against. Once that
      // passage is behind them the loop is a way out; inside it, it is not:
      // back is against the current, and onward was never seen.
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
          _junction(
            '2',
            'b',
            'T2',
            next: const PassageInfo(currentMetersPerMinute: -20),
          ),
          _junction('3', 'c', 'T1'),
        ],
        pace: 15,
      );
      expect(route.exitLegsAt(900), isNotNull);
      expect(route.exitLegsAt(750), isNull);
      expect(route.blockedByCurrent, isTrue);
    });
  });

  group('bends', () {
    final segments = [
      _seg('down', 20, 60, 0),
      _seg('in', 20, 600, 1),
      _seg('on', 20, 600, 2),
    ];
    RouteMarker bend(PassageInfo next) => RouteMarker(
      id: 'b',
      afterSegmentId: 'in',
      kind: RouteMarkerKind.bend,
      label: '',
      next: next,
    );

    test('a bend starts a passage with its own heading and current', () {
      final route = _route(
        segments,
        markers: [bend(const PassageInfo(headingDeg: 90))],
        entrance: const PassageInfo(headingDeg: 0),
      );
      expect(route.passages, hasLength(2));
      expect(route.passages.last.info.headingDeg, 90);
      expect(route.passages.first.toNode, route.passages.last.fromNode);
      expect(route.ignoredMarkers, isEmpty);
    });

    test('the exit runs straight back through a bend', () {
      final route = _route(segments, markers: [bend(PassageInfo.empty)]);
      expect(route.exitSteps.map((s) => s.passage.index), [1, 0]);
      expect(route.exitSeconds(), route.wayInSeconds);
    });

    test('current after a bend counts only from there', () {
      // 5 m/min into the cave on the second half only, pace 15: that half
      // is swum out at 10 m/min instead of 20, so it takes twice as long.
      final route = _route(
        segments,
        markers: [bend(const PassageInfo(currentMetersPerMinute: -5))],
        pace: 15,
      );
      expect(route.exitSeconds(), 660 + 2 * 600);
    });
  });
}
