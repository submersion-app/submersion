import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/weather/data/services/forecast_parser.dart';

String _weatherBody({
  List<String> times = const ['2026-12-21T17:00', '2026-12-21T18:00'],
  List<num?> temps = const [26.4, 25.9],
  List<num?> gusts = const [6.4, 6.1],
}) => jsonEncode({
  'utc_offset_seconds': -18000,
  'hourly': {
    'time': times,
    'temperature_2m': temps,
    'wind_speed_10m': [2.5, 3],
    'wind_gusts_10m': gusts,
    'wind_direction_10m': [45, 90],
    'weather_code': [0, 61],
    'precipitation_probability': [5, 40],
  },
});

void main() {
  group('parseWeatherSeries', () {
    test('reads units, and each hour as the instant it is', () {
      final series = parseWeatherSeries(_weatherBody())!;

      expect(series.hours, hasLength(2));
      final first = series.hours.first;
      // 17:00 on a clock five hours behind UTC.
      expect(first.time, DateTime.utc(2026, 12, 21, 22));
      expect(first.airTemp, 26.4);
      expect(first.windSpeed, 2.5);
      expect(first.windGust, 6.4);
      expect(first.windDirection, 45);
      expect(first.weatherCode, 0);
      expect(first.rainChance, 5);
      // A whole number arrives as an int and is still read.
      expect(series.hours.last.windSpeed, 3.0);
    });

    test('a null inside an array stays null and shifts nothing', () {
      final series = parseWeatherSeries(_weatherBody(temps: [null, 25.9]))!;

      expect(series.hours.first.airTemp, isNull);
      expect(series.hours.last.airTemp, 25.9);
    });

    test('an array shorter than time reads as null past its end', () {
      final series = parseWeatherSeries(_weatherBody(gusts: [6.4]))!;

      expect(series.hours.first.windGust, 6.4);
      expect(series.hours.last.windGust, isNull);
      expect(series.hours.last.windSpeed, 3.0);
    });

    test('an hour with an unreadable time is left out', () {
      final series = parseWeatherSeries(
        _weatherBody(times: ['soon', '2026-12-21T18:00']),
      )!;

      expect(series.hours.single.time, DateTime.utc(2026, 12, 21, 23));
      expect(series.hours.single.airTemp, 25.9);
    });

    final unusable = {
      'not JSON': 'oops',
      'an HTML page': '<html><body>Sign in to Wi-Fi</body></html>',
      'a JSON list': '[]',
      'a missing hourly block': '{"utc_offset_seconds":0}',
      'an error body': '{"error":true,"reason":"Out of range"}',
      'no hours': '{"utc_offset_seconds":0,"hourly":{"time":[]}}',
      'a missing offset': '{"hourly":{"time":["2026-12-21T17:00"]}}',
      'no value in any hour':
          '{"utc_offset_seconds":0,"hourly":{"time":["2026-12-21T17:00"]}}',
    };
    for (final MapEntry(key: name, value: body) in unusable.entries) {
      test('$name gives null', () {
        expect(parseWeatherSeries(body), isNull);
      });
    }
  });

  group('parseSeaSeries', () {
    String seaBody(List<num?> heights, List<num?> temps) => jsonEncode({
      'utc_offset_seconds': 3600,
      'hourly': {
        'time': ['2026-12-21T17:00', '2026-12-21T18:00'],
        'wave_height': heights,
        'wave_period': [null, null],
        'sea_surface_temperature': temps,
      },
    });

    test('reads the hours that carry a value and drops the empty ones', () {
      final series = parseSeaSeries(seaBody([0.7, null], [null, null]))!;

      expect(series.hours.single.time, DateTime.utc(2026, 12, 21, 16));
      expect(series.hours.single.waveHeight, 0.7);
      expect(series.hours.single.waterTemp, isNull);
    });

    test('an inland answer is a series with no hours', () {
      final series = parseSeaSeries(seaBody([null, null], [null, null]))!;

      expect(series.hours, isEmpty);
    });

    test('an answer that lacks a value asked for gives null', () {
      const columns = ['wave_height', 'wave_period', 'sea_surface_temperature'];
      for (final missing in columns) {
        final body = jsonDecode(seaBody([0.7, 0.8], [27, 27])) as Map;
        (body['hourly'] as Map).remove(missing);
        expect(parseSeaSeries(jsonEncode(body)), isNull, reason: missing);
      }
      expect(
        parseSeaSeries(
          '{"utc_offset_seconds":0,"hourly":{"time":["2026-12-21T17:00"]}}',
        ),
        isNull,
      );
    });

    test('an answer without a place for every hour gives null', () {
      const columns = ['wave_height', 'wave_period', 'sea_surface_temperature'];
      for (final column in columns) {
        for (final values in [
          <num?>[],
          [0.7],
          [0.7, 0.8, 0.9],
        ]) {
          final body = jsonDecode(seaBody([0.7, 0.8], [27, 27])) as Map;
          (body['hourly'] as Map)[column] = values;
          expect(
            parseSeaSeries(jsonEncode(body)),
            isNull,
            reason: '$column $values',
          );
        }
      }
    });

    test('an answer with no hours at all gives null', () {
      final body = jsonDecode(seaBody([], [])) as Map;
      final hourly = body['hourly'] as Map;
      hourly['time'] = <String>[];
      hourly['wave_period'] = <num?>[];

      expect(parseSeaSeries(jsonEncode(body)), isNull);
    });

    test('an HTML page and an error body each give null', () {
      expect(parseSeaSeries('<html></html>'), isNull);
      expect(parseSeaSeries('{"error":true}'), isNull);
    });
  });
}
