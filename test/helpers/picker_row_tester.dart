import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens the sheet of the picker row [row] and waits it in. Pumps set times
/// rather than settling, so it also works on a page that never settles.
Future<void> openPickerSheet(WidgetTester tester, Finder row) async {
  await tester.ensureVisible(row);
  await tester.tap(row);
  await _pumpSheet(tester);
}

/// Picks [option] in the sheet of the single-choice picker row [row], which
/// closes the sheet.
Future<void> pickFromRow(WidgetTester tester, Finder row, String option) async {
  await openPickerSheet(tester, row);
  await tester.tap(
    find.descendant(
      of: find.byType(BottomSheet),
      matching: find.widgetWithText(ListTile, option),
    ),
  );
  await _pumpSheet(tester);
}

/// Dismisses the open sheet by a tap outside it.
Future<void> dismissSheet(WidgetTester tester) async {
  await tester.tapAt(const Offset(10, 10));
  await _pumpSheet(tester);
}

Future<void> _pumpSheet(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
}
