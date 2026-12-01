import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/services/segment_chain.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_edit_controller.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_geometry.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_series_painter.dart';
import 'package:submersion/features/planner/presentation/chart/plan_profile_chart.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/planner_results.dart';
import '../../../helpers/test_app.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Issue #3113: dragging a waypoint used to remap the pointer through an axis
/// that rescaled under it, so a small move ran the dive time away. The axes
/// now hold still for the whole drag and refit on release.

/// The quick plan's old shape, a descent and a separate bottom leg, so the
/// chart has a waypoint at each end of the bottom.
void _addDescentAndBottom(
  ProviderContainer container, {
  required double depth,
  required int minutes,
}) {
  final notifier = container.read(divePlanNotifierProvider.notifier);
  final tank = container.read(divePlanNotifierProvider).tanks.first;
  notifier.addSegment(
    PlanSegment.travel(
      id: 'descent',
      fromDepth: 0,
      targetDepth: depth,
      ratePerMinute: 18,
      tankId: tank.id,
      gasMix: tank.gasMix,
    ),
  );
  notifier.addSegment(
    PlanSegment.hold(
      id: 'bottom',
      depth: depth,
      durationMinutes: minutes,
      tankId: tank.id,
      gasMix: tank.gasMix,
      order: 1,
    ),
  );
}

