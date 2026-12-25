import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/data/services/ssi_site_fetch_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

const _id = '107845';
const _asked = 'https://www.scubago.com/en/explore/divesite/107845';
const _slug =
    'https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845';

const _block =
    '{"@type":"Place","name":"Laje Dois Irmãos","url":"$_slug","geo":{"@type":"GeoCoordinates","latitude":-3.8481,"longitude":-32.4408}}';
const _html =
    '<html><head><script type="application/ld+json">$_block</script></head></html>';

http.Response _page([String html = _html]) => http.Response.bytes(
  utf8.encode(html),
  200,
  headers: {'content-type': 'text/html; charset=UTF-8'},
);

http.Response _redirect(String? location, [int status = 302]) =>
    http.Response('', status, headers: {'location': ?location});

/// Fetching a dive site's page from SSI's locator (issue #5659).
void main() {
  late List<http.BaseRequest> requests;

  setUp(() => requests = []);

  /// A service whose requests [answer] answers, each kept in [requests].
  SsiSiteFetchService serviceOf(
    FutureOr<http.Response> Function(Uri url) answer,
  ) => SsiSiteFetchService(
    client: MockClient((request) async {
      requests.add(request);
      return answer(request.url);
    }),
  );

  test('asks the address it builds, as itself, and reads the page', () async {
    final result = await serviceOf((_) => _page()).fetch(_id);

    final site = (result as SsiSiteFound).site;
    expect(site.name, 'Laje Dois Irmãos');
    expect(site.location, const GeoPoint(-3.8481, -32.4408));
    expect(site.pageUrl, Uri.parse(_slug));
    final request = requests.single;
    expect(request.method, 'GET');
    expect(request.url, Uri.parse(_asked));
    expect(request.followRedirects, isFalse);
    expect(request.headers['User-Agent'], LocationService.userAgent);
  });

  group('no such site', () {
    test('when the locator sends the request to its 404 page', () async {
      final result = await serviceOf((_) => _redirect('/en/404')).fetch(_id);

      expect(result, isA<SsiSiteNotFound>());
      expect(requests, hasLength(1));
    });

    for (final status in [404, 410]) {
      test('on status $status', () async {
        final result = await serviceOf(
          (_) => http.Response('', status),
        ).fetch(_id);

        expect(result, isA<SsiSiteNotFound>());
      });
    }
  });

  group('redirects', () {
    test('are followed on the locator', () async {
      final result = await serviceOf(
        (url) => url == Uri.parse(_asked) ? _redirect(_slug, 301) : _page(),
      ).fetch(_id);

      expect(result, isA<SsiSiteFound>());
      expect([for (final r in requests) r.url.toString()], [_asked, _slug]);
      expect(requests.last.followRedirects, isFalse);
    });

    for (final target in [
      'https://evil.example/x',
      'http://www.scubago.com/x',
    ]) {
      test('are never followed to $target', () async {
        final result = await serviceOf(
          (url) => url == Uri.parse(_asked) ? _redirect(target) : _page(),
        ).fetch(_id);

        expect(result, isA<SsiSiteFetchFailed>());
        expect(requests.single.url, Uri.parse(_asked));
      });
    }

    test('stop after three', () async {
      var hop = 0;
      final result = await serviceOf(
        (_) => _redirect('/en/explore/divesite/hop${hop++}-107845'),
      ).fetch(_id);

      expect(result, isA<SsiSiteFetchFailed>());
      expect(requests, hasLength(4));
    });

    test('that name no address fail', () async {
      final result = await serviceOf((_) => _redirect(null)).fetch(_id);

      expect(result, isA<SsiSiteFetchFailed>());
    });
  });

  group('fails, and never says there is no such site', () {
    test('on a page with no place', () async {
      final result = await serviceOf(
        (_) => _page('<html><body>Maintenance</body></html>'),
      ).fetch(_id);

      expect(result, isA<SsiSiteFetchFailed>());
    });

    for (final status in [403, 500, 503]) {
      test('on status $status', () async {
        final result = await serviceOf(
          (_) => http.Response('', status),
        ).fetch(_id);

        expect(result, isA<SsiSiteFetchFailed>());
      });
    }

    test('with no connection', () async {
      final result = await serviceOf(
        (_) => throw http.ClientException('offline'),
      ).fetch(_id);

      expect(result, isA<SsiSiteFetchFailed>());
    });

    test('with no answer in 10 seconds', () {
      fakeAsync((async) {
        SsiSiteFetch? result;
        serviceOf(
          (_) => Completer<http.Response>().future,
        ).fetch(_id).then((r) => result = r);

        async.elapse(const Duration(seconds: 9));
        expect(result, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(result, isA<SsiSiteFetchFailed>());
      });
    });
  });

  test('reads a page whose bytes are not all UTF-8', () async {
    final bytes = [...utf8.encode('<p>'), 0xFF, 0xFE, ...utf8.encode(_html)];
    final result = await serviceOf(
      (_) => http.Response.bytes(bytes, 200),
    ).fetch(_id);

    expect(result, isA<SsiSiteFound>());
  });

  group('the log', () {
    for (final (name, answer, reason) in [
      ('a refusal', (Uri _) => http.Response('', 503), 'status 503'),
      ('an unreadable page', (Uri _) => _page('<html></html>'), 'unreadable'),
      (
        'a redirect off the locator',
        (Uri _) => _redirect('https://evil.example/x'),
        'redirect',
      ),
    ]) {
      test('gives the reason for $name, never the site', () async {
        final messages = <String>[];
        final logs = LoggerService.logStream.listen(
          (entry) => messages.add(entry.message),
        );
        addTearDown(logs.cancel);

        await SsiSiteFetchService(
          client: MockClient((request) async => answer(request.url)),
        ).fetch(_id);
        await pumpEventQueue();

        expect(messages.single, contains(reason));
        expect(messages.single, isNot(matches('107845|scubago|evil|https:')));
      });
    }
  });
}
