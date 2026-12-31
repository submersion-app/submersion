import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/equipment/data/services/inventory_photo_fetch.dart';
import 'package:submersion/features/media/data/services/network_credentials_service.dart';
import 'package:submersion/features/media/data/services/network_url_resolver.dart';

const _chunk = 1024 * 1024;

/// The start of a JPEG: what a photo server sends.
final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);

/// Saved credentials per host, as the credentials service keeps them.
class _Creds implements NetworkCredentialsService {
  _Creds(this.byHost);

  final Map<String, Map<String, String>> byHost;

  @override
  Future<Map<String, String>?> headersFor(Uri uri) async => byHost[uri.host];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

NetworkUrlResolver _resolver(
  http.Client client, [
  Map<String, Map<String, String>> creds = const {},
]) => NetworkUrlResolver(client: client, credentials: _Creds(creds));

/// A body of [chunks] one-MiB chunks that counts how many were read.
({Stream<List<int>> stream, int Function() read}) _body(int chunks) {
  var read = 0;
  Stream<List<int>> stream() async* {
    for (var i = 0; i < chunks; i++) {
      read++;
      yield Uint8List(_chunk);
    }
  }

  return (stream: stream(), read: () => read);
}

void main() {
  final url = Uri.parse('https://example.com/reg.jpg');

  test('a redirect to another host carries none of the first host\'s '
      'credentials', () async {
    final sent = <String, String?>{};
    final client = MockClient((request) async {
      sent[request.url.host] = request.headers['Authorization'];
      return request.url.host == 'example.com'
          ? http.Response('', 302, headers: {'location': 'https://cdn.test/r'})
          : http.Response.bytes(_jpeg, 200);
    });

    final bytes = await fetchInventoryPhoto(
      _resolver(client, {
        'example.com': {'Authorization': 'Bearer t'},
      }),
      url,
    );

    expect(bytes, _jpeg);
    expect(sent, {'example.com': 'Bearer t', 'cdn.test': null});
  });

  test('returns the body, sent with the host\'s credentials', () async {
    Map<String, String>? sent;
    final client = MockClient((request) async {
      sent = request.headers;
      return http.Response.bytes(_jpeg, 200);
    });

    final bytes = await fetchInventoryPhoto(
      _resolver(client, {
        'example.com': {'Authorization': 'Bearer t'},
      }),
      url,
    );

    expect(bytes, _jpeg);
    expect(sent?['Authorization'], 'Bearer t');
  });

  test('a declared length over the cap is refused before its body', () async {
    final body = _body(60);
    final client = MockClient.streaming(
      (request, _) async =>
          http.StreamedResponse(body.stream, 200, contentLength: 60 * _chunk),
    );

    expect(await fetchInventoryPhoto(_resolver(client), url), isNull);
    // Cancelling the body starts it, so its first chunk is all that runs.
    expect(body.read(), lessThanOrEqualTo(1));
  });

  test('an undeclared body stops being read past the cap', () async {
    final body = _body(60);
    final client = MockClient.streaming(
      (request, _) async => http.StreamedResponse(body.stream, 200),
    );

    expect(await fetchInventoryPhoto(_resolver(client), url), isNull);
    expect(body.read(), lessThan(60));
  });

  test('a failure logs the host, never the query', () async {
    final messages = <String>[];
    final sub = LoggerService.logStream.listen((e) => messages.add(e.message));
    addTearDown(sub.cancel);
    final client = MockClient((_) async => http.Response('no', 403));

    await fetchInventoryPhoto(
      _resolver(client),
      Uri.parse('https://photos.example.com/reg.jpg?k=s3cr3t'),
    );
    await pumpEventQueue();

    expect(messages, isNotEmpty);
    expect(messages.join('\n'), isNot(contains('s3cr3t')));
    expect(messages.join('\n'), contains('photos.example.com'));
  });

  test('a sign-in page served as a success is no photo', () async {
    final client = MockClient(
      (_) async => http.Response(
        '<html><body>Sign in</body></html>',
        200,
        headers: {'content-type': 'text/html'},
      ),
    );
    expect(await fetchInventoryPhoto(_resolver(client), url), isNull);
  });

  test(
    'bytes that are not an image are no photo, whatever the label',
    () async {
      final client = MockClient(
        (_) async => http.Response.bytes(
          [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
          200,
          headers: {'content-type': 'image/jpeg'},
        ),
      );
      expect(await fetchInventoryPhoto(_resolver(client), url), isNull);
    },
  );

  test('an image under a binary label is a photo', () async {
    final client = MockClient(
      (_) async => http.Response.bytes(
        _jpeg,
        200,
        headers: {'content-type': 'application/octet-stream'},
      ),
    );
    expect(await fetchInventoryPhoto(_resolver(client), url), _jpeg);
  });

  test('a failed response is no photo', () async {
    final client = MockClient((_) async => http.Response('gone', 404));
    expect(await fetchInventoryPhoto(_resolver(client), url), isNull);
  });

  test('a refused sign-in is no photo', () async {
    final client = MockClient((_) async => http.Response('', 401));
    expect(await fetchInventoryPhoto(_resolver(client), url), isNull);
  });

  test('a network error is no photo', () async {
    final client = MockClient((_) async => throw http.ClientException('off'));
    expect(await fetchInventoryPhoto(_resolver(client), url), isNull);
  });
}
