import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_migration.dart';

/// The route built from what the diver enters (issue #6156): the way back
/// that needs the least gas, currents from the diver's side, and plans
/// stored before it.
const _air = GasMix(o2: 21);

PlanSegment _seg(String id, double depth, int minutes) => PlanSegment(
  id: id,
  targetDepth: depth,
  durationSeconds: minutes * 60,
  tankId: 'back',
  gasMix: _air,
);

domain.DivePlan _plan(List<PlanSegment> segments, PlanOverhead overhead) =>
    domain.DivePlan(
      id: 'cave',
      name: 'Cave',
      mode: domain.PlanMode.oc,
      tanks: const [
        DiveTank(id: 'back', volume: 24, startPressure: 230, gasMix: _air),
      ],
      segments: [for (final (i, s) in segments.indexed) s.copyWith(order: i)],
      overhead: overhead,
      createdAt: DateTime.utc(2026, 12, 25),
      updatedAt: DateTime.utc(2026, 12, 25),
    );

RouteJunction _t(String after, String label) =>
    RouteJunction(id: '$label-$after', afterSegmentId: after, label: label);

OverheadRoute _route(List<PlanSegment> segments, RouteEntry entry) =>
    overheadRouteFor(_plan(segments, PlanOverhead(entry: entry)))!;

int _seconds(OverheadRoute route, String after) =>
    route.generatedAfter[after]!.fold(0, (sum, s) => sum + s.durationSeconds);

/// What one segment's worth of swimming is, whatever its ids.
List<(double, int)> _swum(domain.DivePlan plan) => [
  for (final s in withOverheadSegments(plan).segments)
    (s.targetDepth, s.durationSeconds),
];

