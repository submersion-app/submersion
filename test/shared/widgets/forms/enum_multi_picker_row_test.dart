import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/forms/blank_row_placeholder.dart';
import 'package:submersion/shared/widgets/forms/enum_multi_picker_row.dart';

enum Flavor { mild, medium, spicy }

String flavorName(Flavor f) => switch (f) {
  Flavor.mild => 'Mild',
  Flavor.medium => 'Medium',
  Flavor.spicy => 'Spicy',
};

/// Holds the selection the way a form does, so each toggle re-renders the
/// row with the value it reported.
class _Host extends StatefulWidget {
  const _Host({required this.initial, required this.reports});

  final List<Flavor> initial;
  final List<List<Flavor>> reports;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late List<Flavor> _value = widget.initial;

  @override
  Widget build(BuildContext context) => EnumMultiPickerRow<Flavor>(
    label: 'Flavor',
    value: _value,
    values: Flavor.values,
    displayName: flavorName,
    placeholder: 'Not specified',
    onChanged: (v) {
      widget.reports.add(v);
      setState(() => _value = v);
    },
  );
}

Future<List<List<Flavor>>> _pump(
  WidgetTester tester, {
  List<Flavor> initial = const [],
}) async {
  final reports = <List<Flavor>>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Material(
          child: _Host(initial: initial, reports: reports),
        ),
      ),
    ),
  );
  return reports;
}

void main() {
  testWidgets('an empty selection shows the placeholder', (tester) async {
    await _pump(tester);
    expect(find.text('Not specified'), findsOneWidget);
  });

  testWidgets('a selection shows the names joined in order', (tester) async {
    await _pump(tester, initial: const [Flavor.mild, Flavor.spicy]);
    expect(find.text('Mild, Spicy'), findsOneWidget);
  });

  testWidgets('ticking reports the selection in declaration order', (
    tester,
  ) async {
    final reports = await _pump(tester);
    await tester.tap(find.text('Flavor'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(CheckboxListTile, 'Spicy'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Mild'));
    await tester.pumpAndSettle();

    expect(reports, [
      [Flavor.spicy],
      [Flavor.mild, Flavor.spicy],
    ]);
  });

  testWidgets('the sheet shows the current selection ticked', (tester) async {
    await _pump(tester, initial: const [Flavor.medium]);
    await tester.tap(find.text('Flavor'));
    await tester.pumpAndSettle();

    final medium = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'Medium'),
    );
    final mild = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'Mild'),
    );
    expect(medium.value, isTrue);
    expect(mild.value, isFalse);
  });

  testWidgets('unticking the last item reports an empty selection', (
    tester,
  ) async {
    final reports = await _pump(tester, initial: const [Flavor.medium]);
    await tester.tap(find.text('Flavor'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Medium'));
    await tester.pumpAndSettle();

    expect(reports, [<Flavor>[]]);
  });

  testWidgets('a field bulk edit leaves alone shows no Not set', (
    tester,
  ) async {
    Widget row({required bool shown}) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: BlankRowCue(
          shown: shown,
          child: EnumMultiPickerRow<Flavor>(
            label: 'Flavor',
            value: const [],
            values: Flavor.values,
            displayName: flavorName,
            onChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpWidget(row(shown: false));
    expect(find.text('Not set'), findsNothing);
    await tester.pumpWidget(row(shown: true));
    expect(find.text('Not set'), findsOneWidget);
  });

  // A weather fetch can land while the sheet is open: what it added must
  // survive the next tick.
  testWidgets('a toggle keeps what was selected elsewhere meanwhile', (
    tester,
  ) async {
    final value = ValueNotifier(<Flavor>[]);
    addTearDown(value.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<List<Flavor>>(
            valueListenable: value,
            builder: (context, current, _) => EnumMultiPickerRow<Flavor>(
              label: 'Flavor',
              value: current,
              values: Flavor.values,
              displayName: flavorName,
              placeholder: 'Not specified',
              onChanged: (v) => value.value = v,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Flavor'));
    await tester.pumpAndSettle();

    value.value = [Flavor.mild];
    await tester.pump();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Spicy'));
    await tester.pumpAndSettle();

    expect(value.value, [Flavor.mild, Flavor.spicy]);
    final mild = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'Mild'),
    );
    expect(mild.value, isTrue);
  });

  // A window resized past the two-column breakpoint gives the form a new
  // row under the open sheet, which still answers to the old one.
  testWidgets('toggles add up after the row under the sheet is replaced', (
    tester,
  ) async {
    var value = <Flavor>[];
    var rowKey = const ValueKey('narrow');
    late StateSetter setHost;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              setHost = setState;
              return EnumMultiPickerRow<Flavor>(
                key: rowKey,
                label: 'Flavor',
                value: value,
                values: Flavor.values,
                displayName: flavorName,
                placeholder: 'Not specified',
                onChanged: (v) => setState(() => value = v),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Flavor'));
    await tester.pumpAndSettle();
    setHost(() => rowKey = const ValueKey('wide'));
    await tester.pump();

    await tester.tap(find.widgetWithText(CheckboxListTile, 'Mild'));
    await tester.pump();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Spicy'));
    await tester.pump();

    expect(value, [Flavor.mild, Flavor.spicy]);
  });

  // The owner's selection can move before the row is rebuilt with it, and a
  // replaced row is never rebuilt again.
  for (final replaced in [false, true]) {
    testWidgets('a toggle builds on the current value '
        '${replaced ? 'after the row is replaced' : 'before a rebuild'}', (
      tester,
    ) async {
      var value = <Flavor>[Flavor.medium];
      var rowKey = const ValueKey('narrow');
      late StateSetter setHost;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setHost = setState;
                return EnumMultiPickerRow<Flavor>(
                  key: rowKey,
                  label: 'Flavor',
                  value: value,
                  currentValue: () => value,
                  values: Flavor.values,
                  displayName: flavorName,
                  placeholder: 'Not specified',
                  onChanged: (v) => setState(() => value = v),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Flavor'));
      await tester.pumpAndSettle();
      if (replaced) {
        setHost(() => rowKey = const ValueKey('wide'));
        await tester.pump();
      }

      value = [Flavor.mild];
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Spicy'));
      await tester.pump();

      expect(value, [Flavor.mild, Flavor.spicy]);
    });
  }

  testWidgets('the open sheet follows a selection changed elsewhere', (
    tester,
  ) async {
    final value = ValueNotifier(<Flavor>[Flavor.mild]);
    addTearDown(value.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<List<Flavor>>(
            valueListenable: value,
            builder: (context, current, _) => EnumMultiPickerRow<Flavor>(
              label: 'Flavor',
              value: current,
              values: Flavor.values,
              displayName: flavorName,
              placeholder: 'Not specified',
              onChanged: (v) => value.value = v,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Flavor'));
    await tester.pumpAndSettle();
    bool ticked(String name) => tester
        .widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, name))
        .value!;
    expect(ticked('Mild'), isTrue);

    value.value = [Flavor.medium];
    await tester.pumpAndSettle();

    expect(ticked('Mild'), isFalse);
    expect(ticked('Medium'), isTrue);
    expect(value.value, [Flavor.medium]);
  });

  // A slow frame can hold back two taps and deliver both before the owner
  // has rebuilt the row with the first.
  testWidgets('two toggles before a rebuild both count', (tester) async {
    final reports = await _pump(tester);
    await tester.tap(find.text('Flavor'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(CheckboxListTile, 'Mild'));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Spicy'));
    await tester.pumpAndSettle();

    expect(reports.last, [Flavor.mild, Flavor.spicy]);
  });
}
