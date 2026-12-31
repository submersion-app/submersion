import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/features/media/data/services/gallery_asset_reader.dart';

/// The hash of asset [assetId]'s original as the library has it now, or null
/// when it cannot be read (issue #5815).
///
/// On Android photo_manager hands out a copy it made in [cacheDirectory] the
/// first time the original was read, an upload included, and never makes it
/// again. After an edit in a gallery app that copy is still the old photo, so
/// it is deleted first and the original read afresh, then deleted again so
/// that checking a whole library does not leave a second one in the cache.
///
/// Before Android 10 it hands out the photo itself. That is always current,
/// and nothing outside [cacheDirectory] is ever deleted.
Future<String?> galleryOriginalHash(
  GalleryAssetReader reader,
  String assetId, {
  required Future<Directory> Function() cacheDirectory,
}) async {
  final cache = (await cacheDirectory()).path;
  bool isCopy(File file) {
    final named = p.basename(file.path).startsWith('pm_${assetId}_');
    final cached = p.equals(p.dirname(file.path), cache);
    // One without the other is a copy this cannot tell the age of.
    if (named != cached) {
      throw StateError('unexpected place for a photo library original');
    }
    return cached;
  }

  var file = await reader.originFile(assetId);
  if (file == null) return null;
  if (isCopy(file)) {
    await file.delete();
    file = await reader.originFile(assetId);
    if (file == null) return null;
  }
  try {
    return (await sha256OfFile(file)).hash;
  } finally {
    if (isCopy(file) && await file.exists()) await file.delete();
  }
}
