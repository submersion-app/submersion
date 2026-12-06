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
///
/// The body is read as a stream and dropped as soon as it passes the cap, so
/// a link to a huge file never sits whole in memory. Logs name only the
/// host: a URL's query may carry a signature or a token.
Future<Uint8List?> fetchInventoryPhoto(
  Uri url,
  Map<String, String> headers, {
  http.Client? client,
}) async {
  final httpClient = client ?? _newClient();
  try {
    return await _read(httpClient, url, headers).timeout(_timeout);
  } on Object catch (e) {
    final reason = e is http.ClientException ? e.message : '${e.runtimeType}';
    _log.warning('Photo from ${url.host} not fetched: $reason');
    return null;
  } finally {
    if (client == null) httpClient.close();
  }
}

Future<Uint8List?> _read(
  http.Client client,
  Uri url,
  Map<String, String> headers,
) async {
  final request = http.Request('GET', url)..headers.addAll(headers);
  final response = await client.send(request);
  if (response.statusCode != 200) {
    _log.warning('Photo from ${url.host} answered ${response.statusCode}');
    return null;
  }
  final declared = response.contentLength;
  if (declared != null && declared > inventoryPhotoFetchMaxBytes) {
    _log.warning('Photo from ${url.host} is too large to print');
    return null;
  }
  final body = BytesBuilder(copy: false);
  // Leaving the loop cancels the stream, so a body past the cap is never
  // read to its end.
  await for (final chunk in response.stream) {
    if (body.length + chunk.length > inventoryPhotoFetchMaxBytes) {
      _log.warning('Photo from ${url.host} is too large to print');
      return null;
    }
    body.add(chunk);
  }
  return body.takeBytes();
}

http.Client _newClient() => http.Client();
