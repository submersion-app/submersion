import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/query/registry/query_field.dart';
import 'package:submersion/features/dive_sites/query/site_query_entity.dart'
    show dartWhitespaceSqlChars;

/// The members of the dive aliased `{r}`'s weather conditions (issue
/// #5578), one row each in a `value` column, read as the app's decoder reads
/// them: only a top-level JSON array, its text members trimmed as Dart's
/// `String.trim` trims and case folded, and only the names this build knows.
/// A value that is not valid JSON or not an array, a non-string member and a
/// newer peer's name all read as none, rather than failing or widening the
/// query. The array test sits inside the validity test because `json_type`
/// raises an error on malformed JSON.
final String _members =
    'SELECT value FROM (SELECT unicode_lower(TRIM(value, '
    '$dartWhitespaceSqlChars)) AS value FROM json_each('
    'CASE WHEN json_valid({r}.weather_conditions) THEN '
    "CASE WHEN json_type({r}.weather_conditions) = 'array' "
    "THEN {r}.weather_conditions END END) WHERE type = 'text') "
    'WHERE value IN ($_known)';

/// The names this build knows, as SQL string literals.
final String _known = [
  for (final v in WeatherCondition.values) "'${v.name.toLowerCase()}'",
].join(', ');

/// The dive query's `weatherConditions` field: `= fog` finds a dive whose
/// conditions hold fog, `in [haze, storm]` one holding either.
final QueryField diveWeatherConditionsQueryField = QueryField(
  key: 'weatherConditions',
  type: FieldType.enumName,
  sql: '{r}.weather_conditions',
  emptySql: 'NOT EXISTS ($_members)',
  setMemberSql: _members,
  labelKey: 'query_dives_weatherConditions',
  enumValues: [for (final v in WeatherCondition.values) v.name],
);
