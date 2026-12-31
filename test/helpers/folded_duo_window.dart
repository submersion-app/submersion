import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The outer display of a folded iPhone Duo held sideways, in points.
const foldedDuoLandscape = Size(678, 466);

/// What the system bar's column, with the camera in it, takes from the side.
const foldedDuoColumn = 84.0;

/// The on-screen keyboard's height in that window.
const foldedDuoKeyboard = 230.0;

/// Gives [tester] the window of a folded iPhone Duo turned clockwise: the
/// system bar on the right, the camera at its bottom.
void useFoldedDuoLandscape(WidgetTester tester) {
  const insets = FakeViewPadding(right: foldedDuoColumn, bottom: 21);
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = foldedDuoLandscape
    ..padding = insets
    ..viewPadding = insets;
  addTearDown(tester.view.reset);
}

/// Opens the on-screen keyboard over the window.
Future<void> showFoldedDuoKeyboard(WidgetTester tester) async {
  tester.view.viewInsets = const FakeViewPadding(bottom: foldedDuoKeyboard);
  await tester.pumpAndSettle();
}

/// Expects that a diver can bring [finder] on screen and touch it.
Future<void> expectCanReach(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 400));
  expect(finder.hitTestable(), findsOneWidget);
}

/// Expects [finder] to end before the system bar's column.
void expectClearOfColumn(WidgetTester tester, Finder finder) => expect(
  tester.getRect(finder).right,
  lessThanOrEqualTo(foldedDuoLandscape.width - foldedDuoColumn),
);
