import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';

import '../../../../../helpers/test_app.dart';

/// Hosts a [PlanNumberField] plus a second focusable field, so a test can move
/// focus away and exercise the commit-on-blur clamp.
Widget _harness({
  required double? value,
  required ValueChanged<double?> onChanged,
  double? min,
  double? max,
  bool isInteger = true,
  int decimals = 0,
  bool allowEmpty = true,
  String? rangeText,
  String? outOfRangeText,
  ValueChanged<bool>? onUnreadableChanged,
  Key? fieldKey,
}) => testApp(
  locale: const Locale('en'),
  child: Column(
    children: [
      PlanNumberField(
        key: fieldKey,
        label: 'Ascent rate',
        value: value,
        hintValue: 9,
        suffixText: 'm/min',
        decimals: decimals,
        isInteger: isInteger,
        min: min,
        max: max,
        allowEmpty: allowEmpty,
        rangeText: rangeText,
        outOfRangeText: outOfRangeText,
        onUnreadableChanged: onUnreadableChanged,
        onChanged: onChanged,
      ),
      const TextField(key: Key('elsewhere')),
    ],
  ),
);

TextField _field(WidgetTester tester) => tester.widget<TextField>(
  find.descendant(
    of: find.byType(PlanNumberField),
    matching: find.byType(TextField),
  ),
);

bool _hasError(WidgetTester tester) =>
    _field(tester).decoration?.errorText != null;

