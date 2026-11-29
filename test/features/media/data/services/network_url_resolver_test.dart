import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/features/media/data/services/network_url_resolver.dart';
import 'package:submersion/features/media/data/services/network_credentials_service.dart';

class _StubCreds implements NetworkCredentialsService {
  _StubCreds(this.headers);
  final Map<String, String>? headers;
  @override
  Future<Map<String, String>?> headersFor(Uri uri) async => headers;
  @override
  noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  group('NetworkUrlResolver.fetch with a time limit (issue #5127)', () {
    test('a body that stops coming is cancelled once the time is up', () async {
      var cancelled = false;
      final body = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      body.add(const [1, 2]);
      final resolver = NetworkUrlResolver(
        client: MockClient.streaming(
          (request, _) async => http.StreamedResponse(body.stream, 200),
        ),
        credentials: _StubCreds(null),
      );

      final result = await resolver.fetch(
        Uri.parse('https://example.com/a.jpg'),
        timeout: const Duration(milliseconds: 50),
      );

      expect(result, isA<NetworkBytesError>());
      expect((result as NetworkBytesError).message, 'timed out');
      expect(cancelled, isTrue);
      await body.close();
    });

    test('a server that never answers is given up on', () async {
      final resolver = NetworkUrlResolver(
        client: MockClient.streaming(
          (request, _) => Completer<http.StreamedResponse>().future,
        ),
        credentials: _StubCreds(null),
      );

      final result = await resolver.fetch(
        Uri.parse('https://example.com/a.jpg'),
        timeout: const Duration(milliseconds: 50),
      );

      expect(result, isA<NetworkBytesError>());
    });

    test('an answer within the time is read whole', () async {
      final resolver = NetworkUrlResolver(
        client: MockClient((request) async => http.Response.bytes([9], 200)),
        credentials: _StubCreds(null),
      );

      final result = await resolver.fetch(
        Uri.parse('https://example.com/a.jpg'),
        timeout: const Duration(seconds: 5),
      );

      expect((result as NetworkBytesOk).bytes, [9]);
    });
  });

  group('NetworkUrlResolver.fetch with a size limit (issue #5127)', () {
    NetworkUrlResolver resolver(http.StreamedResponse Function() answer) =>
        NetworkUrlResolver(
          client: MockClient.streaming((request, body) async => answer()),
          credentials: _StubCreds(null),
        );

    http.StreamedResponse streamed(
      List<int> bytes, {
      bool declareLength = true,
      int status = 200,
    }) => http.StreamedResponse(
      Stream.fromIterable([
        for (var i = 0; i < bytes.length; i += 4)
          bytes.sublist(i, i + 4 > bytes.length ? bytes.length : i + 4),
      ]),
      status,
      contentLength: declareLength ? bytes.length : null,
      headers: {'content-type': 'image/jpeg'},
    );

    final url = Uri.parse('https://example.com/a.jpg');

    test('an answer within the limit is read whole', () async {
      final result = await resolver(
        () => streamed(List.filled(10, 1)),
      ).fetch(url, maxBytes: 10);

      expect((result as NetworkBytesOk).bytes, List.filled(10, 1));
      expect(result.contentType, 'image/jpeg');
    });

    test('a server saying it is larger is not read', () async {
      final result = await resolver(
        () => streamed(List.filled(11, 1)),
      ).fetch(url, maxBytes: 10);

      expect(result, isA<NetworkBytesError>());
    });

    test('an answer of no stated size stops once past the limit', () async {
      final result = await resolver(
        () => streamed(List.filled(40, 1), declareLength: false),
      ).fetch(url, maxBytes: 10);

      expect(result, isA<NetworkBytesError>());
    });

    test('a refusal is still told as one', () async {
      final result = await resolver(
        () => streamed(const [], status: 401),
      ).fetch(url, maxBytes: 10);

      expect(result, isA<NetworkBytesUnauthenticated>());
    });
  });

  group('NetworkUrlResolver.fetch', () {
    test('returns BytesData on 200', () async {
      final body = utf8.encode('hello');
      final client = MockClient(
        (req) async => http.Response.bytes(
          body,
          200,
          headers: {'content-type': 'image/jpeg'},
        ),
      );
      final resolver = NetworkUrlResolver(
        client: client,
        credentials: _StubCreds(null),
      );
      final result = await resolver.fetch(
        Uri.parse('https://example.com/a.jpg'),
      );
      expect(result, isA<NetworkBytesOk>());
      final ok = result as NetworkBytesOk;
      expect(ok.bytes, body);
      expect(ok.contentType, 'image/jpeg');
    });

    test('returns Unauthenticated on 401', () async {
      final client = MockClient((req) async => http.Response('', 401));
      final resolver = NetworkUrlResolver(
        client: client,
        credentials: _StubCreds(null),
      );
      expect(
        await resolver.fetch(Uri.parse('https://example.com/a.jpg')),
        isA<NetworkBytesUnauthenticated>(),
      );
    });

    test('attaches credentials when host is known', () async {
      Map<String, String>? seenHeaders;
      final client = MockClient((req) async {
        seenHeaders = req.headers;
        return http.Response.bytes(const [1, 2, 3], 200);
      });
      final resolver = NetworkUrlResolver(
        client: client,
        credentials: _StubCreds({'Authorization': 'Bearer x'}),
      );
      await resolver.fetch(Uri.parse('https://example.com/a.jpg'));
      expect(seenHeaders!['Authorization'], 'Bearer x');
    });

    test('records finalUrl when redirect chain ends elsewhere', () async {
      // 3 redirects then 200.
      var hops = 0;
      final client = MockClient((req) async {
        hops += 1;
        if (hops < 3) {
          return http.Response(
            '',
            302,
            headers: {'location': 'https://cdn.example.com/a.jpg'},
          );
        }
        return http.Response.bytes(const [1], 200);
      });
      final resolver = NetworkUrlResolver(
        client: client,
        credentials: _StubCreds(null),
      );
      final result = await resolver.fetch(
        Uri.parse('https://example.com/a.jpg'),
      );
      final ok = result as NetworkBytesOk;
      expect(ok.finalUrl, 'https://cdn.example.com/a.jpg');
    });

    test('aborts after 5 redirects', () async {
      final client = MockClient(
        (req) async => http.Response(
          '',
          302,
          headers: {'location': 'https://example.com/loop'},
        ),
      );
      final resolver = NetworkUrlResolver(
        client: client,
        credentials: _StubCreds(null),
      );
      expect(
        await resolver.fetch(Uri.parse('https://example.com/start')),
        isA<NetworkBytesError>(),
      );
    });

    test('returns NetworkError on >= 500', () async {
      final client = MockClient((req) async => http.Response('', 503));
      final resolver = NetworkUrlResolver(
        client: client,
        credentials: _StubCreds(null),
      );
      expect(
        await resolver.fetch(Uri.parse('https://example.com/a.jpg')),
        isA<NetworkBytesError>(),
      );
    });
  });
}
