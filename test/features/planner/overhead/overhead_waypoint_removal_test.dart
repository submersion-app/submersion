import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_resolver.dart';
import 'package:submersion/features/planner/presentation/chart/plan_profile_chart.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/planner_results.dart';
import '../../../helpers/test_app.dart';

/// A waypoint removed in the chart of an overhead plan (issue #6156): the
/// next segment takes its time over, so a T there is no nearer the entrance.
class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _air = GasMix(o2: 21);

PlanSegment _seg(String id, int minutes) => PlanSegment(
  id: id,
  targetDepth: 20,
  durationSeconds: minutes * 60,
  tankId: 'back',
  gasMix: _air,
);

RouteJunction _t(String after, String label) =>
    RouteJunction(id: '$label-$after', afterSegmentId: after, label: label);

domain.DivePlan _plan(List<PlanSegment> segments, RouteEntry entry) =>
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
    );

/// The Ts of [entry] as (segment before, name), in order.
List<(String, String)> _ts(RouteEntry entry) => [
  for (final j in entry.junctions) (j.afterSegmentId, j.label),
];

void main() {
  /// Opens [plan] in the chart, removes the waypoint after [segmentId] with
  /// the Delete key, and returns the plan as it is then.
  Future<domain.DivePlan> removeWaypoint(
    WidgetTester tester,
    domain.DivePlan plan,
    String segmentId,
  ) async {
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...plannerResultsInline(),
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        ],
        child: const SizedBox(
          width: 500,
          height: 400,
          child: PlanProfileChart(),
        ),
      ),
    );
    final chart = find.byType(PlanProfileChart);
    final container = ProviderScope.containerOf(tester.element(chart));
    container
        .read(divePlanNotifierProvider.notifier)
        .loadPlan(stateFromDivePlan(plan));
    container.read(selectedSegmentIdProvider.notifier).state = segmentId;
    await tester.pumpAndSettle();
    tester
        .widget<Focus>(
          find.descendant(of: chart, matching: find.byType(Focus)).first,
        )
        .focusNode!
        .requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    return divePlanFromState(container.read(divePlanNotifierProvider));
  }

  /// Seconds out from the end of the way in of [plan].
  int exit(domain.DivePlan plan) {
    final route = overheadRouteFor(plan)!;
    return route
        .exitLegsAt(route.wayInSeconds)!
        .fold(0, (sum, leg) => sum + leg.durationSeconds);
  }

  testWidgets('a waypoint removed at a T shortens no way out', (tester) async {
    // 10 minutes to T1, then a loop of 5 and 5 back to it.
    final plan = _plan([
      _seg('a', 10),
      _seg('b', 5),
      _seg('c', 5),
    ], RouteEntry(junctions: [_t('a', 'T1'), _t('c', 'T1')]));
    expect(exit(plan), 10 * 60);
    final after = await removeWaypoint(tester, plan, 'a');
    final entry = after.overhead!.route;
    expect(withoutOverheadSegments(after.segments).map((s) => s.id), [
      'b',
      'c',
    ]);
    // The place of T1 within the merged segment is gone: it is at its end.
    expect(_ts(entry), [('b', 'T1'), ('c', 'T1')]);
    expect(exit(after), 15 * 60);
  });

  testWidgets('the last waypoint takes its time along, and its T stays', (
    tester,
  ) async {
    final after = await removeWaypoint(
      tester,
      _plan([
        _seg('a', 10),
        _seg('b', 5),
      ], RouteEntry(junctions: [_t('b', 'T1')])),
      'b',
    );
    expect(_ts(after.overhead!.route), [('a', 'T1')]);
    expect(exit(after), 10 * 60);
  });

  group('a segment whose time the next one takes over', () {
    const order = ['a', 'b', 'c', 'd'];

    test('leaves a T that closed a loop where the merged segment starts', () {
      final merged = routeWithSegmentMerged(
        RouteEntry(junctions: [_t('a', 'T1'), _t('c', 'T1'), _t('c', 'T2')]),
        'c',
        order,
      );
      expect(_ts(merged), [('a', 'T1'), ('b', 'T1'), ('d', 'T2')]);
    });

    test('hands on its start, its current and the heading unknown', () {
      final merged = routeWithSegmentMerged(
        RouteEntry(
          junctions: [_t('', 'T0'), _t('', 'T1'), _t('a', 'T2')],
          segments: const {
            'a': SegmentRoute(
              startsAt: 'T0',
              headingDeg: 90,
              againstMetersPerMinute: 5,
            ),
            // Where the team stood: no longer a T reached before it.
            'b': SegmentRoute(startsAt: 'T2'),
          },
        ),
        'a',
        order,
      );
      expect(_ts(merged), [('', 'T0'), ('', 'T1'), ('b', 'T2')]);
      expect(merged.segment('b').startsAt, 'T0');
      expect(merged.segment('b').againstMetersPerMinute, 5);
      expect(
        resolveRouteEntry(merged, const ['b', 'c', 'd'])['b']!.headingDeg,
        isNull,
      );
      expect(merged.strandedSegments(const ['b', 'c', 'd']), isEmpty);
    });

    test('names a T the next one ends at only once', () {
      final merged = routeWithSegmentMerged(
        RouteEntry(junctions: [_t('a', 'T1'), _t('b', 'T1'), _t('b', 'T2')]),
        'a',
        order,
      );
      expect(_ts(merged), [('b', 'T1'), ('b', 'T2')]);
    });

    test('without a next one is deleted with its time', () {
      final entry = RouteEntry(junctions: [_t('d', 'T1')]);
      expect(
        routeWithSegmentMerged(entry, 'd', order),
        routeWithoutSegment(entry, 'd', order),
      );
    });
  });
}
