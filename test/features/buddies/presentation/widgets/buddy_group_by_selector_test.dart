import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_group_by_selector.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// The Buddies sort sheet's "Group by" control (issue #5814).
void main() {
  testWidgets('offers none, buddy group and tag, and saves the choice', (
    tester,
  ) async {
    final settings = MockSettingsNotifier();
    await tester.pumpWidget(
      testApp(
        overrides: [settingsProvider.overrideWith((ref) => settings)],
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              builder: (_) => const BuddyGroupBySelector(),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Group by'), findsOneWidget);
    expect(find.text('None'), findsOneWidget);
    expect(find.text('Buddy group'), findsOneWidget);
    expect(find.text('Tag'), findsOneWidget);

    await tester.tap(find.text('Tag'));
    await tester.pumpAndSettle();

    expect(settings.state.listArrangements.buddyGroupBy, 'tag');
    expect(find.byType(BuddyGroupBySelector), findsNothing);
  });
}
