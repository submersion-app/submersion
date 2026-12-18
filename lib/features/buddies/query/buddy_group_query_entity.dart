import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/registry/query_entity.dart';
import 'package:submersion/core/query/registry/query_field.dart';
import 'package:submersion/core/query/registry/query_relation.dart';

/// Every field and relation a buddy group query can name (issue #5814),
/// reached through `buddies.groups`. Scoped to the active diver, whose
/// groups alone it reads, on a hop too: a buddy every profile sees can sit
/// in another profile's private group, which must not match.
const buddyGroupQueryEntity = QueryEntity(
  subject: QuerySubject.buddyGroups,
  table: 'buddy_groups',
  diverScopeColumn: 'diver_id',
  scopesHopsToDiver: true,
  textSearchSql: ["search_fold({r}.name) LIKE ? ESCAPE '\\'"],
  fields: [
    QueryField(
      key: 'name',
      type: FieldType.text,
      sql: '{r}.name',
      emptySql: "({r}.name IS NULL OR TRIM({r}.name) = '')",
      labelKey: 'query_buddyGroups_name',
    ),
    QueryField(
      key: 'notes',
      type: FieldType.text,
      sql: '{r}.notes',
      emptySql: "({r}.notes IS NULL OR TRIM({r}.notes) = '')",
      labelKey: 'query_buddyGroups_notes',
    ),
    QueryField(
      key: 'memberCount',
      type: FieldType.number,
      dimension: FieldDimension.count,
      sql:
          '(SELECT COUNT(*) FROM buddy_group_members j '
          'WHERE j.group_id = {r}.id)',
      emptySql: '0',
      labelKey: 'query_buddyGroups_memberCount',
      tables: ['buddy_group_members'],
    ),
  ],
  relations: [
    QueryRelation(
      key: 'members',
      target: QuerySubject.buddies,
      shape: RelationShape.junction,
      joinSql:
          '{to}.id IN (SELECT j.buddy_id FROM buddy_group_members j '
          'WHERE j.group_id = {from}.id)',
      isMany: true,
      labelKey: 'query_buddyGroups_members',
      tables: ['buddy_group_members'],
    ),
  ],
);
