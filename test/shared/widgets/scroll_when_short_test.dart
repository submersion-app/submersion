import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/scroll_when_short.dart';

/// A note of [height] over a button, centred as the app's messages are.
Widget _note(double height, {VoidCallback? onPressed}) => Center(
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(height: height, width: 100, child: const Text('note')),
      TextButton(onPressed: onPressed, child: const Text('Retry')),
    ],
  ),
);

Future<void> _pump(WidgetTester tester, double room, Widget child) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: room,
              child: ScrollWhenShort(child: child),
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets('a child taller than its room does not overflow, and the part '
      'out of sight is reached by scrolling', (tester) async {
    var retried = 0;
    await _pump(tester, 120, _note(200, onPressed: () => retried++));

    expect(tester.takeException(), isNull);
    final retry = find.text('Retry');
    expect(retry.hitTestable(), findsNothing, reason: 'below the room');

    await tester.drag(find.byType(ScrollWhenShort), const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.tap(retry);

    expect(retried, 1);
  });

  testWidgets('with room to spare the child keeps all of it, centred, and '
      'does not move when dragged', (tester) async {
    await _pump(tester, 400, _note(40));
    final note = find.text('note');
    final before = tester.getCenter(note);

    // 40 of note over a 48 button, centred in 400.
    expect(tester.getTopLeft(note).dy, moreOrLessEquals((400 - 88) / 2));

    await tester.drag(find.byType(ScrollWhenShort), const Offset(0, -100));
    await tester.pumpAndSettle();

    expect(tester.getCenter(note), before);
  });

  testWidgets('a child given no limit on its height is laid out as it is', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [ScrollWhenShort(child: _note(40))]),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('note'), findsOneWidget);
  });
}
