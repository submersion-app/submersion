import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// The buddy repository stores a name suffix trimmed, and a blank one as
/// null (issue #5795).
void main() {
  late AppDatabase db;
  late BuddyRepository repo;

  setUp(() async {
    db = await setUpTestDatabase();
    repo = BuddyRepository();
  });

  tearDown(() => tearDownTestDatabase());

  domain.Buddy buddy({String? suffix}) => domain.Buddy(
    id: '',
    name: 'Test Buddy',
    nameSuffix: suffix,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Future<String?> storedSuffix(String id) async => (await (db.select(
    db.buddies,
  )..where((t) => t.id.equals(id))).getSingle()).nameSuffix;

  test('create stores the suffix trimmed and reads it back', () async {
    final created = await repo.createBuddy(buddy(suffix: ' Egypt '));

    expect(await storedSuffix(created.id), 'Egypt');
    expect(created.nameSuffix, 'Egypt');
    expect((await repo.getBuddyById(created.id))!.nameSuffix, 'Egypt');
    expect((await repo.getBuddyById(created.id))!.name, 'Test Buddy');
  });

  test('update stores a blank suffix as null', () async {
    final created = await repo.createBuddy(buddy(suffix: 'Egypt'));

    await repo.updateBuddy(created.copyWith(nameSuffix: '  '));

    expect(await storedSuffix(created.id), isNull);
  });

  test('update keeps the suffix when another field changes', () async {
    final created = await repo.createBuddy(buddy(suffix: 'Egypt'));

    await repo.updateBuddy(created.copyWith(notes: 'Met in Dahab'));

    expect(await storedSuffix(created.id), 'Egypt');
  });

  test('a merge writes the merged suffix and undo restores both', () async {
    final a = await repo.createBuddy(buddy(suffix: 'Egypt'));
    final b = await repo.createBuddy(buddy(suffix: 'Mexico'));

    final result = await repo.mergeBuddies(
      mergedBuddy: a.copyWith(nameSuffix: 'Red Sea'),
      buddyIds: [a.id, b.id],
    );

    expect(await storedSuffix(a.id), 'Red Sea');
    await repo.undoMerge(result!.snapshot!);
    expect(await storedSuffix(a.id), 'Egypt');
    expect(await storedSuffix(b.id), 'Mexico');
  });

  test('searchBuddies finds a buddy by its suffix', () async {
    final eg = await repo.createBuddy(buddy(suffix: 'Egypt'));
    await repo.createBuddy(buddy(suffix: 'Mexico'));

    final found = await repo.searchBuddies('egypt');

    expect(found.map((b) => b.id), [eg.id]);
  });

  test('the with-dive-count search finds a buddy by its suffix', () async {
    final eg = await repo.createBuddy(buddy(suffix: 'Egypt'));
    await repo.createBuddy(buddy(suffix: 'Mexico'));

    final found = await repo.getAllBuddiesWithDiveCount(query: 'egy');

    expect(found.map((b) => b.buddy.id), [eg.id]);
  });
}
