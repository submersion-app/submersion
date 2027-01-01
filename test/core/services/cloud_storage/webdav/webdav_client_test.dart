import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/services/cloud_storage/webdav/webdav_client.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_config.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_errors.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_tls.dart';

import '../../../../helpers/fake_webdav_server.dart';

WebDavConfig _config({String password = 'secret'}) => WebDavConfig(
  serverUrl: 'https://dav.test/dav',
  username: 'alice',
  password: password,
);

class _Recording extends http.BaseClient {
  _Recording(this.inner);
  final http.Client inner;
  final seen = <http.BaseRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    seen.add(request);
    return inner.send(request);
  }
}

class _HandshakeFailingClient extends http.BaseClient {
  _HandshakeFailingClient(this.recorder, this.details);
  final CertificateTrustRecorder recorder;
  final WebDavCertificateDetails details;
  int sends = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    sends++;
    recorder.evaluate(details);
    throw const HandshakeException('CERTIFICATE_VERIFY_FAILED');
  }
}

/// Takes the first body chunk, holds the stream paused for a while, then
/// drains the rest: a real socket under a slow link behaves like this.
class _PausingConsumer extends http.BaseClient {
  _PausingConsumer(this.whilePaused);
  final void Function() whilePaused;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = StreamIterator(request.finalize());
    await body.moveNext();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    whilePaused();
    while (await body.moveNext()) {}
    return http.StreamedResponse(const Stream.empty(), 201);
  }
}

