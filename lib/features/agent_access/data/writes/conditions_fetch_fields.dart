import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart' show setEquals;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase, Dive;
import 'package:submersion/features/agent_access/data/documents/document_dates.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart'
    show conditionsGapColumns;
import 'package:submersion/features/dive_log/domain/weather_conditions.dart';
import 'package:submersion/features/weather/domain/entities/weather_data.dart';

/// The dive fields, by document key, that fetched [weather] gives the dive
/// stored as [row], as `fetch_conditions` asks the planner to write them.
///
/// Without [refetch] it fills, as the app's fetch for selected dives does
/// ([DiveRepository.fillDiveConditions]): only empty columns are set, and the
/// source and fetch time are stamped only on a dive whose weather has no
/// source yet, so hand-entered weather is never relabelled as fetched, and a
/// stored weather code is named beside a filled sky so the planner keeps it
/// (`weatherEffects` would otherwise clear it). An empty map means the
/// archive had nothing for the dive's gaps.
///
/// With [refetch] it replaces, as the app does for a dive moved to another
/// site ([DiveRepository.replaceDiveConditions]): wind, direction, cloud,
/// precipitation, humidity and code are set to the fetch, a missing value
/// clearing the stored one; air temperature and surface pressure are only
/// filled, since they are often the dive computer's own readings; and the
/// source and fetch time are stamped. Null when the fetch holds none of the
/// replaced values, as the archive answers for its last days: that would
/// only clear the dive's weather.
///
/// The description is never written: it holds the diver's own words.
Map<String, Object?>? conditionsFetchFields(
  Dive row,
  WeatherData weather, {
  required bool refetch,
  required DateTime fetchedAt,
}) {
  final fetched = <String, Object?>{
    'wind_speed_m_s': weather.windSpeed,
    'wind_direction': weather.windDirection?.name,
    'cloud_cover': weather.cloudCover?.name,
    'precipitation': weather.precipitation?.name,
    'humidity_percent': weather.humidity,
    'weather_code': weather.weatherCode,
  };
  final stored = <String, Object?>{
    'wind_speed_m_s': row.windSpeed,
    'wind_direction': row.windDirection,
    'cloud_cover': row.cloudCover,
    'precipitation': row.precipitation,
    'humidity_percent': row.humidity,
    'weather_code': row.weatherCode,
    'air_temp_c': row.airTemp,
    'surface_pressure_bar': row.surfacePressure,
  };
  final fillOnly = <String, Object?>{
    'air_temp_c': weather.airTemp,
    'surface_pressure_bar': weather.surfacePressure,
  };
  final stamp = <String, Object?>{
    'weather_source': WeatherSource.openMeteo.name,
    'weather_fetched_at': instant(fetchedAt),
  };

  Map<String, Object?> filled(Map<String, Object?> incoming) => {
    for (final MapEntry(:key, :value) in incoming.entries)
      if (stored[key] == null && value != null) key: value,
  };

  // Fog and thunderstorm from the code, as the app's writers derive them
  // (issue #5578): named only when the set changes.
  final storedConditions = decodeWeatherConditions(row.weatherConditions);
  Map<String, Object?> conditions(Set<WeatherCondition> next) =>
      setEquals(next, storedConditions)
      ? const {}
      : {
          'weather_conditions': [
            for (final c in WeatherCondition.values)
              if (next.contains(c)) c.name,
          ],
        };

  if (refetch) {
    if (fetched.values.every((value) => value == null)) return null;
    // A replace swaps what the old code implied for what the new one does;
    // the diver's own picks stay.
    return {
      ...fetched,
      ...filled(fillOnly),
      ...stamp,
      ...conditions({
        ...storedConditions.difference(
          weatherConditionsForCode(row.weatherCode),
        ),
        ...weatherConditionsForCode(weather.weatherCode),
      }),
    };
  }
  final fields = filled({...fetched, ...fillOnly});
  if (fields.isEmpty) return const {};
  // A fill adds them only beside a code it writes, on a dive without a sky
  // of its own (a sky the diver set drops the code).
  if (fields.containsKey('weather_code') &&
      row.cloudCover == null &&
      row.precipitation == null) {
    fields.addAll(
      conditions({
        ...storedConditions,
        ...weatherConditionsForCode(weather.weatherCode),
      }),
    );
  }
  // A sky the planner sees change clears the code, as the editor's does; a
  // fill keeps the stored one, as the app's fill does, so it names it.
  final keepsCode =
      row.weatherCode != null &&
      (fields.containsKey('cloud_cover') ||
          fields.containsKey('precipitation'));
  return {
    ...fields,
    if (keepsCode) 'weather_code': row.weatherCode,
    if (row.weatherSource == null) ...stamp,
  };
}

/// Whether [row] has a weather column a fill could still set: one of
/// [conditionsGapColumns], the list the app's own fetch queries test, so the
/// agent's `complete` skip and the app's counts never disagree.
bool hasConditionsGap(AppDatabase db, Dive row) {
  final values = row.toColumns(false);
  return conditionsGapColumns(
    db.dives,
  ).any((column) => (values[column.name]! as Variable).value == null);
}
