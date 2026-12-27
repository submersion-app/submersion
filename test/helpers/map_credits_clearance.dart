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
