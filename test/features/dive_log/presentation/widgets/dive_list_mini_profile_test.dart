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

  Future<ProviderContainer> pump(WidgetTester tester) async {
    taps = 0;
    scroll = ScrollController();
    addTearDown(scroll.dispose);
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
                  child: const SizedBox(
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

  MiniProfileDotPainter dot(WidgetTester tester) =>
      tester.widget<CustomPaint>(find.byKey(_dotKey)).painter!
          as MiniProfileDotPainter;

  group('DiveListMiniProfile (#5223)', () {
    testWidgets('hovering moves no cursor', (tester) async {
      final container = await pump(tester);
      final rect = box(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: rect.centerLeft);
      addTearDown(mouse.removePointer);

      await mouse.moveTo(rect.center);
      await tester.pump();

      expect(container.read(listProfileCursorProvider), isNull);
      expect(find.byKey(_dotKey), findsNothing);
    });

    testWidgets('a sideways drag moves no cursor', (tester) async {
      final container = await pump(tester);
      final rect = box(tester);

      final finger = await tester.startGesture(
        rect.centerLeft + const Offset(10, 0),
      );
      await finger.moveBy(const Offset(20, 0));
      await finger.moveBy(const Offset(20, 0));
      await tester.pump();

      expect(container.read(listProfileCursorProvider), isNull);
      await finger.up();
    });

    testWidgets('a vertical drag scrolls the list', (tester) async {
      await pump(tester);

      await tester.drag(
        find.byType(DiveListMiniProfile),
        const Offset(0, -200),
      );
      await tester.pump();

      expect(scroll.offset, greaterThan(0));
    });

    testWidgets('a tap reaches the row', (tester) async {
      await pump(tester);

      await tester.tap(find.byType(DiveListMiniProfile));
      await tester.pump(const Duration(milliseconds: 500));

      expect(taps, 1);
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
      expect(
        dot(tester).center,
        MiniProfileGeometry.of(_profile).dotOffset(180, const Size(120, 50)),
      );

      cursor.state = null;
      await tester.pump();
      expect(find.byKey(_dotKey), findsNothing);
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

      expect(dot(tester).outline, fill);
    });
  });
}
