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
  labelKey: 'query_certifications_$key',
);

QueryField _date(String key, String column, {required String alias}) =>
    QueryField(
      key: key,
      aliases: [alias],
      type: FieldType.date,
      dateFrame: DateFrame.localInstant,
      sql: '{r}.$column',
      emptySql: '{r}.$column IS NULL',
      labelKey: 'query_certifications_$key',
    );

/// A buddy's certification row, as stored in `buddy_id`/`instructor_id`.
QueryRelation _buddy(String key, String column) => QueryRelation(
  key: key,
  target: QuerySubject.buddies,
  shape: RelationShape.fk,
  joinSql: '{to}.id = {from}.$column',
  isMany: false,
  labelKey: 'query_certifications_$key',
);

/// Every field and relation a certification query can name (#2365). The
/// certification list's query roots here; `buddies.certifications` reaches
/// it from dives. `agency` and `level` store built-in enum names or custom
/// ids (issue #690), which are valid values too.
final certificationQueryEntity = QueryEntity(
  subject: QuerySubject.certifications,
  table: 'certifications',
  diverScopeColumn: 'diver_id',
  // The certification search route's columns, the extra credentials' card
  // numbers included (issue #5734): a card that is also a CMAS brevet is
  // found by its CMAS number.
  textSearchSql: const [
    "search_fold({r}.name) LIKE ? ESCAPE '\\'",
    "search_fold({r}.agency) LIKE ? ESCAPE '\\'",
    "search_fold({r}.card_number) LIKE ? ESCAPE '\\'",
    'EXISTS (SELECT 1 FROM json_each(CASE WHEN '
        'json_valid({r}.credential_card_numbers) '
        'THEN {r}.credential_card_numbers END) '
        "WHERE search_fold(value) LIKE ? ESCAPE '\\')",
  ],
  fields: [
    _text('name', 'name'),
    QueryField(
      key: 'agency',
      type: FieldType.enumName,
      sql: '{r}.agency',
      emptySql: "({r}.agency IS NULL OR TRIM({r}.agency) = '')",
      labelKey: 'query_certifications_agency',
      enumValues: [for (final a in CertificationAgency.values) a.name],
      customValueSubject: QuerySubject.certificationAgencies,
    ),
    QueryField(
      key: 'level',
      type: FieldType.enumName,
      sql: '{r}.level',
      emptySql: "({r}.level IS NULL OR TRIM({r}.level) = '')",
      labelKey: 'query_certifications_level',
      enumValues: [for (final l in CertificationLevel.values) l.name],
      customValueSubject: QuerySubject.certificationLevels,
    ),
    _text('cardNumber', 'card_number'),
    _text('instructorName', 'instructor_name'),
    _text('instructorNumber', 'instructor_number'),
    _text('notes', 'notes'),
    _date('issueDate', 'issue_date', alias: 'issued'),
    _date('expiryDate', 'expiry_date', alias: 'expires'),
  ],
  relations: [
    _buddy('buddy', 'buddy_id'),
    _buddy('instructor', 'instructor_id'),
    // certifications.course_id is the truth since v288 (#2515).
    const QueryRelation(
      key: 'course',
      target: QuerySubject.courses,
      shape: RelationShape.fk,
      joinSql: '{to}.id = {from}.course_id',
      isMany: false,
      labelKey: 'query_certifications_course',
    ),
  ],
);
