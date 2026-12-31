import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'blocked_network.dart';
import 'fake_hosts.dart';
import 'redirect_following.dart';

/// Opens [url] with [method] through the harness's HttpClient, lets [prepare]
/// adjust the request, and returns the final response with its body.
Future<({HttpClientResponse response, String body})> _send(
  String method,
  String url, {
  void Function(HttpClientRequest request)? prepare,
  String? body,
}) async {
  final client = HttpClient();
  addTearDown(() => client.close(force: true));
  final request = await client.openUrl(method, Uri.parse(url));
  prepare?.call(request);
  if (body != null) request.write(body);
  final response = await request.close();
  return (
    response: response,
    body: await response.transform(utf8.decoder).join(),
  );
}

/// A loopback server that answers every request with [handle].
Future<HttpServer> _loopbackServer(
  void Function(HttpRequest request) handle,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen(handle);
  return server;
}

void main() {
  group('a fake host that answers with a redirect', () {
    test('is followed to another fake host', () async {
      serveFakeHost(
        'old.example.test',
        const FakeResponse.redirect('https://new.example.test/b'),
      );
      serveFakeHost('new.example.test', const FakeResponse(200, body: 'new'));

      final result = await _send('GET', 'https://old.example.test/a');

      expect(result.response.statusCode, 200);
      expect(result.body, 'new');
      expect(result.response.isRedirect, isFalse);
      final hop = result.response.redirects.single;
      expect(hop.statusCode, 302);
      expect(hop.method, 'GET');
      expect(hop.location, Uri.parse('https://new.example.test/b'));
      expect(fakeHostRequests.map((request) => '${request.url}'), [
        'https://old.example.test/a',
        'https://new.example.test/b',
      ]);
    });

    test('is followed through package:http', () async {
      serveFakeHost(
        'old.example.test',
        const FakeResponse.redirect(
          'https://new.example.test/',
          statusCode: 301,
        ),
      );
      serveFakeHost('new.example.test', FakeResponse.json({'ok': true}));

      final response = await http.get(Uri.parse('https://old.example.test/'));

      expect(response.statusCode, 200);
      expect(jsonDecode(response.body), {'ok': true});
    });

    testWidgets('is followed inside a widget test without real async', (
      tester,
    ) async {
      serveFakeHost(
        'old.example.test',
        const FakeResponse.redirect('https://new.example.test/'),
      );
      serveFakeHost('new.example.test', const FakeResponse(200, body: 'new'));

      final response = await http.get(Uri.parse('https://old.example.test/'));

      expect(response.body, 'new');
    });

    test('is returned unfollowed when followRedirects is off', () async {
      serveFakeHost(
        'old.example.test',
        const FakeResponse.redirect('https://new.example.test/'),
      );
      serveFakeHost('new.example.test', const FakeResponse(200, body: 'new'));

      final result = await _send(
        'GET',
        'https://old.example.test/',
        prepare: (request) => request.followRedirects = false,
      );

      expect(result.response.statusCode, 302);
      expect(result.response.isRedirect, isTrue);
      expect(result.response.redirects, isEmpty);
      expect(
        result.response.headers.value(HttpHeaders.locationHeader),
        'https://new.example.test/',
      );
      expect(fakeHostRequests, hasLength(1));
    });

    test('can be followed by hand with redirect()', () async {
      serveFakeHost(
        'old.example.test',
        const FakeResponse.redirect('https://new.example.test/'),
      );
      serveFakeHost('new.example.test', const FakeResponse(200, body: 'new'));
      final first = await _send(
        'GET',
        'https://old.example.test/',
        prepare: (request) => request.followRedirects = false,
      );

      final next = await first.response.redirect();

      expect(await next.transform(utf8.decoder).join(), 'new');
      expect(
        next.redirects.single.location,
        Uri.parse('https://new.example.test/'),
      );
    });

    test('resolves a relative Location against the request URL', () async {
      serveFakeHostWith(
        'api.example.test',
        (request) => request.url.path == '/v1/old'
            ? const FakeResponse.redirect('new?x=1')
            : FakeResponse(200, body: '${request.url}'),
      );

      final result = await _send('GET', 'https://api.example.test/v1/old');

      expect(result.body, 'https://api.example.test/v1/new?x=1');
      // dart:io records the Location as the server gave it.
      expect(result.response.redirects.single.location, Uri.parse('new?x=1'));
    });

    test('is followed to a loopback server', () async {
      final server = await _loopbackServer((request) {
        request.response
          ..write('local ${request.uri}')
          ..close();
      });
      serveFakeHost(
        'old.example.test',
        FakeResponse.redirect('http://127.0.0.1:${server.port}/here'),
      );

      final result = await _send('GET', 'https://old.example.test/');

      expect(result.body, 'local /here');
      expect(result.response.redirects, hasLength(1));
    });

    test('to a host that is not declared is refused', () async {
      expectNetworkRefusals();
      serveFakeHost(
        'old.example.test',
        const FakeResponse.redirect('https://example.com/'),
      );

      await expectLater(
        _send('GET', 'https://old.example.test/'),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('https://example.com/'),
          ),
        ),
      );
    });

    test('stops at maxRedirects', () async {
      serveFakeHostWith('hops.example.test', (request) {
        final hop = int.parse(request.url.pathSegments.single);
        return FakeResponse.redirect('https://hops.example.test/${hop + 1}');
      });

      await expectLater(
        _send(
          'GET',
          'https://hops.example.test/0',
          prepare: (request) => request.maxRedirects = 3,
        ),
        throwsA(
          isA<RedirectException>()
              .having(
                (error) => error.message,
                'message',
                'Redirect limit exceeded',
              )
              .having((error) => error.redirects, 'redirects', hasLength(3)),
        ),
      );
      expect(fakeHostRequests, hasLength(4));
    });

    test('that loops is stopped', () async {
      serveFakeHostWith(
        'loop.example.test',
        (request) => FakeResponse.redirect(
          request.url.path == '/a'
              ? 'https://loop.example.test/b'
              : 'https://loop.example.test/a',
        ),
      );

      await expectLater(
        _send('GET', 'https://loop.example.test/a'),
        throwsA(
          isA<RedirectException>().having(
            (error) => error.message,
            'message',
            'Redirect loop detected',
          ),
        ),
      );
    });

    test('without a Location header fails the request', () async {
      serveFakeHost('old.example.test', const FakeResponse(302));

      await expectLater(
        _send('GET', 'https://old.example.test/'),
        throwsA(isA<RedirectException>()),
      );
    });

    test('to a POST is followed only for 303, as a GET', () async {
      serveFakeHostWith(
        'api.example.test',
        (request) => switch (request.url.path) {
          '/see-other' => const FakeResponse.redirect(
            '/result',
            statusCode: 303,
          ),
          '/found' => const FakeResponse.redirect('/result'),
          _ => FakeResponse(200, body: '${request.method} ${request.body}'),
        },
      );

      final seeOther = await _send(
        'POST',
        'https://api.example.test/see-other',
        body: 'form',
      );
      final found = await _send(
        'POST',
        'https://api.example.test/found',
        body: 'form',
      );

      expect(seeOther.body, 'GET ');
      expect(seeOther.response.redirects.single.method, 'GET');
      expect(found.response.statusCode, 302);
      expect(found.response.isRedirect, isFalse);
    });

    test(
      'carries headers on, and credentials only to the same origin',
      () async {
        serveFakeHostWith(
          'old.example.test',
          (request) => switch (request.url.path) {
            '/same' => const FakeResponse.redirect(
              'https://old.example.test/target',
            ),
            '/other' => const FakeResponse.redirect(
              'https://new.example.test/target',
            ),
            _ => const FakeResponse(200),
          },
        );
        serveFakeHost('new.example.test', const FakeResponse(200));
        void prepare(HttpClientRequest request) {
          request.headers
            ..set('X-Trace', 'abc')
            ..set(HttpHeaders.authorizationHeader, 'Bearer secret');
        }

        final same = await _send(
          'GET',
          'https://old.example.test/same',
          prepare: prepare,
        );
        final other = await _send(
          'GET',
          'https://old.example.test/other',
          prepare: prepare,
        );

        expect(same.response.statusCode, 200);
        expect(other.response.statusCode, 200);
        final sameHop = fakeHostRequests[1];
        final otherHop = fakeHostRequests[3];
        expect(sameHop.headers['x-trace'], ['abc']);
        expect(sameHop.headers['authorization'], ['Bearer secret']);
        expect(otherHop.headers['x-trace'], ['abc']);
        expect(otherHop.headers['authorization'], isNull);
      },
    );
  });

  group('an aborted request', () {
    test('fails at close when aborted before it', () async {
      serveFakeHost('old.example.test', const FakeResponse(200));
      final request = RedirectFollowingRequest(
        FakeHostClientRequest('GET', Uri.parse('https://old.example.test/')),
        (method, url) => fail('no hop should open'),
      );

      request.abort();

      await expectLater(request.close(), throwsA(isA<HttpException>()));
      expect(fakeHostRequests, isEmpty);
    });

    test('opens no further hop once aborted mid-redirect', () async {
      serveFakeHost(
        'old.example.test',
        const FakeResponse.redirect('https://new.example.test/'),
      );
      serveFakeHost('new.example.test', const FakeResponse(200));
      late final RedirectFollowingRequest request;
      HttpClientRequest? hop;
      request = RedirectFollowingRequest(
        FakeHostClientRequest('GET', Uri.parse('https://old.example.test/')),
        (method, url) async {
          // The abort lands while the next hop is being opened.
          request.abort(const HttpException('stop'));
          return hop = FakeHostClientRequest(method, url);
        },
      );

      await expectLater(
        request.close(),
        throwsA(
          isA<HttpException>().having(
            (error) => error.message,
            'message',
            'stop',
          ),
        ),
      );
      // A turn passes with nothing listening to the hop: its failure must not
      // be left uncaught.
      await Future<void>.delayed(Duration.zero);
      await expectLater(hop!.done, throwsA(isA<HttpException>()));
      expect(fakeHostRequests.map((request) => request.url.host), [
        'old.example.test',
      ]);
    });
  });

  group('the harness client', () {
    test('does not answer a fake host over another scheme', () {
      serveFakeHost('api.example.test');
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      expect(
        () => client.getUrl(Uri.parse('ftp://api.example.test/')),
        throwsArgumentError,
      );
      expect(fakeHostRequests, isEmpty);
    });

    test('fails a redirect to a fake host over another scheme', () async {
      serveFakeHostWith(
        'api.example.test',
        (request) => const FakeResponse.redirect('ftp://api.example.test/'),
      );

      await expectLater(
        _send('GET', 'https://api.example.test/'),
        throwsArgumentError,
      );
      expect(fakeHostRequests, hasLength(1));
    });

    test('still throws an unsupported scheme synchronously', () {
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      expect(
        () => client.getUrl(Uri.parse('ftp://127.0.0.1/')),
        throwsArgumentError,
      );
    });
  });

  group('a loopback server that answers with a redirect', () {
    test('is followed to a declared fake host', () async {
      final server = await _loopbackServer((request) {
        request.response
          ..statusCode = HttpStatus.found
          ..headers.set(
            HttpHeaders.locationHeader,
            'https://api.example.test/x',
          )
          ..close();
      });
      serveFakeHost('api.example.test', const FakeResponse(200, body: 'fake'));

      final result = await _send('GET', 'http://127.0.0.1:${server.port}/');

      expect(result.body, 'fake');
      expect(
        result.response.redirects.single.location,
        Uri.parse('https://api.example.test/x'),
      );
    });

    test('is followed to another loopback path', () async {
      final server = await _loopbackServer((request) {
        if (request.uri.path == '/old') {
          request.response
            ..statusCode = HttpStatus.movedPermanently
            ..headers.set(HttpHeaders.locationHeader, '/new')
            ..close();
        } else {
          request.response
            ..write('at ${request.uri.path}')
            ..close();
        }
      });

      final result = await _send('GET', 'http://127.0.0.1:${server.port}/old');

      expect(result.body, 'at /new');
      expect(result.response.redirects.single.statusCode, 301);
    });

    test('is followed by package:http to a fake host', () async {
      final server = await _loopbackServer((request) {
        request.response
          ..statusCode = HttpStatus.temporaryRedirect
          ..headers.set(HttpHeaders.locationHeader, 'https://api.example.test/')
          ..close();
      });
      serveFakeHost('api.example.test', FakeResponse.json({'via': 'fake'}));

      final response = await http.get(
        Uri.parse('http://127.0.0.1:${server.port}/'),
      );

      expect(jsonDecode(response.body), {'via': 'fake'});
    });

    test('to a public host is still refused', () async {
      expectNetworkRefusals();
      final server = await _loopbackServer((request) {
        request.response
          ..statusCode = HttpStatus.found
          ..headers.set(HttpHeaders.locationHeader, 'https://example.com/')
          ..close();
      });

      await expectLater(
        _send('GET', 'http://127.0.0.1:${server.port}/'),
        throwsA(isA<StateError>()),
      );
    });
  });
}
