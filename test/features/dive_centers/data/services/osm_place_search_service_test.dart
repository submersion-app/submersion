import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/core/services/geocoding/nominatim_host.dart';
import 'package:submersion/core/services/geocoding/nominatim_throttle.dart';
import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_centers/data/services/osm_place_search_service.dart';

class _CountingThrottle extends NominatimThrottle {
  _CountingThrottle() : super(minimumGap: Duration.zero);

  int waits = 0;

  @override
  Future<void> wait() {
    waits++;
    return super.wait();
  }
}

http.Response _answer(Object? json) => http.Response.bytes(
  utf8.encode(jsonEncode(json)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, Object?> _shop(String name) => {
  'lat': '1',
  'lon': '2',
  'category': 'shop',
  'type': 'scuba_diving',
  'name': name,
};

/// The OpenStreetMap search for a dive center's details (issue #4663).
void main() {
  late List<http.BaseRequest> requests;
  late _CountingThrottle throttle;

  setUp(() {
    requests = [];
    throttle = _CountingThrottle();
  });

  /// A service whose requests [answer] answers, each kept in [requests].
  OsmPlaceSearchService serviceOf(
    FutureOr<http.Response> Function(String query) answer,
  ) => OsmPlaceSearchService(
    client: MockClient((request) async {
      requests.add(request);
      return answer(request.url.queryParameters['q']!);
    }),
    throttle: throttle,
  );

  test('asks Nominatim for twenty places with contact tags', () async {
    await serviceOf(
      (_) => _answer([_shop('Pro Dive')]),
    ).search('Pro Dive, Cairns', languageCode: 'de');

    final request = requests.single;
    expect(request.method, 'GET');
    expect(request.url.scheme, 'https');
    expect(request.url.host, 'nominatim.openstreetmap.org');
    expect(request.url.path, '/search');
    expect(request.url.queryParameters, {
      'q': 'Pro Dive, Cairns',
      'format': 'jsonv2',
      'addressdetails': '1',
      'extratags': '1',
      'limit': '20',
      'accept-language': 'de',
    });
    expect(request.headers['User-Agent'], LocationService.userAgent);
    expect(LocationService.userAgent, 'Submersion Dive Log App');
  });

  test('reads names outside Latin and searches odd ones whole', () async {
    const name = 'Sun & Sea #1 伊豆';
    final result = await serviceOf(
      (_) => _answer([_shop(name)]),
    ).search(name, languageCode: 'en');

    expect(requests.single.url.queryParameters['q'], name);
    expect((result as OsmPlacesFound).places.single.name, name);
    expect(result.query, name);
  });

  test('nothing found is found with no places', () async {
    final result = await serviceOf(
      (_) => _answer([]),
    ).search('Nowhere', languageCode: 'en');

    expect((result as OsmPlacesFound).places, isEmpty);
    expect(requests, hasLength(1));
  });

  group('is a failure, never no matches:', () {
    for (final (what, answer) in <(String, http.Response Function())>[
      ('a refusal', () => http.Response('[]', 429)),
      ('a server error', () => http.Response('[]', 503)),
      ('an unreadable body', () => http.Response('<html>', 200)),
      ('bytes that are not text', () => http.Response.bytes([0xff], 200)),
      ('an answer that is not a list', () => _answer({'error': 'no'})),
      ('no connection', () => throw http.ClientException('offline')),
    ]) {
      test(what, () async {
        final result = await serviceOf((_) => answer()).search(
          'Pro Dive, Cairns',
          fallbackQuery: 'Pro Dive',
          languageCode: 'en',
        );

        expect(result, isA<OsmPlaceSearchFailed>());
        // A failure is not "found nothing", so the name alone is not tried.
        expect(requests, hasLength(1));
      });
    }

    test('no answer in ten seconds', () {
      fakeAsync((async) {
        // Its queue has to be born on the fake clock to be driven by it.
        throttle = _CountingThrottle();
        OsmPlaceSearch? result;
        serviceOf(
          (_) => Completer<http.Response>().future,
        ).search('Pro Dive', languageCode: 'en').then((r) => result = r);

        async.elapse(const Duration(seconds: 9));
        expect(result, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(result, isA<OsmPlaceSearchFailed>());
      });
    });
  });

  group('logs why it failed, never what was searched for:', () {
    for (final (what, reason, answer)
        in <(String, String, http.Response Function(Uri url))>[
          (
            'no connection',
            'no connection',
            (url) => throw http.ClientException('Failed host lookup', url),
          ),
          (
            'an unreadable body',
            'unreadable answer',
            (_) => http.Response('<html>Pro Dive, Cairns</html>', 200),
          ),
          ('a refusal', 'status 429', (_) => http.Response('Pro Dive', 429)),
        ]) {
      test(what, () async {
        final messages = <String>[];
        final logs = LoggerService.logStream.listen(
          (entry) => messages.add(entry.message),
        );
        addTearDown(logs.cancel);

        await OsmPlaceSearchService(
          client: MockClient((request) async => answer(request.url)),
          throttle: throttle,
        ).search('Pro Dive, Cairns', languageCode: 'en');
        await pumpEventQueue();

        expect(messages.single, contains(reason));
        expect(messages.single, isNot(matches('Pro|Cairns|https:')));
      });
    }
  });

  group('the fallback', () {
    test('is searched when the first finds nothing', () async {
      final result =
          await serviceOf(
            (query) => _answer([if (query == 'Pro Dive') _shop('Pro Dive')]),
          ).search(
            'Pro Dive, Cairns',
            fallbackQuery: 'Pro Dive',
            languageCode: 'en',
          );

      expect(requests.map((r) => r.url.queryParameters['q']), [
        'Pro Dive, Cairns',
        'Pro Dive',
      ]);
      expect((result as OsmPlacesFound).query, 'Pro Dive');
      expect(result.places, hasLength(1));
      expect(throttle.waits, 2);
    });

    test('is searched when the first finds only a road', () async {
      final result =
          await serviceOf(
            (query) => _answer([
              if (query == 'Pro Dive')
                _shop('Pro Dive')
              else
                {..._shop('Dive Road'), 'category': 'highway'},
            ]),
          ).search(
            'Pro Dive, Cairns',
            fallbackQuery: 'Pro Dive',
            languageCode: 'en',
          );

      expect((result as OsmPlacesFound).query, 'Pro Dive');
    });

    test('is not searched when the first finds something', () async {
      final result = await serviceOf((_) => _answer([_shop('A')])).search(
        'Pro Dive, Cairns',
        fallbackQuery: 'Pro Dive',
        languageCode: 'en',
      );

      expect(requests, hasLength(1));
      expect((result as OsmPlacesFound).query, 'Pro Dive, Cairns');
    });

    test('equal to the query is not searched again', () async {
      await serviceOf(
        (_) => _answer([]),
      ).search('Pro Dive', fallbackQuery: 'Pro Dive', languageCode: 'en');

      expect(requests, hasLength(1));
    });
  });

  group('the hosted settings', () {
    void host(String settings) {
      final shared = NominatimHost.current;
      addTearDown(() => NominatimHost.current = shared);
      NominatimHost.current = NominatimHost.hosted(
        createClient: () =>
            MockClient((_) async => http.Response(settings, 200)),
      );
    }

    test('move the search to another server', () async {
      host('{"nominatim":{"enabled":true,"baseUrl":"https://geo.example"}}');

      await serviceOf(
        (_) => _answer([]),
      ).search('Pro Dive, Cairns', languageCode: 'en');

      expect(requests.single.url.host, 'geo.example');
      expect(requests.single.url.queryParameters['q'], 'Pro Dive, Cairns');
    });

    test('switch the search off', () async {
      host('{"nominatim":{"enabled":false}}');

      final result = await serviceOf(
        (_) => _answer([]),
      ).search('Pro Dive', languageCode: 'en');

      expect(result, isA<OsmPlaceSearchFailed>());
      expect(requests, isEmpty);
      expect(throttle.waits, 0);
    });
  });

  test('without a throttle of its own it waits on the shared one', () async {
    final shared = LocationService.throttle;
    addTearDown(() => LocationService.throttle = shared);
    LocationService.throttle = throttle;

    await OsmPlaceSearchService(
      client: MockClient((_) async => _answer([])),
    ).search('Pro Dive', languageCode: 'en');

    expect(throttle.waits, 1);
  });
}
