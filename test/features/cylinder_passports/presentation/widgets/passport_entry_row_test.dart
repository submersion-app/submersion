import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/cylinder_passports/presentation/widgets/passport_entry_row.dart';

/// The passport cards' row (issue #6209): the code, the text and Open
/// passport, with the button under the text where the three do not fit on
/// one line, as in the gear page's side rail at its narrowest.
void main() {
  Future<void> pump(
    WidgetTester tester,
    double width, {
    String? subtitle = 'Last serviced Mar 9, 2024',
  }) async {
    // Tall: the test font is far wider than a real one, so a row that
    // keeps its button beside the text at its narrowest wraps the text a
    // letter to a line.
    tester.view.physicalSize = const Size(800, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: PassportEntryRow(
                leading: const SizedBox.square(dimension: 72),
                title: 'Gear passport',
                subtitle: subtitle,
                openLabel: 'Open passport',
                onOpen: () => opened++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Open passport'));
    expect(opened, 1);
  }

  Rect of(WidgetTester tester, String text) => tester.getRect(find.text(text));

  testWidgets('the button sits beside the text from 300', (tester) async {
    await pump(tester, 300);

    final button = of(tester, 'Open passport');
    expect(button.left, greaterThan(of(tester, 'Gear passport').left));
    expect(
      button.top,
      lessThan(of(tester, 'Last serviced Mar 9, 2024').bottom),
    );
    expect(button.right, lessThanOrEqualTo(300));
  });

  testWidgets('narrower, the button goes under the text', (tester) async {
    await pump(tester, 299);

    final button = of(tester, 'Open passport');
    final subtitle = of(tester, 'Last serviced Mar 9, 2024');
    expect(button.top, greaterThanOrEqualTo(subtitle.bottom));
    // The text keeps everything beside the code.
    expect(subtitle.right, lessThanOrEqualTo(299));
    expect(of(tester, 'Gear passport').left, 72 + 16);
  });

  testWidgets('a row with no second line still places its button', (
    tester,
  ) async {
    await pump(tester, 280, subtitle: null);

    expect(
      of(tester, 'Open passport').top,
      greaterThanOrEqualTo(of(tester, 'Gear passport').bottom),
    );
  });
}
