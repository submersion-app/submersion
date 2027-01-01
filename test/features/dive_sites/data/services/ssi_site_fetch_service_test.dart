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

/// An address no reader can take apart: its host never closes.
const _unreadable = 'https://[www.scubago.com/en/explore/divesite/107845';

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

/// A failure of no kind the service knows, which quotes what was asked.
class _Odd implements Exception {
  const _Odd();

  @override
  String toString() => 'Could not ask $_asked';
}

/// A client that keeps what it was asked and gives [answer] to it, or
/// nothing at all. It does not end a request it is told to end: what the
/// service lets go of, it lets go of itself.
class _SilentClient extends http.BaseClient {
  _SilentClient([this.answer]);

  final Future<http.StreamedResponse>? answer;
  final sent = <http.BaseRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    sent.add(request);
    return answer ?? Completer<http.StreamedResponse>().future;
  }
}

/// A client that says when it was closed.
class _ClosableClient extends http.BaseClient {
  _ClosableClient(this._answer, this._onClose);

  final Future<http.Response> Function(Uri url) _answer;
  final void Function() _onClose;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _answer(request.url);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
    );
  }

  @override
  void close() => _onClose();
}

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

  group('asks nothing for what is not a site number', () {
    for (final id in ['', '../../x', 'a?b', '107845/../x', ' 107845', _slug]) {
      test('"$id"', () async {
        final result = await serviceOf((_) => _page()).fetch(id);

        expect(result, isA<SsiSiteFetchFailed>());
        expect(requests, isEmpty);
      });
    }
  });

  test('asks for a number without the zeros that lead it', () async {
    final result = await serviceOf((_) => _page()).fetch('0107845');

    expect(result, isA<SsiSiteFound>());
    expect(requests.single.url, Uri.parse(_asked));
  });

  group('a page far larger than a site page', () {
    const tooLarge = 5 * 1024 * 1024;

    test('fails by its declared length', () async {
      final result = await serviceOf(
        (_) => http.Response.bytes(List.filled(tooLarge, 0x20), 200),
      ).fetch(_id);

      expect(result, isA<SsiSiteFetchFailed>());
    });

    test('lets go of an answer it refuses by its declared length', () async {
      var cancelled = false;
      final body = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      final service = SsiSiteFetchService(
        client: MockClient.streaming(
          (request, _) async =>
              http.StreamedResponse(body.stream, 200, contentLength: tooLarge),
        ),
      );

      expect(await service.fetch(_id), isA<SsiSiteFetchFailed>());
      expect(cancelled, isTrue);
    });

    test('fails once that much has arrived, with no length declared', () async {
      var sent = 0;
      Stream<List<int>> body() async* {
        final chunk = List.filled(64 * 1024, 0x20);
        // Far more than the limit, were all of it read.
        for (var i = 0; i < 4096; i++) {
          sent++;
          yield chunk;
        }
      }

      final service = SsiSiteFetchService(
        client: MockClient.streaming(
          (request, _) async => http.StreamedResponse(body(), 200),
        ),
      );

      expect(await service.fetch(_id), isA<SsiSiteFetchFailed>());
      // It stopped reading soon after the limit.
      expect(sent, lessThan(200));
    });
  });

  group('no such site', () {
    test('when the locator sends the request to its 404 page', () async {
      final result = await serviceOf((_) => _redirect('/en/404')).fetch(_id);

      expect(result, isA<SsiSiteNotFound>());
      expect(requests, hasLength(1));
    });

    test('is not said of site 404, sent on to its own address', () async {
      const page =
          '<script type="application/ld+json">{"@type":"Place","name":"Four Oh Four","url":"https://www.scubago.com/en/explore/divesite/four-oh-four-404"}</script>';
      final result = await serviceOf(
        (url) => url.path.endsWith('/404')
            ? _redirect('/en/explore/divesite/404/')
            : _page(page),
      ).fetch('404');

      expect((result as SsiSiteFound).site.name, 'Four Oh Four');
      expect(requests, hasLength(2));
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

    test('are not followed to the page of another site', () async {
      // That site's page may hold a place with no address, which would be
      // read as the site that was asked for.
      const other =
          '<script type="application/ld+json">{"@type":"Place","name":"Pedras Secas","geo":{"latitude":-3.83,"longitude":-32.4}}</script>';
      final messages = <String>[];
      final logs = LoggerService.logStream.listen(
        (entry) => messages.add(entry.message),
      );
      addTearDown(logs.cancel);

      final result = await serviceOf(
        (url) => url == Uri.parse(_asked)
            ? _redirect('/en/explore/divesite/pedras-secas-64407', 301)
            : _page(other),
      ).fetch(_id);
      await pumpEventQueue();

      expect(result, isA<SsiSiteFetchFailed>());
      expect(requests.single.url, Uri.parse(_asked));
      expect(messages.single, contains('redirect'));
      expect(messages.single, isNot(matches('107845|64407|scubago')));
    });

    test(
      'are followed to the same site under zeros that lead its number',
      () async {
        final result = await serviceOf(
          (url) => url == Uri.parse(_asked)
              ? _redirect('/en/explore/divesite/laje-dois-irmos-0107845')
              : _page(),
        ).fetch(_id);

        expect(result, isA<SsiSiteFound>());
        expect(requests, hasLength(2));
      },
    );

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

    test('to an address that cannot be read fail', () async {
      final result = await serviceOf((_) => _redirect(_unreadable)).fetch(_id);

      expect(result, isA<SsiSiteFetchFailed>());
      expect(requests.single.url, Uri.parse(_asked));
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

    test('when redirects use up its 10 seconds between them', () {
      fakeAsync((async) {
        SsiSiteFetch? result;
        var hop = 0;
        serviceOf((_) async {
          await Future<void>.delayed(const Duration(seconds: 4));
          return _redirect('/en/explore/divesite/hop${hop++}-107845');
        }).fetch(_id).then((r) => result = r);

        async.elapse(const Duration(seconds: 9));
        expect(result, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(result, isA<SsiSiteFetchFailed>());
        expect(requests.length, lessThanOrEqualTo(3));
      });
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

  test('ends a request it has stopped waiting for', () {
    fakeAsync((async) {
      final client = _SilentClient();
      SsiSiteFetch? result;
      var ended = false;
      SsiSiteFetchService(client: client).fetch(_id).then((r) => result = r);
      async.flushMicrotasks();
      final request = client.sent.single as http.Abortable;
      request.abortTrigger!.then((_) => ended = true);

      async.elapse(const Duration(seconds: 9));
      expect(ended, isFalse);
      async.elapse(const Duration(seconds: 2));

      expect(result, isA<SsiSiteFetchFailed>());
      expect(ended, isTrue);
    });
  });

  test('stops reading a page that stops arriving', () {
    fakeAsync((async) {
      var cancelled = false;
      final page = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      final client = _SilentClient(
        Future.value(http.StreamedResponse(page.stream, 200)),
      );
      SsiSiteFetch? result;
      var ended = false;
      SsiSiteFetchService(client: client).fetch(_id).then((r) => result = r);
      async.flushMicrotasks();
      final request = client.sent.single as http.Abortable;
      request.abortTrigger!.then((_) => ended = true);
      page.add(utf8.encode('<html><head>'));

      async.elapse(const Duration(seconds: 9));
      expect(result, isNull);
      expect(cancelled, isFalse);
      async.elapse(const Duration(seconds: 2));

      expect(result, isA<SsiSiteFetchFailed>());
      expect(ended, isTrue);
      expect(cancelled, isTrue);
      // One request: nothing was asked again behind the diver's back.
      expect(client.sent, hasLength(1));
    });
  });

  test('does not read an answer that comes after it stopped waiting', () {
    fakeAsync((async) {
      var listened = false;
      var cancelled = false;
      final page = StreamController<List<int>>(
        onListen: () => listened = true,
        onCancel: () => cancelled = true,
      );
      final late = Completer<http.StreamedResponse>();
      SsiSiteFetch? result;
      SsiSiteFetchService(
        client: _SilentClient(late.future),
      ).fetch(_id).then((r) => result = r);

      async.elapse(const Duration(seconds: 11));
      expect(result, isA<SsiSiteFetchFailed>());
      late.complete(http.StreamedResponse(page.stream, 200));
      async.flushMicrotasks();

      // Taken and let go of at once, so its connection is not held open.
      expect(listened, isTrue);
      expect(cancelled, isTrue);
    });
  });

  test('reads a page whose bytes are not all UTF-8', () async {
    final bytes = [...utf8.encode('<p>'), 0xFF, 0xFE, ...utf8.encode(_html)];
    final result = await serviceOf(
      (_) => http.Response.bytes(bytes, 200),
    ).fetch(_id);

    expect(result, isA<SsiSiteFound>());
  });

  test('a read abandoned by closing the service is not logged', () async {
    final messages = <String>[];
    final logs = LoggerService.logStream.listen(
      (entry) => messages.add(entry.message),
    );
    addTearDown(logs.cancel);
    final answer = Completer<http.Response>();
    var closed = false;
    final service = SsiSiteFetchService(
      client: _ClosableClient((_) => answer.future, () => closed = true),
    );

    final read = service.fetch(_id);
    service.close();
    answer.completeError(http.ClientException('Connection closed'));

    expect(await read, isA<SsiSiteFetchFailed>());
    await pumpEventQueue();
    expect(closed, isTrue);
    expect(messages, isEmpty);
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
      (
        'a redirect to an address that cannot be read',
        (Uri _) => _redirect(_unreadable),
        'redirect',
      ),
      (
        'a failure of no kind it knows, by its kind alone',
        (Uri _) => throw const _Odd(),
        '_Odd',
      ),
      (
        'a page too large',
        (Uri _) => http.Response.bytes(List.filled(5 * 1024 * 1024, 0x20), 200),
        'too large',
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
