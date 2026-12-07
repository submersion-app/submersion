import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/registry/query_entity.dart';
import 'package:submersion/core/query/registry/query_field.dart';
import 'package:submersion/core/query/registry/query_relation.dart';
import 'package:submersion/features/dive_log/data/sql/multi_cylinder_sac_sql.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/domain/services/safety_review_service.dart';

/// The dive's child tables, reachable only through a dive relation
/// (`tanks.o2 > 32`, `weights[amount >= 2]`, `customFields[key = k]`).

QueryField _num(
  String subject,
  String key,
  String sql, {
  FieldDimension dimension = FieldDimension.none,
  String? emptySql,
}) => QueryField(
  key: key,
  type: FieldType.number,
  dimension: dimension,
  sql: sql,
  emptySql: emptySql ?? '$sql IS NULL',
  labelKey: 'query_${subject}_$key',
);

QueryField _text(String subject, String key, String column) => QueryField(
  key: key,
  type: FieldType.text,
  sql: '{r}.$column',
  emptySql: "({r}.$column IS NULL OR TRIM({r}.$column) = '')",
  labelKey: 'query_${subject}_$key',
);

/// A cylinder's role as the app reads it: the stored name when this build
/// knows it, else back gas ([TankRole.fromName]'s fallback).
final _tankRoleSql =
    "(CASE WHEN {r}.tank_role IN "
    "(${TankRole.values.map((r) => "'${r.name}'").join(', ')}) "
    "THEN {r}.tank_role ELSE '${TankRole.backGas.name}' END)";

final tankQueryEntity = QueryEntity(
  subject: QuerySubject.tanks,
  table: 'dive_tanks',
  fields: [
    // A suit inflation bottle holds no breathing gas (issue #4243), so an O2
    // or He condition, the dive filter's O2 range among them, never matches
    // the dive on it. Its mix is still recorded, so `:none` reads the raw
    // column and does not match a dive for carrying one.
    _num(
      'tanks',
      'o2',
      "CASE WHEN ${breathingTankSql('{r}')} THEN {r}.o2_percent END",
      dimension: FieldDimension.percent,
      emptySql: '{r}.o2_percent IS NULL',
    ),
    _num(
      'tanks',
      'he',
      "CASE WHEN ${breathingTankSql('{r}')} THEN {r}.he_percent END",
      dimension: FieldDimension.percent,
      emptySql: '{r}.he_percent IS NULL',
    ),
    // What the cylinder was for (issue #5495), so `tanks[role = backGas and
    // o2 > 21]` finds a nitrox dive and not an air dive with a nitrox deco
    // bottle. Not limited to breathing gas: a suit inflation bottle's role is
    // a fact about the dive even though its gas is not breathed. An empty or
    // unknown role (a newer peer's) reads as back gas, as TankRole.fromName
    // and the tank configuration classifier read it, so a cylinder the dive
    // shows as back gas matches `role = backGas`. The role is never unset,
    // so `:none` and `:any` are not offered.
    QueryField(
      key: 'role',
      type: FieldType.enumName,
      sql: _tankRoleSql,
      emptySql: '0',
      labelKey: 'query_tanks_role',
      enumValues: [for (final role in TankRole.values) role.name],
      ops: const {QueryOp.eq, QueryOp.neq, QueryOp.inList},
    ),
    _num(
      'tanks',
      'startPressure',
      '{r}.start_pressure',
      dimension: FieldDimension.pressure,
    ),
    _num(
      'tanks',
      'endPressure',
      '{r}.end_pressure',
      dimension: FieldDimension.pressure,
    ),
    _num('tanks', 'volume', '{r}.volume', dimension: FieldDimension.volume),
    _text('tanks', 'name', 'tank_name'),
  ],
  relations: const [
    QueryRelation(
      key: 'cylinder',
      target: QuerySubject.equipment,
      shape: RelationShape.fk,
      joinSql: '{to}.id = {from}.equipment_id',
      isMany: false,
      labelKey: 'query_tanks_cylinder',
    ),
  ],
);

final weightQueryEntity = QueryEntity(
  subject: QuerySubject.weights,
  table: 'dive_weights',
  fields: [
    _num(
      'weights',
      'amount',
      '{r}.amount_kg',
      dimension: FieldDimension.weight,
    ),
    QueryField(
      key: 'type',
      type: FieldType.enumName,
      sql: '{r}.weight_type',
      emptySql: '{r}.weight_type IS NULL',
      labelKey: 'query_weights_type',
      enumValues: [for (final v in WeightType.values) v.name],
    ),
    _text('weights', 'notes', 'notes'),
    // The diver's own name for a weight, e.g. "Top pocket" (issue #956).
    _text('weights', 'label', 'label'),
  ],
);

final customFieldQueryEntity = QueryEntity(
  subject: QuerySubject.customFields,
  table: 'dive_custom_fields',
  fields: [
    _text('customFields', 'key', 'field_key'),
    _text('customFields', 'value', 'field_value'),
  ],
);

final sightingQueryEntity = QueryEntity(
  subject: QuerySubject.sightings,
  table: 'sightings',
  fields: [
    // Only an exact count is a number: a Seen or REEF-group sighting
    // (abundance not null) stores count 1, which must not match `= 1` or
    // fall short of `> 10` (issue #4337).
    _num(
      'sightings',
      'count',
      'CASE WHEN {r}.abundance IS NULL THEN {r}.count END',
      dimension: FieldDimension.count,
    ),
    _text('sightings', 'notes', 'notes'),
  ],
  relations: const [
    QueryRelation(
      key: 'species',
      target: QuerySubject.species,
      shape: RelationShape.fk,
      joinSql: '{to}.id = {from}.species_id',
      isMany: false,
      labelKey: 'query_sightings_species',
    ),
  ],
);

/// `file_type` is text rather than a closed enum: the row mapper accepts
/// both `instructor_signature` and `instructorSignature`, so a typed value
/// matches by contains rather than by one spelling.
final mediaQueryEntity = QueryEntity(
  subject: QuerySubject.media,
  table: 'media',
  fields: [
    _text('media', 'type', 'file_type'),
    _text('media', 'caption', 'caption'),
    const QueryField(
      key: 'favorite',
      type: FieldType.bool,
      sql: '{r}.is_favorite',
      emptySql: '0',
      labelKey: 'query_media_favorite',
    ),
  ],
);

/// A finding the diver still sees: not dismissed, and from the current
/// review engine (an older one is replaced when the dive is next reviewed).
/// The `findings` relation's target filter, written against `{to}`.
const kLiveFindingSql =
    '{to}.dismissed_at IS NULL '
    'AND {to}.engine_version >= ${SafetyReviewService.engineVersion}';

/// A dive's safety review findings, reached through the dive relation
/// `findings`, whose target filter hides every finding that is not live.
final findingQueryEntity = QueryEntity(
  subject: QuerySubject.findings,
  table: 'dive_safety_findings',
  fields: [
    QueryField(
      key: 'rule',
      type: FieldType.enumName,
      sql: '{r}.rule_id',
      emptySql: '{r}.rule_id IS NULL',
      labelKey: 'query_findings_rule',
      enumValues: [for (final r in SafetyRuleId.values) r.dbValue],
    ),
  ],
);
