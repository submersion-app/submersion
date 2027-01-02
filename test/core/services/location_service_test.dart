import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
// `geocoding` declares its own app-facing `Geocoding`, which shadows the
// platform-interface class of the same name that fakes must extend.
import 'package:geocoding_platform_interface/geocoding_platform_interface.dart'
    as gpi;
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/geocoding/water_evidence.dart';
import 'package:submersion/core/services/geocoding/water_lookup.dart';
import 'package:submersion/core/services/geocoding/nominatim_host.dart';
import 'package:submersion/core/services/geocoding/nominatim_throttle.dart';
import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/core/services/geocoding/sea_area.dart';
import 'package:submersion/core/services/geocoding/sea_area_index.dart';
import 'package:submersion/core/services/geocoding/sea_area_service.dart';
import 'package:submersion/core/services/location_service.dart';

import '../../helpers/fake_nominatim.dart';
import '../../helpers/fake_hosts.dart';

/// A square sea area covering [size] degrees from its lower-left corner.
SeaArea _seaArea(String name, double lon, double lat, double size) => SeaArea(
  name: name,
  minLon: lon,
  minLat: lat,
  maxLon: lon + size,
  maxLat: lat + size,
  areaSquareDegrees: size * size,
  polygons: [
    SeaAreaPolygon(
      outer: SeaAreaRing(
        Float64List.fromList([
          lon,
          lat,
          lon + size,
          lat,
          lon + size,
          lat + size,
          lon,
          lat + size,
          lon,
          lat,
        ]),
      ),
    ),
  ],
);

