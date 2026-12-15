import 'package:drift/drift.dart' show Value;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart'
    show Dive, DivesCompanion;
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart'
    show weatherStamp;
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/weather_conditions.dart';

/// The weather columns of a dive an agent writes, by document key: what a
/// conditions fetch fills (`fetch_conditions`), and what a diver can enter
/// by hand in the editor. `air_temp_c` and `weather_description` are the
/// dive's own fields and are listed with them.
final Map<String, FieldCodec> weatherFields = {
  'wind_speed_m_s': const FieldCodec.number(min: 0, max: 200, nullable: true),
  'wind_direction': FieldCodec.enumName(
    CurrentDirection.values,
    nullable: true,
  ),
  'cloud_cover': FieldCodec.enumName(CloudCover.values, nullable: true),
  'precipitation': FieldCodec.enumName(Precipitation.values, nullable: true),
  // Fog, haze, storm, thunderstorm (#5578); an empty list clears them.
  'weather_conditions': FieldCodec.enumSet(WeatherCondition.values),
  'humidity_percent': const FieldCodec.number(min: 0, max: 100, nullable: true),
  // A WMO weather code, as the archive reports it.
  'weather_code': const FieldCodec.integer(min: 0, max: 99, nullable: true),
  'surface_pressure_bar': const FieldCodec.number(
    min: 0.2,
    max: 1.2,
    nullable: true,
  ),
  'weather_source': FieldCodec.enumName(WeatherSource.values, nullable: true),
  'weather_fetched_at': const FieldCodec.instant(nullable: true),
};

/// The weather fields an update of a dive also changes, as the editor changes
/// them (`weatherSkyEdited`, `weatherDescriptionEdited`), so an agent's edit
/// reads on the dive page as the diver's own would:
///
/// * a cloud cover, precipitation or weather conditions that change clear
///   the weather code,
///   since the dive page names the sky from the code before either of them;
/// * words in the description of fetched weather make the weather the
///   diver's own (source manual), since the dive page shows a stored
///   description only for weather that was not fetched.
///
/// [values] are the update's changed values and [document] the dive as
/// stored. A field the update names itself wins over these, so a fetch that
/// names the stored code keeps it. Returns a new map the caller may add to.
Map<String, Object?> weatherEffects(
  Map<String, Object?> values,
  Map<String, Object?> document,
) => {
  if ((values.containsKey('cloud_cover') ||
          values.containsKey('precipitation') ||
          values.containsKey('weather_conditions')) &&
      document['weather_code'] != null)
    'weather_code': null,
  if (values['weather_description'] != null &&
      document['weather_source'] == WeatherSource.openMeteo.name)
    'weather_source': WeatherSource.manual.name,
};

/// The values an update of the dive stored as [row] writes: [values] with
/// the [weatherEffects] the preview showed, read again from the row as it is
/// now. A field [values] names wins over an effect, as in the preview.
Map<String, Object?> withWeatherEffects(
  Map<String, Object?> values,
  Dive? row,
) => {
  ...weatherEffects(values, {
    'weather_code': row?.weatherCode,
    'weather_source': row?.weatherSource,
  }),
  ...values,
};

/// [dive], about to be created, with the [weatherFields] that the parsed
/// values [v] give it.
domain.Dive withCreatedWeather(domain.Dive dive, Map<String, Object?> v) =>
    dive.copyWith(
      windSpeed: v['wind_speed_m_s'] as double?,
      windDirection: _enum(CurrentDirection.values, v['wind_direction']),
      cloudCover: _enum(CloudCover.values, v['cloud_cover']),
      precipitation: _enum(Precipitation.values, v['precipitation']),
      weatherConditions: _conditions(v['weather_conditions']),
      humidity: v['humidity_percent'] as double?,
      weatherCode: v['weather_code'] as int?,
      surfacePressure: v['surface_pressure_bar'] as double?,
      weatherSource: _enum(WeatherSource.values, v['weather_source']),
      weatherFetchedAt: v['weather_fetched_at'] as DateTime?,
    );

/// [companion] with the [weatherFields] that the parsed update values [v]
/// name; a field left out of [v] stays absent.
DivesCompanion withUpdatedWeather(
  DivesCompanion companion,
  Map<String, Object?> v,
) {
  Value<T> field<T>(String key) =>
      v.containsKey(key) ? Value(v[key] as T) : const Value.absent();
  return companion.copyWith(
    windSpeed: field('wind_speed_m_s'),
    windDirection: field('wind_direction'),
    cloudCover: field('cloud_cover'),
    precipitation: field('precipitation'),
    weatherConditions: v.containsKey('weather_conditions')
        ? Value(encodeWeatherConditions(_conditions(v['weather_conditions'])))
        : const Value.absent(),
    humidity: field('humidity_percent'),
    weatherCode: field('weather_code'),
    surfacePressure: field('surface_pressure_bar'),
    weatherSource: field('weather_source'),
    // Unix seconds, where most columns hold milliseconds (issue #4119).
    weatherFetchedAt: v.containsKey('weather_fetched_at')
        ? Value(weatherStamp(v['weather_fetched_at'] as DateTime?))
        : const Value.absent(),
  );
}

T? _enum<T extends Enum>(List<T> values, Object? name) =>
    name == null ? null : values.byName(name as String);

/// The conditions a `weather_conditions` value names: the
/// [FieldCodec.enumSet] parse (names joined with commas) or the list the
/// update gave; none for null.
Set<WeatherCondition> _conditions(Object? value) => switch (value) {
  final String joined => parseWeatherConditionNames(joined.split(',')),
  final Iterable<Object?> names => parseWeatherConditionNames(
    names.whereType<String>(),
  ),
  _ => const {},
};
