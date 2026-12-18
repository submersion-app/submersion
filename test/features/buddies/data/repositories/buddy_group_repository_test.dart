import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_group_repository.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';

import '../../../../helpers/test_database.dart';

/// Buddy groups (issue #5814): CRUD, membership, and scoping to the profile
/// that owns the group.
void main() {
  late AppDatabase db;
  late BuddyGroupRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = BuddyGroupRepository();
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
    for (final (id, diver) in [
      ('b1', "'d1'"),
      ('b2', "'d1'"),
      ('shared', 'NULL'),
    ]) {
      await db.customStatement(
        "INSERT INTO buddies (id, diver_id, name, created_at, updated_at) "
        "VALUES ('$id', $diver, '$id', 0, 0)",
      );
    }
  });
  tearDown(tearDownTestDatabase);

  BuddyGroup draft(String name, {String diverId = 'd1', String? centerId}) =>
      BuddyGroup(
        id: '',
        diverId: diverId,
        name: name,
        diveCenterId: centerId,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );

  Future<List<String>> tombstones(String entityType) async => [
    for (final r
        in await db
            .customSelect(
              'SELECT record_id FROM deletion_log WHERE entity_type = ?',
              variables: [Variable<String>(entityType)],
            )
            .get())
      r.read<String>('record_id'),
  ];

  test('createGroup then getGroups returns it with no members', () async {
    final created = await repository.createGroup(
      draft('Ocean Divers staff', centerId: 'c1'),
    );
    expect(created.id, isNotEmpty);
    final groups = await repository.getGroups(diverId: 'd1');
    expect(groups.single.name, 'Ocean Divers staff');
    expect(groups.single.diveCenterId, 'c1');
    expect(groups.single.memberIds, isEmpty);
  });

  test('getGroups is alphabetical, folding case and accents', () async {
    await repository.createGroup(draft('zebra club'));
    await repository.createGroup(draft('Ábaco staff'));
    await repository.createGroup(draft('Blue crew'));
    final names = [
      for (final g in await repository.getGroups(diverId: 'd1')) g.name,
    ];
    expect(names, ['Ábaco staff', 'Blue crew', 'zebra club']);
  });

  test('updateGroup changes the name, centre and notes', () async {
    final g = await repository.createGroup(draft('Staff', centerId: 'c1'));
    await repository.updateGroup(
      g.copyWith(name: 'Crew', diveCenterId: null, notes: 'Tuesdays'),
    );
    final stored = (await repository.getGroup(g.id))!;
    expect(stored.name, 'Crew');
    expect(stored.diveCenterId, isNull);
    expect(stored.notes, 'Tuesdays');
  });

  test('setMembers adds and removes and tombstones removals', () async {
    final g = await repository.createGroup(draft('Staff'));
    await repository.setMembers(g.id, {'b1', 'b2'});
    expect((await repository.getGroup(g.id))!.memberIds.toSet(), {'b1', 'b2'});
    final before = await db
        .customSelect("SELECT id FROM buddy_group_members WHERE buddy_id='b2'")
        .getSingle();
    await repository.setMembers(g.id, {'b1'});
    expect((await repository.getGroup(g.id))!.memberIds, ['b1']);
    expect(
      await tombstones('buddyGroupMembers'),
      contains(before.read<String>('id')),
    );
  });

  test('add and remove one buddy', () async {
    final g = await repository.createGroup(draft('Staff'));
    await repository.addBuddyToGroup(g.id, 'b1');
    await repository.addBuddyToGroup(g.id, 'b1');
    expect((await repository.getGroup(g.id))!.memberIds, ['b1']);
    await repository.removeBuddyFromGroup(g.id, 'b1');
    expect((await repository.getGroup(g.id))!.memberIds, isEmpty);
  });

  test('deleteGroup removes members, buddies stay', () async {
    final g = await repository.createGroup(draft('Staff'));
    await repository.setMembers(g.id, {'b1'});
    await repository.deleteGroup(g.id);
    expect(await repository.getGroup(g.id), isNull);
    expect(await tombstones('buddyGroups'), contains(g.id));
    expect(await tombstones('buddyGroupMembers'), hasLength(1));
    final buddies = await db.customSelect('SELECT id FROM buddies').get();
    expect(buddies, hasLength(3));
  });

  test('deleting a centre leaves its group with no centre', () async {
    final g = await repository.createGroup(draft('Staff', centerId: 'c1'));
    await db.customStatement("DELETE FROM dive_centers WHERE id = 'c1'");
    expect((await repository.getGroup(g.id))!.diveCenterId, isNull);
  });

  test("groupsForBuddy returns only the active diver's groups for an ownerless "
      'buddy', () async {
    final mine = await repository.createGroup(draft('Mine'));
    final theirs = await repository.createGroup(draft('Theirs', diverId: 'd2'));
    await repository.addBuddyToGroup(mine.id, 'shared');
    await repository.addBuddyToGroup(theirs.id, 'shared');
    expect(
      [
        for (final g in await repository.groupsForBuddy(
          'shared',
          diverId: 'd1',
        ))
          g.name,
      ],
      ['Mine'],
    );
    expect(
      [
        for (final g in await repository.groupsForBuddy(
          'shared',
          diverId: 'd2',
        ))
          g.name,
      ],
      ['Theirs'],
    );
  });

  test(
    'groupsForCenter returns every group linking it, alphabetical',
    () async {
      await repository.createGroup(draft('Tuesday crew', centerId: 'c1'));
      await repository.createGroup(draft('Staff', centerId: 'c1'));
      await repository.createGroup(draft('Club'));
      await repository.createGroup(
        draft('Other profile', diverId: 'd2', centerId: 'c1'),
      );
      final names = [
        for (final g in await repository.groupsForCenter('c1', diverId: 'd1'))
          g.name,
      ];
      expect(names, ['Staff', 'Tuesday crew']);
    },
  );

  test('membershipByBuddy maps each buddy to its groups', () async {
    final a = await repository.createGroup(draft('A'));
    final b = await repository.createGroup(draft('B'));
    final other = await repository.createGroup(draft('C', diverId: 'd2'));
    await repository.setMembers(a.id, {'b1', 'b2'});
    await repository.setMembers(b.id, {'b1'});
    await repository.setMembers(other.id, {'b1'});
    final map = await repository.membershipByBuddy(diverId: 'd1');
    expect(map['b1'], {a.id, b.id});
    expect(map['b2'], {a.id});
  });

  // A page can hold a group or a buddy a sync has since deleted, with no
  // chip left to take it out; a save then goes through without it rather
  // than failing on the foreign key every time.
  test('adding to a group or a buddy that is gone is skipped', () async {
    final a = await repository.createGroup(draft('A'));
    await repository.deleteGroup(a.id);
    await repository.addBuddyToGroup(a.id, 'b1');
    await repository.setMembers(a.id, {'b1'});

    final b = await repository.createGroup(draft('B'));
    await repository.addBuddyToGroup(b.id, 'gone');
    await repository.setMembers(b.id, {'b1', 'gone'});
    final c = await repository.createGroup(
      draft('C').copyWith(memberIds: ['b2', 'gone']),
    );

    final rows = await db
        .customSelect('SELECT group_id, buddy_id FROM buddy_group_members')
        .get();
    expect(
      {
        for (final r in rows)
          (r.read<String>('group_id'), r.read<String>('buddy_id')),
      },
      {(b.id, 'b1'), (c.id, 'b2')},
    );
  });

  // One read for a whole group, so a shop of hundreds is not a query each.
  test('memberNames lists a group\'s members by name in one read', () async {
    final a = await repository.createGroup(draft('A'));
    await db.customStatement("UPDATE buddies SET name = 'Zoe' WHERE id = 'b1'");
    await db.customStatement(
      "UPDATE buddies SET name = 'adam' WHERE id = 'b2'",
    );
    // A suffix tells two buddies of one name apart (issue #5795).
    await db.customStatement(
      "UPDATE buddies SET name_suffix = 'Boat' WHERE id = 'b1'",
    );
    await repository.setMembers(a.id, {'b1', 'b2', 'shared'});
    expect(await repository.memberNames(a.id), [
      (id: 'b2', name: 'adam', nameSuffix: null),
      (id: 'shared', name: 'shared', nameSuffix: null),
      (id: 'b1', name: 'Zoe', nameSuffix: 'Boat'),
    ]);
    expect(await repository.memberNames('missing'), isEmpty);
  });

  test('deleteBuddy tombstones its memberships and tag links', () async {
    final g = await repository.createGroup(draft('Staff'));
    await repository.setMembers(g.id, {'b1'});
    final member = await db
        .customSelect('SELECT id FROM buddy_group_members')
        .getSingle();
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at, applies_to_buddies) "
      "VALUES ('t', 'Instructor', 0, 0, 1)",
    );
    await db.customStatement(
      'INSERT INTO buddy_tags (id, buddy_id, tag_id, created_at) '
      "VALUES ('l1', 'b1', 't', 0)",
    );
    await BuddyRepository().deleteBuddy('b1');
    expect(
      await tombstones('buddyGroupMembers'),
      contains(member.read<String>('id')),
    );
    expect(await tombstones('buddyTags'), contains('l1'));
  });

  test('bulk delete tombstones memberships and tag links too', () async {
    final g = await repository.createGroup(draft('Staff'));
    await repository.setMembers(g.id, {'b1', 'b2'});
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at, applies_to_buddies) "
      "VALUES ('t', 'Instructor', 0, 0, 1)",
    );
    await db.customStatement(
      'INSERT INTO buddy_tags (id, buddy_id, tag_id, created_at) '
      "VALUES ('l2', 'b2', 't', 0)",
    );
    await BuddyRepository().bulkDeleteBuddies(['b1', 'b2']);
    expect(await tombstones('buddyGroupMembers'), hasLength(2));
    expect(await tombstones('buddyTags'), contains('l2'));
  });

  test('updateGroup refuses a group that no longer exists', () async {
    final g = await repository.createGroup(draft('Staff'));
    await repository.deleteGroup(g.id);
    await expectLater(
      repository.updateGroup(g.copyWith(name: 'Crew')),
      throwsStateError,
    );
    expect(await repository.getGroup(g.id), isNull);
  });
}
