import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/features/equipment/data/services/inventory_photo_fetch.dart';

void main() {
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
}
