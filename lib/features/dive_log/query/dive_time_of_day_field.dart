import 'package:submersion/core/query/registry/query_field.dart';
import 'package:submersion/features/insights/data/time_of_day_sql.dart';
import 'package:submersion/features/insights/domain/time_of_day_bucket.dart';

/// The dive's time of day (issue #5623): dawn, morning, afternoon, dusk or
/// night by sunrise and sunset at its site, the Time Patterns chart's own
/// buckets, so a rule can mark the chart's night dives and an agent can find
/// them. [labelKey] is the entity's label key for the field.
QueryField diveTimeOfDayField(String labelKey) => QueryField(
  key: 'timeOfDay',
  type: FieldType.enumName,
  sql: diveTimeOfDaySql('{r}'),
  emptySql: "${diveTimeOfDaySql('{r}')} IS NULL",
  labelKey: labelKey,
  enumValues: [for (final bucket in TimeOfDayBucket.values) bucket.name],
  tables: kDiveTimeOfDayTables,
);
