import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/presentation/widgets/bulk_field_gate.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';

void main() {
  testWidgets('toggling the gate checkbox reports enabled changes', (
    tester,
  ) async {
    var enabled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => BulkFieldGate(
              enabled: enabled,
              onChanged: (v) => setState(() => enabled = v),
              child: const Text('field'),
            ),
          ),
        ),
      ),
    );
    expect(enabled, isFalse);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(enabled, isTrue);
  });

  testWidgets('disabled gate blocks interaction with the child', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BulkFieldGate(
            enabled: false,
            onChanged: (_) {},
            child: ElevatedButton(
              onPressed: () => tapped = true,
              child: const Text('inner'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('inner'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(tapped, isFalse); // IgnorePointer blocks it while gate is off
  });

  // A field left alone writes nothing, so its blank says nothing either; a
  // field the edit will write reads Not set, the value a save would give
  // every dive (issue #5936).
  testWidgets('a blank field reads Not set only while its gate is on', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var enabled = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => BulkFieldGate(
              enabled: enabled,
              onChanged: (v) => setState(() => enabled = v),
              child: FormRow.text(
                label: 'Boat name',
                controller: controller,
                alwaysEditing: true,
              ),
            ),
          ),
        ),
      ),
    );
    String? hint() =>
        tester.widget<TextField>(find.byType(TextField)).decoration?.hintText;
    expect(hint(), isNull);

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(hint(), 'Not set');
  });
}
