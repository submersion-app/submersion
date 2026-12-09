import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';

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

/// `dives.weather_fetched_at` holds Unix seconds, where most columns hold
/// milliseconds (issue #4119).
int? weatherStamp(DateTime? fetchedAt) =>
    fetchedAt == null ? null : fetchedAt.millisecondsSinceEpoch ~/ 1000;
