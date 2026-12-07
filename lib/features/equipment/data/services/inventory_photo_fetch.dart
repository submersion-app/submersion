import 'dart:async';
import 'dart:typed_data';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/services/network_url_resolver.dart';

const _log = LoggerService('InventoryPhotoFetch');

/// The largest photo the inventory downloads from a URL: past this it is
/// not a gear photo, and holding it would only cost memory.
const inventoryPhotoFetchMaxBytes = 50 * 1024 * 1024;

const _timeout = Duration(seconds: 30);

/// The bytes at [url], a gear photo linked by URL; null when the server says
/// no, the body is over [inventoryPhotoFetchMaxBytes], the time runs out or
/// the network fails. Never throws.
///
/// Fetched through [resolver], the app's one path for network media: it
/// follows each redirect itself and looks credentials up for every hop, so
/// one host's sign-in never travels to another, and it drops a body as soon
/// as it passes the cap. Logs name only the host: a URL's query may carry a
/// signature or a token.
Future<Uint8List?> fetchInventoryPhoto(
  NetworkUrlResolver resolver,
  Uri url,
) async {
  try {
    final result = await resolver.fetch(
      url,
      maxBytes: inventoryPhotoFetchMaxBytes,
      timeout: _timeout,
    );
    switch (result) {
      case NetworkBytesOk(:final bytes):
        return bytes;
      case NetworkBytesUnauthenticated():
        _log.warning('Photo from ${url.host} needs a sign-in');
      case NetworkBytesError(:final statusCode):
        _log.warning(
          'Photo from ${url.host} not fetched'
          '${statusCode == null ? '' : ' (HTTP $statusCode)'}',
        );
    }
  } on Object catch (e) {
    _log.warning('Photo from ${url.host} not fetched: ${e.runtimeType}');
  }
  return null;
}
