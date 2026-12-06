import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'package:submersion/core/services/logger_service.dart';

const _log = LoggerService('InventoryPhotoFetch');

/// The largest photo the inventory downloads from a URL: past this it is
/// not a gear photo, and holding it would only cost memory.
const inventoryPhotoFetchMaxBytes = 50 * 1024 * 1024;

const _timeout = Duration(seconds: 30);

/// The bytes at [url], a gear photo linked by URL, sent with [headers]; null
/// when the server says no, the body is over [inventoryPhotoFetchMaxBytes],
/// or the network fails. Never throws.
Future<Uint8List?> fetchInventoryPhoto(
  Uri url,
  Map<String, String> headers, {
  http.Client? client,
}) async {
  final httpClient = client ?? _newClient();
  try {
    final response = await httpClient
        .get(url, headers: headers)
        .timeout(_timeout);
    if (response.statusCode != 200) {
      _log.warning('Photo $url answered ${response.statusCode}');
      return null;
    }
    if (response.bodyBytes.length > inventoryPhotoFetchMaxBytes) {
      _log.warning('Photo $url is too large to print');
      return null;
    }
    return response.bodyBytes;
  } on Object catch (e) {
    _log.warning('Photo $url not fetched: $e');
    return null;
  } finally {
    if (client == null) httpClient.close();
  }
}

http.Client _newClient() => http.Client();
