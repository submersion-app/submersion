import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

/// The sizes a full-page map is checked at: a phone, where the map is alone,
/// and a desktop window, where the list pane sits beside it.
const kMapCreditsViewports = {
  'phone': Size(360, 780),
  'desktop': Size(1200, 800),
};

/// Checks that the credits of the map on screen can be opened, and that the
/// page's floating button covers no line of them (tile providers require the
/// credits to be readable).
///
/// Uses fixed pumps: a map's tile layer never settles.
Future<void> expectMapCreditsClearOfFab(WidgetTester tester) async {
  final open = find.byIcon(Icons.info_outlined).hitTestable();
  expect(open, findsOneWidget, reason: 'the credits button cannot be tapped');
  await tester.tap(open);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  expect(
    find.byIcon(Icons.cancel_outlined).hitTestable(),
    findsOneWidget,
    reason: 'the credits did not open, or cannot be closed',
  );

  final fab = tester.getRect(find.byType(FloatingActionButton));
  final lines = find.byType(TextSourceAttribution);
  expect(lines, findsWidgets);
  for (final line in lines.evaluate()) {
    final rect = tester.getRect(find.byWidget(line.widget));
    expect(
      rect.overlaps(fab),
      isFalse,
      reason:
          '"${(line.widget as TextSourceAttribution).text}" at $rect '
          'sits under the floating button at $fab',
    );
  }
}

/// Points around the edge of [rect] and its middle: enough to notice a
/// control lying over any side of it.
List<Offset> _probes(Rect rect) {
  final r = rect.deflate(1);
  return [r.center, r.centerLeft, r.centerRight, r.topCenter, r.bottomCenter];
}

/// Checks that nothing lies over the credits button, and that opening it
/// shows every one of [credits] in full, with no part behind a control.
///
/// For a page whose own controls cover the map's corners, so there is no one
/// floating button to stay clear of.
Future<void> expectMapCreditsReadable(
  WidgetTester tester,
  List<String> credits,
) async {
  final icon = find.byIcon(Icons.info_outlined);
  final open = icon.hitTestable();
  expect(open, findsOneWidget, reason: 'the credits button cannot be tapped');

  void expectOnTop(Finder finder, String what) {
    final target = tester.renderObject(finder);
    final rect = tester.getRect(finder);
    for (final point in _probes(rect)) {
      final hit = tester.hitTestOnBinding(point).path;
      expect(
        hit.any((entry) => entry.target == target),
        isTrue,
        reason: '$what at $rect is covered at $point',
      );
    }
  }

  expectOnTop(
    find.ancestor(of: icon, matching: find.byType(IconButton)),
    'the credits button',
  );
  await tester.tap(open);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  final screen = Offset.zero & tester.view.physicalSize;
  for (final credit in credits) {
    final line = find.text(credit);
    expect(line, findsOneWidget, reason: 'the credit "$credit" is not shown');
    final paragraph = find.descendant(
      of: line,
      matching: find.byType(RichText),
    );
    expect(screen.contains(tester.getRect(paragraph).bottomRight), isTrue);
    expectOnTop(paragraph, '"$credit"');
  }
}
