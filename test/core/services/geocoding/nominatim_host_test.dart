import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/services/geocoding/nominatim_host.dart';

final _asked = Uri.parse(
  'https://nominatim.openstreetmap.org/search?q=Pro%20Dive%2C+Cairns&limit=1',
);

String _settings({Object? enabled = true, Object? baseUrl}) => jsonEncode({
  'nominatim': {'enabled': enabled, 'baseUrl': ?baseUrl},
});

/// Which Nominatim the app asks, switchable without an update (issue #4663).
void main() {
  late List<Uri> reads;
  late DateTime now;

  setUp(() {
    reads = [];
    now = DateTime.utc(2027);
  });

  NominatimHost hosted(FutureOr<http.Response> Function() answer) =>
      NominatimHost.hosted(
        createClient: () => MockClient((request) async {
          reads.add(request.url);
          return answer();
        }),
      );

  Future<Uri> resolve(NominatimHost host) =>
      withClock(Clock(() => now), () => host.resolve(_asked));

  test('the public service is asked as it is, with nothing read', () async {
    expect(await resolve(NominatimHost.public()), _asked);
    expect(reads, isEmpty);
  });

  test('another server gets the same request', () async {
    final host = hosted(
      () => http.Response(_settings(baseUrl: 'https://geo.example/osm/'), 200),
    );

    expect(
      (await resolve(host)).toString(),
      'https://geo.example/osm/search?q=Pro%20Dive%2C+Cairns&limit=1',
    );
    expect(reads.single, Uri.parse(kPlaceLookupSettingsUrl));
  });

  test('switched off refuses the lookup', () async {
    final host = hosted(() => http.Response(_settings(enabled: false), 200));

    await expectLater(resolve(host), throwsA(isA<NominatimSwitchedOff>()));
  });

  test('is read once an hour, and a change is taken up', () async {
    var base = 'https://a.example';
    final host = hosted(() => http.Response(_settings(baseUrl: base), 200));

    expect((await resolve(host)).host, 'a.example');
    base = 'https://b.example';
    now = now.add(const Duration(minutes: 59));
    expect((await resolve(host)).host, 'a.example');
    expect(reads, hasLength(1));
    now = now.add(const Duration(minutes: 1));
    expect((await resolve(host)).host, 'b.example');
    expect(reads, hasLength(2));
  });

  test('lookups at the same time share one read', () async {
    final host = hosted(
      () => http.Response(_settings(baseUrl: 'https://a.example'), 200),
    );

    await Future.wait([resolve(host), resolve(host), resolve(host)]);

    expect(reads, hasLength(1));
  });

  group('the public service is asked while the settings are', () {
    for (final (what, answer) in <(String, http.Response Function())>[
      ('out of reach', () => throw http.ClientException('offline')),
      ('missing', () => http.Response('404: Not Found', 404)),
      ('not JSON', () => http.Response('<html>', 200)),
      ('empty', () => http.Response('{}', 200)),
      ('without an address', () => http.Response(_settings(), 200)),
      (
        'not a plain yes or no',
        () => http.Response(
          _settings(enabled: 'no', baseUrl: 'https://a.example'),
          200,
        ),
      ),
      (
        'naming an address that is not https',
        () => http.Response(_settings(baseUrl: 'http://a.example'), 200),
      ),
    ]) {
      test(what, () async {
        expect(await resolve(hosted(answer)), _asked);
      });
    }
  });

  test('a failed read keeps the last address and is tried again', () async {
    var up = true;
    final host = hosted(
      () => up
          ? http.Response(_settings(baseUrl: 'https://a.example'), 200)
          : http.Response('', 503),
    );
    await resolve(host);
    up = false;
    now = now.add(const Duration(hours: 1));

    expect((await resolve(host)).host, 'a.example');
    now = now.add(const Duration(minutes: 4));
    await resolve(host);
    expect(reads, hasLength(2));
    now = now.add(const Duration(minutes: 1));
    await resolve(host);
    expect(reads, hasLength(3));
  });

  test('the file in this repository is one the app can read', () async {
    final text = File(p.join('config', 'place-lookup.json')).readAsStringSync();
    expect(kPlaceLookupSettingsUrl, endsWith('/main/config/place-lookup.json'));

    final host = hosted(() => http.Response(text, 200));
    final settings = (jsonDecode(text) as Map)['nominatim'] as Map;
    if (settings['enabled'] == false) {
      await expectLater(resolve(host), throwsA(isA<NominatimSwitchedOff>()));
    } else {
      final base = Uri.parse(settings['baseUrl'] as String);
      expect((await resolve(host)).host, base.host);
    }
    // Read well: a file it could not read is asked for again in minutes.
    now = now.add(const Duration(minutes: 30));
    try {
      await resolve(host);
    } on NominatimSwitchedOff {
      // As the file says.
    }
    expect(reads, hasLength(1));
  });
}
