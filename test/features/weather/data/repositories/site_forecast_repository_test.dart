import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/weather/data/repositories/forecast_cache_dao.dart';
import 'package:submersion/features/weather/data/repositories/site_forecast_repository.dart';
import 'package:submersion/features/weather/data/services/forecast_service.dart';

const _place = GeoPoint(12.083, -68.283);
const _elsewhere = GeoPoint(27.8, 34.3);
final _now = DateTime.utc(2026, 12, 21, 12);

String _weather(double temp) => jsonEncode({
  'utc_offset_seconds': 0,
  'hourly': {
    'time': ['2026-12-21T12:00'],
    'temperature_2m': [temp],
  },
});

String _sea(double? height) => jsonEncode({
  'utc_offset_seconds': 0,
  'hourly': {
    'time': ['2026-12-21T12:00'],
    'wave_height': [height],
  },
});

/// Answers each host in turn and counts what it was asked.
class _Hosts {
  Future<http.Response> Function() weather = () async =>
      http.Response(_weather(30), 200);
  Future<http.Response> Function() sea = () async =>
      http.Response(_sea(0.7), 200);
  final asked = <String>[];

  late final client = MockClient((request) {
    asked.add(request.url.host);
    return request.url.host.startsWith('marine') ? sea() : weather();
  });
}

Future<http.Response> _refused() async => http.Response('busy', 500);

/// A cache on a device whose storage is unusable.
class _BrokenCache implements ForecastCacheDao {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('disk');
}

