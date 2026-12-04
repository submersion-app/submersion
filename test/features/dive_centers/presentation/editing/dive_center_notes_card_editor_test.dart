import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_cards.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

DiveCenter _center() => DiveCenter(
  id: 'dc1',
  name: 'Reef Divers',
  notes: 'Boat at 8',
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);

/// The Notes editor of a dive centre in a sitting, its frame letting it
/// take the focus or not ([autofocus]; no frame at all when null).
Future<EditSession<DiveCenter>> _pumpEditor(
  WidgetTester tester, {
  bool? autofocus,
}) async {
  final session = EditSession(_center());
  addTearDown(session.dispose);
  final overrides = await getBaseOverrides();
  final Widget editor = DiveCenterNotesCardEditor(session: session);
  await tester.pumpWidget(
    testApp(
      overrides: overrides,
      child: Scaffold(
        body: autofocus == null
            ? editor
            : RecordCardFrameScope(
                data: RecordCardFrameData(
                  isOpen: true,
                  isChanged: false,
                  onOpen: () {},
                  onDone: () {},
                  autofocus: autofocus,
                ),
                child: editor,
              ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return session;
}

bool _focused(WidgetTester tester) =>
    tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;

/// The dive centre's Notes card editor (issue #4527), which takes the focus
/// only when its frame allows it (issue #5285).
void main() {
  testWidgets('shows the notes and puts what is typed on the sitting', (
    tester,
  ) async {
    final session = await _pumpEditor(tester);
    expect(find.text('Boat at 8'), findsOneWidget);

    await tester.enterText(find.byType(EditableText), 'Boat at 9');
    await tester.pump();

    expect(session.working.notes, 'Boat at 9');
  });

  testWidgets('takes the focus when its frame allows it', (tester) async {
    await _pumpEditor(tester, autofocus: true);

    expect(_focused(tester), isTrue);
  });

  testWidgets('leaves the focus alone when its frame does not', (tester) async {
    await _pumpEditor(tester, autofocus: false);

    expect(_focused(tester), isFalse);
  });
}
