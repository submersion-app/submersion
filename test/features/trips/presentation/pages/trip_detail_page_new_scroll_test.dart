import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/test_database.dart';
import 'trip_detail_page_new_harness.dart';

/// Scrolling a new trip's page on a phone stays where the diver scrolls it
/// (issue #5285): the Notes card, laid out open below the fold, does not
/// take the focus as the list first builds it and pull the page down to
/// itself.
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  Finder nameField() => find.byKey(const Key('trip-edit-name'));
  Finder notesField() => find.byKey(const Key('trip-edit-notes'));

  ScrollPosition pagePosition(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const Key('trip-prepare-overview')),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;

  bool hasFocus(WidgetTester tester, Finder field) {
    final focused = FocusManager.instance.primaryFocus?.context;
    final found = field.evaluate();
    if (focused == null || found.isEmpty) return false;
    var inside = false;
    focused.visitAncestorElements((element) {
      inside = element == found.single;
      return !inside;
    });
    return inside;
  }

  testWidgets('on an Android phone, Back closes the keyboard and scrolling '
      'down a new trip stays where it is scrolled, Notes unfocused', (
    tester,
  ) async {
    await pumpNewTripPage(tester, size: const Size(402, 874));
    expect(hasFocus(tester, nameField()), isTrue);
    // The keyboard the name field raises as the page opens, which leaves
    // the list too short to have built Notes yet.
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('trip-edit-notes'), skipOffstage: false),
      findsNothing,
      reason: 'Notes must start beyond what the list has built',
    );

    // Back closes the keyboard and takes the focus off the name field.
    await tester.binding.handlePopRoute();
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('trip-prepare-overview')), findsOneWidget);
    expect(hasFocus(tester, nameField()), isFalse);

    // The diver scrolls down a little at a time until Notes is built.
    const from = Offset(201, 600);
    for (var i = 0; i < 12 && notesField().evaluate().isEmpty; i++) {
      final before = pagePosition(tester).pixels;
      await tester.dragFrom(from, const Offset(0, -80));
      await tester.pumpAndSettle();
      // The page moves by the drag at most: it is not pulled on to Notes.
      expect(pagePosition(tester).pixels, lessThanOrEqualTo(before + 81));
    }
    expect(notesField(), findsOneWidget);
    expect(hasFocus(tester, notesField()), isFalse);
  });
}
