import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/shared/widgets/opening_hours/opening_hours_card_editor.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../helpers/test_app.dart';

/// The Opening hours card while something else changes the hours, as
/// Search for details does (issue #4663).
void main() {
  final note = find.byKey(const ValueKey('hours_note'));

  Future<EditSession<DiveCenter>> pumpEditor(WidgetTester tester) async {
    final session = EditSession(
      DiveCenter(
        id: 'dc1',
        name: 'Reef',
        createdAt: DateTime(2020),
        updatedAt: DateTime(2020),
      ),
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      testApp(
        child: SingleChildScrollView(
          child: OpeningHoursCardEditor<DiveCenter>(
            session: session,
            field: diveCenterOpeningHoursField,
          ),
        ),
      ),
    );
    return session;
  }

  String shown(WidgetTester tester) =>
      tester.widget<TextField>(note).controller!.text;

  testWidgets('shows a note set from outside, and its going', (tester) async {
    final session = await pumpEditor(tester);

    session.set(
      diveCenterOpeningHoursField,
      OpeningHours(note: 'by appointment'),
    );
    await tester.pump();
    expect(shown(tester), 'by appointment');

    session.set(diveCenterOpeningHoursField, null);
    await tester.pump();
    expect(shown(tester), '');
  });

  testWidgets('leaves spaces being typed alone', (tester) async {
    final session = await pumpEditor(tester);

    await tester.enterText(note, ' ');
    await tester.pump();
    expect(shown(tester), ' ');

    await tester.enterText(note, 'call ');
    await tester.pump();
    expect(shown(tester), 'call ');
    expect(session.working.openingHours?.note, 'call ');
  });
}
