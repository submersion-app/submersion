import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/site_detail_sections.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/weather/data/repositories/forecast_cache_dao.dart';
import 'package:submersion/features/weather/data/repositories/site_forecast_repository.dart';
import 'package:submersion/features/weather/data/services/forecast_service.dart';
import 'package:submersion/features/weather/presentation/providers/site_forecast_providers.dart';

import '../../../../helpers/mock_providers.dart';

const _site = (
  location: GeoPoint(12.083, -68.283),
  waterType: WaterType.salt,
  enclosed: false,
);

final _body = jsonEncode({
  'utc_offset_seconds': 0,
  'hourly': {
    'time': ['2026-12-21T12:00'],
    'temperature_2m': [26],
  },
});

/// Keeps rows in memory: a database's own timers do not run on a fake clock.
class _MemoryCache implements ForecastCacheDao {
  final _rows = <ForecastSource, ({String body, DateTime fetchedAt})>{};

  @override
  Future<({String body, DateTime fetchedAt})?> read(
    ForecastSource source,
    GeoPoint point,
  ) async => _rows[source];

  @override
  Future<void> write(ForecastSource source, GeoPoint point, String body) async {
    _rows[source] = (body: body, fetchedAt: clock.now().toUtc());
  }
}

/// Settings that start on the defaults, which show Weather, and hold the
/// diver's own once [land] is called.
class _LoadingSettings extends MockSettingsNotifier {
  final _loaded = Completer<void>();

  @override
  Future<void> get settingsLoaded => _loaded.future;

  void land({required bool showsWeather}) {
    state = AppSettings(
      siteDetailSections: [
        for (final section in SiteDetailSectionConfig.defaultSections)
          section.id == SiteDetailSectionId.weather
              ? section.copyWith(visible: showsWeather)
              : section,
      ],
    );
    _loaded.complete();
  }

  void fail() => _loaded.completeError(StateError('no database'));
}

