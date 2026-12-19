import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_groups_section.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

import '../../../../helpers/test_app.dart';
import '../fake_buddy_group_repository.dart';

/// Making a group from the buddy page (issue #5814): a failed write says so
/// instead of failing silently.
void main() {
  Future<BuddyGroup?> create(
    WidgetTester tester,
    FakeBuddyGroupRepository repository,
  ) async {
    BuddyGroup? result;
    await tester.pumpWidget(
      testApp(
        overrides: [
          buddyGroupRepositoryProvider.overrideWithValue(repository),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
        ],
        child: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () async =>
                  result = await createBuddyGroupOrTell(context, ref, 'Club'),
              child: const Text('make'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('make'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('makes the group for the active profile', (tester) async {
    final repository = FakeBuddyGroupRepository();
    final created = await create(tester, repository);
    expect(created?.name, 'Club');
    expect(created?.diverId, 'd1');
    expect(repository.all, hasLength(1));
  });

  testWidgets('a failed write says so and makes nothing', (tester) async {
    final repository = FakeBuddyGroupRepository()..failWrites = true;
    final created = await create(tester, repository);
    expect(tester.takeException(), isNull);
    expect(created, isNull);
    expect(find.text("Couldn't save the group"), findsOneWidget);
  });
}
