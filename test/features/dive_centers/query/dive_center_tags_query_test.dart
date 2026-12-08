import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/dive_centers/query/dive_center_query_entity.dart';
import 'package:submersion/features/query/app_query_registry.dart';
import 'package:submersion/features/query/data/query_id_set_runner.dart';

import '../../../helpers/test_database.dart';

/// A centre's tags are a query relation (issue #5286): the filter a tag
/// chip sets lists only the centres carrying that tag.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
  });
  tearDown(tearDownTestDatabase);

  test('tags in [Avoid] lists only the tagged centres', () async {
    for (final id in ['a', 'b', 'c']) {
      await db.customStatement(
        'INSERT INTO dive_centers (id, name, created_at, updated_at) '
        "VALUES ('$id', '$id', 0, 0)",
      );
    }
    await db.customStatement(
      'INSERT INTO tags (id, name, created_at, updated_at, '
      "applies_to_centers) VALUES ('avoid', 'Avoid', 0, 0, 1)",
    );
    for (final (link, center) in [('l1', 'a'), ('l2', 'c')]) {
      await db.customStatement(
        'INSERT INTO dive_center_tags (id, dive_center_id, tag_id, '
        "created_at) VALUES ('$link', '$center', 'avoid', 0)",
      );
    }
    final node = ConditionNode(
      FieldPath(const ['tags']),
      QueryOp.inList,
      ListValue([const RefValue('avoid', 'Avoid')]),
    );
    final ids = await QueryIdSetRunner(
      db,
    ).ids(compileQuery(node, diveCenterQueryEntity, appQueryRegistry));
    expect(ids, {'a', 'c'});
  });
}
