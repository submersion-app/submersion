import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/query/registry/query_field.dart';

/// The members of the dive aliased `{r}`'s weather conditions (issue
/// #5578), one row each in a `value` column. A value that is not valid JSON
/// reads as none, as the app reads it, rather than failing the query.
const String _members =
    'SELECT value FROM json_each(CASE WHEN json_valid({r}.weather_conditions) '
    'THEN {r}.weather_conditions END)';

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
