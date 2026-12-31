import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_action_button.dart';

import '../../dive_day_test_support.dart';

Finder _button(String label) => find.widgetWithText(DiveDayActionButton, label);

/// The smaller Entered water of Ready, when the recording it starts first
/// cannot start (#6052).
void main() {
  testWidgets('a recording that cannot start still marks the dive, and '
      'says the recording failed', (tester) async {
    final day = await pumpDiveDay(tester);
    day.recorder.failStart = true;

    await tester.tap(_button('Entered water'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    // The dive is marked either way: its time matters without a position.
    expect(day.marks.calls, ['entered:a']);
    expect(day.recorder.log, isEmpty);
    expect(_button('Surfaced'), findsOneWidget);
    // Nothing is recording, and the diver is told rather than left to
    // find Not recording on the status line after the dive.
    expect(find.byType(SnackBar), findsOneWidget);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
  });

  testWidgets('with location off the dive is still marked, and the diver '
      'is told it has no positions', (tester) async {
    final day = await pumpDiveDay(
      tester,
      geolocator: FakeDayGeolocator(serviceOn: false),
    );

    await tester.tap(_button('Entered water'));
    await tester.pumpAndSettle();

    expect(day.marks.calls, ['entered:a']);
    expect(day.recorder.log, isEmpty);
    // The lasting notice sits on Ready, which the mark has just left.
    expect(_button('Surfaced'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining('Location is off'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('with location off and a mark that fails, Ready keeps its '
      'notice and only the mark is said', (tester) async {
    final day = await pumpDiveDay(
      tester,
      geolocator: FakeDayGeolocator(serviceOn: false),
    );
    day.marks.fail = true;

    await tester.tap(_button('Entered water'));
    await tester.pumpAndSettle();

    expect(_button('Start dive day'), findsOneWidget);
    expect(find.text('That could not be saved. Try again.'), findsOneWidget);
    expect(find.textContaining('Location is off'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('when the mark fails as well, each failure is said', (
    tester,
  ) async {
    final day = await pumpDiveDay(tester);
    day.recorder.failStart = true;
    day.marks.fail = true;

    await tester.tap(_button('Entered water'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(day.marks.calls, ['entered:a']);
    expect(_button('Start dive day'), findsOneWidget);
    expect(find.text('That could not be saved. Try again.'), findsOneWidget);
    expect(find.text('Something went wrong. Please try again.'), findsNothing);

    // The recording's failure waits its turn behind the mark's.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('That could not be saved. Try again.'), findsNothing);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
  });
}