void main() {
  Widget harness({bool locked = false}) => testApp(
    overrides: [
      ...plannerResultsInline(),
      settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
      if (locked) planLockedProvider.overrideWithValue(true),
    ],
    child: const SizedBox(width: 500, height: 400, child: PlanProfileChart()),
  );

  PlanChartGeometry paintedGeometry(WidgetTester tester) =>
      (tester
                  .widget<CustomPaint>(find.byKey(const Key('planChartSeries')))
                  .painter
              as PlanChartSeriesPainter)
          .geometry;

  Future<
    ({
      ProviderContainer container,
      PlanSegment bottom,
      int bottomIndex,
      Rect rect,
      PlanChartGeometry geometry,
      Offset handle,
    })
  >
  setUpPlan(WidgetTester tester, {bool locked = false}) async {
    await tester.pumpWidget(harness(locked: locked));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanProfileChart)),
    );
    _addDescentAndBottom(container, depth: 30, minutes: 10);
    await tester.pumpAndSettle();

    final segments = container.read(divePlanNotifierProvider).segments;
    const chain = SegmentChain();
    final legs = chain.resolve(segments);
    final bottom = legs[chain.bottomLegIndex(legs)!].segment;
    final vertices = planVertices(segments);
    final bottomIndex = vertices.indexWhere((v) => v.segmentId == bottom.id);
    final vertex = vertices[bottomIndex];
    final rect = tester.getRect(find.byKey(const Key('planChartOverlay')));
    final geometry = paintedGeometry(tester);
    final handle = geometry.toPixel(vertex.timeSeconds, vertex.depth);
    return (
      container: container,
      bottom: bottom,
      bottomIndex: bottomIndex,
      rect: rect,
      geometry: geometry,
      handle: handle,
    );
  }

  testWidgets('dragging right extends time at a steady scale, then refits', (
    tester,
  ) async {
    final s = await setUpPlan(tester);
    final startMaxTime = s.geometry.maxTimeSeconds;

    final gesture = await tester.startGesture(s.rect.topLeft + s.handle);
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(const Offset(6, 0));
      await tester.pump();
      expect(paintedGeometry(tester).maxTimeSeconds, startMaxTime);
    }

    // Handles dragged past the frozen axes stay off the axis labels.
    final overlayClip = tester.widget<ClipRect>(
      find
          .ancestor(
            of: find.byKey(const Key('planChartOverlay')),
            matching: find.byType(ClipRect),
          )
          .first,
    );
    expect(overlayClip.clipBehavior, Clip.hardEdge);
    expect(
      overlayClip.clipper!.getClip(s.rect.size),
      s.geometry.plotRect.inflate(8),
    );

    final ordered = List<PlanSegment>.from(
      s.container.read(divePlanNotifierProvider).segments,
    )..sort((a, b) => a.order.compareTo(b.order));
    final expected = dragVertex(
      ordered: ordered,
      vertexIndex: s.bottomIndex,
      newDepthMeters: s.geometry.dragDepthAtDy(s.handle.dy),
      newTimeSeconds: s.geometry.dragTimeAtDx(s.handle.dx + 120),
      depthUnitScale: 1,
    ).updates.single.$2;
    final dragged = ordered.firstWhere((x) => x.id == s.bottom.id);
    expect(dragged.durationSeconds, expected.durationSeconds);
    expect(dragged.durationSeconds, greaterThan(s.bottom.durationSeconds));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      paintedGeometry(tester).maxTimeSeconds,
      s.container.read(planCanvasSeriesProvider).maxTimeSeconds,
    );
    expect(paintedGeometry(tester).maxTimeSeconds, greaterThan(startMaxTime));
  });

  testWidgets('dragging down deepens at a steady scale', (tester) async {
    final s = await setUpPlan(tester);
    final startMaxDepth = s.geometry.maxDepthMeters;

    final gesture = await tester.startGesture(s.rect.topLeft + s.handle);
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 6));
      await tester.pump();
      expect(paintedGeometry(tester).maxDepthMeters, startMaxDepth);
    }

    final dragged = s.container
        .read(divePlanNotifierProvider)
        .segments
        .firstWhere((x) => x.id == s.bottom.id);
    final expectedDepth = s.geometry
        .dragDepthAtDy(s.handle.dy + 60)
        .roundToDouble();
    expect(dragged.targetDepth, expectedDepth);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('pointer moves that do not change the snapped waypoint leave '
      'the plan untouched', (tester) async {
    final s = await setUpPlan(tester);
    final gesture = await tester.startGesture(s.rect.topLeft + s.handle);
    await gesture.moveBy(const Offset(1, 0));
    await tester.pump();
    final before = s.container.read(divePlanNotifierProvider);
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(Offset(i.isEven ? -1 : 1, 0));
      await tester.pump();
    }
    expect(
      identical(s.container.read(divePlanNotifierProvider), before),
      isTrue,
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a plan cleared mid-drag does not freeze the next plan', (
    tester,
  ) async {
    final s = await setUpPlan(tester);
    final gesture = await tester.startGesture(s.rect.topLeft + s.handle);
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();

    final notifier = s.container.read(divePlanNotifierProvider.notifier);
    notifier.newPlan();
    await tester.pump();
    notifier.addSimplePlan(maxDepth: 45, bottomTimeMinutes: 30);
    await tester.pump();
    expect(
      paintedGeometry(tester).maxTimeSeconds,
      s.container.read(planCanvasSeriesProvider).maxTimeSeconds,
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('removing a hovered waypoint does not leave a stale index', (
    tester,
  ) async {
    final s = await setUpPlan(tester);
    final segments = List<PlanSegment>.from(
      s.container.read(divePlanNotifierProvider).segments,
    )..sort((a, b) => a.order.compareTo(b.order));
    final last = planVertices(segments).last;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: s.rect.topLeft + const Offset(80, 40));
    await mouse.moveTo(
      s.rect.topLeft + s.geometry.toPixel(last.timeSeconds, last.depth),
    );
    await tester.pump();

    s.container
        .read(divePlanNotifierProvider.notifier)
        .removeSegment(last.segmentId);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await mouse.removePointer();
  });

  testWidgets('a cancelled sequence does not pair with the next tap', (
    tester,
  ) async {
    final s = await setUpPlan(tester);
    final before = s.container.read(divePlanNotifierProvider).segments.length;
    // Empty chart space past the plan, where a double-tap appends.
    final spot = s.rect.topLeft + Offset(s.rect.width - 30, 60);
    await tester.tapAt(spot);
    final cancelled = await tester.startGesture(spot);
    await cancelled.cancel();
    await tester.tapAt(spot);
    await tester.pumpAndSettle();
    expect(s.container.read(divePlanNotifierProvider).segments.length, before);
  });

  testWidgets('a segment removed mid-drag does not redirect the drag', (
    tester,
  ) async {
    final s = await setUpPlan(tester);
    final notifier = s.container.read(divePlanNotifierProvider.notifier);
    // Give the dragged waypoint a successor to be redirected onto.
    notifier.addSegment(
      s.bottom.copyWith(id: 'after', targetDepth: 10, order: 99),
    );
    await tester.pumpAndSettle();
    final ordered = List<PlanSegment>.from(
      s.container.read(divePlanNotifierProvider).segments,
    )..sort((a, b) => a.order.compareTo(b.order));
    final first = ordered.first;
    expect(first.id, isNot(s.bottom.id));
    final vertex = planVertices(
      ordered,
    ).firstWhere((v) => v.segmentId == s.bottom.id);
    final handle = paintedGeometry(
      tester,
    ).toPixel(vertex.timeSeconds, vertex.depth);

    final gesture = await tester.startGesture(s.rect.topLeft + handle);
    await gesture.moveBy(const Offset(10, 0));
    await tester.pump();
    notifier.removeSegment(first.id);
    await tester.pump();
    final after = s.container
        .read(divePlanNotifierProvider)
        .segments
        .firstWhere((x) => x.id == 'after');
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();

    final segments = s.container.read(divePlanNotifierProvider).segments;
    expect(segments.firstWhere((x) => x.id == 'after'), after);
    expect(
      segments.firstWhere((x) => x.id == s.bottom.id).durationSeconds,
      greaterThan(s.bottom.durationSeconds),
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a cancelled drag releases the frozen axes', (tester) async {
    final s = await setUpPlan(tester);
    final gesture = await tester.startGesture(s.rect.topLeft + s.handle);
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(
      paintedGeometry(tester).maxTimeSeconds,
      s.container.read(planCanvasSeriesProvider).maxTimeSeconds,
    );
  });

  testWidgets('a locked plan does not move under a drag (issue #3565)', (
    tester,
  ) async {
    final s = await setUpPlan(tester, locked: true);
    final before = s.container.read(divePlanNotifierProvider).segments;

    final gesture = await tester.startGesture(s.rect.topLeft + s.handle);
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(const Offset(6, 6));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(s.container.read(divePlanNotifierProvider).segments, before);
  });
}
