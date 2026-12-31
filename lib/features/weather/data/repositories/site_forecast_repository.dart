import 'dart:developer' as developer;

import 'package:clock/clock.dart';
import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/reef/domain/services/reef_coordinate_key.dart';
import 'package:submersion/features/weather/data/repositories/forecast_cache_dao.dart';
import 'package:submersion/features/weather/data/services/forecast_parser.dart';
import 'package:submersion/features/weather/data/services/forecast_service.dart';
import 'package:submersion/features/weather/domain/entities/forecast_series.dart';
import 'package:submersion/features/weather/domain/services/site_water.dart';

/// A forecast and the instant it was fetched.
class ForecastReading<T> extends Equatable {
  final ForecastSeries<T> series;
  final DateTime fetchedAt;

  const ForecastReading({required this.series, required this.fetchedAt});

  @override
  List<Object?> get props => [series, fetchedAt];
}

/// What is known of a site's forecast at one moment.
class SiteForecastSnapshot extends Equatable {
  final ForecastReading<WeatherHour>? weather;

  final ForecastReading<SeaHour>? sea;

  /// Whether a request is still on its way.
  final bool refreshing;

  /// Whether the last request for the weather failed. [weather] is then an
  /// older forecast, or null.
  final bool weatherFailed;
  final bool seaFailed;

  const SiteForecastSnapshot({
    this.weather,
    this.sea,
    this.refreshing = false,
    this.weatherFailed = false,
    this.seaFailed = false,
  });

  SiteForecastSnapshot copyWith({
    ForecastReading<WeatherHour>? weather,
    ForecastReading<SeaHour>? sea,
    bool? refreshing,
    bool? weatherFailed,
    bool? seaFailed,
  }) => SiteForecastSnapshot(
    weather: weather ?? this.weather,
    sea: sea ?? this.sea,
    refreshing: refreshing ?? this.refreshing,
    weatherFailed: weatherFailed ?? this.weatherFailed,
    seaFailed: seaFailed ?? this.seaFailed,
  );

  @override
  List<Object?> get props => [
    weather,
    sea,
    refreshing,
    weatherFailed,
    seaFailed,
  ];
}

/// A snapshot with what one request brought.
typedef _Update = SiteForecastSnapshot Function(SiteForecastSnapshot snapshot);

/// Serves site forecasts from this device first, asking for a new one once
/// the saved one is an hour old.
class SiteForecastRepository {
  SiteForecastRepository({
    required ForecastCacheDao cache,
    required ForecastService service,
  }) : _cache = cache,
       _service = service;

  /// How long a forecast is used without asking again.
  static const Duration freshFor = Duration(hours: 1);

  final ForecastCacheDao _cache;
  final ForecastService _service;

  /// The requests whose last answer was a failure. Kept across [watch] calls,
  /// so asking again does not make an old forecast look current meanwhile.
  final Set<({ForecastSource source, String place})> _failed = {};

  /// Forecasts the cache could not store, used in its place until one is, so
  /// a forecast on show is not lost the next time it is looked at.
  final Map<({ForecastSource source, String place}), ForecastReading<Object?>>
  _unsaved = {};

