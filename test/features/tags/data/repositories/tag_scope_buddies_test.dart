import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';

import '../../../../helpers/test_database.dart';

/// Buddy tags (issue #5814): the `buddy_tags` junction through
/// TagLinkRepository, written as clockless children of the buddy.
void main() {
  setUp(() async {
    await setUpTestDatabase();
    final db = DatabaseService.instance.database;
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'Ana', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO buddies (id, diver_id, name, created_at, updated_at) '
      "VALUES ('b1', 'd1', 'Maria', 1, 1)",
    );
    await db.customStatement(
      'INSERT INTO tags (id, diver_id, name, created_at, updated_at, '
      'applies_to_buddies) VALUES '
      "('instructor', 'd1', 'Instructor', 0, 0, 1), "
      "('photo', 'd1', 'Photographer', 0, 0, 1)",
    );
  });
  tearDown(() async => tearDownTestDatabase());

  Future<int> count(String sql) async =>
      (await DatabaseService.instance.database.customSelect(sql).getSingle())
          .read<int>('n');

  test('the buddy scope stores its links in buddy_tags', () {
    expect(TagScope.buddies.table.junctionTable, 'buddy_tags');
    expect(TagScope.buddies.table.parentColumn, 'buddy_id');
    expect(TagScope.everywhere, contains(TagScope.buddies));
  });

  test('replaceTags sets the exact set and leaves the buddy alone', () async {
    final repository = TagLinkRepository(TagScope.buddies);
    await repository.replaceTags('b1', ['instructor', 'photo']);
    expect(
      {for (final t in await repository.getTagsFor('b1')) t.id},
      {'instructor', 'photo'},
    );
    await repository.replaceTags('b1', ['photo']);
    expect(
      [for (final t in await repository.getTagsFor('b1')) t.id],
      ['photo'],
    );
    expect(
      await count(
        "SELECT COUNT(*) AS n FROM deletion_log WHERE entity_type = 'buddyTags'",
      ),
      1,
    );
    expect(
      await count(
        "SELECT COUNT(*) AS n FROM sync_records WHERE entity_type = 'buddies'",
      ),
      0,
      reason: 'a link change never marks the buddy pending (#1769)',
    );
  });
}