/// Leaves the app and comes back to it.
void _leaveAndReturn() {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    WidgetsBinding.instance.handleAppLifecycleStateChanged(state);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Runs [body] with a container whose requests take a second. Those for
  /// the weather count; the sea is asked at the same moments.
  void run(
    void Function(FakeAsync async, ProviderContainer container, List<Uri> sent)
    body, {
    int status = 200,
    SettingsNotifier Function()? settings,
  }) {
    fakeAsync((async) {
      final sent = <Uri>[];
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => settings?.call() ?? MockSettingsNotifier(),
          ),
          siteForecastRepositoryProvider.overrideWithValue(
            SiteForecastRepository(
              cache: _MemoryCache(),
              service: ForecastService(
                client: MockClient((request) async {
                  if (!request.url.host.startsWith('marine')) {
                    sent.add(request.url);
                  }
                  await Future<void>.delayed(const Duration(seconds: 1));
                  return http.Response(_body, status);
                }),
              ),
            ),
          ),
        ],
      );
      body(async, container, sent);
      container.dispose();
    }, initialTime: DateTime.utc(2026, 12, 21, 12));
  }

  test('asks again soon after an hour while watched, not before', () {
    run((async, container, sent) {
      container.listen(siteForecastProvider(_site), (_, _) {});

      async.elapse(const Duration(minutes: 59));
      expect(sent, hasLength(1));
      async.elapse(const Duration(minutes: 12));
      expect(sent, hasLength(2));
    });
  });

  test('keeps the forecast on show while it rechecks', () {
    run((async, container, sent) {
      final missing = <AsyncValue<SiteForecastSnapshot>>[];
      container.listen(siteForecastProvider(_site), (_, next) {
        if (sent.isNotEmpty && next.value?.weather == null) missing.add(next);
      });
      async.elapse(const Duration(seconds: 5));
      missing.clear();

      async.elapse(const Duration(minutes: 90));

      expect(missing, isEmpty);
    });
  });

  test('covered by another page it asks nothing, and catches up after', () {
    run((async, container, sent) {
      final watcher = container.listen(siteForecastProvider(_site), (_, _) {});
      async.elapse(const Duration(seconds: 5));
      watcher.pause();
      async.elapse(const Duration(hours: 3));
      expect(sent, hasLength(1));

      watcher.resume();
      async.elapse(const Duration(seconds: 5));
      expect(sent, hasLength(2));

      async.elapse(const Duration(minutes: 71));
      expect(sent, hasLength(3));
    });
  });

  test('looks again on return from a sleep that stopped its timer', () {
    run((async, container, sent) {
      container.listen(siteForecastProvider(_site), (_, _) {});
      async.elapse(const Duration(seconds: 5));

      // The wall clock moves on overnight; no timer of the app's runs.
      final morning = clock.now().add(const Duration(hours: 10));
      withClock(Clock.fixed(morning), () {
        _leaveAndReturn();
        async.elapse(const Duration(seconds: 5));
      });

      expect(sent, hasLength(2));
      final snapshot = container.read(siteForecastProvider(_site)).value;
      expect(snapshot?.weather?.fetchedAt, morning.toUtc());
    });
  });

  test('a short trip out of the app asks nothing', () {
    // With nothing saved, every look sends a request.
    run(status: 500, (async, container, sent) {
      container.listen(siteForecastProvider(_site), (_, _) {});
      async.elapse(const Duration(minutes: 2));
      expect(sent, hasLength(1));

      _leaveAndReturn();
      async.elapse(const Duration(seconds: 5));

      expect(sent, hasLength(1));
    });
  });

  group('while the diver\'s settings are still loading', () {
    test('it asks nothing, then asks if they show Weather', () {
      // Made inside the fake clock, or its completion would never run there.
      late _LoadingSettings settings;
      run(settings: () => settings = _LoadingSettings(), (
        async,
        container,
        sent,
      ) {
        container.listen(siteForecastProvider(_site), (_, _) {});
        async.elapse(const Duration(seconds: 5));
        expect(sent, isEmpty);

        settings.land(showsWeather: true);
        async.elapse(const Duration(seconds: 5));

        expect(sent, hasLength(1));
        final snapshot = container.read(siteForecastProvider(_site)).value;
        expect(snapshot?.weather, isNotNull);
      });
    });

    test('it never asks if they hide Weather', () {
      late _LoadingSettings settings;
      run(settings: () => settings = _LoadingSettings(), (
        async,
        container,
        sent,
      ) {
        container.listen(siteForecastProvider(_site), (_, _) {});
        async.elapse(const Duration(seconds: 5));

        settings.land(showsWeather: false);
        async.elapse(const Duration(minutes: 30));

        expect(sent, isEmpty);
      });
    });

    test('it asks nothing and says so if they cannot be read', () {
      late _LoadingSettings settings;
      run(settings: () => settings = _LoadingSettings(), (
        async,
        container,
        sent,
      ) {
        container.listen(siteForecastProvider(_site), (_, _) {});
        async.elapse(const Duration(seconds: 5));

        settings.fail();
        async.elapse(const Duration(seconds: 5));

        expect(sent, isEmpty);
        final snapshot = container.read(siteForecastProvider(_site)).value;
        expect(snapshot?.weatherFailed, isTrue);
        expect(snapshot?.refreshing, isFalse);
      });
    });

    test('closed meanwhile, it asks nothing', () {
      late _LoadingSettings settings;
      run(settings: () => settings = _LoadingSettings(), (
        async,
        container,
        sent,
      ) {
        final watcher = container.listen(
          siteForecastProvider(_site),
          (_, _) {},
        );
        async.elapse(const Duration(seconds: 5));
        watcher.close();
        async.elapse(const Duration(seconds: 5));

        settings.land(showsWeather: true);
        async.elapse(const Duration(seconds: 5));

        expect(sent, isEmpty);
      });
    });
  });

  test('stops with the last watcher', () {
    run((async, container, sent) {
      final watcher = container.listen(siteForecastProvider(_site), (_, _) {});
      async.elapse(const Duration(minutes: 5));
      watcher.close();

      async.elapse(const Duration(hours: 5));
      _leaveAndReturn();
      async.elapse(const Duration(seconds: 5));

      expect(sent, hasLength(1));
      expect(async.pendingTimers, isEmpty);
    });
  });
}
