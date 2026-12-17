import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_group_name_dialog.dart';

import '../../../../helpers/test_app.dart';

/// The name asked for when a group is made from the buddy page (issue
/// #5814): the dialog owns its text, so closing it leaves nothing used
/// after it is gone.
void main() {
  Future<String?> open(
    WidgetTester tester,
    Future<void> Function() act, {
    List<String> existingNames = const [],
  }) async {
    String? result;
    await tester.pumpWidget(
      testApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showBuddyGroupNameDialog(
              context,
              existingNames: existingNames,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await act();
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('Save returns the trimmed name and closes cleanly', (
    tester,
  ) async {
    final name = await open(tester, () async {
      await tester.enterText(find.byType(TextField), '  Thursday club ');
      await tester.tap(find.text('Save'));
    });
    expect(name, 'Thursday club');
    expect(tester.takeException(), isNull);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Cancel returns nothing', (tester) async {
    final name = await open(tester, () => tester.tap(find.text('Cancel')));
    expect(name, isNull);
  });

  testWidgets('a blank name returns nothing', (tester) async {
    final name = await open(tester, () async {
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.text('Save'));
    });
    expect(name, isNull);
  });

  testWidgets('the name stops at 100 characters', (tester) async {
    final name = await open(tester, () async {
      await tester.enterText(find.byType(TextField), 'a' * 150);
      await tester.tap(find.text('Save'));
    });
    expect(name, hasLength(100));
  });

  // The group page warns of a name another group has; so does this dialog,
  // case and accents folded the same way.
  testWidgets('a name another group has is flagged, not refused', (
    tester,
  ) async {
    final name = await open(tester, () async {
      await tester.enterText(find.byType(TextField), 'thursday CLUB');
      await tester.pump();
      expect(find.text('Another group has this name'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Friday club');
      await tester.pump();
      expect(find.text('Another group has this name'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Thursday club');
      await tester.tap(find.text('Save'));
    }, existingNames: ['Thursday Club']);
    expect(name, 'Thursday club');
  });
}
