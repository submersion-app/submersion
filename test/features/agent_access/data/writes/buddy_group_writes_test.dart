import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';

/// Buddy groups and buddy tags written by an agent (issue #5814), as the
/// Manage groups page and the buddy page save them.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
    await db.customStatement(
      'INSERT INTO buddies (id, diver_id, name, created_at, updated_at) '
      "VALUES ('maria', '$kDiverA', 'Maria', 0, 0), "
      "('javier', '$kDiverA', 'Javier', 0, 0)",
    );
  });
  tearDown(() => tearDownTestDatabase());

  Future<String> created(Map<String, Object?> fields) async =>
      (await h.run([createOp('buddy_groups', fields)])).created.single.id;

  Map<String, Object?> link(
    String entity,
    String id,
    String relation, {
    List<String> add = const [],
    List<String> remove = const [],
  }) => {
    'op': 'update',
    'entity': entity,
    'id': id,
    'relations': {
      relation: {'add': add, 'remove': remove},
    },
  };

  Future<Set<String>> members(String groupId) async => {
    for (final r in await (db.select(
      db.buddyGroupMembers,
    )..where((m) => m.groupId.equals(groupId))).get())
      r.buddyId,
  };

  Future<Set<String>> buddyTags(String buddyId) async => {
    for (final r in await (db.select(
      db.buddyTags,
    )..where((l) => l.buddyId.equals(buddyId))).get())
      r.tagId,
  };

  Future<void> tag(String id, {required bool buddies}) => db.customStatement(
    'INSERT INTO tags (id, diver_id, name, created_at, updated_at, '
    "applies_to_buddies) VALUES ('$id', '$kDiverA', '$id', 0, 0, "
    '${buddies ? 1 : 0})',
  );

  test('a group is made, given members, renamed and deleted', () async {
    final id = await created({'name': 'Staff'});
    await h.run([
      link('buddy_groups', id, 'member_ids', add: ['maria', 'javier']),
    ]);
    expect(await members(id), {'maria', 'javier'});

    await h.run([
      link('buddy_groups', id, 'member_ids', remove: ['javier']),
    ]);
    expect(await members(id), {'maria'});

    await h.run([
      {
        'op': 'update',
        'entity': 'buddy_groups',
        'id': id,
        'fields': {'name': 'Crew'},
      },
    ]);
    final row = await (db.select(
      db.buddyGroups,
    )..where((g) => g.id.equals(id))).getSingle();
    expect(row.name, 'Crew');

    await h.run([
      {'op': 'delete', 'entity': 'buddy_groups', 'id': id},
    ]);
    expect(await members(id), isEmpty);
    expect(await db.select(db.buddies).get(), hasLength(2));
  });

  test('a buddy takes a buddy tag', () async {
    await tag('instructor', buddies: true);
    await h.run([
      link('buddies', 'maria', 'tags', add: ['instructor']),
    ]);
    expect(await buddyTags('maria'), {'instructor'});
  });

  test('a tag not used for buddies cannot link', () async {
    await tag('dives-only', buddies: false);
    final plan = await h.preview([
      link('buddies', 'maria', 'tags', add: ['dives-only']),
    ]);
    expect(plan.items.single.block!.reason, BlockReason.invalidValue);
    expect(plan.items.single.block!.detail, contains('dives-only'));
  });
}
