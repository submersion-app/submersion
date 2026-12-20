import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/features/buddies/presentation/editing/buddy_tags_sitting.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';

import '../../../../helpers/test_database.dart';

/// A buddy's tags held in the buddy page's sitting (issue #5814): Save
/// applies what the diver changed over what is stored then.
void main() {
  late AppDatabase db;
  final links = TagLinkRepository(TagScope.buddies);

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'd1', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO buddies (id, diver_id, name, created_at, updated_at) "
      "VALUES ('b1', 'd1', 'Maria', 0, 0)",
    );
    for (final (id, name) in [('t1', 'Instructor'), ('t2', 'Photographer')]) {
      await db.customStatement(
        'INSERT INTO tags (id, diver_id, name, created_at, updated_at, '
        "applies_to_buddies) VALUES ('$id', 'd1', '$name', 0, 0, 1)",
      );
    }
  });
  tearDown(tearDownTestDatabase);

  Future<Set<String>> stored() async => {
    for (final t in await links.getTagsFor('b1')) t.id,
  };

  test('a tag removed elsewhere meanwhile stays removed', () async {
    await links.replaceTags('b1', ['t1']);
    final loaded = await links.getTagsFor('b1');
    // Another device removes Instructor while the page is open.
    await links.replaceTags('b1', []);
    final photographer = Tag(
      id: 't2',
      name: 'Photographer',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final wrote = await writeBuddyTagsForSitting('b1', loaded, [
      ...loaded,
      photographer,
    ]);
    expect(wrote, isTrue);
    expect(await stored(), {'t2'});
  });

  test('a tag the diver removed goes, one added elsewhere stays', () async {
    await links.replaceTags('b1', ['t1']);
    final loaded = await links.getTagsFor('b1');
    await links.replaceTags('b1', ['t1', 't2']);
    final wrote = await writeBuddyTagsForSitting('b1', loaded, const []);
    expect(wrote, isTrue);
    expect(await stored(), {'t2'});
  });

  test('nothing changed writes nothing', () async {
    await links.replaceTags('b1', ['t1']);
    final loaded = await links.getTagsFor('b1');
    expect(await writeBuddyTagsForSitting('b1', loaded, loaded), isFalse);
    expect(await stored(), {'t1'});
  });
}
