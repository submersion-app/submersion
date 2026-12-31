import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/features/planner/presentation/chart/plan_annotation_layer.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_geometry.dart';
import 'package:submersion/features/planner/presentation/chart/plan_profile_chart.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/planner_results.dart';
import '../../../helpers/test_app.dart';

/// Plan notes on the profile chart (issue #3533): where they are drawn, and
/// the right-click, long-press and tap that add and open them.
class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _note = PlanAnnotation(
  id: 'n-1',
  runtimeSeconds: 600,
  depthMeters: 30,
  tag: 'First T',
  icon: PlanAnnotationIcon.junction,
);

const _style = TextStyle(fontSize: 9);

const _geometry = PlanChartGeometry(
  size: Size(500, 400),
  maxTimeSeconds: 1200,
  maxDepthMeters: 30,
  depthUnitScale: 1,
);

void main() {
  group('placing', () {
    List<PlacedPlanAnnotation> place(List<PlanAnnotation> notes) =>
        placePlanAnnotations(
          annotations: notes,
          geometry: _geometry,
          tagStyle: _style,
          textDirection: TextDirection.ltr,
        );

    test('a note sits on its point, its pin above it inside the plot', () {
      final placed = place([_note]).single;
      final plot = _geometry.plotRect;
      expect(placed.anchor, _geometry.toPixel(600, 30));
      expect(placed.pin.bottom, lessThan(placed.anchor.dy));
      expect(placed.pin.left, greaterThanOrEqualTo(plot.left));
      expect(placed.pin.right, lessThanOrEqualTo(plot.right));
    });

    test('a note past the end of the dive is held at the plot edge', () {
      final placed = place([
        _note.copyWith(runtimeSeconds: 9000, depthMeters: 200),
      ]).single;
      final plot = _geometry.plotRect;
      expect(placed.anchor.dx, plot.right);
      expect(placed.anchor.dy, plot.bottom);
      expect(placed.pin.right, lessThanOrEqualTo(plot.right));
    });

    test('a note at the surface puts its pin below the point', () {
      final placed = place([_note.copyWith(depthMeters: 0)]).single;
      expect(placed.pin.top, greaterThan(placed.anchor.dy));
    });

    test('notes at one point stack their pins rather than cover them', () {
      final placed = place([
        _note,
        const PlanAnnotation(
          id: 'n-2',
          runtimeSeconds: 600,
          depthMeters: 30,
          tag: 'Drop stage',
        ),
      ]);
      expect(placed[0].pin.overlaps(placed[1].pin), isFalse);
    });

    test('a pin moves clear of the worst-case pill', () {
      final alone = place([_note]).single;
      final moved = placePlanAnnotations(
        annotations: [_note],
        geometry: _geometry,
        tagStyle: _style,
        textDirection: TextDirection.ltr,
        avoid: [alone.pin],
      ).single;
      expect(moved.pin.overlaps(alone.pin), isFalse);
      expect(moved.anchor, alone.anchor);
    });

    test('a long tag is cut short on the chart', () {
      final short = planAnnotationPinSize('T', _style, TextDirection.ltr);
      final long = planAnnotationPinSize('x' * 24, _style, TextDirection.ltr);
      expect(long.width, greaterThan(short.width));
      expect(long.width, lessThanOrEqualTo(150));
    });

    test('a hit on the pin or the point finds the note', () {
      final placed = place([_note]);
      expect(hitTestPlanAnnotation(placed, placed.single.pin.center), 0);
      expect(hitTestPlanAnnotation(placed, placed.single.anchor), 0);
      expect(
        hitTestPlanAnnotation(
          placed,
          placed.single.anchor + const Offset(0, 60),
        ),
        isNull,
      );
    });
  });

  group('on the chart', () {
    Future<ProviderContainer> pump(
      WidgetTester tester, {
      bool locked = false,
    }) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...plannerResultsInline(),
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            if (locked) planLockedProvider.overrideWithValue(true),
          ],
          child: const SizedBox(
            width: 500,
            height: 400,
            child: PlanProfileChart(),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlanProfileChart)),
      );
      container
          .read(divePlanNotifierProvider.notifier)
          .addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
      await tester.pumpAndSettle();
      return container;
    }

    // Mid-plot, well above the bottom leg and the warning markers on it: an
    // empty spot, where a hold is not a tap on a marker.
    Offset emptySpot(WidgetTester tester) =>
        tester.getRect(find.byKey(const Key('planChartOverlay'))).center -
        const Offset(0, 40);

    Future<void> rightClick(WidgetTester tester, Offset at) async {
      final gesture = await tester.startGesture(
        at,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();
    }

    Future<void> saveTag(WidgetTester tester, String tag) async {
      await tester.enterText(
        find.byKey(const ValueKey('planAnnotation_tag')),
        tag,
      );
      final save = find.byKey(const ValueKey('planAnnotation_save'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
    }

    testWidgets('a right-click on an empty spot adds a note there', (
      tester,
    ) async {
      final container = await pump(tester);
      final before = container.read(divePlanNotifierProvider).segments;
      await rightClick(tester, emptySpot(tester));
      expect(find.text('New note'), findsOneWidget);

      await saveTag(tester, 'Jump');
      final state = container.read(divePlanNotifierProvider);
      final note = state.annotations.single;
      expect(note.tag, 'Jump');
      expect(note.runtimeSeconds % 6, 0);
      expect(note.depthMeters, note.depthMeters.roundToDouble());
      expect(state.segments, before, reason: 'a note never edits the profile');
      expect(
        find.byKey(ValueKey('planChartAnnotation_${note.id}')),
        findsOneWidget,
      );
    });

    testWidgets('a long-press on an empty spot adds a note on touch', (
      tester,
    ) async {
      final container = await pump(tester);
      await tester.longPressAt(emptySpot(tester));
      await tester.pumpAndSettle();
      expect(find.text('New note'), findsOneWidget);
      await saveTag(tester, 'Touch');
      expect(
        container.read(divePlanNotifierProvider).annotations.single.tag,
        'Touch',
      );
    });

    testWidgets('a tap on a note opens it, and selects no leg', (tester) async {
      final container = await pump(tester);
      container.read(divePlanNotifierProvider.notifier).addAnnotation(_note);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('planChartAnnotation_n-1')));
      await tester.pumpAndSettle();
      expect(find.text('Edit note'), findsOneWidget);
      expect(container.read(selectedSegmentIdProvider), isNull);

      await saveTag(tester, 'Second T');
      expect(
        container.read(divePlanNotifierProvider).annotations.single.tag,
        'Second T',
      );
    });

    testWidgets('a note on a waypoint opens on a tap; a drag still moves the '
        'waypoint', (tester) async {
      final container = await pump(tester);
      final plan = container.read(divePlanNotifierProvider);
      final seconds = plan.segments.fold<int>(
        0,
        (sum, s) => sum + s.durationSeconds,
      );
      container
          .read(divePlanNotifierProvider.notifier)
          .addAnnotation(
            _note.copyWith(runtimeSeconds: seconds, depthMeters: 30),
          );
      await tester.pumpAndSettle();

      // The note's point is the pin's bottom centre plus the gap below it,
      // on the waypoint at the end of the bottom leg.
      final pin = tester.getRect(
        find.byKey(const ValueKey('planChartAnnotation_n-1')),
      );
      final anchor = pin.bottomCenter + const Offset(0, 6);
      final before = container.read(divePlanNotifierProvider).segments;

      await tester.tapAt(anchor);
      await tester.pumpAndSettle();
      expect(find.text('Edit note'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(container.read(divePlanNotifierProvider).segments, before);

      await tester.dragFrom(anchor, const Offset(0, -60));
      await tester.pumpAndSettle();
      expect(find.text('Edit note'), findsNothing);
      expect(
        container.read(divePlanNotifierProvider).segments,
        isNot(before),
        reason: 'a drag from the waypoint still moves it',
      );
    });

    testWidgets('a locked plan shows its notes and opens none', (tester) async {
      final container = await pump(tester, locked: true);
      container.read(divePlanNotifierProvider.notifier).addAnnotation(_note);
      await tester.pumpAndSettle();

      final pin = find.byKey(const ValueKey('planChartAnnotation_n-1'));
      expect(pin, findsOneWidget);
      await tester.tap(pin);
      await tester.pumpAndSettle();
      await rightClick(tester, emptySpot(tester));
      expect(find.text('Edit note'), findsNothing);
      expect(find.text('New note'), findsNothing);
    });

    testWidgets('a screen reader reads a note and can open it', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await pump(tester);
      container.read(divePlanNotifierProvider.notifier).addAnnotation(_note);
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsLabel(RegExp('Note at 10:00, 30m: First T')),
        findsOneWidget,
      );
      handle.dispose();
    });
  });
}
