import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Tag;
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_tag_filter.dart';
import 'package:submersion/features/buddies/query/buddy_query_entity.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/query/app_query_registry.dart';
import 'package:submersion/features/query/data/query_id_set_runner.dart';

import '../../../helpers/test_database.dart';

/// A buddy's groups and tags are query relations (issue #5814): the
/// Buddies filter can narrow to a group's members or a tag's buddies.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'd1', 0, 0), ('d2', 'd2', 0, 0)",
    );
    for (final id in ['a', 'b', 'c']) {
      await db.customStatement(
        'INSERT INTO buddies (id, diver_id, name, created_at, updated_at) '
        "VALUES ('$id', 'd1', '$id', 0, 0)",
      );
    }
  });
  tearDown(tearDownTestDatabase);

  Future<Set<String>> run(ConditionNode node) => QueryIdSetRunner(
    db,
  ).ids(compileQuery(node, buddyQueryEntity, appQueryRegistry));

  test('groups in [Staff] lists only its members', () async {
    await db.customStatement(
      'INSERT INTO buddy_groups (id, diver_id, name, created_at, updated_at) '
      "VALUES ('g1', 'd1', 'Staff', 0, 0)",
    );
    for (final (m, b) in [('m1', 'a'), ('m2', 'c')]) {
      await db.customStatement(
        'INSERT INTO buddy_group_members (id, group_id, buddy_id, '
        "created_at) VALUES ('$m', 'g1', '$b', 0)",
      );
    }
    final ids = await run(
      ConditionNode(
        FieldPath(const ['groups']),
        QueryOp.inList,
        ListValue([const RefValue('g1', 'Staff')]),
      ),
    );
    expect(ids, {'a', 'c'});
  });

  test('tags in [Instructor] lists only the tagged buddies', () async {
    await db.customStatement(
      'INSERT INTO tags (id, name, created_at, updated_at, '
      "applies_to_buddies) VALUES ('t1', 'Instructor', 0, 0, 1)",
    );
    await db.customStatement(
      'INSERT INTO buddy_tags (id, buddy_id, tag_id, created_at) '
      "VALUES ('l1', 'b', 't1', 0)",
    );
    final ids = await run(
      ConditionNode(
        FieldPath(const ['tags']),
        QueryOp.inList,
        ListValue([const RefValue('t1', 'Instructor')]),
      ),
    );
    expect(ids, {'b'});
  });

  test("a buddy's tag chip filters the list to that tag", () async {
    await db.customStatement(
      'INSERT INTO tags (id, name, created_at, updated_at, '
      "applies_to_buddies) VALUES ('t1', 'Instructor', 0, 0, 1)",
    );
    await db.customStatement(
      'INSERT INTO buddy_tags (id, buddy_id, tag_id, created_at) '
      "VALUES ('l1', 'c', 't1', 0)",
    );
    final tag = Tag(
      id: 't1',
      name: 'Instructor',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    expect(await run(buddyTagQuery(tag)), {'c'});
  });

  // A group is one profile's alone: another profile's group holding the
  // same buddy must not match "my groups named Staff".
  test("a hop into groups reads only the active diver's", () async {
    await db.customStatement(
      'INSERT INTO buddy_groups (id, diver_id, name, created_at, updated_at) '
      "VALUES ('mine', 'd1', 'Club', 0, 0), ('theirs', 'd2', 'Staff', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO buddy_group_members (id, group_id, buddy_id, created_at) '
      "VALUES ('m1', 'mine', 'a', 0), ('m2', 'theirs', 'b', 0)",
    );
    final ids = await QueryIdSetRunner(db).ids(
      compileQuery(
        ConditionNode(
          FieldPath(const ['groups', 'name']),
          QueryOp.contains,
          const StringValue('Staff'),
        ),
        buddyQueryEntity,
        appQueryRegistry,
        diverId: 'd1',
      ),
    );
    expect(ids, isEmpty);
  });

  test('buddy groups are a registered subject scoped to the diver', () {
    final entity = appQueryRegistry.entityFor(QuerySubject.buddyGroups);
    expect(entity.table, 'buddy_groups');
    expect(entity.diverScopeColumn, 'diver_id');
  });
}
