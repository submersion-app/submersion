import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_group_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_groups_sitting.dart';

import '../../../../helpers/test_database.dart';

/// A buddy's groups held in the buddy page's sitting (issue #5814): read
/// across profiles, so a write applies only what the sitting changed and
/// never touches another profile's group.
void main() {
  late AppDatabase db;
  final repository = BuddyGroupRepository();

  setUp(() async {
    db = await setUpTestDatabase();
    for (final id in ['d1', 'd2']) {
      await db.customStatement(
        "INSERT INTO divers (id, name, created_at, updated_at) "
        "VALUES ('$id', '$id', 0, 0)",
      );
    }
    await db.customStatement(
      "INSERT INTO buddies (id, diver_id, name, created_at, updated_at) "
      "VALUES ('b1', NULL, 'Maria', 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<BuddyGroup> group(String name, {String diverId = 'd1'}) =>
      repository.createGroup(
        BuddyGroup(
          id: '',
          diverId: diverId,
          name: name,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      );

  Future<Set<String>> groupsOf(String buddyId, String diverId) async => {
    for (final g in await repository.groupsForBuddy(buddyId, diverId: diverId))
      g.name,
  };

  test(
    'the sitting reads every group id holding the buddy, no names',
    () async {
      final mine = await group('Mine');
      final theirs = await group('Theirs', diverId: 'd2');
      await repository.addBuddyToGroup(mine.id, 'b1');
      await repository.addBuddyToGroup(theirs.id, 'b1');
      final read = await readBuddyGroupsForSitting('b1');
      expect({for (final g in read) g.id}, {mine.id, theirs.id});
      // Only ids: another profile's group name never enters the sitting.
      expect({for (final g in read) g.name}, {''});
    },
  );

  test('a write adds and removes only what the sitting changed', () async {
    final club = await group('Club');
    final staff = await group('Staff');
    final theirs = await group('Theirs', diverId: 'd2');
    await repository.addBuddyToGroup(club.id, 'b1');
    await repository.addBuddyToGroup(theirs.id, 'b1');
    final loaded = await readBuddyGroupsForSitting('b1');

    final changed = await writeBuddyGroupsForSitting('b1', loaded, [
      ...loaded.where((g) => g.id != club.id),
      staff,
    ]);

    expect(changed, isTrue);
    expect(await groupsOf('b1', 'd1'), {'Staff'});
    expect(await groupsOf('b1', 'd2'), {'Theirs'});
  });

  test('a membership a sync added meanwhile survives the save', () async {
    final club = await group('Club');
    final synced = await group('Synced');
    final loaded = await readBuddyGroupsForSitting('b1');
    await repository.addBuddyToGroup(synced.id, 'b1');

    await writeBuddyGroupsForSitting('b1', loaded, [club]);

    expect(await groupsOf('b1', 'd1'), {'Club', 'Synced'});
  });

  test('an unchanged sitting writes nothing', () async {
    final club = await group('Club');
    await repository.addBuddyToGroup(club.id, 'b1');
    final loaded = await readBuddyGroupsForSitting('b1');
    expect(await writeBuddyGroupsForSitting('b1', loaded, loaded), isFalse);
  });
}
