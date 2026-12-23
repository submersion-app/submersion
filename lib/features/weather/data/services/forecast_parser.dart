import 'dart:convert';

import 'package:submersion/features/weather/domain/entities/forecast_series.dart';

/// Reads an Open-Meteo forecast response, or null when [body] is not one
/// that carries at least one hour of weather.
///
/// Null also covers a Wi-Fi sign-in page answering 200 in place of the
/// service, so a caller can trust any series it gets.
ForecastSeries<WeatherHour>? parseWeatherSeries(String body) {
  final series = _parse(
    body,
    (time, column) => WeatherHour(
      time: time,
      airTemp: column('temperature_2m'),
      windSpeed: column('wind_speed_10m'),
      windGust: column('wind_gusts_10m'),
      windDirection: column('wind_direction_10m'),
      weatherCode: column('weather_code')?.round(),
      rainChance: column('precipitation_probability'),
    ),
    (hour) => hour.isEmpty,
  );
  return series == null || series.hours.isEmpty ? null : series;
}

/// Reads an Open-Meteo marine response, or null when [body] is not one that
/// has a place for every value asked for, at every hour.
///
/// A point inland is answered with nulls throughout. That is a real answer,
/// so it reads as a series with no hours. One that lacks values altogether is
/// not: taken as real, it would replace a good forecast with an empty one, and
/// waves without a temperature mean a great lake.
ForecastSeries<SeaHour>? parseSeaSeries(String body) => _parse(
  body,
  (time, column) => SeaHour(
    time: time,
    waveHeight: column('wave_height'),
    wavePeriod: column('wave_period'),
    waterTemp: column('sea_surface_temperature'),
  ),
  (hour) => hour.isEmpty,
  required: const ['wave_height', 'wave_period', 'sea_surface_temperature'],
);

/// The response keeps one array per value, lined up with `time` by index, so
/// a missing value has to stay in its place rather than be skipped. Unless the
/// array of each of [required] has as many places as there are hours, and
/// there are any, it is no answer.
ForecastSeries<T>? _parse<T>(
  String body,
  T Function(DateTime time, double? Function(String name) column) build,
  bool Function(T hour) isEmpty, {
  List<String> required = const [],
}) {
  final Object? root;
  try {
    root = jsonDecode(body);
  } on FormatException {
    return null;
  }
  if (root is! Map) return null;
  final offset = root['utc_offset_seconds'];
  final hourly = root['hourly'];
  if (offset is! num || hourly is! Map) return null;
  // How far the labels' clock is ahead of UTC, the same for every hour.
  final ahead = Duration(seconds: offset.toInt());
  final times = hourly['time'];
  if (times is! List) return null;
  for (final name in required) {
    final values = hourly[name];
    if (times.isEmpty || values is! List || values.length != times.length) {
      return null;
    }
  }

  final hours = <T>[];
  for (final (index, label) in times.indexed) {
    // The label names no zone. The Z keeps its digits as they are; parsed as
    // device time, an hour that a clock change skips on the device would move.
    final time = label is String ? DateTime.tryParse('${label}Z') : null;
    if (time == null) continue;
    final hour = build(time.subtract(ahead), (name) {
      final values = hourly[name];
      if (values is! List || index >= values.length) return null;
      final value = values[index];
      return value is num ? value.toDouble() : null;
    });
    if (!isEmpty(hour)) hours.add(hour);
  }
  return ForecastSeries(hours: List.unmodifiable(hours));
}
