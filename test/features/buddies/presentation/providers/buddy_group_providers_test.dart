import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_group_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

import '../../../../helpers/test_database.dart';

/// The buddy group providers read the active profile's groups and refresh
/// when a group or member changes (issue #5814).
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    for (final id in ['d1', 'd2']) {
      await db.customStatement(
        "INSERT INTO divers (id, name, created_at, updated_at) "
        "VALUES ('$id', '$id', 0, 0)",
      );
    }
    await db.customStatement(
      "INSERT INTO dive_centers (id, name, created_at, updated_at) "
      "VALUES ('c1', 'Ocean Divers', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO buddies (id, diver_id, name, created_at, updated_at) "
      "VALUES ('b1', 'd1', 'Maria', 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  ProviderContainer container({String? diverId = 'd1'}) {
    final c = ProviderContainer(
      overrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => diverId),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  BuddyGroup draft(String name, {String diverId = 'd1', String? center}) =>
      BuddyGroup(
        id: '',
        diverId: diverId,
        name: name,
        diveCenterId: center,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );

  test('buddyGroupsProvider lists only the active profile', () async {
    await BuddyGroupRepository().createGroup(draft('Mine'));
    await BuddyGroupRepository().createGroup(draft('Theirs', diverId: 'd2'));
    final groups = await container().read(buddyGroupsProvider.future);
    expect([for (final g in groups) g.name], ['Mine']);
  });

  test('no active profile means no groups', () async {
    await BuddyGroupRepository().createGroup(draft('Mine'));
    final groups = await container(
      diverId: null,
    ).read(buddyGroupsProvider.future);
    expect(groups, isEmpty);
  });

  test('membership and centre lookups follow the active profile', () async {
    final g = await BuddyGroupRepository().createGroup(
      draft('Staff', center: 'c1'),
    );
    await BuddyGroupRepository().setMembers(g.id, {'b1'});
    final c = container();
    expect(await c.read(buddyGroupMembershipProvider.future), {
      'b1': {g.id},
    });
    expect(
      [
        for (final x in await c.read(buddyGroupsForCenterProvider('c1').future))
          x.id,
      ],
      [g.id],
    );
    expect(
      [
        for (final x in await c.read(buddyGroupsForBuddyProvider('b1').future))
          x.id,
      ],
      [g.id],
    );
  });

  test('a new group refreshes the list', () async {
    final c = container();
    final sub = c.listen(buddyGroupsProvider, (_, _) {});
    addTearDown(sub.close);
    expect(await c.read(buddyGroupsProvider.future), isEmpty);
    await BuddyGroupRepository().createGroup(draft('Club'));
    await pumpEventQueue();
    expect(
      [for (final g in await c.read(buddyGroupsProvider.future)) g.name],
      ['Club'],
    );
  });
}
