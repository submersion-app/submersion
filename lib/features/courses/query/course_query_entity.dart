import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/registry/query_entity.dart';
import 'package:submersion/core/query/registry/query_field.dart';
import 'package:submersion/core/query/registry/query_relation.dart';

QueryField _text(String key, String column) => QueryField(
  key: key,
  type: FieldType.text,
  sql: '{r}.$column',
  emptySql: "({r}.$column IS NULL OR TRIM({r}.$column) = '')",
  labelKey: 'query_courses_$key',
);

QueryField _date(String key, String column) => QueryField(
  key: key,
  type: FieldType.date,
  dateFrame: DateFrame.localInstant,
  sql: '{r}.$column',
  emptySql: '{r}.$column IS NULL',
  labelKey: 'query_courses_$key',
);

/// Every field and relation a course query can name (#2365). The course
/// list's query (and its status chips, as `completionDate:none`/`:any`)
/// roots here; dives reach it through `course`.
final courseQueryEntity = QueryEntity(
  subject: QuerySubject.courses,
  table: 'courses',
  diverScopeColumn: 'diver_id',
  textSearchSql: const [
    "search_fold({r}.name) LIKE ? ESCAPE '\\'",
    "search_fold({r}.location) LIKE ? ESCAPE '\\'",
  ],
  fields: [
    _text('name', 'name'),
    QueryField(
      key: 'agency',
      type: FieldType.enumName,
      sql: '{r}.agency',
      emptySql: "({r}.agency IS NULL OR TRIM({r}.agency) = '')",
      labelKey: 'query_courses_agency',
      enumValues: [for (final a in CertificationAgency.values) a.name],
      customValueSubject: QuerySubject.certificationAgencies,
    ),
    _date('startDate', 'start_date'),
    _date('completionDate', 'completion_date'),
    _text('location', 'location'),
    // Any instructor's name (issue #5728); a course with no entries yet, as
    // an older version wrote it, has only its single-instructor column.
    const QueryField(
      key: 'instructorName',
      type: FieldType.text,
      sql:
          'CASE WHEN EXISTS (SELECT 1 FROM course_instructors x '
          'WHERE x.course_id = {r}.id) '
          'THEN (SELECT group_concat(ci.name, char(10)) '
          'FROM course_instructors ci WHERE ci.course_id = {r}.id) '
          'ELSE {r}.instructor_name END',
      emptySql:
          "(CASE WHEN EXISTS (SELECT 1 FROM course_instructors x "
          "WHERE x.course_id = {r}.id) "
          "THEN NOT EXISTS (SELECT 1 FROM course_instructors ci "
          "WHERE ci.course_id = {r}.id AND TRIM(COALESCE(ci.name, '')) != '') "
          "ELSE ({r}.instructor_name IS NULL "
          "OR TRIM({r}.instructor_name) = '') END)",
      labelKey: 'query_courses_instructorName',
      // `=`, `!=` and `in` ask about each instructor, not the joined names.
      setMemberSql:
          'SELECT ci.name AS value FROM course_instructors ci '
          'WHERE ci.course_id = {r}.id AND ci.name IS NOT NULL '
          'UNION ALL SELECT {r}.instructor_name AS value '
          'WHERE {r}.instructor_name IS NOT NULL AND NOT EXISTS '
          '(SELECT 1 FROM course_instructors x WHERE x.course_id = {r}.id)',
      tables: ['course_instructors'],
    ),
    _text('notes', 'notes'),
  ],
  relations: const [
    // Any instructor linked to a buddy (issue #5728), or the single one of a
    // course with no entries yet.
    QueryRelation(
      key: 'instructor',
      target: QuerySubject.buddies,
      shape: RelationShape.junction,
      joinSql:
          '({to}.id IN (SELECT ci.buddy_id FROM course_instructors ci '
          'WHERE ci.course_id = {from}.id) '
          'OR ({to}.id = {from}.instructor_id AND NOT EXISTS '
          '(SELECT 1 FROM course_instructors x '
          'WHERE x.course_id = {from}.id)))',
      isMany: true,
      labelKey: 'query_courses_instructor',
      tables: ['course_instructors'],
    ),
    // certifications.course_id is the truth since v288 (#2515);
    // courses.certification_id is only a representative.
    QueryRelation(
      key: 'certification',
      target: QuerySubject.certifications,
      shape: RelationShape.child,
      joinSql: '{to}.course_id = {from}.id',
      isMany: true,
      labelKey: 'query_courses_certification',
    ),
    // A course's dives come from the dive_courses junction (#2515).
    QueryRelation(
      key: 'dives',
      target: QuerySubject.dives,
      shape: RelationShape.junction,
      joinSql:
          '{to}.id IN (SELECT j.dive_id FROM dive_courses j '
          'WHERE j.course_id = {from}.id)',
      isMany: true,
      labelKey: 'query_courses_dives',
      tables: ['dive_courses'],
    ),
  ],
);
