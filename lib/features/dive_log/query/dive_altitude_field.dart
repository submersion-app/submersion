import 'package:submersion/core/query/registry/query_field.dart';
import 'package:submersion/features/dive_log/data/sql/multi_cylinder_sac_sql.dart';

/// The dive's altitude in metres (issue #5783): its own, else its site's,
/// as `Dive.effectiveAltitude` reads it and the Altitude column shows it.
/// So a rule can add a dive type to every dive at a mountain lake, whether
/// the altitude was typed on the dive or only on the site. [labelKey] is
/// the entity's label key for the field.
QueryField diveAltitudeField(String labelKey) {
  final sql = diveEffectiveAltitudeSql('{r}');
  return QueryField(
    key: 'altitude',
    type: FieldType.number,
    dimension: FieldDimension.altitude,
    sql: sql,
    emptySql: '$sql IS NULL',
    labelKey: labelKey,
    tables: const ['dive_sites'],
  );
}
