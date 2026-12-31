import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';

import '../../../../helpers/test_database.dart';
import '../../../media/data/repositories/species_photo_fixtures.dart';

/// Merging buddies keeps their groups and tags (issue #5814): memberships
/// and tag links on a merged-away buddy move to the survivor, a pair the
/// survivor already has is dropped, and the merge's undo restores every row
/// as it was.
void main() {
  late AppDatabase db;
  final repo = BuddyRepository();

  setUp(() async {
    db = await setUpTestDatabase();
    await insertTestDiver('A');
    await insertTestBuddy(id: 'keep', name: 'Alex', diverId: 'A');
    await insertTestBuddy(id: 'dup', name: 'Alex R', diverId: 'A');
    await insertTestBuddy(id: 'dup2', name: 'A. R.', diverId: 'A');
    for (final g in ['g1', 'g2']) {
      await db.customStatement(
        'INSERT INTO buddy_groups (id, diver_id, name, created_at, updated_at) '
        "VALUES ('$g', 'A', '$g', 0, 0)",
      );
    }
    for (final t in ['t1', 't2']) {
      await db.customStatement(
        'INSERT INTO tags (id, diver_id, name, created_at, updated_at, '
        "applies_to_buddies) VALUES ('$t', 'A', '$t', 0, 0, 1)",
      );
    }
  });
  tearDown(tearDownTestDatabase);

  Future<void> member(String id, String group, String buddy) =>
      db.customStatement(
        'INSERT INTO buddy_group_members (id, group_id, buddy_id, created_at) '
        "VALUES ('$id', '$group', '$buddy', 1)",
      );

  Future<void> tagLink(String id, String tag, String buddy) =>
      db.customStatement(
        'INSERT INTO buddy_tags (id, buddy_id, tag_id, created_at) '
        "VALUES ('$id', '$buddy', '$tag', 1)",
      );

  Future<Map<String, String>> rows(String table) async => {
    for (final r
        in await db.customSelect('SELECT id, buddy_id FROM $table').get())
      r.read<String>('id'): r.read<String>('buddy_id'),
  };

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

  Future<BuddyMergeResult> merge() async {
    final survivor = (await repo.getBuddyById('keep'))!;
    return (await repo.mergeBuddies(
      mergedBuddy: survivor,
      buddyIds: ['keep', 'dup', 'dup2'],
    ))!;
  }

  test(
    "merge moves a duplicate's memberships and tags to the survivor",
    () async {
      await member('m1', 'g1', 'dup');
      await tagLink('l1', 't1', 'dup2');

      await merge();

      expect(await rows('buddy_group_members'), {'m1': 'keep'});
      expect(await rows('buddy_tags'), {'l1': 'keep'});
    },
  );

  test('merge drops a duplicate membership and undo restores it', () async {
    await member('m0', 'g1', 'keep');
    await member('m1', 'g1', 'dup');
    await member('m2', 'g2', 'dup');
    await member('m3', 'g2', 'dup2');

    final result = await merge();

    expect(await rows('buddy_group_members'), {'m0': 'keep', 'm2': 'keep'});
    expect(await tombstones('buddyGroupMembers'), containsAll(['m1', 'm3']));

    await repo.undoMerge(result.snapshot!);

    expect(await rows('buddy_group_members'), {
      'm0': 'keep',
      'm1': 'dup',
      'm2': 'dup',
      'm3': 'dup2',
    });
    expect(
      await tombstones('buddyGroupMembers'),
      isNot(anyOf(contains('m1'), contains('m3'))),
    );
  });

  test('merge drops a duplicate tag link and undo restores it', () async {
    await tagLink('l0', 't1', 'keep');
    await tagLink('l1', 't1', 'dup');
    await tagLink('l2', 't2', 'dup2');

    final result = await merge();

    expect(await rows('buddy_tags'), {'l0': 'keep', 'l2': 'keep'});
    expect(await tombstones('buddyTags'), contains('l1'));

    await repo.undoMerge(result.snapshot!);

    final restored = await rows('buddy_tags');
    expect(restored, containsPair('l0', 'keep'));
    expect(restored, containsPair('l1', 'dup'));
    expect(restored.values.where((b) => b == 'dup2'), hasLength(1));
  });

  // A peer applies an incoming buddy_tags row with DoNothing on an id it
  // already holds, so a link moved back by rewriting its buddy_id would stay
  // on the survivor there. The undo re-links under a fresh id and tombstones
  // the moved row instead, which every peer applies.
  test('undo re-links a moved tag under a fresh id', () async {
    await tagLink('l2', 't2', 'dup2');

    final result = await merge();
    expect(await rows('buddy_tags'), {'l2': 'keep'});

    await repo.undoMerge(result.snapshot!);

    final restored = await rows('buddy_tags');
    expect(restored.keys, isNot(contains('l2')));
    expect(restored.values, ['dup2']);
    expect(await tombstones('buddyTags'), contains('l2'));
  });
}