  /// The forecast for [location]: what is saved, then what a request brings
  /// when one is due. Ends once nothing more is on its way.
  ///
  /// The weather and the sea come from different servers, so each is given as
  /// it lands and a slow one does not hold back the other.
  ///
  /// Whether the weather is that over the water goes by [isOverWater]. Where
  /// only the sea's answer can tell, the first look shows the weather on land
  /// until that answer is in, then asks for the one over the water. The two
  /// are saved apart; the one on land stands in while there is no other.
  Stream<SiteForecastSnapshot> watch(
    GeoPoint location, {
    WaterType? waterType,
    bool enclosed = false,
  }) async* {
    bool overWater(ForecastReading<SeaHour>? sea) =>
        isOverWater(sea?.series, waterType, enclosed: enclosed);

    final sea = await _saved(ForecastSource.sea, location, parseSeaSeries);
    final startsOverWater = overWater(sea);
    final weatherSource = startsOverWater
        ? ForecastSource.weatherAtSea
        : ForecastSource.weather;
    final weather = await _saved(weatherSource, location, parseWeatherSeries);
    final standIn = weather == null && startsOverWater
        ? await _saved(ForecastSource.weather, location, parseWeatherSeries)
        : null;

    final weatherDue = _isDue(weather);
    final seaDue = _isDue(sea);
    var snapshot = SiteForecastSnapshot(
      weather: weather ?? standIn,
      sea: sea,
      refreshing: weatherDue || seaDue,
      weatherFailed:
          weatherDue && _failed.contains(_id(weatherSource, location)),
      seaFailed: seaDue && _failed.contains(_id(ForecastSource.sea, location)),
    );
    yield snapshot;

    final requests = [
      if (weatherDue) _newWeather(weatherSource, location),
      if (seaDue) _newSea(location),
    ];
    var left = requests.length;
    var foundWater = false;
    await for (final update in Stream.fromFutures(requests)) {
      left--;
      snapshot = update(snapshot);
      foundWater = !startsOverWater && overWater(snapshot.sea);
      snapshot = snapshot.copyWith(refreshing: left > 0 || foundWater);
      yield snapshot;
    }
    if (!foundWater) return;
    final update = await _newWeather(ForecastSource.weatherAtSea, location);
    yield update(snapshot).copyWith(refreshing: false);
  }

  Future<_Update> _newWeather(ForecastSource source, GeoPoint location) async {
    final reading = await _fetch(source, location, parseWeatherSeries);
    return (SiteForecastSnapshot snapshot) =>
        snapshot.copyWith(weather: reading, weatherFailed: reading == null);
  }

  Future<_Update> _newSea(GeoPoint location) async {
    final reading = await _fetch(ForecastSource.sea, location, parseSeaSeries);
    return (SiteForecastSnapshot snapshot) =>
        snapshot.copyWith(sea: reading, seaFailed: reading == null);
  }

  static ({ForecastSource source, String place}) _id(
    ForecastSource source,
    GeoPoint location,
  ) => (source: source, place: ReefCoordinateKey.format(location));

  /// A saved time ahead of the clock means the clock was set back. How old
  /// the forecast is cannot be told then, so it is due.
  static bool _isDue(ForecastReading<Object?>? saved) {
    if (saved == null) return true;
    final age = clock.now().difference(saved.fetchedAt);
    return age.isNegative || age >= freshFor;
  }

  /// The last forecast, or null when there is none that can be read. The
  /// cache is a convenience: one that throws is worked around, not reported.
  Future<ForecastReading<T>?> _saved<T>(
    ForecastSource source,
    GeoPoint location,
    ForecastSeries<T>? Function(String body) parse,
  ) async {
    final unsaved = _unsaved[_id(source, location)];
    if (unsaved != null) return unsaved as ForecastReading<T>;
    try {
      final row = await _cache.read(source, location);
      final series = row == null ? null : parse(row.body);
      if (row == null || series == null) return null;
      return ForecastReading(series: series, fetchedAt: row.fetchedAt);
    } catch (error, stack) {
      _logCacheError('read', error, stack);
      return null;
    }
  }

  /// A new forecast, saved for next time, or null when the request failed. An
  /// answer that cannot be read is a failure and is not saved, so it never
  /// replaces a good one.
  Future<ForecastReading<T>?> _fetch<T>(
    ForecastSource source,
    GeoPoint location,
    ForecastSeries<T>? Function(String body) parse,
  ) async {
    final body = await _service.fetch(source, location);
    final series = body == null ? null : parse(body);
    if (body == null || series == null) {
      _failed.add(_id(source, location));
      return null;
    }
    _failed.remove(_id(source, location));
    final reading = ForecastReading<T>(
      series: series,
      fetchedAt: clock.now().toUtc(),
    );
    try {
      await _cache.write(source, location, body);
      _unsaved.remove(_id(source, location));
    } catch (error, stack) {
      _unsaved[_id(source, location)] = reading;
      _logCacheError('write', error, stack);
    }
    return reading;
  }

  static void _logCacheError(String action, Object error, StackTrace stack) =>
      developer.log(
        'Could not $action the forecast cache',
        name: 'SiteForecastRepository',
        error: error,
        stackTrace: stack,
      );
}
