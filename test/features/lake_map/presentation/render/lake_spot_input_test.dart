import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/presentation/render/lake_spot_input.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_source_sheet.dart';

import '../../../../helpers/test_app.dart';
import '../lake_map_fixtures.dart';

void main() {
  late List<Offset> taps;
  late List<Offset> presses;
  late List<Offset?> hovers;

  Future<void> pump(WidgetTester tester, {Widget? over}) async {
    taps = [];
    presses = [];
    hovers = [];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          fit: StackFit.expand,
          children: [
            LakeSpotInput(
              onPress: presses.add,
              onTap: () => taps.add(presses.last),
              onHover: hovers.add,
              child: const SizedBox.expand(),
            ),
            ?over,
          ],
        ),
      ),
    );
  }

  testWidgets('a short tap counts, with a finger and with the mouse', (
    tester,
  ) async {
    await pump(tester);
    await tester.tapAt(const Offset(100, 200));
    await tester.tapAt(const Offset(50, 60), kind: PointerDeviceKind.mouse);
    expect(taps, const [Offset(100, 200), Offset(50, 60)]);
  });

  testWidgets('a drag, a long press and the other buttons do not', (
    tester,
  ) async {
    await pump(tester);
    await tester.dragFrom(const Offset(100, 200), const Offset(60, 0));
    // Out and back again is still a drag.
    final back = await tester.startGesture(const Offset(100, 200));
    await back.moveBy(const Offset(40, 0));
    await back.moveBy(const Offset(-40, 0));
    await back.up();
    final long = await tester.startGesture(const Offset(100, 200));
    await long.up(timeStamp: const Duration(seconds: 1));
    await tester.tapAt(
      const Offset(100, 200),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    expect(taps, isEmpty);
  });

  testWidgets('two fingers are a gesture of the camera', (tester) async {
    await pump(tester);
    final one = await tester.startGesture(const Offset(100, 200), pointer: 1);
    final two = await tester.startGesture(const Offset(200, 200), pointer: 2);
    await two.up();
    await one.up();
    expect(taps, isEmpty);
    await tester.tapAt(const Offset(10, 20));
    expect(taps, const [Offset(10, 20)]);
  });

  testWidgets('a shaky tap is where the finger came down', (tester) async {
    await pump(tester);
    final shaky = await tester.startGesture(const Offset(100, 200));
    expect(presses, const [Offset(100, 200)]);
    await shaky.moveBy(const Offset(6, 5));
    await shaky.up();
    expect(taps, const [Offset(100, 200)]);
    // The view already turned visibly with a longer one.
    final flick = await tester.startGesture(const Offset(100, 200));
    await flick.moveBy(const Offset(14, 0));
    await flick.up();
    expect(taps, hasLength(1));
  });

  testWidgets('nor a pinch with a finger on what lies over it', (tester) async {
    await pump(
      tester,
      over: const Align(
        alignment: Alignment.topLeft,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          child: SizedBox(width: 40, height: 40),
        ),
      ),
    );
    final on = await tester.startGesture(const Offset(20, 20), pointer: 1);
    final beside = await tester.startGesture(
      const Offset(200, 200),
      pointer: 2,
    );
    await beside.up();
    await on.up();
    final first = await tester.startGesture(const Offset(200, 200), pointer: 3);
    final second = await tester.startGesture(const Offset(20, 20), pointer: 4);
    await first.up();
    await second.up();
    expect(taps, isEmpty);
  });

  testWidgets('what lies over it keeps its taps', (tester) async {
    var opened = 0;
    await pump(
      tester,
      over: Align(
        alignment: Alignment.topLeft,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => opened++,
          child: const SizedBox(width: 40, height: 40),
        ),
      ),
    );
    await tester.tapAt(const Offset(20, 20));
    expect(opened, 1);
    expect(taps, isEmpty);
  });

  testWidgets('a tap on the credit is no tap on the terrain, a drag from it '
      'still reaches the camera', (tester) async {
    taps = [];
    presses = [];
    hovers = [];
    var dragged = Offset.zero;
    await tester.pumpWidget(
      testApp(
        child: GestureDetector(
          onPanUpdate: (d) => dragged += d.delta,
          child: Stack(
            fit: StackFit.expand,
            children: [
              LakeSpotInput(
                onPress: presses.add,
                onTap: () => taps.add(presses.last),
                onHover: hovers.add,
                child: const SizedBox.expand(),
              ),
              Align(
                alignment: Alignment.bottomLeft,
                child: LakeMapAttribution(
                  sources: [lakeSource('a', 'Survey A')],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final credit = find.byKey(const ValueKey('lakeMapAttribution'));
    final at = tester.getCenter(credit);
    await tester.dragFrom(at, const Offset(0, -80));
    expect(dragged.dy, lessThan(0));
    expect(presses, isEmpty);
    // Beside it the terrain is tapped as ever.
    await tester.tapAt(const Offset(300, 100));
    expect(taps, const [Offset(300, 100)]);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(find.byType(LakeSourceSheet), findsOneWidget);
    expect(taps, hasLength(1));
  });

  testWidgets('the mouse pointer is followed until it is pressed or leaves', (
    tester,
  ) async {
    await pump(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    await mouse.moveTo(const Offset(30, 40));
    expect(hovers.last, const Offset(30, 40));
    await mouse.down(const Offset(30, 40));
    expect(hovers.last, isNull);
    await mouse.up();
    await mouse.moveTo(const Offset(31, 40));
    expect(hovers.last, const Offset(31, 40));
    await mouse.moveTo(const Offset(-50, -50));
    await tester.pump();
    expect(hovers.last, isNull);
  });
}
