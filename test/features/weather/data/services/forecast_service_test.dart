import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/weather/data/services/forecast_service.dart';

const _point = GeoPoint(12.083421, -68.283987);

void main() {
  Future<Uri> uriFor(ForecastSource source) async {
    late Uri asked;
    final service = ForecastService(
      client: MockClient((request) async {
        asked = request.url;
        return http.Response('body', 200);
      }),
    );
    expect(await service.fetch(source, _point), 'body');
    return asked;
  }

  test('asks the forecast service for the weather', () async {
    final uri = await uriFor(ForecastSource.weather);

    expect(uri.scheme, 'https');
    expect(uri.host, 'api.open-meteo.com');
    expect(uri.path, '/v1/forecast');
    expect(uri.queryParameters, {
      'latitude': '12.083',
      'longitude': '-68.284',
      'hourly':
          'temperature_2m,wind_speed_10m,wind_gusts_10m,wind_direction_10m,'
          'weather_code,precipitation_probability',
      'wind_speed_unit': 'ms',
      'past_days': '1',
      'forecast_days': '7',
      'timezone': 'GMT',
    });
  });

  test('asks for the weather over the water at a site in the sea', () async {
    final land = await uriFor(ForecastSource.weather);
    final sea = await uriFor(ForecastSource.weatherAtSea);

    expect((sea.host, sea.path), (land.host, land.path));
    expect(sea.queryParameters, {
      ...land.queryParameters,
      'cell_selection': 'sea',
      'elevation': 'nan',
    });
  });

  test('asks the marine service for the sea', () async {
    final uri = await uriFor(ForecastSource.sea);

    expect(uri.host, 'marine-api.open-meteo.com');
    expect(uri.path, '/v1/marine');
    expect(uri.queryParameters, {
      'latitude': '12.083',
      'longitude': '-68.284',
      'hourly': 'wave_height,wave_period,sea_surface_temperature',
      'past_days': '1',
      'forecast_days': '7',
      'timezone': 'GMT',
    });
  });

  test('a refusal and a lost connection each give null', () async {
    for (final answer in <Future<http.Response> Function()>[
      () async => http.Response('busy', 500),
      () async => throw http.ClientException('offline'),
    ]) {
      final service = ForecastService(client: MockClient((_) => answer()));
      expect(await service.fetch(ForecastSource.weather, _point), isNull);
    }
  });

  test('a silent server is given up on after 15 seconds', () {
    fakeAsync((async) {
      final service = ForecastService(
        client: MockClient((_) => Completer<http.Response>().future),
      );
      var done = false;
      String? body = 'unset';
      service.fetch(ForecastSource.weather, _point).then((value) {
        done = true;
        body = value;
      });

      async.elapse(const Duration(seconds: 14));
      expect(done, isFalse);
      async.elapse(const Duration(seconds: 1));
      expect(done, isTrue);
      expect(body, isNull);
    });
  });
}