void main() {
  test('the way out takes the shallow passage that needs less gas', () {
    // Two ways between T1 and T2: 5 minutes at 40 m or 8 at 10 m.
    final route = _route(
      [
        _seg('down', 10, 1),
        _seg('drop', 40, 0),
        _seg('deep', 40, 5),
        _seg('rise', 10, 0),
        _seg('on', 10, 2),
        _seg('shallow', 10, 8),
        _seg('on2', 10, 1),
      ],
      RouteEntry(
        junctions: [_t('down', 'T1'), _t('rise', 'T2'), _t('shallow', 'T1')],
        segments: const {
          'shallow': SegmentRoute(startsAt: 'T2'),
          'on2': SegmentRoute(startsAt: 'T2'),
        },
      ),
    );
    // From T1, reached again by the shallow passage, back to T2: 8 minutes
    // shallow rather than 5 deep.
    expect(_seconds(route, 'shallow'), 8 * 60);
    expect(
      route.generatedAfter['shallow']!.every((s) => s.targetDepth == 10),
      isTrue,
    );
    // And out from T2 the same way.
    expect(_seconds(route, ''), (1 + 8 + 1) * 60);
    expect(route.generatedAfter['']!.every((s) => s.targetDepth <= 10), isTrue);
  });

  test('an older plan keeps the side of its currents where the way that needs '
      'the least gas is not the shortest', () {
    // X is 5 minutes from T1 at 40 m, Y 8 minutes at 10 m: Y is farther by
    // time and nearer by gas. The link from X to Y runs away from the
    // entrance, as the older version read it.
    RouteMarker marker(
      String after,
      RouteMarkerKind kind,
      String label, [
      PassageInfo next = PassageInfo.empty,
    ]) => RouteMarker(
      id: '$after-$label',
      afterSegmentId: after,
      kind: kind,
      label: label,
      next: next,
    );
    final plan = _plan(
      [
        _seg('in', 10, 1),
        _seg('deep', 40, 5),
        _seg('shallow', 10, 8),
        _seg('link', 10, 4),
      ],
      PlanOverhead(
        markers: [
          marker('in', RouteMarkerKind.junction, 'T1'),
          marker('deep', RouteMarkerKind.junction, 'X'),
          marker('deep', RouteMarkerKind.turnBack, 'T1'),
          marker('shallow', RouteMarkerKind.junction, 'Y'),
          marker(
            'shallow',
            RouteMarkerKind.turnBack,
            'X',
            const PassageInfo(currentMetersPerMinute: 5),
          ),
          marker('link', RouteMarkerKind.junction, 'Y'),
        ],
      ),
    );
    expect(overheadRouteFor(plan)!.passages.last.swumOut, isFalse);
    final link = withRouteEntry(plan).overhead!.entry!.segment('link');
    expect(link.startsAt, 'X');
    // Positive is against the team, before and after.
    expect(link.againstMetersPerMinute, 5);
  });

  test('a loop drops out of the way back once it is closed', () {
    final segments = [
      _seg('in', 20, 5),
      _seg('b', 20, 4),
      _seg('c', 20, 3),
      _seg('d', 20, 6),
      _seg('e', 20, 2),
    ];
    RouteEntry entry({required bool closed}) => RouteEntry(
      junctions: [_t('in', 'T1'), if (closed) _t('c', 'T1')],
      segments: const {'e': SegmentRoute(startsAt: 'T1')},
    );
    expect(_seconds(_route(segments, entry(closed: true)), 'd'), 6 * 60);
    // Without the T entered again the planner knows of no loop.
    expect(
      _seconds(_route(segments, entry(closed: false)), 'd'),
      (4 + 3 + 6) * 60,
    );
  });

  test('a current against the diver helps on the way back', () {
    // Pace 15 m/min against 5: 10 in, 20 out, so half the time.
    final out = _route(
      [_seg('in', 20, 10)],
      const RouteEntry(
        segments: {'in': SegmentRoute(againstMetersPerMinute: 5)},
      ),
    );
    expect(_seconds(out, ''), 5 * 60);
    final into = _route(
      [_seg('in', 20, 10)],
      const RouteEntry(
        segments: {'in': SegmentRoute(againstMetersPerMinute: -5)},
      ),
    );
    expect(_seconds(into, ''), 20 * 60);
  });

  test('a T before every segment is at the entrance', () {
    final route = _route(
      [_seg('a', 20, 5), _seg('b', 20, 2)],
      RouteEntry(
        junctions: [_t('', 'T0')],
        segments: const {'b': SegmentRoute(startsAt: 'T0')},
      ),
    );
    expect(_seconds(route, 'a'), 5 * 60);
    expect(_seconds(route, ''), 2 * 60);
    expect(route.ignoredMarkers, isEmpty);
  });

  test('a change of current alone is no waypoint, a turn is', () {
    List<String> kinds(SegmentRoute b) => [
      for (final w in _route(
        [_seg('a', 20, 5), _seg('b', 20, 2)],
        RouteEntry(segments: {'a': const SegmentRoute(headingDeg: 90), 'b': b}),
      ).waypoints)
        w.kind.name,
    ];
    expect(kinds(const SegmentRoute(againstMetersPerMinute: 3)), isEmpty);
    // On the way in and on the exit.
    expect(kinds(const SegmentRoute(headingDeg: 180)), ['bend', 'bend']);
  });

  group('plans stored before', () {
    RouteMarker marker(
      String after,
      RouteMarkerKind kind,
      String label, {
      PassageInfo next = PassageInfo.empty,
    }) => RouteMarker(
      id: '${kind.name}-$after',
      afterSegmentId: after,
      kind: kind,
      label: label,
      next: next,
    );

    // In to T1 against an outflow, a bend, a loop from T1 by T2 swum back
    // towards the entrance, and a side passage left by a "back to".
    final segments = [
      _seg('in', 20, 5),
      _seg('in2', 20, 3),
      _seg('loop1', 25, 6),
      _seg('loop2', 20, 4),
      _seg('side', 15, 3),
      _seg('on', 20, 2),
    ];
    final old = PlanOverhead(
      entrancePassage: const PassageInfo(
        headingDeg: 90,
        currentMetersPerMinute: 5,
      ),
      markers: [
        marker(
          'in',
          RouteMarkerKind.junction,
          'T1',
          next: const PassageInfo(headingDeg: 180, currentMetersPerMinute: 5),
        ),
        marker(
          'in2',
          RouteMarkerKind.junction,
          'T2',
          next: const PassageInfo(headingDeg: 270),
        ),
        marker(
          'loop1',
          RouteMarkerKind.bend,
          '',
          next: const PassageInfo(headingDeg: 0, currentMetersPerMinute: 5),
        ),
        marker(
          'loop2',
          RouteMarkerKind.junction,
          'T1',
          next: const PassageInfo(currentMetersPerMinute: -2),
        ),
        marker('side', RouteMarkerKind.turnBack, 'T1'),
      ],
      teamPaceMetersPerMinute: 12,
    );
    final stored = _plan(segments, old);

    test('swim the same dive, entered in the new order', () {
      final migrated = withRouteEntry(stored);
      final entry = migrated.overhead!.route;
      expect(migrated.overhead!.markers, isEmpty);
      expect(migrated.overhead!.teamPaceMetersPerMinute, 12);
      expect(entry.junctions.map((j) => (j.afterSegmentId, j.label)), [
        ('in', 'T1'),
        ('in2', 'T2'),
        ('loop2', 'T1'),
      ]);
      expect(entry.junctions.first.id, 'junction-in');
      expect(
        entry.segment('in'),
        const SegmentRoute(headingDeg: 90, againstMetersPerMinute: 5),
      );
      // Swum towards the entrance: what flows out is with the team there.
      expect(entry.segment('loop2').againstMetersPerMinute, -5);
      expect(entry.segment('loop1').againstMetersPerMinute, 0);
      expect(entry.segment('side').againstMetersPerMinute, -2);
      expect(entry.segment('on').startsAt, 'T1');
      expect(_swum(migrated), _swum(stored));
    });

    test('are read the same by an older build after a save', () {
      final migrated = withRouteEntry(stored);
      final json =
          jsonDecode(encodePlanOverhead(overheadForStorage(migrated))!)
              as Map<String, Object?>;
      // Such a build knows no "route" and reads the rest.
      final older = PlanOverhead.tryFromJson(json..remove('route'))!;
      expect(older.entry, isNull);
      expect(_swum(_plan(segments, older)), _swum(stored));
      // What it saves is migrated to the same entry again.
      final again = withRouteEntry(_plan(segments, older));
      expect(_swum(again), _swum(stored));
      expect(again.overhead!.route.segments, migrated.overhead!.route.segments);
    });

    test('a last "back to" on the way out goes: the exit swims it itself', () {
      final last = _plan(segments.take(5).toList(), old);
      final migrated = withRouteEntry(last);
      expect(migrated.overhead!.route.segment('side').startsAt, isNull);
      int total(domain.DivePlan p) => _swum(p).fold(0, (sum, s) => sum + s.$2);
      expect(total(migrated), total(last));
    });

    test('a T named after a "back to" is where that led', () {
      // Back at T1 the team named the place T2 as well, and later went back
      // to it by that name.
      final old = _plan(
        [
          _seg('a', 20, 5),
          _seg('s', 20, 10),
          _seg('m', 20, 5),
          _seg('x', 20, 5),
        ],
        PlanOverhead(
          markers: [
            marker('a', RouteMarkerKind.junction, 'T1'),
            marker('s', RouteMarkerKind.turnBack, 'T1'),
            marker('s', RouteMarkerKind.junction, 'T2'),
            marker('m', RouteMarkerKind.turnBack, 'T2'),
          ],
        ),
      );
      final migrated = withRouteEntry(old);
      final entry = migrated.overhead!.route;
      expect(entry.junctions.map((j) => (j.afterSegmentId, j.label)), [
        ('a', 'T1'),
        ('a', 'T2'),
      ]);
      expect(entry.segment('m').startsAt, 'T2');
      expect(entry.segment('x').startsAt, 'T2');
      expect(_swum(migrated), _swum(old));
    });

    test('a T known elsewhere, named after a "back to", closes no loop', () {
      // T2 lies 10 minutes past T1. Named again right after the return to T1
      // it says nothing of a way between them the team swam.
      final migrated = withRouteEntry(
        _plan(
          [
            _seg('a', 20, 5),
            _seg('b', 20, 10),
            _seg('s', 20, 3),
            _seg('m', 20, 5),
          ],
          PlanOverhead(
            markers: [
              marker('a', RouteMarkerKind.junction, 'T1'),
              marker('b', RouteMarkerKind.junction, 'T2'),
              marker('s', RouteMarkerKind.turnBack, 'T1'),
              marker('s', RouteMarkerKind.junction, 'T2'),
            ],
          ),
        ),
      );
      final entry = migrated.overhead!.route;
      expect(entry.junctions.map((j) => (j.afterSegmentId, j.label)), [
        ('a', 'T1'),
        ('b', 'T2'),
      ]);
      expect(entry.segment('m').startsAt, 'T2');
      final route = overheadRouteFor(migrated)!;
      expect(_seconds(route, 's'), 3 * 60);
      expect(_seconds(route, ''), (5 + 10 + 5) * 60);
    });

    test('a "back to" never reached stays in its passage, and says so', () {
      final old = _plan(
        [_seg('a', 20, 5), _seg('b', 20, 3)],
        PlanOverhead(
          entrancePassage: const PassageInfo(currentMetersPerMinute: -10),
          markers: [marker('a', RouteMarkerKind.turnBack, 'T1')],
        ),
      );
      final migrated = withRouteEntry(old);
      expect(
        migrated.overhead!.route.segment('b'),
        const SegmentRoute(startsAt: 'T1'),
      );
      expect(migrated.overhead!.route.strandedSegments(['a', 'b']), ['b']);
      expect(_swum(migrated), _swum(old));
    });

    test('a "back to" never reached leaves the way back beside it', () {
      // After "c" the team goes back to T1. T9 was removed, and the old route
      // ignored the "back to" that led to it, before or after the other one.
      for (final labels in [
        ['T1', 'T9'],
        ['T9', 'T1'],
      ]) {
        final old = _plan(
          [
            _seg('a', 20, 10),
            _seg('b', 20, 10),
            _seg('c', 20, 5),
            _seg('d', 20, 5),
          ],
          PlanOverhead(
            markers: [
              marker('a', RouteMarkerKind.junction, 'T1'),
              marker('b', RouteMarkerKind.junction, 'T2'),
              for (final label in labels)
                RouteMarker(
                  id: 'back-$label',
                  afterSegmentId: 'c',
                  kind: RouteMarkerKind.turnBack,
                  label: label,
                ),
            ],
          ),
        );
        final migrated = withRouteEntry(old);
        expect(migrated.overhead!.route.segment('d').startsAt, 'T1');
        expect(_swum(migrated), _swum(old), reason: '$labels');
        expect(_seconds(overheadRouteFor(migrated)!, 'c'), 15 * 60);
      }
    });

    test('an older build reads the current after a T at the start', () {
      final plan = _plan(
        [_seg('a', 20, 5)],
        PlanOverhead(
          entry: RouteEntry(
            junctions: [_t('', 'T0'), _t('', 'T1')],
            segments: const {
              'a': SegmentRoute(headingDeg: 90, againstMetersPerMinute: -10),
            },
          ),
        ),
      );
      final storage = overheadForStorage(plan)!;
      expect(storage.markers, isEmpty);
      final older = PlanOverhead.tryFromJson(storage.toJson()..remove('route'));
      expect(older!.entrancePassage.headingDeg, 90);
      expect(_swum(plan.copyWith(overhead: older)), _swum(plan));
    });

    test('a migrated plan and one without overhead are left as they are', () {
      final migrated = withRouteEntry(stored);
      expect(withRouteEntry(migrated), same(migrated));
      final plain = stored.copyWith(clearOverhead: true);
      expect(withRouteEntry(plain), same(plain));
    });

    test('an empty plan with overhead on migrates to an empty route', () {
      final empty = withRouteEntry(_plan(const [], const PlanOverhead()));
      expect(empty.overhead!.entry, RouteEntry.empty);
      expect(overheadForStorage(empty)!.markers, isEmpty);
    });
  });

  test('a plan file carries the route by position', () {
    final plan = _plan(
      [_seg('a', 20, 5), _seg('b', 20, 3), _seg('c', 20, 2)],
      PlanOverhead(
        entry: RouteEntry(
          junctions: [_t('', 'T0'), _t('a', 'T1')],
          segments: const {
            'a': SegmentRoute(headingDeg: 90, againstMetersPerMinute: 3),
            'c': SegmentRoute(startsAt: 'T1', againstMetersPerMinute: 0),
          },
        ),
      ),
    );
    final imported = subplanFromJson(
      planToSubplanJson(withOverheadSegments(plan)),
    );
    final own = withoutOverheadSegments(imported.segments);
    final entry = imported.overhead!.route;
    expect(imported.overhead!.markers, isEmpty);
    expect(entry.junctions.map((j) => (j.afterSegmentId, j.label)), [
      ('', 'T0'),
      (own[0].id, 'T1'),
    ]);
    expect(entry.junctions.map((j) => j.id), isNot(contains('T1-a')));
    expect(entry.segment(own[0].id), plan.overhead!.route.segment('a'));
    expect(entry.segment(own[2].id), plan.overhead!.route.segment('c'));
    expect(_swum(imported), _swum(plan));
  });
}
