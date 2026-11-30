import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/list_profile_cursor_provider.dart';
import 'package:submersion/features/dive_log/presentation/utils/mini_profile_geometry.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_mini_profile.dart';

import '../../../../helpers/test_app.dart';

const _profile = [
  DiveProfilePoint(timestamp: 60, depth: 0),
  DiveProfilePoint(timestamp: 120, depth: 10),
  DiveProfilePoint(timestamp: 240, depth: 20),
  DiveProfilePoint(timestamp: 360, depth: 0),
];

const _dotKey = ValueKey('mini-profile-dot');

void main() {
  late int taps;
  late ScrollController scroll;
  late ValueNotifier<bool> shown;

  Future<ProviderContainer> pump(WidgetTester tester) async {
    taps = 0;
    scroll = ScrollController();
    shown = ValueNotifier(true);
    addTearDown(scroll.dispose);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      testApp(
        child: ListView(
          controller: scroll,
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Align(
                alignment: Alignment.topLeft,
                child: InkWell(
                  onTap: () => taps++,
                  child: SizedBox(
                    width: 120,
                    height: 50,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: shown,
                      builder: (context, visible, _) => visible
                          ? const DiveListMiniProfile(
                              diveId: 'd1',
                              profile: _profile,
                              height: 50,
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    );
    await tester.pump();
    return ProviderScope.containerOf(tester.element(find.byType(ListView)));
  }

  Rect box(WidgetTester tester) =>
      tester.getRect(find.byType(DiveListMiniProfile));

  Future<TestGesture> mouseAt(WidgetTester tester, Offset at) async {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: at);
    addTearDown(gesture.removePointer);
    await tester.pump();
    return gesture;
  }

  group('DiveListMiniProfile (#5223)', () {
    testWidgets('hovering writes this dive\'s seconds', (tester) async {
      final container = await pump(tester);
      final rect = box(tester);
      final mouse = await mouseAt(
        tester,
        rect.bottomRight + const Offset(40, 40),
      );

      await mouse.moveTo(Offset(rect.left + 60, rect.center.dy));
      await tester.pump();

      expect(container.read(listProfileCursorProvider), (
        diveId: 'd1',
        seconds: 180,
      ));
    });

    testWidgets('entering without moving starts the scrub', (tester) async {
      final container = await pump(tester);
      final rect = box(tester);

      await mouseAt(tester, Offset(rect.left + 60, rect.center.dy));

      expect(container.read(listProfileCursorProvider), (
        diveId: 'd1',
        seconds: 180,
      ));
    });

    testWidgets('leaving clears it', (tester) async {
      final container = await pump(tester);
      final rect = box(tester);
      final mouse = await mouseAt(tester, rect.center);

      await mouse.moveTo(rect.bottomRight + const Offset(40, 40));
      await tester.pump();

      expect(container.read(listProfileCursorProvider), isNull);
    });

    testWidgets('leaving does not clear another dive\'s cursor', (
      tester,
    ) async {
      final container = await pump(tester);
      final rect = box(tester);
      final mouse = await mouseAt(tester, rect.center);

      container.read(listProfileCursorProvider.notifier).state = (
        diveId: 'd2',
        seconds: 10,
      );
      await mouse.moveTo(rect.bottomRight + const Offset(40, 40));
      await tester.pump();

      expect(container.read(listProfileCursorProvider), (
        diveId: 'd2',
        seconds: 10,
      ));
    });

    testWidgets('a sideways touch drag scrubs and lifting clears', (
      tester,
    ) async {
      final container = await pump(tester);
      final rect = box(tester);

      final finger = await tester.startGesture(
        rect.centerLeft + const Offset(10, 0),
      );
      await finger.moveBy(const Offset(20, 0));
      await finger.moveBy(const Offset(20, 0));
      await tester.pump();
      expect(container.read(listProfileCursorProvider)?.diveId, 'd1');

      await finger.up();
      await tester.pump();
      expect(container.read(listProfileCursorProvider), isNull);
    });

    testWidgets('a vertical touch drag scrolls instead', (tester) async {
      final container = await pump(tester);

      await tester.drag(
        find.byType(DiveListMiniProfile),
        const Offset(0, -200),
      );
      await tester.pump();

      expect(container.read(listProfileCursorProvider), isNull);
      expect(scroll.offset, greaterThan(0));
    });

    testWidgets('a tap still reaches the row', (tester) async {
      final container = await pump(tester);

      await tester.tap(find.byType(DiveListMiniProfile));
      await tester.pump(const Duration(milliseconds: 500));

      expect(taps, 1);
      expect(container.read(listProfileCursorProvider), isNull);
    });

    testWidgets('the dot shows only for this dive', (tester) async {
      final container = await pump(tester);
      final cursor = container.read(listProfileCursorProvider.notifier);

      cursor.state = (diveId: 'd2', seconds: 120);
      await tester.pump();
      expect(find.byKey(_dotKey), findsNothing);

      cursor.state = (diveId: 'd1', seconds: 180);
      await tester.pump();
      expect(find.byKey(_dotKey), findsOneWidget);
      final painter =
          tester.widget<CustomPaint>(find.byKey(_dotKey)).painter!
              as MiniProfileDotPainter;
      expect(
        painter.center,
        MiniProfileGeometry.of(_profile).dotOffset(180, const Size(120, 50)),
      );
    });

    testWidgets('unmounting while owning the cursor clears it', (tester) async {
      final container = await pump(tester);
      final rect = box(tester);
      await mouseAt(tester, rect.center);
      expect(container.read(listProfileCursorProvider), isNotNull);

      shown.value = false;
      await tester.pump();
      await tester.pump();

      expect(container.read(listProfileCursorProvider), isNull);
    });

    testWidgets('the dot\'s ring matches the card it sits on', (tester) async {
      const fill = Color(0xFF1A2230);
      await tester.pumpWidget(
        testApp(
          child: const Card(
            color: fill,
            child: SizedBox(
              width: 120,
              height: 50,
              child: DiveListMiniProfile(
                diveId: 'd1',
                profile: _profile,
                height: 50,
              ),
            ),
          ),
        ),
      );
      ProviderScope.containerOf(
        tester.element(find.byType(DiveListMiniProfile)),
      ).read(listProfileCursorProvider.notifier).state = (
        diveId: 'd1',
        seconds: 180,
      );
      await tester.pump();

      final painter =
          tester.widget<CustomPaint>(find.byKey(_dotKey)).painter!
              as MiniProfileDotPainter;
      expect(painter.outline, fill);
    });

    testWidgets('a mouse drag scrubs, and the hover keeps it on release', (
      tester,
    ) async {
      final container = await pump(tester);
      final rect = box(tester);
      final mouse = await mouseAt(
        tester,
        rect.centerLeft + const Offset(10, 0),
      );

      await mouse.down(rect.centerLeft + const Offset(10, 0));
      await mouse.moveBy(const Offset(20, 0));
      await mouse.moveBy(const Offset(20, 0));
      await tester.pump();
      expect(container.read(listProfileCursorProvider), (
        diveId: 'd1',
        seconds: 150,
      ));

      await mouse.up();
      await tester.pump();
      expect(container.read(listProfileCursorProvider)?.diveId, 'd1');
    });

    testWidgets('a mouse drag released off the profile clears it', (
      tester,
    ) async {
      final container = await pump(tester);
      final rect = box(tester);
      final mouse = await mouseAt(tester, rect.center);

      await mouse.down(rect.center);
      await mouse.moveBy(const Offset(40, 0));
      await mouse.moveBy(const Offset(200, 0));
      await tester.pump();
      await mouse.up();
      await tester.pump();

      expect(container.read(listProfileCursorProvider), isNull);
    });

    testWidgets('a row remounted under a still mouse keeps the hover', (
      tester,
    ) async {
      final generation = ValueNotifier(0);
      addTearDown(generation.dispose);
      await tester.pumpWidget(
        testApp(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 120,
              height: 50,
              child: ValueListenableBuilder<int>(
                valueListenable: generation,
                builder: (context, value, _) => DiveListMiniProfile(
                  key: ValueKey(value),
                  diveId: 'd1',
                  profile: _profile,
                  height: 50,
                ),
              ),
            ),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveListMiniProfile)),
      );
      await mouseAt(tester, box(tester).center);
      expect(container.read(listProfileCursorProvider), isNotNull);

      generation.value++;
      await tester.pump();
      await tester.pump();

      expect(container.read(listProfileCursorProvider)?.diveId, 'd1');
    });
  });
}
