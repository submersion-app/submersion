import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_sketch.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_route_sketch.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_hover.dart';

import '../../helpers/test_app.dart';

/// The shared hover of the planner (issue #5540): a row of the segment
/// list, a line of the deco schedule or a passage of the route sketch points
/// at a stretch of run time, and every view lights what lies in it.
void main() {
  /// [planHoverHits] for one hovered or pinned range and one stretch.
  bool hit({
    required PlanHoverRange? range,
    required double? scrub,
    PlanHoverRange? pinned,
    required int start,
    required int end,
  }) => planHoverHits(
    ranges: range == null ? null : [range],
    scrub: scrub,
    pinned: pinned == null ? null : [pinned],
    spans: [(start: start, end: end)],
  );

  group('planHoverHits', () {
    test('nothing is lit without a pointer', () {
      expect(hit(range: null, scrub: null, start: 0, end: 60), isFalse);
    });

    test('a hovered range lights the stretches it overlaps', () {
      const range = (start: 60, end: 120);
      bool hits(int start, int end) =>
          hit(range: range, scrub: null, start: start, end: end);
      expect(hits(0, 60), isFalse, reason: 'ends where the range starts');
      expect(hits(30, 90), isTrue);
      expect(hits(60, 120), isTrue);
      expect(hits(100, 200), isTrue);
      expect(hits(120, 180), isFalse, reason: 'starts where the range ends');
    });

    test('a range of no length lights the stretch it ends', () {
      const range = (start: 60, end: 60);
      expect(hit(range: range, scrub: null, start: 0, end: 60), isTrue);
      expect(hit(range: range, scrub: null, start: 60, end: 120), isFalse);
    });

    test('the profile pointer lights the stretch that holds it', () {
      expect(hit(range: null, scrub: 90, start: 60, end: 120), isTrue);
      expect(
        hit(range: null, scrub: 60, start: 60, end: 120),
        isFalse,
        reason: 'a waypoint belongs to the stretch it ends',
      );
      expect(hit(range: null, scrub: 60, start: 0, end: 60), isTrue);
      expect(
        hit(range: null, scrub: 0, start: 0, end: 60),
        isTrue,
        reason: 'the start of the dive belongs to the first stretch',
      );
    });

    test('a row with several stretches lights when any of them is hit', () {
      const spans = [(start: 0, end: 60), (start: 600, end: 660)];
      expect(
        planHoverHits(
          ranges: const [(start: 620, end: 630)],
          scrub: null,
          spans: spans,
        ),
        isTrue,
        reason: 'the way back through the same passage',
      );
      expect(planHoverHits(ranges: null, scrub: 650, spans: spans), isTrue);
      expect(
        planHoverHits(
          ranges: const [(start: 100, end: 200), (start: 640, end: 700)],
          scrub: null,
          spans: const [(start: 0, end: 60)],
        ),
        isFalse,
      );
    });

    test('a hovered range wins over the profile pointer', () {
      expect(
        hit(range: (start: 200, end: 300), scrub: 90, start: 60, end: 120),
        isFalse,
      );
    });
  });

  group('PlanHoverTarget', () {
    Future<ProviderContainer> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        testApp(
          child: Column(
            children: [
              for (final (start, end) in [(0, 60), (60, 120)])
                PlanHoverTarget(
                  key: Key('row$start'),
                  start: start,
                  end: end,
                  builder: (_, hovered) => SizedBox(
                    height: 40,
                    width: 200,
                    child: Text(hovered ? 'lit $start' : 'dark $start'),
                  ),
                ),
            ],
          ),
        ),
      );
      return ProviderScope.containerOf(
        tester.element(find.byKey(const Key('row0'))),
      );
    }

    testWidgets('pointing at a row sets its range and lights it', (
      tester,
    ) async {
      final container = await pump(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.byKey(const Key('row60'))));
      await tester.pump();

      expect(container.read(planHoverRangeProvider), [(start: 60, end: 120)]);
      expect(find.text('lit 60'), findsOneWidget);
      expect(find.text('dark 0'), findsOneWidget);

      await mouse.moveTo(const Offset(390, 590));
      await tester.pump();
      expect(container.read(planHoverRangeProvider), isNull);
      expect(find.text('dark 60'), findsOneWidget);
    });

    testWidgets('the profile pointer lights the row it lies in', (
      tester,
    ) async {
      final container = await pump(tester);
      container.read(scrubTimeProvider.notifier).state = 30;
      await tester.pump();
      expect(find.text('lit 0'), findsOneWidget);
      expect(find.text('dark 60'), findsOneWidget);
      container.read(scrubTimeProvider.notifier).state = null;
      await tester.pump();
    });

    testWidgets('a finger pins a row on a tap and lets go on the next', (
      tester,
    ) async {
      final container = await pump(tester);
      await tester.tap(find.byKey(const Key('row60')));
      await tester.pump();
      expect(container.read(planPinnedRangeProvider), [(start: 60, end: 120)]);
      expect(find.text('lit 60'), findsOneWidget);

      // The profile's own pointer wins while it is on the chart.
      container.read(scrubTimeProvider.notifier).state = 30;
      await tester.pump();
      expect(find.text('lit 0'), findsOneWidget);
      expect(find.text('dark 60'), findsOneWidget);
      container.read(scrubTimeProvider.notifier).state = null;
      await tester.pump();
      expect(find.text('lit 60'), findsOneWidget);

      await tester.tap(find.byKey(const Key('row60')));
      await tester.pump();
      expect(container.read(planPinnedRangeProvider), isNull);
      expect(find.text('dark 60'), findsOneWidget);
    });

    testWidgets('times that move under a resting pointer let go on leaving', (
      tester,
    ) async {
      Widget row(int end) => testApp(
        child: Center(
          child: PlanHoverTarget(
            key: const Key('row'),
            start: 0,
            end: end,
            builder: (_, hovered) => const SizedBox(width: 200, height: 40),
          ),
        ),
      );
      await tester.pumpWidget(row(60));
      final container = ProviderScope.containerOf(
        tester.element(find.byKey(const Key('row'))),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.byKey(const Key('row'))));
      await tester.pump();
      expect(container.read(planHoverRangeProvider), [(start: 0, end: 60)]);

      // An edit moves the row's times while the pointer rests on it.
      await tester.pumpWidget(row(90));
      await tester.pump();
      expect(container.read(planHoverRangeProvider), [(start: 0, end: 90)]);

      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(container.read(planHoverRangeProvider), isNull);
    });

    testWidgets('a tap after a plan edit pins again', (tester) async {
      // The edit rebuilds the pin provider; a row must not keep the
      // controller it had before.
      final container = await pump(tester);
      await tester.tap(find.byKey(const Key('row60')));
      await tester.pump();
      expect(container.read(planPinnedRangeProvider), isNotNull);

      container
          .read(divePlanNotifierProvider.notifier)
          .setOverheadEnabled(true);
      await tester.pump();
      expect(container.read(planPinnedRangeProvider), isNull);

      await tester.tap(find.byKey(const Key('row60')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(container.read(planPinnedRangeProvider), [(start: 60, end: 120)]);
    });

    testWidgets('a mouse click pins nothing', (tester) async {
      final container = await pump(tester);
      await tester.tap(
        find.byKey(const Key('row0')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(container.read(planPinnedRangeProvider), isNull);
    });
  });

  test('a pinned range is shaded only while the profile pointer is off', () {
    const pinned = [(start: 10, end: 20)];
    expect(planShadedRange(ranges: null, scrub: null, pinned: pinned), pinned);
    expect(planShadedRange(ranges: null, scrub: 5, pinned: pinned), isNull);
    expect(
      planShadedRange(
        ranges: const [(start: 1, end: 2)],
        scrub: null,
        pinned: pinned,
      ),
      [(start: 1, end: 2)],
    );
  });

  test('an edit to the overhead settings lets a pinned range go', () {
    // The team pace moves the exit's times without touching a segment.
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final plan = container.read(divePlanNotifierProvider.notifier);
    plan.setOverheadEnabled(true);
    final pin = container.read(planPinnedRangeProvider.notifier);
    pin.state = const [(start: 10, end: 20)];
    expect(container.read(planPinnedRangeProvider), isNotNull);

    plan.editOverhead((o) => o.copyWith(teamPaceMetersPerMinute: 12));
    expect(container.read(planPinnedRangeProvider), isNull);
  });

  group('planPassageMoments', () {
    const passages = {
      0: [(start: 0, end: 180), (start: 3660, end: 3840)],
      1: [(start: 180, end: 780), (start: 3060, end: 3660)],
    };

    test('a row takes every stretch of the passage it swims', () {
      expect(planPassageMoments(passages, 0, 180), passages[0]);
      expect(planPassageMoments(passages, 3060, 3660), passages[1]);
    });

    test('a row that only grazes a neighbour leaves it out', () {
      expect(planPassageMoments(passages, 170, 780), passages[1]);
    });

    test('a row outside every passage, or of no length, takes none', () {
      expect(planPassageMoments(passages, 4000, 4100), isEmpty);
      expect(planPassageMoments(passages, 100, 100), isEmpty);
    });
  });

  group('route sketch', () {
    // Two passages: south from the entrance, then east.
    const sketch = OverheadSketch(
      nodes: {'': (x: 0, y: 0), 'T1': (x: 0, y: -100), 'T2': (x: 100, y: -100)},
      passages: [
        SketchPassage(
          index: 0,
          from: (x: 0, y: 0),
          to: (x: 0, y: -100),
          onExit: true,
          byHeading: false,
          fromNode: '',
          toNode: 'T1',
        ),
        SketchPassage(
          index: 1,
          from: (x: 0, y: -100),
          to: (x: 100, y: -100),
          onExit: true,
          byHeading: false,
          fromNode: 'T1',
          toNode: 'T2',
        ),
      ],
      turnPoint: (x: 100, y: -100),
      toScale: false,
    );
    const spans = {
      0: [(start: 0, end: 300), (start: 900, end: 1200)],
      1: [(start: 300, end: 600), (start: 600, end: 900)],
    };

    Finder paint() => find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is OverheadSketchPainter,
    );
    Set<int> lit(WidgetTester tester) =>
        (tester.widget<CustomPaint>(paint()).painter! as OverheadSketchPainter)
            .highlighted;

    Future<ProviderContainer> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        testApp(
          child: const SizedBox(
            width: 400,
            child: OverheadRouteSketch(sketch: sketch, spans: spans),
          ),
        ),
      );
      return ProviderScope.containerOf(tester.element(paint()));
    }

    testWidgets('a passage lights while its time is pointed at', (
      tester,
    ) async {
      final container = await pump(tester);
      expect(lit(tester), isEmpty);

      container.read(planHoverRangeProvider.notifier).state = const [
        (start: 400, end: 500),
      ];
      await tester.pump();
      expect(lit(tester), {1});

      // The exit swims the first passage again.
      container.read(planHoverRangeProvider.notifier).state = null;
      container.read(scrubTimeProvider.notifier).state = 1000;
      await tester.pump();
      expect(lit(tester), {0});
      container.read(scrubTimeProvider.notifier).state = null;
      await tester.pump();
    });

    testWidgets('pointing at a passage sets all its stretches', (tester) async {
      final container = await pump(tester);
      final box = tester.getRect(paint());
      final frame = sketch.fit(
        box.width,
        box.height,
        OverheadSketchPainter.margin,
      );
      final middle = frame.map((x: 50, y: -100));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(box.topLeft + Offset(middle.x, middle.y));
      await tester.pump();
      expect(container.read(planHoverRangeProvider), spans[1]);
      expect(lit(tester), {1});

      // Away from every line, inside the sketch: nothing is pointed at.
      final empty = frame.map((x: 100, y: 0));
      await mouse.moveTo(box.topLeft + Offset(empty.x, empty.y));
      await tester.pump();
      expect(container.read(planHoverRangeProvider), isNull);
    });

    testWidgets('a resting pointer follows its passage when the times move', (
      tester,
    ) async {
      final container = await pump(tester);
      final box = tester.getRect(paint());
      final frame = sketch.fit(
        box.width,
        box.height,
        OverheadSketchPainter.margin,
      );
      final middle = frame.map((x: 50, y: -100));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(box.topLeft + Offset(middle.x, middle.y));
      await tester.pump();
      expect(container.read(planHoverRangeProvider), spans[1]);

      // An edit moves the passage's times while the pointer rests on it.
      const moved = {
        0: [(start: 0, end: 360), (start: 960, end: 1260)],
        1: [(start: 360, end: 660), (start: 660, end: 960)],
      };
      await tester.pumpWidget(
        testApp(
          child: const SizedBox(
            width: 400,
            child: OverheadRouteSketch(sketch: sketch, spans: moved),
          ),
        ),
      );
      await tester.pump();
      expect(container.read(planHoverRangeProvider), moved[1]);
    });

    testWidgets('a finger pins a passage, and lets go off every passage', (
      tester,
    ) async {
      final container = await pump(tester);
      final box = tester.getRect(paint());
      final frame = sketch.fit(
        box.width,
        box.height,
        OverheadSketchPainter.margin,
      );
      final middle = frame.map((x: 50, y: -100));
      await tester.tapAt(box.topLeft + Offset(middle.x, middle.y));
      await tester.pump();
      expect(container.read(planPinnedRangeProvider), spans[1]);
      expect(lit(tester), {1});

      final empty = frame.map((x: 100, y: 0));
      await tester.tapAt(box.topLeft + Offset(empty.x, empty.y));
      await tester.pump();
      expect(container.read(planPinnedRangeProvider), isNull);
      expect(lit(tester), isEmpty);
    });

    testWidgets('the cross is explained, and a plan past it is flagged', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byKey(const Key('overheadSketchTurnHelp')), findsOneWidget);
      expect(find.byKey(const Key('overheadSketchPastTurn')), findsNothing);

      await tester.pumpWidget(
        testApp(
          child: const SizedBox(
            width: 400,
            child: OverheadRouteSketch(sketch: sketch, pastTurn: true),
          ),
        ),
      );
      expect(find.byKey(const Key('overheadSketchPastTurn')), findsOneWidget);
    });
  });

  group('sketch labels', () {
    const size = Size(40, 12);
    const bounds = Rect.fromLTWH(0, 0, 400, 300);

    test('a label sits right of and above its point when that is clear', () {
      final rect = placeSketchLabel(
        anchor: const Offset(100, 100),
        size: size,
        bounds: bounds,
        lines: const [],
        avoid: const [],
      );
      expect(rect.left, greaterThan(100));
      expect(rect.bottom, lessThan(100));
    });

    test('a label moves off a line that runs through its usual spot', () {
      // A line up and to the right from the point, through the usual spot.
      const line = (Offset(100, 100), Offset(200, 0));
      final rect = placeSketchLabel(
        anchor: const Offset(100, 100),
        size: size,
        bounds: bounds,
        lines: const [line],
        avoid: const [],
      );
      for (var t = 0.0; t <= 1; t += 0.01) {
        expect(rect.contains(Offset.lerp(line.$1, line.$2, t)!), isFalse);
      }
    });

    test('a label keeps off another and inside the sketch', () {
      final first = placeSketchLabel(
        anchor: const Offset(100, 100),
        size: size,
        bounds: bounds,
        lines: const [],
        avoid: const [],
      );
      final second = placeSketchLabel(
        anchor: const Offset(100, 100),
        size: size,
        bounds: bounds,
        lines: const [],
        avoid: [first],
      );
      expect(second.overlaps(first), isFalse);

      final corner = placeSketchLabel(
        anchor: const Offset(395, 5),
        size: size,
        bounds: bounds,
        lines: const [],
        avoid: const [],
      );
      expect(bounds.contains(corner.topLeft), isTrue);
      expect(bounds.contains(corner.bottomRight), isTrue);
    });
  });
}