/// A device at 47.03, 8.40 that may use its location.
class _FixedGeolocator extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async => Position(
    latitude: 47.027631,
    longitude: 8.400640,
    timestamp: DateTime.utc(2027),
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

void main() {
  // The code under test calls Nominatim; it answers as offline, as it
  // would on a device without a network.
  setUp(() {
    serveFakeHost('nominatim.openstreetmap.org');
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  final service = LocationService.instance;

  setUp(() {
    LocationService.throttle = NominatimThrottle(minimumGap: Duration.zero);
    addTearDown(() => LocationService.throttle = NominatimThrottle());
    // Every test states its own sea table. The default is an empty one, so
    // a test that says nothing about oceans exercises the online path and
    // never reaches for the 1.3 MB asset.
    SeaAreaService.setIndexForTesting(const SeaAreaIndex([]));
    addTearDown(SeaAreaService.resetCacheForTesting);
  });

  group('the hosted settings (#4663)', () {
    void host(String settings) {
      final shared = NominatimHost.current;
      addTearDown(() => NominatimHost.current = shared);
      NominatimHost.current = NominatimHost.hosted(
        createClient: () =>
            MockClient((_) async => http.Response(settings, 200)),
      );
    }

    test('move every lookup to another server', () async {
      host('{"nominatim":{"enabled":true,"baseUrl":"https://geo.example"}}');
      final server = FakeNominatim(
        bodyFor: (uri) => uri.path == '/search' ? '[]' : '{"address":{}}',
      );

      await server.run(() async {
        await service.reverseGeocode(47.0, 8.4, languageCode: 'en');
        await service.forwardGeocode('Tarifa');
      });

      // The address, the water it lies in, and the place name.
      expect(server.requestedUris, hasLength(3));
      expect(server.requestedUris.map((uri) => uri.host).toSet(), {
        'geo.example',
      });
      expect(server.lastUri.queryParameters['q'], 'Tarifa');
    });

    test('switch every lookup off, as a service out of reach', () async {
      host('{"nominatim":{"enabled":false}}');
      final server = FakeNominatim();

      final (place, found) = await server.run(
        () async => (
          await service.reverseGeocode(47.0, 8.4, languageCode: 'en'),
          await service.forwardGeocode('Tarifa'),
        ),
      );

      expect(place.networkFailed, isTrue);
      expect(found, isNull);
      expect(server.requestedUris, isEmpty);
    });
  });

  group('Nominatim URIs pin English results (#214)', () {
    test('reverse geocode URI carries the requested accept-language', () {
      final uri = LocationService.buildReverseGeocodeUri(
        36.0,
        -5.6,
        languageCode: 'fr',
      );
      expect(
        uri.queryParameters['accept-language'],
        'fr',
        reason:
            'without a pinned language Nominatim answers in the request '
            'locale, splitting statistics into Spain/Spanien/España rows',
      );
      expect(uri.queryParameters['lat'], '36.0');
      expect(uri.queryParameters['lon'], '-5.6');
    });

    test('the language code is query-encoded, never interpolated', () {
      // The code is synced user data; a stray separator must not become a
      // second query parameter.
      for (final uri in [
        LocationService.buildReverseGeocodeUri(
          36.0,
          -5.6,
          languageCode: 'en&foo=bar',
        ),
        LocationService.buildNaturalFeatureUri(
          36.0,
          -5.6,
          languageCode: 'en&foo=bar',
        ),
      ]) {
        expect(uri.queryParameters['accept-language'], 'en&foo=bar');
        expect(uri.queryParameters.containsKey('foo'), isFalse);
      }
    });

    test('forward geocode URI carries accept-language=en', () {
      final uri = LocationService.buildForwardGeocodeUri('Blue Hole');
      expect(uri.queryParameters['accept-language'], 'en');
      expect(uri.queryParameters['q'], 'Blue Hole');
    });
  });

  group('reverseGeocode web fallback', () {
    test('carries the country code, upper-cased (issue #4426)', () async {
      final server = FakeNominatim(
        body: jsonEncode(<String, dynamic>{
          'address': <String, dynamic>{'country': '대한민국', 'country_code': 'kr'},
        }),
      );

      final result = await server.run(
        () => service.reverseGeocode(33.22, 126.56, languageCode: 'ko'),
      );

      expect(result.country, '대한민국');
      expect(result.countryCode, 'KR');
    });

    test(
      'parses country, region and locality from a Nominatim response',
      () async {
        final server = FakeNominatim(
          body: jsonEncode(<String, dynamic>{
            'address': <String, dynamic>{
              'country': 'Spain',
              'state': 'Andalusia',
              'city': 'Tarifa',
            },
          }),
        );

        final result = await server.run(
          () => service.reverseGeocode(36.0143, -5.6044, languageCode: 'en'),
        );

        expect(result.country, 'Spain');
        expect(result.region, 'Andalusia');
        expect(result.locality, 'Tarifa');
      },
    );

    test(
      'drops a country-restating pseudo-region (Metropolitan France)',
      () async {
        final server = FakeNominatim(
          body: jsonEncode(<String, dynamic>{
            'address': <String, dynamic>{
              'country': 'France',
              'state': 'Metropolitan France',
              'city': 'Sanary-sur-Mer',
            },
          }),
        );

        final result = await server.run(
          () => service.reverseGeocode(43.12, 5.8, languageCode: 'en'),
        );

        expect(result.country, 'France');
        expect(
          result.region,
          isNull,
          reason: '"Metropolitan France" only restates the country',
        );
        expect(result.locality, 'Sanary-sur-Mer');
      },
    );

    test('drops a region that just repeats the country', () async {
      final server = FakeNominatim(
        body: jsonEncode(<String, dynamic>{
          'address': <String, dynamic>{
            'country': 'Singapore',
            'state': 'Singapore',
            'city': 'Singapore',
          },
        }),
      );

      final result = await server.run(
        () => service.reverseGeocode(1.29, 103.85, languageCode: 'en'),
      );

      expect(result.region, isNull);
    });

    test('a pseudo-region state falls through to a real province', () async {
      final server = FakeNominatim(
        body: jsonEncode(<String, dynamic>{
          'address': <String, dynamic>{
            'country': 'France',
            'state': 'Metropolitan France',
            'province': 'Provence-Alpes-Côte d\'Azur',
            'city': 'Sanary-sur-Mer',
          },
        }),
      );

      final result = await server.run(
        () => service.reverseGeocode(43.12, 5.8, languageCode: 'en'),
      );

      expect(result.region, 'Provence-Alpes-Côte d\'Azur');
    });

    test(
      'sends the English pin in both the URI and the request headers',
      () async {
        final server = FakeNominatim(
          body: jsonEncode(<String, dynamic>{
            'address': <String, dynamic>{'country': 'Spain'},
          }),
        );

        await server.run(
          () => service.reverseGeocode(36.0143, -5.6044, languageCode: 'en'),
        );

        expect(server.requestedUris, hasLength(2));
        expect(
          server.requestedUris.first.queryParameters['accept-language'],
          'en',
          reason: 'the request itself must carry the pin, not just the builder',
        );
        expect(
          server.lastHeaders['accept-language'],
          'en',
          reason:
              'Nominatim honours the Accept-Language header over the query '
              'parameter, so both have to say en (#214)',
        );
        expect(
          server.lastUri.host,
          'nominatim.openstreetmap.org',
          reason: 'the fake must have intercepted the real endpoint',
        );
      },
    );

    test('sends the requested language in the URI and the headers', () async {
      final server = FakeNominatim(
        body: jsonEncode(<String, dynamic>{
          'address': <String, dynamic>{'country': 'Schweiz'},
        }),
      );

      final result = await server.run(
        () => service.reverseGeocode(47.0276, 8.4006, languageCode: 'de'),
      );

      expect(result.country, 'Schweiz');
      expect(server.lastUri.queryParameters['accept-language'], 'de');
      expect(server.lastHeaders['accept-language'], 'de');
    });

    test('returns PlaceLookup.unavailable when the request throws', () async {
      final result = await HttpOverrides.runZoned(
        () => service.reverseGeocode(47.0, 8.4, languageCode: 'en'),
        createHttpClient: (_) => ThrowingHttpClient(),
      );

      expect(result.isEmpty, isTrue);
      expect(result.networkFailed, isTrue);
    });

    test('falls back from state to province for the region', () async {
      final server = FakeNominatim(
        body: jsonEncode(<String, dynamic>{
          'address': <String, dynamic>{
            'country': 'Canada',
            'province': 'Ontario',
            'town': 'Tobermory',
          },
        }),
      );

      final result = await server.run(
        () => service.reverseGeocode(45.2542, -81.6653, languageCode: 'en'),
      );

      expect(result.region, 'Ontario');
      expect(result.locality, 'Tobermory', reason: 'town backs up city');
    });

    test('falls back from province to region, and to village', () async {
      final server = FakeNominatim(
        body: jsonEncode(<String, dynamic>{
          'address': <String, dynamic>{
            'country': 'Egypt',
            'region': 'Red Sea',
            'village': 'Dahab',
          },
        }),
      );

      final result = await server.run(
        () => service.reverseGeocode(28.5091, 34.5136, languageCode: 'en'),
      );

      expect(result.country, 'Egypt');
      expect(result.region, 'Red Sea');
      expect(result.locality, 'Dahab');
    });

    test(
      'returns empty fields when the payload has no address block',
      () async {
        final server = FakeNominatim(
          body: jsonEncode(<String, dynamic>{'error': 'Unable to geocode'}),
        );

        final result = await server.run(
          () => service.reverseGeocode(0.0, 0.0, languageCode: 'en'),
        );

        expect(result.country, isNull);
        expect(result.region, isNull);
        expect(result.locality, isNull);
      },
    );

    test('reports the geocoder as unavailable on a non-200 response', () async {
      // Nominatim says "nothing here" with a 200 and an error body, so a
      // non-200 is the service itself: a rate limit or an outage, which must
      // not read as "no location details found" (and must not count as
      // unchanged in the bulk backfill).
      final server = FakeNominatim(
        statusCode: 503,
        body: 'Service Unavailable',
      );

      final result = await server.run(
        () => service.reverseGeocode(36.0143, -5.6044, languageCode: 'en'),
      );

      expect(result.isEmpty, isTrue);
      expect(result.networkFailed, isTrue);
    });

    test('a rate limit is reported the same way', () async {
      final server = FakeNominatim(statusCode: 429, body: 'Too Many Requests');

      final result = await server.run(
        () => service.reverseGeocode(36.0143, -5.6044, languageCode: 'en'),
      );

      expect(result.networkFailed, isTrue);
    });

    test('swallows malformed JSON instead of throwing', () async {
      final server = FakeNominatim(body: '<html>rate limited</html>');

      final result = await server.run(
        () => service.reverseGeocode(36.0143, -5.6044, languageCode: 'en'),
      );

      expect(result.country, isNull);
      expect(result.region, isNull);
      expect(result.locality, isNull);
      expect(
        result.addressUnknown,
        isTrue,
        reason: 'a broken answer is not "nothing here" (#4992)',
      );
    });

    test('an unable-to-geocode answer is a real, empty answer', () async {
      final server = FakeNominatim(
        body: jsonEncode({'error': 'Unable to geocode'}),
      );

      final result = await server.run(
        () => service.reverseGeocode(36.0143, -5.6044, languageCode: 'en'),
      );

      expect(result.isEmpty, isTrue);
      expect(result.addressUnknown, isFalse);
      expect(result.networkFailed, isFalse);
    });

    test('a request that stalls times out instead of hanging (#4992)', () {
      fakeAsync((async) {
        // Built inside the fake zone, so its timers run on the fake clock.
        LocationService.throttle = NominatimThrottle(minimumGap: Duration.zero);
        final server = FakeNominatim(
          body: jsonEncode({
            'address': {'country': 'Switzerland'},
          }),
          hangFor: (uri) => uri.queryParameters['layer'] != 'natural',
        );
        PlaceLookup? result;
        server
            .run(() => service.reverseGeocode(47.0, 8.4, languageCode: 'en'))
            .then((r) => result = r);

        async.elapse(
          LocationService.requestTimeout - const Duration(seconds: 1),
        );
        expect(result, isNull, reason: 'still waiting on the address');

        async.elapse(const Duration(seconds: 2));
        expect(result, isNotNull);
        expect(result!.addressUnknown, isTrue);
        expect(result!.country, isNull);
        expect(
          server.forcedCloseCount,
          1,
          reason: 'the stalled request is aborted, not left holding a socket',
        );
      });
    });

    test('closes the HttpClient even when the body fails to parse', () async {
      final server = FakeNominatim(body: 'not json');

      await server.run(
        () => service.reverseGeocode(36.0143, -5.6044, languageCode: 'en'),
      );

      expect(
        server.clientCloseCount,
        server.requestedUris.length,
        reason:
            'the finally block must release the sockets on the error path, '
            'once per request (address layer, then natural layer)',
      );
    });
  });

  group('forwardGeocode', () {
    test('carries the country code (issue #4426)', () async {
      final server = FakeNominatim(
        body: jsonEncode(<dynamic>[
          <String, dynamic>{
            'lat': '33.22',
            'lon': '126.56',
            'address': <String, dynamic>{
              'country': 'South Korea',
              'country_code': 'kr',
            },
          },
        ]),
      );

      final result = await server.run(() => service.forwardGeocode('Jeju'));

      expect(result!.countryCode, 'KR');
      expect(result.place.countryCode, 'KR');
    });

    test('returns the parsed coordinates and address details', () async {
      final server = FakeNominatim(
        body: jsonEncode(<dynamic>[
          <String, dynamic>{
            'lat': '36.0143',
            'lon': '-5.6044',
            'address': <String, dynamic>{
              'country': 'Spain',
              'state': 'Andalusia',
              'city': 'Tarifa',
            },
          },
        ]),
      );

      final result = await server.run(() => service.forwardGeocode('Tarifa'));

      expect(result, isNotNull);
      expect(result!.latitude, closeTo(36.0143, 1e-9));
      expect(result.longitude, closeTo(-5.6044, 1e-9));
      expect(result.country, 'Spain');
      expect(result.region, 'Andalusia');
      expect(result.locality, 'Tarifa');
      expect(result.accuracy, isNull);
    });

    test(
      'sends the English pin in both the URI and the request headers',
      () async {
        final server = FakeNominatim(
          body: jsonEncode(<dynamic>[
            <String, dynamic>{'lat': '36.0143', 'lon': '-5.6044'},
          ]),
        );

        await server.run(() => service.forwardGeocode('Blue Hole'));

        expect(server.requestedUris, hasLength(1));
        expect(server.lastUri.queryParameters['accept-language'], 'en');
        expect(server.lastUri.queryParameters['q'], 'Blue Hole');
        expect(server.lastHeaders['accept-language'], 'en');
      },
    );

    test('falls back from state to province, and from city to town', () async {
      final server = FakeNominatim(
        body: jsonEncode(<dynamic>[
          <String, dynamic>{
            'lat': '45.2542',
            'lon': '-81.6653',
            'address': <String, dynamic>{
              'country': 'Canada',
              'province': 'Ontario',
              'town': 'Tobermory',
            },
          },
        ]),
      );

      final result = await server.run(
        () => service.forwardGeocode('Tobermory'),
      );

      expect(result!.region, 'Ontario');
      expect(result.locality, 'Tobermory');
    });

    test('falls back to region and village as the last options', () async {
      final server = FakeNominatim(
        body: jsonEncode(<dynamic>[
          <String, dynamic>{
            'lat': '28.5091',
            'lon': '34.5136',
            'address': <String, dynamic>{
              'country': 'Egypt',
              'region': 'Red Sea',
              'village': 'Dahab',
            },
          },
        ]),
      );

      final result = await server.run(() => service.forwardGeocode('Dahab'));

      expect(result!.region, 'Red Sea');
      expect(result.locality, 'Dahab');
    });

    test(
      'returns coordinates with null details when address is absent',
      () async {
        final server = FakeNominatim(
          body: jsonEncode(<dynamic>[
            <String, dynamic>{'lat': '12.5', 'lon': '-70.0'},
          ]),
        );

        final result = await server.run(() => service.forwardGeocode('Aruba'));

        expect(result!.latitude, closeTo(12.5, 1e-9));
        expect(result.longitude, closeTo(-70.0, 1e-9));
        expect(result.country, isNull);
        expect(result.region, isNull);
        expect(result.locality, isNull);
      },
    );

    test('returns null when Nominatim has no match', () async {
      final server = FakeNominatim(body: '[]');

      final result = await server.run(
        () => service.forwardGeocode('Nowhere At All'),
      );

      expect(result, isNull);
    });

    test('returns null when the coordinates are not parseable', () async {
      final server = FakeNominatim(
        body: jsonEncode(<dynamic>[
          <String, dynamic>{'lat': 'not-a-number', 'lon': '-5.6044'},
        ]),
      );

      final result = await server.run(() => service.forwardGeocode('Tarifa'));

      expect(result, isNull);
    });

    test('returns null on a non-200 response', () async {
      final server = FakeNominatim(statusCode: 429, body: 'Too Many Requests');

      final result = await server.run(() => service.forwardGeocode('Tarifa'));

      expect(result, isNull);
      expect(
        server.clientCloseCount,
        1,
        reason: 'the client is closed even when the request is rejected',
      );
    });

    test('swallows malformed JSON instead of throwing', () async {
      final server = FakeNominatim(body: '<html>rate limited</html>');

      final result = await server.run(() => service.forwardGeocode('Tarifa'));

      expect(result, isNull);
    });

    test(
      'short-circuits a blank address without hitting the network',
      () async {
        final server = FakeNominatim(body: '[]');

        final result = await server.run(() => service.forwardGeocode('   '));

        expect(result, isNull);
        expect(
          server.requestedUris,
          isEmpty,
          reason: 'an empty query must never reach Nominatim',
        );
      },
    );
  });

  group('native geocoder locale (#214)', () {
    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });

    test('carries the placemark country code (issue #4426)', () async {
      final geocoding = _FakeGeocoding(
        placemarks: const [
          Placemark(country: 'South Korea', isoCountryCode: 'kr'),
        ],
      );
      GeocodingPlatformFactory.instance = _FakeGeocodingFactory(geocoding);

      final result = await service.reverseGeocode(
        33.22,
        126.56,
        languageCode: 'en',
      );

      expect(result.countryCode, 'KR');
    });

    test('asks the geocoder for the requested language', () async {
      final geocoding = _FakeGeocoding(
        placemarks: const [
          Placemark(
            country: 'Spain',
            administrativeArea: 'Andalusia',
            locality: 'Tarifa',
          ),
        ],
      );
      GeocodingPlatformFactory.instance = _FakeGeocodingFactory(geocoding);

      final result = await service.reverseGeocode(
        36.0143,
        -5.6044,
        languageCode: 'es',
      );

      expect(geocoding.locales, [const Locale('es')]);
      expect(result.country, 'Spain');
      expect(result.region, 'Andalusia');
      expect(result.locality, 'Tarifa');
    });

    test('every lookup carries the English locale', () async {
      final geocoding = _FakeGeocoding(
        placemarks: const [Placemark(country: 'Spain')],
      );
      GeocodingPlatformFactory.instance = _FakeGeocodingFactory(geocoding);

      await Future.wait([
        service.reverseGeocode(36.0, -5.6, languageCode: 'en'),
        service.reverseGeocode(37.0, -5.7, languageCode: 'en'),
        service.reverseGeocode(38.0, -5.8, languageCode: 'en'),
      ]);

      expect(
        geocoding.locales,
        [const Locale('en'), const Locale('en'), const Locale('en')],
        reason:
            'geocoding 5 resolves the locale per call, so unlike the old '
            'pin-once memo no later caller can inherit an unpinned geocoder',
      );
    });

    test('a failing native lookup falls back to the web geocoder', () async {
      final geocoding = _FakeGeocoding(
        placemarks: const [Placemark(country: 'Spain')],
        failOnce: true,
      );
      GeocodingPlatformFactory.instance = _FakeGeocodingFactory(geocoding);

      // The first attempt throws inside the native branch; the service falls
      // through to the web fallback rather than surfacing the failure.
      final server = FakeNominatim(
        body: '{"address": {"country": "Fallback"}}',
      );
      final first = await server.run(
        () => service.reverseGeocode(36.0, -5.6, languageCode: 'en'),
      );
      expect(
        first.country,
        'Fallback',
        reason: 'a native geocoder failure is non-fatal',
      );

      final second = await service.reverseGeocode(
        36.0,
        -5.6,
        languageCode: 'en',
      );

      expect(
        second.country,
        'Spain',
        reason: 'a later lookup retries the native geocoder',
      );
      expect(geocoding.locales, [const Locale('en'), const Locale('en')]);
    });
  });

  group('Android geocodes through Nominatim (#1762)', () {
    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });

    test('the region follows the requested language', () async {
      // What the Play services geocoder really answers for Attersee when
      // asked in English: only the country name is translated, and the
      // administrative area stays in the local language.
      final geocoding = _FakeGeocoding(
        placemarks: const [
          Placemark(country: 'Austria', administrativeArea: 'Oberösterreich'),
        ],
      );
      GeocodingPlatformFactory.instance = _FakeGeocodingFactory(geocoding);
      final server = FakeNominatim(
        body: jsonEncode(<String, dynamic>{
          'address': <String, dynamic>{
            'country': 'Austria',
            'state': 'Upper Austria',
            'village': 'Nußdorf am Attersee',
          },
        }),
      );

      final result = await server.run(
        () => service.reverseGeocode(47.88, 13.545, languageCode: 'en'),
      );

      expect(
        geocoding.locales,
        isEmpty,
        reason:
            'the Android geocoder ignores the locale for everything but the '
            'country, so a refresh would write local region names back',
      );
      expect(result.country, 'Austria');
      expect(result.region, 'Upper Austria');
      expect(result.locality, 'Nußdorf am Attersee');
      expect(
        server.requestedUris.first.queryParameters['accept-language'],
        'en',
      );
    });

    test(
      'an unreachable Nominatim is reported, not answered natively',
      () async {
        final geocoding = _FakeGeocoding(
          placemarks: const [
            Placemark(country: 'Spain', administrativeArea: 'Canarias'),
          ],
        );
        GeocodingPlatformFactory.instance = _FakeGeocodingFactory(geocoding);

        final result = await HttpOverrides.runZoned(
          () => service.reverseGeocode(28.047, -16.72, languageCode: 'en'),
          createHttpClient: (_) => ThrowingHttpClient(),
        );

        expect(result.networkFailed, isTrue);
        expect(
          geocoding.locales,
          isEmpty,
          reason: 'a native answer would carry the local region name',
        );
      },
    );
  });

  group('LocationResult.place', () {
    test('carries the geocoder outage through to the site form', () {
      const result = LocationResult(
        latitude: 47.0,
        longitude: 8.4,
        geocodeUnavailable: true,
      );
      expect(result.place.networkFailed, isTrue);
      expect(result.place.isEmpty, isTrue);
    });

    test('a geocoded result is a plain lookup', () {
      const result = LocationResult(
        latitude: 47.0,
        longitude: 8.4,
        country: 'Switzerland',
        locality: 'Weggis',
        bodyOfWater: 'Lake Lucerne',
      );
      expect(result.place.networkFailed, isFalse);
      expect(result.place.country, 'Switzerland');
      expect(result.place.locality, 'Weggis');
      expect(result.place.bodyOfWater, 'Lake Lucerne');
    });
  });

  group('body of water (issue #1187)', () {
    Map<String, dynamic> address() => <String, dynamic>{
      'address': <String, dynamic>{
        'country': 'Switzerland',
        'state': 'Lucerne',
        'village': 'Weggis',
      },
    };

    String? natural(Uri uri, Map<String, dynamic> hit) =>
        uri.queryParameters['layer'] == 'natural' ? jsonEncode(hit) : null;

    test('the natural-layer URI asks for water features only', () {
      final uri = LocationService.buildNaturalFeatureUri(
        47.027631,
        8.400640,
        languageCode: 'de',
      );
      expect(uri.host, 'nominatim.openstreetmap.org');
      expect(uri.path, '/reverse');
      expect(uri.queryParameters['layer'], 'natural');
      expect(uri.queryParameters['extratags'], '1');
      expect(uri.queryParameters.keys, isNot(contains('polygon_geojson')));
      expect(uri.queryParameters['zoom'], '14');
      expect(uri.queryParameters['accept-language'], 'de');
      expect(uri.queryParameters['format'], 'json');
    });

    test('the outline is requested only when asked for (#6387)', () {
      final uri = LocationService.buildNaturalFeatureUri(
        47.027631,
        8.400640,
        languageCode: 'de',
        outline: NaturalOutline.simplified,
      );
      expect(uri.queryParameters['layer'], 'natural');
      expect(uri.queryParameters['extratags'], '1');
      expect(uri.queryParameters['polygon_geojson'], '1');
      expect(uri.queryParameters['polygon_threshold'], '0.001');
      expect(uri.queryParameters['accept-language'], 'de');

      final full = LocationService.buildNaturalFeatureUri(
        47.027631,
        8.400640,
        languageCode: 'de',
        outline: NaturalOutline.full,
      );
      expect(full.queryParameters['polygon_geojson'], '1');
      expect(full.queryParameters.keys, isNot(contains('polygon_threshold')));
    });

    bool withOutline(Uri uri) => uri.queryParameters['polygon_geojson'] == '1';

    /// A lake around 47.03, 8.40, its outline sent only when asked for.
    Map<String, dynamic> lake(Uri uri, {String? salt}) => {
      'class': 'water',
      'type': 'lake',
      'name': 'Lake Lucerne',
      'extratags': {'salt': ?salt},
      if (withOutline(uri))
        'geojson': {
          'type': 'Polygon',
          'coordinates': [
            [
              [8.27, 46.88],
              [8.62, 46.88],
              [8.62, 47.08],
              [8.27, 47.08],
              [8.27, 46.88],
            ],
          ],
        },
    };

    test('the salt tag of the lake found comes along (#6387)', () async {
      final server = FakeNominatim(
        body: jsonEncode(address()),
        bodyFor: (uri) => natural(uri, lake(uri, salt: 'no')),
      );
      const fresh = WaterEvidence(
        type: WaterType.fresh,
        isSea: false,
        contained: true,
      );

      final full = await server.run(
        () => service.reverseGeocode(47.027631, 8.400640, languageCode: 'en'),
      );
      expect(full.water!.type, WaterType.fresh);
      expect(full.water!.isCertain, isFalse, reason: 'outline not asked for');
      expect(server.requestedUris, hasLength(2));
      expect(server.requestedUris.where(withOutline), isEmpty);

      final checked = await server.run(
        () =>
            service.confirmWater(full, 47.027631, 8.400640, languageCode: 'en'),
      );
      expect(checked.water, fresh);
      expect(checked.locality, 'Weggis', reason: 'the address is kept');
      expect(server.requestedUris, hasLength(3));
      expect(withOutline(server.lastUri), isTrue);

      final waterOnly = await server.run(
        () => service.lookUpWater(47.027631, 8.400640, languageCode: 'en'),
      );
      expect(waterOnly.water, fresh);
      expect(waterOnly.bodyOfWater, 'Lake Lucerne');
      expect(server.requestedUris, hasLength(5), reason: 'no address request');
    });

    test('a lake that says nothing of its water is asked about once '
        '(#6387)', () async {
      // The outlines of the largest lakes take the service longer than a
      // request may, and here nothing would be read from one.
      final server = FakeNominatim(
        body: jsonEncode(address()),
        bodyFor: (uri) => natural(uri, lake(uri)),
      );
      final result = await server.run(
        () => service.lookUpWater(47.027631, 8.400640, languageCode: 'en'),
      );
      expect(result.bodyOfWater, 'Lake Lucerne');
      expect(result.water, isNull);
      expect(server.requestedUris, hasLength(1));
      expect(server.requestedUris.where(withOutline), isEmpty);
    });

    test(
      'a tagged lake in reach of a sea speaks for the water (#6387)',
      () async {
        // The table holds the point in one, and only reaches it in the other.
        for (final sea in [
          _seaArea('North Sea', 0.0, 40.0, 20.0),
          _seaArea('North Sea', 8.42, 46.0, 2.0),
        ]) {
          SeaAreaService.setIndexForTesting(SeaAreaIndex([sea]));
          final server = FakeNominatim(
            body: jsonEncode(address()),
            bodyFor: (uri) => natural(uri, lake(uri, salt: 'no')),
          );
          final found = await server.run(
            () =>
                service.reverseGeocode(47.027631, 8.400640, languageCode: 'en'),
          );
          expect(found.water!.type, WaterType.salt);
          expect(
            server.requestedUris,
            hasLength(1),
            reason: 'the address only',
          );

          final checked = await server.run(
            () => service.confirmWater(
              found,
              47.027631,
              8.400640,
              languageCode: 'en',
            ),
          );
          expect(checked.water!.type, WaterType.fresh);
          expect(checked.water!.isCertain, isTrue);
          expect(checked.bodyOfWater, 'North Sea', reason: 'the name is kept');
          expect(server.requestedUris, hasLength(3));
        }
      },
    );

    test(
      'an outline too slow to simplify is asked for in full (#6387)',
      () async {
        // Nominatim answers 503 for Lake Huron's simplified outline, every
        // time, and sends the full one in two seconds.
        final server = FakeNominatim(
          bodyFor: (uri) => natural(uri, lake(uri, salt: 'no')),
          statusFor: (uri) =>
              uri.queryParameters.containsKey('polygon_threshold') ? 503 : null,
        );
        final result = await server.run(
          () => service.lookUpWater(47.027631, 8.400640, languageCode: 'en'),
        );
        expect(result.water!.type, WaterType.fresh);
        expect(result.water!.isCertain, isTrue);
        expect(server.requestedUris, hasLength(3));
      },
    );

    test(
      'an outline that cannot be had keeps what was found (#6387)',
      () async {
        // Refused is not too slow: asking for more would not help.
        final refused = FakeNominatim(
          bodyFor: (uri) => natural(uri, lake(uri, salt: 'no')),
          statusFor: (uri) => withOutline(uri) ? 429 : null,
        );
        final result = await refused.run(
          () => service.lookUpWater(47.027631, 8.400640, languageCode: 'en'),
        );
        expect(result.bodyOfWaterUnknown, isTrue);
        expect(result.networkFailed, isFalse, reason: 'the lake was named');
        expect(result.water!.type, WaterType.fresh);
        expect(result.water!.isCertain, isFalse);
        expect(result.bodyOfWater, 'Lake Lucerne');
        expect(refused.requestedUris, hasLength(2));
      },
    );

    test('the water at the device position comes along (#6387)', () async {
      final original = GeolocatorPlatform.instance;
      addTearDown(() => GeolocatorPlatform.instance = original);
      GeolocatorPlatform.instance = _FixedGeolocator();
      final server = FakeNominatim(
        body: jsonEncode(address()),
        bodyFor: (uri) => natural(uri, lake(uri, salt: 'no')),
      );

      final result = await server.run(
        () => service.getCurrentLocation(languageCode: 'en'),
      );

      expect(result!.latitude, 47.027631);
      expect(result.place.bodyOfWater, 'Lake Lucerne');
      expect(result.place.water!.type, WaterType.fresh);
    });

    test('a lookup with no water to check asks nothing (#6387)', () async {
      final server = FakeNominatim(body: '{"error": "Unable to geocode"}');
      const found = PlaceLookup(country: 'Switzerland');
      final checked = await server.run(
        () => service.confirmWater(found, 47, 8, languageCode: 'en'),
      );
      expect(checked, same(found));
      expect(server.requestedUris, isEmpty);
    });

    test('a sea is confirmed by one request (#6387)', () async {
      SeaAreaService.setIndexForTesting(
        SeaAreaIndex([_seaArea('Red Sea', 32.0, 12.0, 20.0)]),
      );
      final server = FakeNominatim(body: '{"error": "Unable to geocode"}');
      final result = await server.run(
        () => service.lookUpWater(24, 36, languageCode: 'en'),
      );
      expect(result.bodyOfWater, 'Red Sea');
      expect(result.water!.type, WaterType.salt);
      expect(result.water!.isCertain, isTrue);
      expect(server.requestedUris, hasLength(1));
    });

    test('a broken answer is unknown, not unreachable (#6387)', () async {
      SeaAreaService.setIndexForTesting(
        SeaAreaIndex([_seaArea('Red Sea', 32.0, 12.0, 20.0)]),
      );
      for (final (latitude, longitude) in [(47.027631, 8.400640), (24, 36)]) {
        final result = await FakeNominatim(body: 'not json').run(
          () => service.lookUpWater(
            latitude.toDouble(),
            longitude.toDouble(),
            languageCode: 'en',
          ),
        );
        expect(result.networkFailed, isFalse);
        expect(result.bodyOfWaterUnknown, isTrue);
        expect(result.water?.isCertain ?? false, isFalse);
      }
    });

    test('water that cannot be asked is unavailable (#6387)', () async {
      final result = await HttpOverrides.runZoned(
        () => service.lookUpWater(47.027631, 8.400640, languageCode: 'en'),
        createHttpClient: (_) => ThrowingHttpClient(),
      );
      expect(result.networkFailed, isTrue);
    });

    test('a lake on the natural layer becomes the body of water', () async {
      final server = FakeNominatim(
        body: jsonEncode(address()),
        bodyFor: (uri) => natural(uri, {
          'class': 'water',
          'type': 'lake',
          'name': 'Lake Lucerne',
        }),
      );

      final result = await server.run(
        () => service.reverseGeocode(47.027631, 8.400640, languageCode: 'en'),
      );

      expect(result.locality, 'Weggis');
      expect(result.bodyOfWater, 'Lake Lucerne');
      expect(server.requestedUris, hasLength(2));
      expect(
        server.forcedCloseCount,
        0,
        reason: 'answered requests close gently',
      );
      expect(server.requestedUris.last.queryParameters['layer'], 'natural');
    });

    test('a bay is accepted', () {
      expect(
        LocationService.bodyOfWaterFromNaturalFeature({
          'class': 'natural',
          'type': 'bay',
          'name': 'Naama Bay',
        }),
        'Naama Bay',
      );
    });

    test('a strait is accepted', () {
      expect(
        LocationService.bodyOfWaterFromNaturalFeature({
          'class': 'natural',
          'type': 'strait',
          'name': 'Strait of Gibraltar',
        }),
        'Strait of Gibraltar',
      );
    });

    test('a mountain range is not a body of water', () {
      expect(
        LocationService.bodyOfWaterFromNaturalFeature({
          'class': 'natural',
          'type': 'mountain_range',
          'name': 'Urner Alps',
        }),
        isNull,
      );
    });

    test('a saddle is not a body of water', () {
      expect(
        LocationService.bodyOfWaterFromNaturalFeature({
          'class': 'natural',
          'type': 'saddle',
          'name': 'coll Roig',
        }),
        isNull,
      );
    });

    test('an unable-to-geocode answer yields no body of water', () {
      expect(
        LocationService.bodyOfWaterFromNaturalFeature({
          'error': 'Unable to geocode',
        }),
        isNull,
      );
    });

    test('a water hit with a blank name is ignored', () {
      expect(
        LocationService.bodyOfWaterFromNaturalFeature({
          'class': 'water',
          'type': 'lake',
          'name': '',
        }),
        isNull,
      );
    });

    test('a non-200 on the natural layer keeps the address result', () async {
      final server = FakeNominatim(
        body: jsonEncode(address()),
        statusFor: (uri) =>
            uri.queryParameters['layer'] == 'natural' ? 503 : null,
      );

      final result = await server.run(
        () => service.reverseGeocode(47.027631, 8.400640, languageCode: 'en'),
      );

      expect(result.country, 'Switzerland');
      expect(result.bodyOfWater, isNull);
      expect(result.networkFailed, isFalse);
      expect(
        result.bodyOfWaterUnknown,
        isTrue,
        reason: 'a refused natural layer is not "no water here" (#4992)',
      );
    });

    test('a natural layer that answers no water is a real answer', () async {
      final server = FakeNominatim(
        body: jsonEncode(address()),
        bodyFor: (uri) => natural(uri, {'error': 'Unable to geocode'}),
      );

      final result = await server.run(
        () => service.reverseGeocode(47.027631, 8.400640, languageCode: 'en'),
      );

      expect(result.bodyOfWater, isNull);
      expect(result.bodyOfWaterUnknown, isFalse);
    });

    test('a failing natural-layer request keeps the address result', () async {
      var calls = 0;
      final server = FakeNominatim(
        body: jsonEncode(address()),
        bodyFor: (uri) {
          if (uri.queryParameters['layer'] != 'natural') return null;
          calls++;
          return 'this is not json';
        },
      );

      final result = await server.run(
        () => service.reverseGeocode(47.027631, 8.400640, languageCode: 'en'),
      );

      expect(calls, 1);
      expect(result.country, 'Switzerland');
      expect(result.locality, 'Weggis');
      expect(result.bodyOfWater, isNull);
      expect(result.networkFailed, isFalse);
      expect(result.bodyOfWaterUnknown, isTrue);
    });

    test(
      'a sea from the bundled table wins without a second request',
      () async {
        // Nominatim has no ocean or sea polygons, so the natural layer can
        // only ever answer "Unable to geocode" here. The bundled table is
        // asked first, which also spares Nominatim a throttled request.
        SeaAreaService.setIndexForTesting(
          SeaAreaIndex([_seaArea('Red Sea', 32.0, 12.0, 20.0)]),
        );
        final server = FakeNominatim(
          body: jsonEncode(<String, dynamic>{
            'address': <String, dynamic>{'country': 'Egypt'},
          }),
        );

        final result = await server.run(
          () => service.reverseGeocode(27.7275, 34.2544, languageCode: 'en'),
        );

        expect(result.bodyOfWater, 'Red Sea');
        expect(result.country, 'Egypt');
        expect(
          server.requestedUris.where(
            (u) => u.queryParameters['layer'] == 'natural',
          ),
          isEmpty,
          reason: 'the table answered, so the natural layer is not consulted',
        );
      },
    );

    test('the sea is named in the diver\'s language', () async {
      // Every other geocoded field honours the place-name setting; the
      // table has to as well, or one column holds two languages.
      SeaAreaService.setIndexForTesting(
        SeaAreaIndex([
          SeaArea(
            name: 'Red Sea',
            minLon: 32,
            minLat: 12,
            maxLon: 52,
            maxLat: 32,
            areaSquareDegrees: 400,
            polygons: [
              SeaAreaPolygon(
                outer: SeaAreaRing(
                  Float64List.fromList([
                    32,
                    12,
                    52,
                    12,
                    52,
                    32,
                    32,
                    32,
                    32,
                    12,
                  ]),
                ),
              ),
            ],
            localizedNames: const {'de': 'Rotes Meer'},
          ),
        ]),
      );
      final server = FakeNominatim(
        body: jsonEncode(<String, dynamic>{
          'address': <String, dynamic>{'country': 'Ägypten'},
        }),
      );

      final result = await server.run(
        () => service.reverseGeocode(27.7275, 34.2544, languageCode: 'de'),
      );

      expect(result.bodyOfWater, 'Rotes Meer');
    });

    test('fresh water still falls through to the natural layer', () async {
      // Lakes, quarries and fjord interiors are not in the IHO table, and
      // the natural layer names them well.
      SeaAreaService.setIndexForTesting(
        SeaAreaIndex([_seaArea('Red Sea', 32.0, 12.0, 20.0)]),
      );
      final server = FakeNominatim(
        body: jsonEncode(address()),
        bodyFor: (uri) => natural(uri, {
          'class': 'water',
          'type': 'lake',
          'name': 'Lake Lucerne',
        }),
      );

      final result = await server.run(
        () => service.reverseGeocode(47.027631, 8.400640, languageCode: 'en'),
      );

      expect(result.bodyOfWater, 'Lake Lucerne');
      expect(server.requestedUris.last.queryParameters['layer'], 'natural');
    });

    test('an empty table degrades to the online lookup alone', () async {
      // The table is consulted first but never required: a point it has no
      // answer for still gets whatever the natural layer knows, which is
      // how fjord interiors and quarries keep their names.
      final server = FakeNominatim(
        body: jsonEncode(address()),
        bodyFor: (uri) => natural(uri, {
          'class': 'natural',
          'type': 'bay',
          'name': 'Vestfjorden',
        }),
      );

      final result = await server.run(
        () => service.reverseGeocode(68.2, 13.6, languageCode: 'en'),
      );

      expect(result.bodyOfWater, 'Vestfjorden');
    });

    test('the address and natural requests are a second apart', () {
      fakeAsync((async) {
        LocationService.throttle = NominatimThrottle();
        final start = clock.now();
        final seenAt = <Duration>[];
        final server = FakeNominatim(
          body: jsonEncode(address()),
          bodyFor: (uri) {
            seenAt.add(clock.now().difference(start));
            return uri.queryParameters['layer'] == 'natural'
                ? jsonEncode({'class': 'water', 'type': 'lake', 'name': 'L'})
                : null;
          },
        );
        PlaceLookup? result;
        server
            .run(() => service.reverseGeocode(47.0, 8.4, languageCode: 'en'))
            .then((r) => result = r);
        async.elapse(const Duration(seconds: 1));
        expect(seenAt, [Duration.zero, const Duration(seconds: 1)]);
        expect(result?.bodyOfWater, 'L');
      });
    });
  });

  group('normalizeGeocodedRegion', () {
    test('passes a real region through, trimmed', () {
      expect(normalizeGeocodedRegion('  Andalusia '), 'Andalusia');
    });

    test('nulls a known Nominatim pseudo-region, case-insensitively', () {
      expect(normalizeGeocodedRegion('Metropolitan France'), isNull);
      expect(normalizeGeocodedRegion('european netherlands'), isNull);
    });

    test('keeps a real region whose name contains the country', () {
      expect(
        normalizeGeocodedRegion('Île-de-France', country: 'France'),
        'Île-de-France',
      );
    });

    test('nulls a region equal to the country', () {
      expect(
        normalizeGeocodedRegion('Singapore', country: 'Singapore'),
        isNull,
      );
    });

    test('nulls empty and whitespace', () {
      expect(normalizeGeocodedRegion(null), isNull);
      expect(normalizeGeocodedRegion('   '), isNull);
    });
  });
}

/// Minimal [GeocodingPlatformFactory] handing out one fake [gpi.Geocoding].
class _FakeGeocodingFactory extends GeocodingPlatformFactory {
  _FakeGeocodingFactory(this.geocoding);

  final _FakeGeocoding geocoding;

  @override
  gpi.Geocoding createGeocoding(GeocodingCreationParams params) => geocoding;
}

/// Minimal geocoder that records the locale each lookup asked for.
class _FakeGeocoding extends gpi.Geocoding {
  _FakeGeocoding({required this.placemarks, this.failOnce = false})
    : super.implementation(const GeocodingCreationParams());

  final List<Placemark> placemarks;
  bool failOnce;

  final List<Locale?> locales = <Locale?>[];

  @override
  Future<List<Placemark>> placemarkFromCoordinates(
    double latitude,
    double longitude, {
    Locale? locale,
  }) async {
    locales.add(locale);
    if (failOnce) {
      failOnce = false;
      throw StateError('geocoder unavailable');
    }
    return placemarks;
  }
}
