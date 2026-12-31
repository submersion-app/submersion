import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_buddy_editor.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_junction_editor.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_units.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';

final _units = OverheadUnits(const UnitFormatter(AppSettings()));

/// Opens a dialog through [show] and returns a reader for what it gave back.
Future<Object? Function()> _open(
  WidgetTester tester,
  Future<Object?> Function(BuildContext context) show,
) async {
  Object? result;
  await tester.pumpWidget(
    testApp(
      child: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await show(context),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => result;
}

/// The text box of the [index]th number field in the dialog.
Finder _field(int index) => find.descendant(
  of: find.byType(PlanNumberField).at(index),
  matching: find.byType(TextField),
);

void main() {
  testWidgets('the buddy editor saves a value still being typed', (
    tester,
  ) async {
    const buddy = OverheadBuddy(
      id: 'b',
      name: 'Kim',
      sacLitersPerMinute: 20,
      cylinderLiters: 12,
      startBar: 200,
      reserveBar: 50,
    );
    final result = await _open(
      tester,
      (context) =>
          showOverheadBuddyEditor(context, buddy: buddy, units: _units),
    );

    // Start (in range) then reserve above it, which only a commit clamps,
    // with the reserve box still focused when Save is tapped.
    await tester.enterText(_field(1), '180');
    await tester.pump();
    await tester.enterText(_field(3), '250');
    await tester.pump();
    await tester.tap(find.byKey(const Key('overheadBuddySave')));
    await tester.pumpAndSettle();

    final saved = result()! as OverheadBuddy;
    expect(saved.startBar, 180);
    expect(saved.reserveBar, 180);
  });

  testWidgets('the T editor trims a name and offers the Ts before it', (
    tester,
  ) async {
    final result = await _open(
      tester,
      (context) => showOverheadJunctionEditor(
        context,
        label: 'T2',
        knownLabels: const ['T1'],
      ),
    );
    final name = find.byKey(const Key('overheadJunctionLabel'));

    // A blank name cannot be saved.
    await tester.enterText(name, '  ');
    await tester.pump();
    final save = find.byKey(const Key('overheadJunctionSave'));
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    await tester.tap(find.widgetWithText(ChoiceChip, 'T1'));
    await tester.pump();
    expect(tester.widget<TextField>(name).controller!.text, 'T1');

    await tester.enterText(name, ' Jump ');
    await tester.pump();
    await tester.tap(find.byKey(const Key('overheadJunctionSave')));
    await tester.pumpAndSettle();

    expect(result(), 'Jump');
  });
}
