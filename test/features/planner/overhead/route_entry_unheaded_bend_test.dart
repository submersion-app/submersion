import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_sketch.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_migration.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_resolver.dart';

/// A bend an older plan holds without a heading (issue #6156): the team turns
/// there, and which way it goes on is not known. An empty heading reads "as
/// before" now, so the segment after such a bend says that it is not.
const _air = GasMix(o2: 21);

PlanSegment _seg(String id, int minutes) => PlanSegment(
  id: id,
  targetDepth: 20,
  durationSeconds: minutes * 60,
  tankId: 'back',
  gasMix: _air,
);

const _order = ['a', 'b', 'c'];

domain.DivePlan _plan(PlanOverhead overhead) => domain.DivePlan(
  id: 'cave',
  name: 'Cave',
  mode: domain.PlanMode.oc,
  tanks: const [
    DiveTank(id: 'back', volume: 24, startPressure: 230, gasMix: _air),
  ],
  segments: [
    for (final (i, s) in [_seg('a', 5), _seg('b', 3), _seg('c', 2)].indexed)
      s.copyWith(order: i),
  ],
  overhead: overhead,
  createdAt: DateTime.utc(2026, 12, 29),
  updatedAt: DateTime.utc(2026, 12, 29),
);

/// An older plan with a bend after "a".
domain.DivePlan _stored({
  double? before,
  PassageInfo next = PassageInfo.empty,
}) => _plan(
  PlanOverhead(
    entrancePassage: PassageInfo(headingDeg: before),
    markers: [
      RouteMarker(
        id: 'm',
        afterSegmentId: 'a',
        kind: RouteMarkerKind.bend,
        label: '',
        next: next,
      ),
    ],
  ),
);

/// What the route shows: its waypoints, the headings of its passages, and
/// whether the sketch claims to be to scale. Lists, so they compare by value.
({List<Object?> waypoints, List<double?> headings, bool toScale}) _shown(
  domain.DivePlan plan,
) {
  final route = overheadRouteFor(plan)!;
  return (
    waypoints: [
      for (final w in route.waypoints) (w.kind.name, w.headingDeg, w.seconds),
    ],
    headings: [for (final p in route.passages) p.info.headingDeg],
    toScale: OverheadSketch.layout(route).toScale,
  );
}

void _expectSame(domain.DivePlan actual, domain.DivePlan expected) {
  final a = _shown(actual);
  final e = _shown(expected);
  expect(a.waypoints, e.waypoints);
  expect(a.headings, e.headings);
  expect(a.toScale, e.toScale);
}

void main() {
  for (final (name, stored) in [
    ('after a passage with a heading', _stored(before: 90)),
    ('in a route without headings', _stored()),
    (
      'that changes the current too',
      _stored(before: 90, next: const PassageInfo(currentMetersPerMinute: 5)),
    ),
  ]) {
    test('a bend without a heading $name shows as before', () {
      final migrated = withRouteEntry(stored);
      final before = _shown(stored);
      expect(before.waypoints, isNotEmpty);
      expect(before.headings.last, isNull);
      expect(before.toScale, isFalse);
      _expectSame(migrated, stored);

      // Stored and read again, by this build and by an older one.
      final json = overheadForStorage(migrated)!.toJson();
      final read = PlanOverhead.tryFromJson(json)!;
      expect(read.route, migrated.overhead!.route);
      final older = PlanOverhead.tryFromJson({...json}..remove('route'))!;
      _expectSame(_plan(older), stored);
      expect(
        withRouteEntry(_plan(older)).overhead!.route.segments,
        migrated.overhead!.route.segments,
      );
    });
  }

  test('a heading entered there, or cleared, is an ordinary one again', () {
    const unknown = SegmentRoute(headingUnknown: true);
    expect(unknown.isEmpty, isFalse);
    expect(unknown.copyWith(startsAt: 'T1').headingUnknown, isTrue);
    expect(
      unknown.copyWith(headingDeg: 45),
      const SegmentRoute(headingDeg: 45),
    );
    expect(unknown.copyWith(clearHeading: true), SegmentRoute.empty);
    // A file that gives both means the heading.
    expect(
      SegmentRoute.fromJson(const {'heading': 45, 'headingUnknown': true}),
      const SegmentRoute(headingDeg: 45),
    );
  });

  test('the segments after it go on without a heading', () {
    const entry = RouteEntry(
      segments: {
        'a': SegmentRoute(headingDeg: 90),
        'b': SegmentRoute(headingUnknown: true),
      },
    );
    final resolved = resolveRouteEntry(entry, _order);
    expect(resolved['b']!.headingDeg, isNull);
    expect(resolved['c']!.headingDeg, isNull);
    // One bend, before "b".
    expect(compileRouteEntry(entry, _order).markers.map((m) => m.id), [
      'bend-b',
    ]);
  });

  test('a segment that took an open heading over keeps it when the one '
      'before is deleted', () {
    const entry = RouteEntry(
      segments: {
        'a': SegmentRoute(headingDeg: 90),
        'b': SegmentRoute(headingUnknown: true),
      },
    );
    final without = routeWithoutSegment(entry, 'b', _order);
    expect(without.segment('c'), const SegmentRoute(headingUnknown: true));
  });
}