void main() {
  late LocalCacheDatabase db;
  late ForecastCacheDao cache;
  late _Hosts hosts;

  setUp(() {
    db = LocalCacheDatabase(NativeDatabase.memory());
    cache = ForecastCacheDao(db);
    hosts = _Hosts();
  });
  tearDown(() => db.close());

  /// Saves [body] as fetched [age] before now.
  Future<void> save(
    ForecastSource source,
    String body, {
    required Duration age,
    GeoPoint at = _place,
  }) => withClock(
    Clock.fixed(_now.subtract(age)),
    () => cache.write(source, at, body),
  );

  Future<List<SiteForecastSnapshot>> watch({ForecastCacheDao? from}) =>
      withClock(
        Clock.fixed(_now),
        () => SiteForecastRepository(
          cache: from ?? cache,
          service: ForecastService(client: hosts.client),
        ).watch(_place).toList(),
      );

  double? temp(SiteForecastSnapshot snapshot) =>
      snapshot.weather?.series.hours.first.airTemp;

  test('nothing saved: refreshing, then the forecast', () async {
    final seen = await watch();

    expect(seen.first.weather, isNull);
    expect(seen.first.refreshing, isTrue);
    final last = seen.last;
    expect(last.refreshing, isFalse);
    expect(temp(last), 30);
    expect(last.weather?.fetchedAt, _now);
    expect(last.sea?.series.hours.single.waveHeight, 0.7);
    expect(last.weatherFailed, isFalse);
    expect(last.seaFailed, isFalse);
  });

  test('59 minutes old: shown, nothing sent', () async {
    const age = Duration(minutes: 59);
    await save(ForecastSource.weather, _weather(20), age: age);
    await save(ForecastSource.sea, _sea(1.1), age: age);

    final seen = await watch();

    expect(hosts.asked, isEmpty);
    expect(temp(seen.single), 20);
    expect(seen.single.refreshing, isFalse);
    expect(seen.single.weather?.fetchedAt, _now.subtract(age));
  });

  test('61 minutes old: shown while a new one is fetched', () async {
    const age = Duration(minutes: 61);
    await save(ForecastSource.weather, _weather(20), age: age);
    await save(ForecastSource.sea, _sea(1.1), age: age);

    final seen = await watch();

    expect(temp(seen.first), 20);
    expect(seen.first.refreshing, isTrue);
    expect(temp(seen.last), 30);
    expect(seen.last.refreshing, isFalse);
    // The new one is what the next visit starts from.
    expect(temp((await watch()).single), 30);
  });

  test('old and the fetch fails: the saved one stays', () async {
    const age = Duration(hours: 9);
    await save(ForecastSource.weather, _weather(20), age: age);
    hosts.weather = _refused;

    final last = (await watch()).last;

    expect(temp(last), 20);
    expect(last.weather?.fetchedAt, _now.subtract(age));
    expect(last.weatherFailed, isTrue);
    expect(last.refreshing, isFalse);
  });

  test('asking again after a failure says so until it is answered', () async {
    const age = Duration(hours: 9);
    await save(ForecastSource.weather, _weather(20), age: age);
    await save(ForecastSource.sea, _sea(1.1), age: age);
    hosts.weather = _refused;
    hosts.sea = _refused;
    final repository = SiteForecastRepository(
      cache: cache,
      service: ForecastService(client: hosts.client),
    );
    Future<List<SiteForecastSnapshot>> look(GeoPoint at) =>
        withClock(Clock.fixed(_now), () => repository.watch(at).toList());

    expect((await look(_place)).first.weatherFailed, isFalse);
    final again = (await look(_place)).first;
    expect(again.refreshing, isTrue);
    expect(again.weatherFailed, isTrue);
    expect(again.seaFailed, isTrue);
    expect((await look(_elsewhere)).first.weatherFailed, isFalse);

    hosts.weather = () async => http.Response(_weather(30), 200);
    hosts.sea = () async => http.Response(_sea(0.7), 200);
    final answered = (await look(_place)).last;
    expect(answered.weatherFailed, isFalse);
    expect(answered.seaFailed, isFalse);
    expect((await look(_place)).single.weatherFailed, isFalse);
  });

  test('nothing saved and the fetch fails: no forecast', () async {
    hosts.weather = _refused;

    final last = (await watch()).last;

    expect(last.weather, isNull);
    expect(last.weatherFailed, isTrue);
    expect(last.refreshing, isFalse);
  });

  test('the sea failing alone keeps the weather', () async {
    hosts.sea = _refused;

    final last = (await watch()).last;

    expect(temp(last), 30);
    expect(last.sea, isNull);
    expect(last.seaFailed, isTrue);
    expect(last.weatherFailed, isFalse);
  });

  test('the weather is shown while the sea is still on its way', () async {
    final sea = Completer<http.Response>();
    hosts.sea = () => sea.future;
    final seen = <SiteForecastSnapshot>[];

    final weatherSeen = Completer<void>();
    final repository = SiteForecastRepository(
      cache: cache,
      service: ForecastService(client: hosts.client),
    );
    final done = repository.watch(_place).forEach((s) {
      seen.add(s);
      if (s.weather != null && !weatherSeen.isCompleted) weatherSeen.complete();
    });
    await weatherSeen.future;

    expect(seen.last.refreshing, isTrue);
    expect(seen.last.sea, isNull);

    sea.complete(http.Response(_sea(0.7), 200));
    await done;
    expect(seen.last.sea, isNotNull);
    expect(seen.last.refreshing, isFalse);
  });

  test('a sign-in page is a failure and leaves the saved row alone', () async {
    await save(
      ForecastSource.weather,
      _weather(20),
      age: const Duration(hours: 2),
    );
    hosts.weather = () async =>
        http.Response('<html>Sign in to Wi-Fi</html>', 200);

    final last = (await watch()).last;

    expect(temp(last), 20);
    expect(last.weatherFailed, isTrue);
    expect(
      (await cache.read(ForecastSource.weather, _place))?.body,
      _weather(20),
    );
  });

  test('weather at sea and on land are saved apart', () async {
    final repository = SiteForecastRepository(
      cache: cache,
      service: ForecastService(client: hosts.client),
    );
    Future<SiteForecastSnapshot> look({required bool atSea}) => withClock(
      Clock.fixed(_now),
      () => repository.watch(_place, atSea: atSea).last,
    );
    expect(temp(await look(atSea: true)), 30);

    // Its water type changed to fresh: the other forecast is another place's.
    hosts.weather = () async => http.Response(_weather(24), 200);
    expect(temp(await look(atSea: false)), 24);
    expect(temp(await look(atSea: true)), 30);
  });

  test('at sea a failure to update is remembered', () async {
    hosts.weather = _refused;
    final repository = SiteForecastRepository(
      cache: cache,
      service: ForecastService(client: hosts.client),
    );
    Future<SiteForecastSnapshot> first() => withClock(
      Clock.fixed(_now),
      () async => (await repository.watch(_place, atSea: true).toList()).first,
    );

    expect((await first()).weatherFailed, isFalse);
    expect((await first()).weatherFailed, isTrue);
  });

  test('an unreadable saved row is fetched again', () async {
    await save(ForecastSource.weather, 'garbage', age: Duration.zero);

    final seen = await watch();

    expect(seen.first.weather, isNull);
    expect(temp(seen.last), 30);
  });

  test('an inland sea answer is kept, not a failure', () async {
    hosts.sea = () async => http.Response(_sea(null), 200);

    final last = (await watch()).last;
    expect(last.seaFailed, isFalse);
    expect(last.sea?.series.hours, isEmpty);

    hosts.asked.clear();
    await watch();
    expect(hosts.asked, isEmpty);
  });

  test('a fetch time in the future counts as old', () async {
    await save(
      ForecastSource.weather,
      _weather(20),
      age: const Duration(days: -3),
    );

    expect(temp((await watch()).last), 30);
  });

  test('writing deletes rows over seven days old, wherever', () async {
    await save(
      ForecastSource.weather,
      _weather(20),
      age: const Duration(days: 8),
      at: _elsewhere,
    );
    await save(
      ForecastSource.sea,
      _sea(1),
      age: const Duration(days: 6),
      at: _elsewhere,
    );

    await watch();

    expect(await cache.read(ForecastSource.weather, _elsewhere), isNull);
    expect(await cache.read(ForecastSource.sea, _elsewhere), isNotNull);
  });

  test('a forecast that could not be saved is kept until one is', () async {
    final repository = SiteForecastRepository(
      cache: _BrokenCache(),
      service: ForecastService(client: hosts.client),
    );
    Future<List<SiteForecastSnapshot>> look(Duration later) => withClock(
      Clock.fixed(_now.add(later)),
      () => repository.watch(_place).toList(),
    );
    await look(Duration.zero);
    hosts.asked.clear();

    // Within the hour it is used as a saved one would be.
    final soon = await look(const Duration(minutes: 10));
    expect(hosts.asked, isEmpty);
    expect(temp(soon.single), 30);
    expect(soon.single.weather?.fetchedAt, _now);
    expect(soon.single.sea, isNotNull);

    // Then, with no signal, it stays on show with the time it is from.
    hosts.weather = _refused;
    hosts.sea = _refused;
    final late = await look(const Duration(hours: 2));
    expect(temp(late.first), 30);
    expect(temp(late.last), 30);
    expect(late.last.weather?.fetchedAt, _now);
    expect(late.last.weatherFailed, isTrue);
  });

  test('a cache that throws still gives the fetched forecast', () async {
    final last = (await watch(from: _BrokenCache())).last;

    expect(temp(last), 30);
    expect(last.sea, isNotNull);
    expect(last.weatherFailed, isFalse);
  });
}
