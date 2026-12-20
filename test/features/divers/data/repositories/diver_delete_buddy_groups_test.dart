import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';

import '../../../../helpers/test_database.dart';

/// Deleting a diver tombstones every buddy group membership the delete
/// removes (issue #5814): those of the diver's own groups, and those of the
/// diver's buddies in another profile's group, which the buddy's cascade
/// would otherwise drop without a word to other devices.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      "INSERT INTO divers (id, name, is_default, created_at, updated_at) "
      "VALUES ('keep', 'Keep', 1, 0, 0), ('gone', 'Gone', 0, 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO buddies (id, diver_id, name, created_at, updated_at) '
      "VALUES ('b-gone', 'gone', 'Maria', 0, 0), ('b-keep', 'keep', 'Sam', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO buddy_groups (id, diver_id, name, created_at, updated_at) '
      "VALUES ('g-gone', 'gone', 'Mine', 0, 0), "
      "('g-keep', 'keep', 'Theirs', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO buddy_group_members (id, group_id, buddy_id, created_at) '
      "VALUES ('m-own', 'g-gone', 'b-keep', 0), "
      "('m-cross', 'g-keep', 'b-gone', 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<List<String>> tombstones() async => [
    for (final r
        in await db
            .customSelect(
              "SELECT record_id FROM deletion_log "
              "WHERE entity_type = 'buddyGroupMembers'",
            )
            .get())
      r.read<String>('record_id'),
  ];

  test("the diver's groups and buddies' memberships are tombstoned", () async {
    await DiverRepository().deleteDiverWithReassignment('gone');
    expect(await tombstones(), containsAll(['m-own', 'm-cross']));
    final left = await db
        .customSelect('SELECT id FROM buddy_group_members')
        .get();
    expect(left, isEmpty);
  });

  test(
    "links of the diver's own tags on other buddies are tombstoned",
    () async {
      await db.customStatement(
        'INSERT INTO tags (id, diver_id, name, created_at, updated_at, '
        "applies_to_buddies) VALUES ('t-gone', 'gone', 'Avoid', 0, 0, 1)",
      );
      await db.customStatement(
        'INSERT INTO buddy_tags (id, buddy_id, tag_id, created_at) '
        "VALUES ('l-cross', 'b-keep', 't-gone', 0)",
      );
      await DiverRepository().deleteDiverWithReassignment('gone');
      final links = await db
          .customSelect(
            "SELECT record_id FROM deletion_log WHERE entity_type = 'buddyTags'",
          )
          .get();
      expect([for (final r in links) r.read<String>('record_id')], ['l-cross']);
    },
  );
}
