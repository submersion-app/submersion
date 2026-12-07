import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/equipment/data/services/inventory_photo_fetch.dart';

const _chunk = 1024 * 1024;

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
  test('a declared length over the cap is refused unread', () async {
    final body = _body(60);
    final client = MockClient.streaming(
      (request, _) async =>
          http.StreamedResponse(body.stream, 200, contentLength: 60 * _chunk),
    );

    final bytes = await fetchInventoryPhoto(
      Uri.parse('https://example.com/huge.tif'),
      const {},
      client: client,
    );

    expect(bytes, isNull);
    expect(body.read(), 0);
  });

  test('an undeclared body stops being read past the cap', () async {
    final body = _body(60);
    final client = MockClient.streaming(
      (request, _) async => http.StreamedResponse(body.stream, 200),
    );

    final bytes = await fetchInventoryPhoto(
      Uri.parse('https://example.com/huge.tif'),
      const {},
      client: client,
    );

    expect(bytes, isNull);
    expect(body.read(), lessThan(60));
  });

  test('a failure logs the host, never the query', () async {
    final messages = <String>[];
    final sub = LoggerService.logStream.listen((e) => messages.add(e.message));
    addTearDown(sub.cancel);
    final client = MockClient((_) async => http.Response('no', 403));

    await fetchInventoryPhoto(
      Uri.parse('https://photos.example.com/reg.jpg?k=s3cr3t'),
      const {},
      client: client,
    );
    await pumpEventQueue();

    expect(messages, isNotEmpty);
    expect(messages.join('\n'), isNot(contains('s3cr3t')));
    expect(messages.join('\n'), contains('photos.example.com'));
  });

  final url = Uri.parse('https://example.com/reg.jpg');

  test('returns the body of a successful response', () async {
    Map<String, String>? sent;
    final client = MockClient((request) async {
      sent = request.headers;
      return http.Response.bytes([1, 2, 3], 200);
    });

    final bytes = await fetchInventoryPhoto(url, const {
      'Authorization': 'Bearer t',
    }, client: client);

    expect(bytes, Uint8List.fromList([1, 2, 3]));
    expect(sent?['Authorization'], 'Bearer t');
  });

  test('a failed response is no photo', () async {
    final client = MockClient((_) async => http.Response('gone', 404));
    expect(await fetchInventoryPhoto(url, const {}, client: client), isNull);
  });

  test('a body over the cap is no photo', () async {
    final client = MockClient(
      (_) async =>
          http.Response.bytes(Uint8List(inventoryPhotoFetchMaxBytes + 1), 200),
    );
    expect(await fetchInventoryPhoto(url, const {}, client: client), isNull);
  });

  test('a network error is no photo', () async {
    final client = MockClient((_) async => throw http.ClientException('off'));
    expect(await fetchInventoryPhoto(url, const {}, client: client), isNull);
  });

  test('without a client it makes and closes its own', () async {
    // Nothing listens on port 1, so the request fails at once.
    final bytes = await fetchInventoryPhoto(
      Uri.parse('http://127.0.0.1:1/reg.jpg'),
      const {},
    );

    expect(bytes, isNull);
  });
}
