import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_returns_in_profile.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

/// Passages with nothing swum in them (issue #6156): a T at the entrance, two
/// Ts in a row, or a segment without time that turns. They join two places,
/// and the way out runs through them.
const _air = GasMix(o2: 21);

PlanSegment _seg(String id, double depth, int minutes) => PlanSegment(
  id: id,
  targetDepth: depth,
  durationSeconds: minutes * 60,
  tankId: 'back',
  gasMix: _air,
);

RouteJunction _t(String after, String label) =>
    RouteJunction(id: '$label-$after', afterSegmentId: after, label: label);

domain.DivePlan _plan(
  List<PlanSegment> segments,
  RouteEntry entry, {
  double startPressure = 230,
}) => domain.DivePlan(
  id: 'cave',
  name: 'Cave',
  mode: domain.PlanMode.oc,
  tanks: [
    DiveTank(
      id: 'back',
      volume: 24,
      startPressure: startPressure,
      gasMix: _air,
    ),
  ],
  segments: [for (final (i, s) in segments.indexed) s.copyWith(order: i)],
  overhead: PlanOverhead(entry: entry),
  createdAt: DateTime.utc(2026, 12, 29),
  updatedAt: DateTime.utc(2026, 12, 29),
);

/// Seconds to swim out from [seconds] into the way in, null without a way.
int? _exit(OverheadRoute route, int seconds) => route
    .exitLegsAt(seconds)
    ?.fold<int>(0, (sum, leg) => sum + leg.durationSeconds);

void main() {
  final segments = [_seg('a', 20, 5), _seg('b', 20, 10), _seg('c', 20, 5)];

  group(
    'the way out from every point is the one without the empty passage:',
    () {
      void sameExits(List<PlanSegment> segments, RouteEntry entry) {
        final plain = overheadRouteFor(_plan(segments, RouteEntry.empty))!;
        final route = overheadRouteFor(_plan(segments, entry))!;
        final points = [for (var t = 0; t <= plain.wayInSeconds; t += 60) t];
        expect(
          [for (final t in points) _exit(route, t)],
          [for (final t in points) _exit(plain, t)],
        );
        final each = route.exitLegsAtEach(points);
        expect(each.values, everyElement(isNotNull));
      }

      test('a T at the entrance', () {
        sameExits(segments, RouteEntry(junctions: [_t('', 'T1')]));
      });

      test('two Ts in a row', () {
        sameExits(
          segments,
          RouteEntry(junctions: [_t('a', 'T1'), _t('a', 'T2')]),
        );
      });

      test('a segment without time that turns', () {
        sameExits(
          [segments[0], _seg('turn', 20, 0), segments[1], segments[2]],
          const RouteEntry(
            segments: {
              'a': SegmentRoute(headingDeg: 90),
              'turn': SegmentRoute(headingDeg: 180),
              'b': SegmentRoute(headingDeg: 270),
            },
          ),
        );
      });
    },
  );

  test('a T at the entrance keeps the warning that the gas is short', () {
    Iterable<PlanIssueType> issues(RouteEntry entry) => const PlanEngine()
        .compute(_plan(segments, entry, startPressure: 60))
        .issues
        .map((i) => i.type);
    expect(issues(RouteEntry.empty), contains(PlanIssueType.overheadShortfall));
    expect(
      issues(RouteEntry(junctions: [_t('', 'T1')])),
      contains(PlanIssueType.overheadShortfall),
    );
  });

  test('an empty passage is a way out only once the team was there', () {
    // From T1 by b to T2 and by c to T3, which turns out to be T1 again.
    final route = overheadRouteFor(
      _plan(
        segments,
        RouteEntry(
          junctions: [
            _t('a', 'T1'),
            _t('b', 'T2'),
            _t('c', 'T3'),
            _t('c', 'T1'),
          ],
        ),
      ),
    )!;
    const a = 5 * 60;
    const b = 10 * 60;
    const c = 5 * 60;
    expect(_exit(route, a + b), b + a);
    expect(_exit(route, a + b + c - 60), c - 60 + b + a);
    expect(_exit(route, a + b + c), a);
  });

  group('of several Ts at the entrance, a start at the first', () {
    final plan = _plan(
      segments,
      RouteEntry(
        junctions: [_t('', 'T1'), _t('', 'T2')],
        segments: const {
          'a': SegmentRoute(
            startsAt: 'T1',
            headingDeg: 90,
            againstMetersPerMinute: 5,
          ),
        },
      ),
    );

    test('is no swim and nothing the route ignores', () {
      final route = overheadRouteFor(plan)!;
      expect(route.ignoredMarkers, isEmpty);
      expect(route.generatedAfter.keys, ['']);
      final first = route.passages.firstWhere((p) => p.legs.isNotEmpty);
      expect(first.fromNode, 'T1');
      expect(first.info.headingDeg, 90);
      expect(first.againstMetersPerMinute, 5);
    });

    test('leaves the waypoints to be edited in the chart', () {
      expect(stateFromDivePlan(plan).overheadReturnsInProfile, isFalse);
    });
  });

  group('the chart is read-only only with a way back in the profile:', () {
    bool readOnly(RouteEntry entry) =>
        stateFromDivePlan(_plan(segments, entry)).overheadReturnsInProfile;

    test('not when the team stands at the T by another name', () {
      expect(
        readOnly(
          RouteEntry(
            junctions: [_t('a', 'T1'), _t('a', 'T2')],
            segments: const {'b': SegmentRoute(startsAt: 'T1')},
          ),
        ),
        isFalse,
      );
    });

    test('not when a current bars the way back, so none is planned', () {
      RouteEntry entry(double against) => RouteEntry(
        junctions: [_t('a', 'T1')],
        segments: {
          'b': SegmentRoute(againstMetersPerMinute: against),
          'c': const SegmentRoute(startsAt: 'T1'),
        },
      );
      // The team pace is 15 m/min.
      expect(readOnly(entry(-20)), isFalse);
      expect(readOnly(entry(-5)), isTrue);
    });
  });
}
