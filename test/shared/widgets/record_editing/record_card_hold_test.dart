import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/hold_to_edit/hold_to_edit.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_bar.dart';

import 'fake_note_record.dart';

/// Holding a card on a locked record page unlocks it and opens that card
/// (issue #5746).
void main() {
  Set<String> openCards(WidgetTester tester) => tester
      .state<FakeNotePageState>(find.byType(FakeNotePage))
      .editController
      .openCardIds;

  Future<TestGesture> holdOnText(WidgetTester tester) =>
      tester.startGesture(tester.getCenter(find.byKey(const ValueKey('text'))));

  testWidgets('a full hold on a card unlocks the page and opens the card', (
    tester,
  ) async {
    await pumpFakeNotes(tester, const FakeNotePage());
    expect(find.byType(RecordEditBar), findsNothing);

    final finger = await holdOnText(tester);
    await tester.pump(HoldToEdit.cardHoldDelay);
    await tester.pump(HoldToEdit.fillTime);
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();

    expect(find.byType(RecordEditBar), findsOneWidget);
    expect(openCards(tester), {fakeTextCard.id});
  });

  testWidgets('a hold shorter than the card delay shows no ring', (
    tester,
  ) async {
    await pumpFakeNotes(tester, const FakeNotePage());

    final finger = await holdOnText(tester);
    // Past a list row's delay, short of a card's.
    await tester.pump(HoldToEdit.holdDelay + const Duration(milliseconds: 50));
    expect(find.byKey(HoldToEdit.ringKey), findsNothing);
    await finger.up();
    await tester.pumpAndSettle();

    expect(find.byType(RecordEditBar), findsNothing);
  });

  testWidgets('letting go early leaves the page locked', (tester) async {
    await pumpFakeNotes(tester, const FakeNotePage());

    final finger = await holdOnText(tester);
    await tester.pump(HoldToEdit.cardHoldDelay);
    await tester.pump(HoldToEdit.fillTime ~/ 2);
    await finger.up();
    await tester.pumpAndSettle();

    expect(find.byType(RecordEditBar), findsNothing);
  });

  testWidgets('on an unlocked page a hold does nothing', (tester) async {
    await pumpFakeNotes(tester, const FakeNotePage());
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    expect(openCards(tester), isEmpty);

    final finger = await holdOnText(tester);
    await tester.pump(HoldToEdit.cardHoldDelay + HoldToEdit.fillTime);
    expect(find.byKey(HoldToEdit.ringKey), findsNothing);
    await finger.up();
    await tester.pumpAndSettle();

    expect(openCards(tester), isEmpty);
  });

  testWidgets('with hold to edit turned off, a full hold leaves the page '
      'locked (issue #5732)', (tester) async {
    await pumpFakeNotes(tester, const FakeNotePage(), holdToEdit: false);

    final finger = await holdOnText(tester);
    await tester.pump(HoldToEdit.cardHoldDelay + HoldToEdit.fillTime);
    expect(find.byKey(HoldToEdit.ringKey), findsNothing);
    await finger.up();
    await tester.pumpAndSettle();

    expect(find.byType(RecordEditBar), findsNothing);
    expect(openCards(tester), isEmpty);
  });

  testWidgets('a page that offers no editing shows no ring', (tester) async {
    await pumpFakeNotes(tester, const FakeNotePage(editable: false));

    final finger = await holdOnText(tester);
    await tester.pump(HoldToEdit.cardHoldDelay + HoldToEdit.fillTime);
    expect(find.byKey(HoldToEdit.ringKey), findsNothing);
    await finger.up();
    await tester.pumpAndSettle();

    expect(find.byType(RecordEditBar), findsNothing);
  });

  testWidgets(
    "a page that joined its record's sitting does not unlock the record",
    (tester) async {
      await pumpFakeNotes(tester, const FakeNotePage());
      final parent = tester
          .state<FakeNotePageState>(find.byType(FakeNotePage))
          .editController;
      // Joined while the record's page is locked, as after its sitting
      // ended: the satellite has no lock of its own.
      unawaited(
        Navigator.of(tester.element(find.byType(FakeNotePage))).push(
          MaterialPageRoute<void>(
            builder: (_) => FakeSatellitePage(joined: parent),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final finger = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('satelliteExtra'))),
      );
      await tester.pump(HoldToEdit.cardHoldDelay + HoldToEdit.fillTime);
      expect(find.byKey(HoldToEdit.ringKey), findsNothing);
      await finger.up();
      await tester.pumpAndSettle();

      expect(parent.isUnlocked, isFalse);
    },
  );
}
