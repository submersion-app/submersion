import 'dart:async';
import 'dart:typed_data';

import 'package:submersion/features/media/data/services/network_url_resolver.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

/// How long one photo may take to arrive before it counts as unreadable.
const kIdentificationFetchTimeout = Duration(seconds: 45);

/// The largest photo species ID reads from the network. A full-size
/// original stays well below this; anything bigger is not a photo.
const kIdentificationFetchMaxBytes = 64 * 1024 * 1024;

/// Fetches the bytes of a photo that lives on the network (a URL import, a
/// manifest entry or a Synology share), so species ID can read it on the
/// device (issue #5147).
///
/// The URL is the one the photo is shown from: an original where the host
/// allows downloads, the largest preview where a share is view-only. The
/// fetch carries the same session or saved credentials as the viewer, via
/// [fetch]. The bytes stay in memory and are never written to disk.
///
/// Returns null for any other source, and for anything that does not come
/// back as a readable image: a refusal, an error, a timeout, an answer over
/// [maxBytes] or one that is plainly not an image. Never throws.
Future<Uint8List?> fetchIdentificationBytes(
  MediaItem item, {
  required Future<NetworkBytesResult> Function(Uri uri) fetch,
  Duration timeout = kIdentificationFetchTimeout,
  int maxBytes = kIdentificationFetchMaxBytes,
}) async {
  if (item.sourceType != MediaSourceType.networkUrl &&
      item.sourceType != MediaSourceType.manifestEntry) {
    return null;
  }
  final uri = Uri.tryParse(item.url ?? '');
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  final NetworkBytesResult result;
  try {
    result = await fetch(uri).timeout(timeout);
  } on Object {
    return null;
  }
  if (result is! NetworkBytesOk) return null;
  if (result.bytes.length > maxBytes) return null;
  final type = result.contentType?.toLowerCase().trim();
  if (type != null &&
      type.isNotEmpty &&
      !type.startsWith('image/') &&
      !type.startsWith('application/octet-stream')) {
    return null;
  }
  return result.bytes;
}
