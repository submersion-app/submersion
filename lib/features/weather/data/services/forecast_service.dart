import 'dart:developer' as developer;

import 'package:http/http.dart' as http;

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/reef/domain/services/reef_coordinate_key.dart';

/// Longest a forecast request may take before it counts as failed. Applied
/// to the whole exchange, so it also covers a body that stalls.
const Duration forecastRequestTimeout = Duration(seconds: 15);

const _weatherHours =
    'temperature_2m,wind_speed_10m,wind_gusts_10m,wind_direction_10m,'
    'weather_code,precipitation_probability';

/// What a site forecast is made from: one of the two kinds of weather, and
/// the sea, each from Open-Meteo. The name is stored with a saved forecast.
enum ForecastSource {
  /// The weather on land, which the service gives unless asked otherwise.
  weather('api.open-meteo.com', '/v1/forecast', {
    'hourly': _weatherHours,
    'wind_speed_unit': 'ms',
  }),

  /// The weather over the water. By the coast its wind is often stronger than
  /// on land, by 10 km/h or more at some sites.
  weatherAtSea('api.open-meteo.com', '/v1/forecast', {
    'hourly': _weatherHours,
    'wind_speed_unit': 'ms',
    'cell_selection': 'sea',
    // No correction of the temperature for height: over water the service
    // gets it wrong, by over 10 degrees at a mountain lake.
    'elevation': 'nan',
  }),
  sea('marine-api.open-meteo.com', '/v1/marine', {
    'hourly': 'wave_height,wave_period,sea_surface_temperature',
  });

  const ForecastSource(this._host, this._path, this._query);

  final String _host;
  final String _path;
  final Map<String, String> _query;
}

/// HTTP client for the Open-Meteo forecast and marine services.
///
/// Sends the rounded coordinates and nothing else about the site or diver.
class ForecastService {
  ForecastService({required http.Client client}) : _client = client;

  final http.Client _client;

  /// The response body for [point], or null on any failure.
  Future<String?> fetch(ForecastSource source, GeoPoint point) async {
    final place = ReefCoordinateKey.quantize(point);
    final uri = Uri.https(source._host, source._path, {
      'latitude': '${place.latitude}',
      'longitude': '${place.longitude}',
      ...source._query,
      // In UTC, and read on the site's clock here: a zone picked by the
      // service has no daylight saving time offshore, and is wrong for the
      // days after a clock change. The site's day may start on the date before
      // or after, and from the evening the forecast starts tomorrow, hence
      // more days than are shown.
      'past_days': '1',
      'forecast_days': '7',
      'timezone': 'GMT',
    });
    try {
      final response = await _client.get(uri).timeout(forecastRequestTimeout);
      if (response.statusCode == 200) return response.body;
      _log(source, 'status ${response.statusCode}');
    } on Exception catch (error) {
      _log(source, error);
    }
    return null;
  }

  static void _log(ForecastSource source, Object reason) => developer.log(
    'No ${source.name} forecast: $reason',
    name: 'ForecastService',
  );
}
