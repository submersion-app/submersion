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
  if (type == null || type.isEmpty || type.startsWith('image/')) {
    return result.bytes;
  }
  // Text is an error page or an API error envelope, never a photo, even
  // one that happens to begin like a bitmap.
  if (_isTextual(type)) return null;
  // Photo servers send a file under many binary labels: octet-stream, or
  // force-download from a Synology share (issue #5302). Any of them is
  // read only when its first bytes are an image's.
  return looksLikeImage(result.bytes) ? result.bytes : null;
}

/// Whether [type] (lower-cased) labels text: plain text, HTML, JSON or XML.
bool _isTextual(String type) =>
    type.startsWith('text/') ||
    type.contains('json') ||
    type.contains('xml') ||
    type.contains('html');

/// Whether [bytes] begin as an image a photo decoder reads: JPEG, PNG, GIF,
/// WebP, TIFF, BMP, or an ISO media image (HEIC, HEIF, AVIF).
bool looksLikeImage(Uint8List bytes) {
  bool at(int offset, List<int> signature) {
    if (bytes.length < offset + signature.length) return false;
    for (var i = 0; i < signature.length; i++) {
      if (bytes[offset + i] != signature[i]) return false;
    }
    return true;
  }

  return at(0, const [0xFF, 0xD8, 0xFF]) ||
      at(0, const [0x89, 0x50, 0x4E, 0x47]) ||
      at(0, const [0x47, 0x49, 0x46, 0x38]) ||
      (at(0, const [0x52, 0x49, 0x46, 0x46]) &&
          at(8, const [0x57, 0x45, 0x42, 0x50])) ||
      at(0, const [0x49, 0x49, 0x2A, 0x00]) ||
      at(0, const [0x4D, 0x4D, 0x00, 0x2A]) ||
      at(0, const [0x42, 0x4D]) ||
      at(4, const [0x66, 0x74, 0x79, 0x70]);
}
