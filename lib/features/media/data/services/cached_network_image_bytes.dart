import 'dart:typed_data';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/species_id/data/services/network_identification_image.dart';

const _log = LoggerService('CachedNetworkImageBytes');

/// The photo at [url] as `cached_network_image` last stored it, which is
/// what the app draws without a connection; null when it holds none, or
/// what it holds is not an image. Never throws.
///
/// Null after [timeout] too: a cache whose index cannot be opened or read
/// never answers, and the photo may still be there to download.
///
/// Logs name only the host, as a web address, which the masking of a problem
/// report knows: a URL's query may carry a signature or a token.
Future<Uint8List?> cachedNetworkImageBytes(
  Uri url, {
  BaseCacheManager? cache,
  Duration timeout = const Duration(seconds: 5),
}) async {
  try {
    // The key CachedNetworkImage stores under when it is given none.
    final held = await (cache ?? DefaultCacheManager())
        .getFileFromCache(url.toString())
        .timeout(timeout);
    final bytes = await held?.file.readAsBytes();
    return bytes != null && looksLikeImage(bytes) ? bytes : null;
  } on Object catch (e) {
    _log.warning(
      'Cached photo from ${url.scheme}://${url.host} not read: '
      '${e.runtimeType}',
    );
    return null;
  }
}