void main() {
  late FakeWebDavServer server;
  late WebDavClient client;
  late Directory tmp;

  setUp(() async {
    server = FakeWebDavServer();
    client = WebDavClient(
      _config(),
      httpClient: server.client,
      backoff: (_) => Duration.zero,
    );
    tmp = await Directory.systemTemp.createTemp('webdav_client_test');
  });

  tearDown(() async {
    client.close();
    await tmp.delete(recursive: true);
  });

  test('uriFor percent-encodes segments under the DAV root', () {
    expect(
      client.uriFor('Submersion Media/a b.json').toString(),
      'https://dav.test/dav/Submersion%20Media/a%20b.json',
    );
    expect(client.uriFor('x', collection: true).path, '/dav/x/');
  });

  test(
    'round-trips bytes with Basic auth and creates missing parents on 409',
    () async {
      await client.putBytes('Submersion/deep/a b.json', utf8.encode('hello'));
      expect(
        server.files['/dav/Submersion/deep/a b.json'],
        utf8.encode('hello'),
      );
      expect(
        utf8.decode(await client.getBytes('Submersion/deep/a b.json')),
        'hello',
      );
      expect(server.captured.every((r) => !r.followRedirects), isTrue);
    },
  );

  test(
    'stat and listChildren decode names and work with absolute hrefs',
    () async {
      server
        ..absoluteHrefs = true
        ..seedFile('/dav/Submersion Media/x y.json', [1, 2, 3])
        ..seedCollection('/dav/Submersion Media/sub');
      final children = await client.listChildren('Submersion Media');
      expect(children.map((e) => e.name), unorderedEquals(['x y.json', 'sub']));
      final file = children.firstWhere((e) => !e.isCollection);
      expect(file.path, 'Submersion Media/x y.json');
      expect(file.sizeBytes, 3);
      expect(await client.stat('Submersion Media/missing.json'), isNull);
      expect((await client.stat(''))!.isCollection, isTrue);
    },
  );

  test(
    'a server that echoes the DAV root in another case still lists it',
    () async {
      server
        ..seedFile('/dav/Submersion/a.json', [1, 2])
        ..hrefPath = ((p) => p.replaceFirst('/dav', '/DAV'));
      final children = await client.listChildren('Submersion');
      expect(children.map((e) => e.path), ['Submersion/a.json']);
      expect((await client.stat('Submersion/a.json'))?.sizeBytes, 2);
    },
  );

  test('a missing DAV root is a notFound naming the address', () async {
    server.collections.remove('/dav');
    await expectLater(
      client.stat(''),
      throwsA(
        isA<WebDavException>()
            .having((e) => e.code, 'code', WebDavErrorCode.notFound)
            .having((e) => e.message, 'message', contains('Check the address')),
      ),
    );
  });

  test('ensureCollection creates nested levels once and caches them', () async {
    await client.ensureCollection('a/b/c');
    expect(
      server.collections,
      containsAll(['/dav/a', '/dav/a/b', '/dav/a/b/c']),
    );
    final before = server.count('MKCOL');
    await client.ensureCollection('a/b/c');
    expect(server.count('MKCOL'), before);
  });

  group('a server that answers 405 for a missing parent (#6078)', () {
    setUp(() => server.missingParentStatus = 405);

    test('ensureCollection still creates every level', () async {
      await client.ensureCollection('a/b/c');
      expect(
        server.collections,
        containsAll(['/dav/a', '/dav/a/b', '/dav/a/b/c']),
      );
    });

    test('a 405 for a collection that is there costs no extra MKCOL', () async {
      server.seedCollection('/dav/a/b');
      await client.ensureCollection('a/b');
      expect(server.count('MKCOL'), 1);
    });

    test('a collection the server will not make is an error, not '
        'cached as made', () async {
      server.methodStatuses['MKCOL'] = 405;
      for (var i = 0; i < 2; i++) {
        await expectLater(
          client.ensureCollection('Submersion Media'),
          throwsA(
            isA<WebDavException>()
                .having((e) => e.code, 'code', WebDavErrorCode.conflict)
                .having(
                  (e) => e.message,
                  'message',
                  contains('Submersion Media'),
                ),
          ),
        );
      }
    });

    test('a PUT into a collection removed behind the cache recreates it and '
        'retries', () async {
      await client.ensureCollection('a/b');
      server.collections.removeWhere((c) => c.startsWith('/dav/a'));
      await client.putBytes('a/b/x.json', Uint8List.fromList([7]));
      expect(server.files['/dav/a/b/x.json'], [7]);
    });
  });

  test('a PUT refused with 405 while its folder is there is sent only '
      'once', () async {
    // 405 is also how a server refuses the PUT itself (a read-only share):
    // sending the body again would upload a whole video twice for nothing.
    server
      ..seedCollection('/dav/a')
      ..methodStatuses['PUT'] = 405;
    for (final path in ['a/x.json', 'x.json']) {
      server.captured.clear();
      await expectLater(
        client.putBytes(path, Uint8List.fromList([7])),
        throwsA(
          isA<WebDavException>().having((e) => e.statusCode, 'status', 405),
        ),
      );
      expect(server.count('PUT'), 1, reason: path);
    }
  });

  test('ensureCollection accepts an existing collection on a server that '
      'redirects an address without its trailing slash', () async {
    server
      ..seedCollection('/dav/Submersion')
      ..redirectsSlashlessCollections = true;
    await client.ensureCollection('Submersion');

    final readOnly = WebDavClient(
      _config(),
      httpClient: _RefuseMkcol(server.client),
      backoff: (_) => Duration.zero,
    );
    addTearDown(readOnly.close);
    await readOnly.ensureCollection('Submersion');
  });

  for (final refusal in [401, 403]) {
    test('a folder the login may use but not look at still counts as there '
        '(PROPFIND $refusal)', () async {
      // The parent of a shared library, say: MKCOL says 405, it exists, and
      // the look that would confirm it is refused.
      server
        ..seedCollection('/dav/shared')
        ..methodStatuses['PROPFIND'] = refusal;
      await client.ensureCollection('shared');
      await client.ensureCollection('shared/site-sync');
      expect(server.collections, contains('/dav/shared/site-sync'));

      server.methodStatuses['PUT'] = 405;
      await expectLater(
        client.putBytes('shared/x.json', Uint8List.fromList([7])),
        throwsA(
          isA<WebDavException>().having((e) => e.statusCode, 'status', 405),
        ),
      );
      expect(server.count('PUT'), 1);

      // A refused MKCOL proves nothing, so there the refusal stands.
      server.methodStatuses['MKCOL'] = 403;
      await expectLater(
        client.ensureCollection('unknown'),
        throwsA(
          isA<WebDavException>().having(
            (e) => e.code,
            'code',
            WebDavErrorCode.forbidden,
          ),
        ),
      );
    });
  }

  test('putFile streams with Content-Length and reports progress', () async {
    // MockClient re-buffers every request, so record the ORIGINAL request
    // to see that it was streamed with an explicit length.
    final recording = _Recording(server.client);
    final streaming = WebDavClient(
      _config(),
      httpClient: recording,
      backoff: (_) => Duration.zero,
    );
    addTearDown(streaming.close);
    final source = File(p.join(tmp.path, 'big.bin'));
    await source.writeAsBytes(List<int>.generate(300000, (i) => i % 251));
    int? last;
    await streaming.putFile(
      'Submersion/big.bin',
      source,
      onProgress: (sent, total) => last = sent,
    );
    final put = recording.seen.lastWhere((r) => r.method == 'PUT');
    // Not a buffered http.Request: the body is streamed from the file.
    expect(put, isNot(isA<http.Request>()));
    expect(put.contentLength, 300000);
    expect(server.files['/dav/Submersion/big.bin']!.length, 300000);
    expect(last, 300000);
  });

  test(
    'getToFile writes the file and leaves nothing behind on failure',
    () async {
      server.seedFile('/dav/Submersion/a.bin', [9, 8, 7]);
      final dest = File(p.join(tmp.path, 'a.bin'));
      await client.getToFile('Submersion/a.bin', dest);
      expect(await dest.readAsBytes(), [9, 8, 7]);

      final missing = File(p.join(tmp.path, 'missing.bin'));
      await expectLater(
        client.getToFile('Submersion/nope.bin', missing),
        throwsA(isA<WebDavException>()),
      );
      expect(await missing.exists(), isFalse);
    },
  );

  test('delete of a missing path succeeds', () async {
    await client.delete('Submersion/nope.json');
  });

  test('401 asks for an app password and never prints the password', () async {
    final bad = WebDavClient(
      _config(password: 'wrong'),
      httpClient: server.client,
      backoff: (_) => Duration.zero,
    );
    addTearDown(bad.close);
    try {
      await bad.getBytes('x');
      fail('expected a WebDavException');
    } on WebDavException catch (e) {
      expect(e.code, WebDavErrorCode.unauthorized);
      expect(e.displayMessage, contains('HTTP 401'));
      expect(e.toString(), isNot(contains('wrong')));
    }
  });

  test('a redirect is reported with its target, not followed', () async {
    server
      ..forcedStatuses.add(301)
      ..forcedHeaders = {'location': 'https://dav.test/dav2/'};
    await expectLater(
      client.stat(''),
      throwsA(
        isA<WebDavException>()
            .having((e) => e.code, 'code', WebDavErrorCode.redirected)
            .having(
              (e) => e.message,
              'message',
              contains('https://dav.test/dav2/'),
            ),
      ),
    );
  });

  test('413 names the refused size', () async {
    server.maxPutBytes = 10;
    await expectLater(
      client.putBytes('Submersion/a.bin', Uint8List(2 * 1024 * 1024)),
      throwsA(
        isA<WebDavException>()
            .having((e) => e.code, 'code', WebDavErrorCode.tooLarge)
            .having((e) => e.message, 'message', contains('2 MB')),
      ),
    );
  });

  test('5xx and transport errors retry; 507 does not', () async {
    server.forcedStatuses.addAll([503, 503]);
    await client.stat('');
    expect(server.count('PROPFIND'), 3);

    server.forcedStatuses.add(507);
    await expectLater(
      client.putBytes('x', Uint8List(1)),
      throwsA(isA<WebDavException>()),
    );
    expect(server.count('PUT'), 1);

    server
      ..throwNext = const SocketException('down')
      ..throwCount = 6;
    await expectLater(
      client.stat(''),
      throwsA(
        isA<WebDavException>().having(
          (e) => e.code,
          'code',
          WebDavErrorCode.unreachable,
        ),
      ),
    );
  });

  test('a PROPFIND answered with HTML is not a WebDAV endpoint', () async {
    final html = WebDavClient(
      _config(),
      httpClient: MockClient(
        (_) async => http.Response('<html>login</html>', 200),
      ),
      backoff: (_) => Duration.zero,
    );
    addTearDown(html.close);
    await expectLater(
      html.stat(''),
      throwsA(
        isA<WebDavException>().having(
          (e) => e.code,
          'code',
          WebDavErrorCode.notWebDav,
        ),
      ),
    );
  });

  test(
    'an untrusted certificate surfaces its details and is not retried',
    () async {
      final config = _config();
      final recorder = CertificateTrustRecorder.forConfig(config);
      final failing = _HandshakeFailingClient(
        recorder,
        WebDavCertificateDetails(
          host: 'dav.test',
          port: 443,
          sha256: 'ab' * 32,
          subject: 'CN=dav.test',
          issuer: 'CN=dav.test',
          startValidity: DateTime.utc(2026),
          endValidity: DateTime.utc(2027),
        ),
      );
      final pinned = WebDavClient(
        config,
        httpClient: failing,
        trustRecorder: recorder,
        backoff: (_) => Duration.zero,
      );
      addTearDown(pinned.close);
      await expectLater(
        pinned.stat(''),
        throwsA(
          isA<WebDavUntrustedCertificateException>().having(
            (e) => e.certificate.sha256,
            'sha',
            'ab' * 32,
          ),
        ),
      );
      expect(failing.sends, 1);
    },
  );

  test(
    'putFile reads the file only as fast as the transport takes it',
    () async {
      final source = File(p.join(tmp.path, 'video.bin'));
      const total = 8 * 1024 * 1024;
      await source.writeAsBytes(Uint8List(total));
      var sent = 0;
      int? sentWhilePaused;
      final slow = WebDavClient(
        _config(),
        httpClient: _PausingConsumer(() => sentWhilePaused = sent),
        backoff: (_) => Duration.zero,
      );
      addTearDown(slow.close);
      await slow.putFile(
        'Submersion/video.bin',
        source,
        onProgress: (s, _) => sent = s,
      );
      expect(
        sentWhilePaused,
        lessThan(total ~/ 2),
        reason: 'the whole file was read while the transport sat paused',
      );
      expect(sent, total);
    },
  );

  test('upload deadlines scale with the body size', () {
    expect(WebDavClient.deadlineFor('GET', null), const Duration(seconds: 30));
    expect(
      WebDavClient.deadlineFor('PUT', 1024 * 1024),
      const Duration(minutes: 10),
    );
    expect(
      WebDavClient.deadlineFor('PUT', 1 << 30),
      greaterThan(const Duration(hours: 2)),
    );
  });

  test('a large error page is read only as far as the excerpt needs', () async {
    var pulled = 0;
    Stream<List<int>> largePage() async* {
      for (var i = 0; i < 2000; i++) {
        pulled++;
        yield List<int>.filled(4096, 0x41);
      }
    }

    final client = WebDavClient(
      _config(),
      httpClient: MockClient.streaming(
        (request, body) async => http.StreamedResponse(largePage(), 418),
      ),
      backoff: (_) => Duration.zero,
    );
    addTearDown(client.close);
    await expectLater(
      client.getBytes('x'),
      throwsA(
        isA<WebDavException>().having((e) => e.statusCode, 'status', 418),
      ),
    );
    expect(pulled, lessThan(10), reason: 'the whole 8 MB page was read');
  });

  test(
    'ensureCollection accepts an existing collection it may not create',
    () async {
      // Read-only credentials: the server refuses MKCOL with 403 even for a
      // collection that is there.
      server.seedCollection('/dav/site-sync');
      final readOnly = WebDavClient(
        _config(),
        httpClient: _RefuseMkcol(server.client),
        backoff: (_) => Duration.zero,
      );
      addTearDown(readOnly.close);
      await readOnly.ensureCollection('site-sync');
      await expectLater(
        readOnly.ensureCollection('missing'),
        throwsA(
          isA<WebDavException>().having(
            (e) => e.code,
            'code',
            WebDavErrorCode.forbidden,
          ),
        ),
      );
    },
  );
}

/// A server that refuses every MKCOL, as read-only credentials make it.
class _RefuseMkcol extends http.BaseClient {
  _RefuseMkcol(this.inner);

  final http.Client inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.method == 'MKCOL') {
      return http.StreamedResponse(const Stream.empty(), 403);
    }
    return inner.send(request);
  }
}
