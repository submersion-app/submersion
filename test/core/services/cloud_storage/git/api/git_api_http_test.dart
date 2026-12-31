import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_api_http.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_api_support.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';

void main() {
  GitErrorCode code(
    int status, {
    Map<String, String> headers = const {},
    String body = '',
  }) => gitApiError(status, headers, body, host: 'h').code;

  GitApiHttp api(
    Future<http.Response> Function(http.Request) handler, {
    String root = 'https://git.example.org/api/v4/projects/a%2Fb',
  }) {
    final api = GitApiHttp(
      root: root,
      token: 's3cret',
      client: MockClient(handler),
    );
    addTearDown(api.close);
    return api;
  }

  test('each refusal has its own meaning', () {
    expect(code(401), GitErrorCode.unauthorized);
    expect(code(403), GitErrorCode.forbidden);
    expect(code(404), GitErrorCode.notFound);
    expect(code(413), GitErrorCode.tooLarge);
    expect(code(423), GitErrorCode.forbidden);
    expect(code(500), GitErrorCode.server);
    expect(code(503), GitErrorCode.server);
    expect(code(418), GitErrorCode.unexpected);
  });

  test('a limit is recognised however the host words it', () {
    expect(code(429), GitErrorCode.rateLimited);
    expect(code(403, headers: {'retry-after': '60'}), GitErrorCode.rateLimited);
    expect(
      code(403, headers: {'x-ratelimit-remaining': '0'}),
      GitErrorCode.rateLimited,
    );
    expect(
      code(403, headers: {'x-ratelimit-remaining': '12'}),
      GitErrorCode.forbidden,
    );
    expect(
      code(403, body: 'You have exceeded a secondary rate limit'),
      GitErrorCode.rateLimited,
    );
  });

  test('a refusal that repeats the token does not pass it on', () async {
    final failing = api((_) async => http.Response('bad s3cret here', 401));
    await expectLater(
      failing.call('GET', '/x'),
      throwsA(
        isA<GitException>()
            .having((e) => e.serverReason, 'reason', 'bad *** here')
            .having((e) => '$e', 'text', isNot(contains('s3cret'))),
      ),
    );
  });

  test('an encoded project path is not encoded again', () async {
    late http.Request sent;
    final ok = api((request) async {
      sent = request;
      return http.Response('{}', 200);
    });
    await ok.call('GET', '/tree', query: {'path': 'a b'});
    expect(
      '${sent.url}',
      'https://git.example.org/api/v4/projects/a%2Fb/tree?path=a+b',
    );
    expect(sent.headers['Authorization'], 'Bearer s3cret');
  });

  test('a request without the token does not carry it', () async {
    late http.Request sent;
    final ok = api((request) async {
      sent = request;
      return http.Response('{}', 200);
    });
    await ok.send('GET', '', auth: false);
    expect(sent.headers.keys, isNot(contains('Authorization')));
  });

  test('a branch position is never answered from a cache', () async {
    final urls = <Uri>[];
    final ok = api((request) async {
      urls.add(request.url);
      return http.Response('{}', 200);
    });
    await ok.call('GET', '/ref', fresh: true);
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await ok.call('GET', '/ref', fresh: true);
    expect(urls.toSet(), hasLength(2));
  });

  test('a request the browser blocks reads as an unreachable host', () async {
    final blocked = api((_) => throw http.ClientException('XMLHttpRequest'));
    await expectLater(
      blocked.call('GET', '/x'),
      throwsA(
        isA<GitException>()
            .having((e) => e.code, 'code', GitErrorCode.unreachable)
            .having((e) => e.host, 'host', 'git.example.org'),
      ),
    );
  });

  test(
    'a certificate that is not trusted reads as an unreachable host',
    () async {
      final untrusted = api((_) => throw const HandshakeException('bad cert'));
      await expectLater(
        untrusted.call('GET', '/x'),
        throwsA(
          isA<GitException>()
              .having((e) => e.code, 'code', GitErrorCode.unreachable)
              .having((e) => e.cause, 'cause', isA<TlsException>()),
        ),
      );
    },
  );

  test('an object id that is none is an error, not a crash', () {
    for (final hex in ['', 'main', 'g' * 40]) {
      expect(
        () => gitHostId(hex),
        throwsA(
          isA<GitException>().having(
            (e) => e.code,
            'code',
            GitErrorCode.unexpected,
          ),
        ),
        reason: hex,
      );
    }
  });

  test('a page where JSON was expected is an error, not a crash', () async {
    final page = api((_) async => http.Response('<html>', 200));
    final reply = await page.call('GET', '/x');
    expect(() => reply.json, throwsA(isA<GitException>()));
    final list = api((_) async => http.Response(jsonEncode([1]), 200));
    final other = await list.call('GET', '/x');
    expect(() => other.object, throwsA(isA<GitException>()));
  });
}
