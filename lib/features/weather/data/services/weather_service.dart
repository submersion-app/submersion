import 'dart:convert';
import 'dart:developer' as developer;

import 'package:http/http.dart' as http;

import 'package:submersion/features/weather/data/services/weather_mapper.dart';
import 'package:submersion/features/weather/domain/entities/weather_data.dart';

/// HTTP client for the Open-Meteo Historical Weather API.
///
/// Returns [WeatherData] on success, null on any failure (network, API error,
/// malformed response). Callers should handle null gracefully.
class WeatherService {
  final http.Client _client;

  static const _baseUrl = 'archive-api.open-meteo.com';
  static const _path = '/v1/archive';
  static const _hourlyParams =
      'temperature_2m,relative_humidity_2m,precipitation,'
      'cloud_cover,wind_speed_10m,wind_direction_10m,'
      'surface_pressure,weathercode';

  WeatherService({http.Client? client}) : _client = client ?? http.Client();

  /// Fetch historical weather for a given location and date.
  ///
  /// [date] and [entryTime] are wall-clock values at the site: the request
  /// asks for the coordinate's own timezone, so the day window and the hourly
  /// timestamps are both in local time there, and [entryTime] selects the
  /// closest hourly data point on its wall-clock fields.
  /// Returns null if the request fails or data is unavailable.
  Future<WeatherData?> fetchWeather({
    required double latitude,
    required double longitude,
    required DateTime date,
    required DateTime entryTime,
  }) async {
    final hourly = await fetchHourly(
      latitude: latitude,
      longitude: longitude,
      date: date,
    );
    if (hourly == null) return null;
    return mapHourly(hourly, entryTime: entryTime);
  }

  /// Fetch the raw hourly block for one site-local day.
  ///
  /// One response covers every dive made at that place on [date]; callers
  /// that serve several dives from it map each with [mapHourly] at its own
  /// entry time. Returns null if the request fails or data is unavailable.
  ///
  /// Completing [abortTrigger] cancels the request and closes its
  /// connection, so a caller that gives up on a stalled request leaves
  /// nothing in flight; an aborted fetch returns null like any failure.
  ///
  /// [onFailed] is called before a null that says nothing about the archive:
  /// the request never got there, or the server was busy or broken. Asking
  /// again may help, unlike for a day the archive has no data for.
  Future<Map<String, dynamic>?> fetchHourly({
    required double latitude,
    required double longitude,
    required DateTime date,
    Future<void>? abortTrigger,
    void Function()? onFailed,
  }) async {
    try {
      final dateStr =
          '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

      final uri = Uri.https(_baseUrl, _path, {
        'latitude': latitude.toString(),
        'longitude': longitude.toString(),
        'start_date': dateStr,
        'end_date': dateStr,
        'hourly': _hourlyParams,
        // Open-Meteo defaults to GMT. Every caller passes the site's wall
        // clock, so the day window and the hourly labels must be in the
        // coordinate's own timezone too (issue #3349).
        'timezone': 'auto',
      });

      final response = abortTrigger == null
          ? await _client.get(uri)
          : await http.Response.fromStream(
              await _client.send(
                http.AbortableRequest('GET', uri, abortTrigger: abortTrigger),
              ),
            );

      if (response.statusCode != 200) {
        developer.log(
          'Weather API error: ${response.statusCode}',
          name: 'WeatherService',
        );
        if (_isWorthRetrying(response.statusCode)) onFailed?.call();
        return null;
      }

      final json = jsonDecode(response.body) as Map<String, dynamic>;
      return json['hourly'] as Map<String, dynamic>?;
    } catch (e) {
      developer.log('Weather fetch failed: $e', name: 'WeatherService');
      onFailed?.call();
      return null;
    }
  }

  /// A timeout, a rate limit or a server error. Any other refusal is about
  /// the request itself, such as a date the archive does not reach.
  static bool _isWorthRetrying(int statusCode) =>
      statusCode == 408 || statusCode == 429 || statusCode >= 500;

  /// Map a block from [fetchHourly] to the sample nearest [entryTime].
  ///
  /// Returns null, and logs, if the block is malformed.
  WeatherData? mapHourly(
    Map<String, dynamic> hourly, {
    required DateTime entryTime,
  }) {
    try {
      return WeatherMapper.mapApiResponse(hourly, targetHour: entryTime);
    } catch (e) {
      developer.log('Weather mapping failed: $e', name: 'WeatherService');
      return null;
    }
  }
}