void main() {
  testWidgets('renders the label, the seeded value and the unit', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(value: 9, onChanged: (_) {}));
    await tester.pumpAndSettle();

    expect(find.byType(Slider), findsNothing);
    expect(find.text('Ascent rate'), findsOneWidget);
    expect(_field(tester).controller!.text, '9');
    // The unit sits outside the box so every planner row lines up.
    expect(find.text('m/min'), findsOneWidget);
  });

  testWidgets('reports a value typed inside the range', (tester) async {
    double? reported;
    await tester.pumpWidget(
      _harness(value: 9, min: 1, max: 30, onChanged: (v) => reported = v),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '12');
    await tester.pumpAndSettle();

    expect(reported, 12);
    expect(_hasError(tester), isFalse);
  });

  testWidgets('marks out-of-range text and withholds it from the callback', (
    tester,
  ) async {
    double? reported;
    await tester.pumpWidget(
      _harness(value: 9, min: 1, max: 30, onChanged: (v) => reported = v),
    );
    await tester.pumpAndSettle();

    // A rate no diver should be able to plan: the field must not quietly pass
    // it to the schedule.
    await tester.enterText(find.byType(TextField).first, '99');
    await tester.pumpAndSettle();

    expect(reported, isNull);
    expect(_hasError(tester), isTrue);
  });

  testWidgets('clamps an out-of-range entry when focus leaves the field', (
    tester,
  ) async {
    double? reported;
    await tester.pumpWidget(
      _harness(value: 9, min: 1, max: 30, onChanged: (v) => reported = v),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '99');
    await tester.pumpAndSettle();
    // Moving on is the diver's way of committing: the box settles on the
    // nearest legal rate rather than staying red with nothing stored.
    await tester.tap(find.byKey(const Key('elsewhere')));
    await tester.pumpAndSettle();

    expect(reported, 30);
    expect(_field(tester).controller!.text, '30');
    expect(_hasError(tester), isFalse);
  });

  testWidgets('commit settles a pending edit without any focus change', (
    tester,
  ) async {
    final key = GlobalKey<PlanNumberFieldState>();
    double? reported;
    await tester.pumpWidget(
      _harness(
        value: 9,
        min: 1,
        max: 30,
        fieldKey: key,
        onChanged: (v) => reported = v,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '99');
    await tester.pumpAndSettle();
    // A button tap on a touch screen leaves focus in the box, so a dialog's
    // submit action has to settle the edit itself, the same way a blur would.
    key.currentState!.commit();
    await tester.pumpAndSettle();

    expect(reported, 30);
    expect(_field(tester).controller!.text, '30');
    expect(_hasError(tester), isFalse);
  });

  testWidgets('a new value from the parent clears a stale out-of-range mark', (
    tester,
  ) async {
    var value = 9.0;
    late StateSetter setOuter;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: StatefulBuilder(
          builder: (context, setState) {
            setOuter = setState;
            return PlanNumberField(
              label: 'Ascent rate',
              value: value,
              hintValue: 9,
              suffixText: 'm/min',
              decimals: 0,
              isInteger: true,
              min: 1,
              max: 30,
              onChanged: (_) {},
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '99');
    await tester.pumpAndSettle();
    expect(_hasError(tester), isTrue);

    // A plan reload or a unit switch reseeds the box with a legal value; the
    // red border belonged to the text it replaced.
    setOuter(() => value = 12);
    await tester.pumpAndSettle();

    expect(_field(tester).controller!.text, '12');
    expect(_hasError(tester), isFalse);
  });

  testWidgets('unreadable text shows the message under the row until it is '
      'committed (#1900)', (tester) async {
    double? reported;
    await tester.pumpWidget(
      _harness(
        value: 9,
        min: 1,
        max: 30,
        isInteger: false,
        decimals: 1,
        onChanged: (v) => reported = v,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '1..8');
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter a valid number'), findsOneWidget);
    expect(_field(tester).decoration!.errorText, isNotNull);
    expect(reported, isNull);

    await tester.tap(find.byKey(const Key('elsewhere')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter a valid number'), findsNothing);
    expect(_field(tester).controller!.text, '9');
  });

  testWidgets('showing the message keeps the same text field, so the '
      'keyboard stays up (#1900 review)', (tester) async {
    await tester.pumpWidget(
      _harness(
        value: 9,
        min: 1,
        max: 30,
        isInteger: false,
        decimals: 1,
        onChanged: (_) {},
      ),
    );
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextField).first);
    final before = tester.state(find.byType(EditableText).first);

    await tester.enterText(find.byType(TextField).first, '1..8');
    await tester.pump();
    expect(find.textContaining('Enter a valid number'), findsOneWidget);
    expect(
      identical(tester.state(find.byType(EditableText).first), before),
      isTrue,
      reason: 'a remounted field closes the input connection',
    );
  });

  testWidgets('a fraction in a whole-number box says so instead of becoming '
      'a different number (#1900 review)', (tester) async {
    double? reported;
    await tester.pumpWidget(
      _harness(value: 9, min: 1, max: 100, onChanged: (v) => reported = v),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '5.5');
    await tester.pumpAndSettle();

    expect(
      _field(tester).controller!.text,
      '5.5',
      reason: 'a digits-only filter turned "5.5" into 55',
    );
    expect(find.text('Enter a whole number'), findsOneWidget);
    expect(reported, isNull);
  });

  testWidgets('a negative in a box with no minimum is refused (#1900 review)', (
    tester,
  ) async {
    double? reported;
    await tester.pumpWidget(
      _harness(
        value: 9,
        isInteger: false,
        decimals: 1,
        onChanged: (v) => reported = v,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '-5');
    await tester.pumpAndSettle();

    expect(find.text('Enter 0 or more'), findsOneWidget);
    expect(reported, isNull);
  });

  testWidgets('restores the current value when unreadable text is committed', (
    tester,
  ) async {
    double? reported;
    await tester.pumpWidget(
      _harness(
        value: 9,
        min: 1,
        max: 30,
        isInteger: false,
        decimals: 1,
        onChanged: (v) => reported = v,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '.,.');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('elsewhere')));
    await tester.pumpAndSettle();

    expect(reported, isNull);
    // formatRoundedForInput drops the trailing zero when seeding a field.
    expect(_field(tester).controller!.text, '9');
  });

  testWidgets('brings back the held value when an emptied box is committed', (
    tester,
  ) async {
    double? reported = 9;
    await tester.pumpWidget(
      _harness(
        value: 9,
        min: 1,
        max: 30,
        allowEmpty: false,
        onChanged: (v) => reported = v,
      ),
    );
    await tester.pumpAndSettle();

    // A rate is a setting the plan always has, so an empty box is a
    // half-finished edit, not "no ascent rate".
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();
    expect(reported, 9);

    await tester.tap(find.byKey(const Key('elsewhere')));
    await tester.pumpAndSettle();
    expect(_field(tester).controller!.text, '9');
  });

  testWidgets('erasing one digit at a time brings back the value from before '
      'the edit, not the leftover digit', (tester) async {
    double? held = 25;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => _harness(
          value: held,
          min: 1,
          max: 30,
          allowEmpty: false,
          onChanged: (v) {
            if (v != null) setState(() => held = v);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final box = find.byType(TextField).first;

    await tester.enterText(box, '2');
    await tester.pumpAndSettle();
    expect(held, 2);
    await tester.enterText(box, '');
    await tester.pumpAndSettle();
    expect(held, 25);
    // Still blank, so the diver can go on and type another value.
    expect(_field(tester).controller!.text, isEmpty);

    await tester.tap(find.byKey(const Key('elsewhere')));
    await tester.pumpAndSettle();
    expect(_field(tester).controller!.text, '25');
    expect(held, 25);

    await tester.enterText(box, '');
    await tester.pumpAndSettle();
    await tester.enterText(box, '18');
    await tester.tap(find.byKey(const Key('elsewhere')));
    await tester.pumpAndSettle();
    expect(held, 18);
    expect(_field(tester).controller!.text, '18');
  });

  testWidgets('reports null for an empty field', (tester) async {
    double? reported = 9;
    await tester.pumpWidget(_harness(value: 9, onChanged: (v) => reported = v));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();

    expect(reported, isNull);
  });

  testWidgets('a field with only one bound clamps to it on commit', (
    tester,
  ) async {
    final key = GlobalKey<PlanNumberFieldState>();
    double? reported;
    await tester.pumpWidget(
      _harness(
        value: 9,
        min: 1,
        isInteger: false,
        decimals: 1,
        fieldKey: key,
        onChanged: (v) => reported = v,
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '0.5');
    await tester.pumpAndSettle();
    key.currentState!.commit();
    await tester.pumpAndSettle();
    expect(reported, 1);

    await tester.pumpWidget(
      _harness(
        value: 9,
        max: 30,
        fieldKey: key,
        onChanged: (v) => reported = v,
      ),
    );
    await tester.enterText(find.byType(TextField).first, '99');
    await tester.pumpAndSettle();
    key.currentState!.commit();
    await tester.pumpAndSettle();
    expect(reported, 30);
  });

  group('text that already reads as the new value (#6173)', () {
    /// Hosts a box that is handed back every number it reports, as the plan
    /// does. Returns a setter for a value or a band changed from outside.
    Future<void Function(double? value, {double max})> pumpHeld(
      WidgetTester tester, {
      required double value,
      double perStoredUnit = 1,
    }) async {
      double? stored = value / perStoredUnit;
      var band = 100.0;
      late StateSetter setOuter;
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: StatefulBuilder(
            builder: (context, setState) {
              setOuter = setState;
              return Column(
                children: [
                  PlanNumberField(
                    label: 'Setpoint',
                    value: stored == null ? null : stored! * perStoredUnit,
                    hintValue: 1.3,
                    suffixText: 'bar',
                    min: 0.4,
                    max: band,
                    onChanged: (v) => setState(
                      () => stored = v == null ? null : v / perStoredUnit,
                    ),
                  ),
                  const TextField(key: Key('elsewhere')),
                ],
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (double? next, {double max = 100}) => setOuter(() {
        stored = next == null ? null : next / perStoredUnit;
        band = max;
      });
    }

    String text(WidgetTester tester) => _field(tester).controller!.text;

    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField).first, text);
      await tester.pumpAndSettle();
    }

    testWidgets('backspacing the last decimal keeps the separator', (
      tester,
    ) async {
      await pumpHeld(tester, value: 1.3);

      await type(tester, '1.');
      expect(text(tester), '1.');
      expect(_field(tester).controller!.selection.baseOffset, 2);

      await type(tester, '1.5');
      expect(text(tester), '1.5');
    });

    testWidgets('keeps a comma in a comma-decimal locale', (tester) async {
      final previous = Intl.defaultLocale;
      addTearDown(() => Intl.defaultLocale = previous);
      Intl.defaultLocale = 'de';
      await pumpHeld(tester, value: 1.3);
      expect(text(tester), '1,3');

      await type(tester, '1,');
      expect(text(tester), '1,');
    });

    testWidgets('a point typed in a comma-decimal locale becomes a comma, so a '
        'third decimal is not read as thousands', (tester) async {
      final previous = Intl.defaultLocale;
      addTearDown(() => Intl.defaultLocale = previous);
      Intl.defaultLocale = 'de';
      double? held = 0.5;
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: StatefulBuilder(
            builder: (context, setState) => PlanNumberField(
              label: 'Bottom RMV',
              value: held,
              hintValue: 0.5,
              suffixText: 'cuft/min',
              decimals: 2,
              onChanged: (v) => setState(() => held = v),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await type(tester, '');
      for (final key in '0.75'.split('')) {
        await type(tester, text(tester) + key);
      }
      expect(text(tester), '0,75');

      await type(tester, '${text(tester)}5');
      expect(held, 0.755);
    });

    testWidgets('keeps it for a depth in feet the plan stores in metres', (
      tester,
    ) async {
      await pumpHeld(tester, value: 20.5, perStoredUnit: 3.28084);
      expect(text(tester), '20.5');

      await type(tester, '20.');
      expect(text(tester), '20.');
    });

    testWidgets('leaving the box drops the unfinished separator', (
      tester,
    ) async {
      await pumpHeld(tester, value: 1.3);
      await type(tester, '1.');

      await tester.tap(find.byKey(const Key('elsewhere')));
      await tester.pumpAndSettle();
      expect(text(tester), '1');
    });

    testWidgets('a different value from outside still replaces the text', (
      tester,
    ) async {
      final setHeld = await pumpHeld(tester, value: 1.3);
      await type(tester, '1.');

      setHeld(1.4);
      await tester.pumpAndSettle();
      expect(text(tester), '1.4');
    });

    testWidgets('a cleared value empties even an unreadable box', (
      tester,
    ) async {
      final setHeld = await pumpHeld(tester, value: 1.3);
      await type(tester, '1..8');
      expect(_hasError(tester), isTrue);

      setHeld(null);
      await tester.pumpAndSettle();
      expect(text(tester), '');
      expect(_hasError(tester), isFalse);
    });

    testWidgets('text the plan now holds loses its out-of-range mark', (
      tester,
    ) async {
      final setHeld = await pumpHeld(tester, value: 1.3);
      await type(tester, '120.');
      expect(_hasError(tester), isTrue);

      setHeld(120, max: 200);
      await tester.pumpAndSettle();
      expect(text(tester), '120.');
      expect(_hasError(tester), isFalse);
    });
  });

  group('a field that refuses out-of-range text', () {
    Widget harness({
      required double? value,
      required ValueChanged<double?> onChanged,
      double min = 5,
      ValueChanged<bool>? onUnreadableChanged,
    }) => _harness(
      value: value,
      min: min,
      max: 30,
      allowEmpty: false,
      rangeText: 'the band',
      outOfRangeText: 'outside the band',
      onUnreadableChanged: onUnreadableChanged,
      onChanged: onChanged,
    );

    testWidgets('shows its band, and the message in its place', (tester) async {
      await tester.pumpWidget(harness(value: 9, onChanged: (_) {}));
      await tester.pumpAndSettle();
      expect(find.text('the band'), findsOneWidget);
      expect(find.text('outside the band'), findsNothing);

      await tester.enterText(find.byType(TextField).first, '99');
      await tester.pumpAndSettle();
      expect(find.text('the band'), findsNothing);
      expect(find.text('outside the band'), findsOneWidget);
      expect(_hasError(tester), isTrue);
    });

    testWidgets('reports the typed value and keeps it when focus leaves', (
      tester,
    ) async {
      final reported = <double?>[];
      await tester.pumpWidget(harness(value: 9, onChanged: reported.add));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '99');
      await tester.tap(find.byKey(const Key('elsewhere')));
      await tester.pumpAndSettle();

      expect(reported, [99]);
      expect(_field(tester).controller!.text, '99');
      expect(_hasError(tester), isTrue);
    });

    testWidgets('marks the text it holds when the band moves', (tester) async {
      await tester.pumpWidget(harness(value: 9, onChanged: (_) {}));
      await tester.pumpAndSettle();
      expect(_hasError(tester), isFalse);

      await tester.pumpWidget(harness(value: 9, min: 10, onChanged: (_) {}));
      await tester.pumpAndSettle();
      expect(_hasError(tester), isTrue);

      await tester.pumpWidget(harness(value: 9, onChanged: (_) {}));
      await tester.pumpAndSettle();
      expect(_hasError(tester), isFalse);
    });

    testWidgets('keeps unreadable text and says so', (tester) async {
      final unreadable = <bool>[];
      await tester.pumpWidget(
        harness(
          value: 9,
          onUnreadableChanged: unreadable.add,
          onChanged: (_) {},
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '9.5');
      await tester.tap(find.byKey(const Key('elsewhere')));
      await tester.pumpAndSettle();

      expect(unreadable, [true]);
      expect(_field(tester).controller!.text, '9.5');
      expect(find.text('the band'), findsNothing);

      await tester.enterText(find.byType(TextField).first, '9');
      await tester.pumpAndSettle();
      expect(unreadable, [true, false]);
      expect(find.text('the band'), findsOneWidget);
    });

    testWidgets('an emptied box comes back to the value held', (tester) async {
      await tester.pumpWidget(harness(value: 99, onChanged: (_) {}));
      await tester.pumpAndSettle();
      expect(_hasError(tester), isTrue);

      await tester.enterText(find.byType(TextField).first, '');
      await tester.tap(find.byKey(const Key('elsewhere')));
      await tester.pumpAndSettle();

      expect(_field(tester).controller!.text, '99');
      expect(_hasError(tester), isTrue);
    });
  });
}
