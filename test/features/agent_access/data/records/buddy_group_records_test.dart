import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';

import '../../../../helpers/test_database.dart';
import 'record_harness.dart';

/// Buddy groups read by an agent (issue #5814): a profile's own groups,
/// their members, and a buddy's groups and tags, never another profile's.
void main() {
  late AppDatabase db;
  late RecordHarness h;

  setUp(() async {
    db = await setUpTestDatabase();
    h = RecordHarness(db);
    await seedTwoDivers(db);
    await db.customStatement(
      'INSERT INTO buddies (id, diver_id, name, created_at, updated_at) '
      "VALUES ('maria', '$kDiverA', 'Maria', 0, 0), ('javier', '$kDiverA', "
      "'Javier', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO buddy_groups (id, diver_id, name, created_at, updated_at) '
      "VALUES ('mine', '$kDiverA', 'Staff', 0, 0), "
      "('theirs', '$kDiverB', 'Private', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO buddy_group_members (id, group_id, buddy_id, created_at) '
      "VALUES ('m1', 'mine', 'maria', 0), ('m2', 'mine', 'javier', 0), "
      "('m3', 'theirs', 'maria', 0)",
    );
    await db.customStatement(
      'INSERT INTO tags (id, diver_id, name, created_at, updated_at, '
      "applies_to_buddies) VALUES ('t1', '$kDiverA', 'Instructor', 0, 0, 1)",
    );
    await db.customStatement(
      'INSERT INTO buddy_tags (id, buddy_id, tag_id, created_at) '
      "VALUES ('l1', 'maria', 't1', 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  test("'buddy_groups' lists only the profile's own", () async {
    expect(await h.list('buddy_groups', diverId: kDiverA), ['mine']);
    expect(await h.list('buddy_groups', diverId: kDiverB), ['theirs']);
  });

  test('a group reads with its members', () async {
    final group = await h.one(
      'buddy_groups',
      'mine',
      diverId: kDiverA,
      include: ['members'],
    );
    expect(group!['name'], 'Staff');
    expect(
      {for (final m in (group['members'] as List).cast<Map>()) m['name']},
      {'Maria', 'Javier'},
    );
  });

  test("a group of another profile does not read", () async {
    expect(await h.one('buddy_groups', 'theirs', diverId: kDiverA), isNull);
  });

  test("a buddy's groups are the reading profile's, with its tags", () async {
    final buddy = await h.one(
      'buddies',
      'maria',
      diverId: kDiverA,
      include: ['groups', 'tags'],
    );
    expect(
      [for (final g in (buddy!['groups'] as List).cast<Map>()) g['id']],
      ['mine'],
    );
    expect(buddy['tags'], ['Instructor']);
  });
}
