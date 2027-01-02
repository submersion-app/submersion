import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/features/media/data/services/gallery_asset_reader.dart';

/// The hash of asset [assetId]'s original as the library has it now, or null
/// when the library no longer has it (issue #5815). Throws when it cannot be
/// read.
///
/// On Android photo_manager hands out a copy it made in [cacheDirectory] the
/// first time the original was read, an upload included, and never makes it
/// again. After an edit in a gallery app that copy is still the old photo, so
/// it is deleted first and the original read afresh.
///
/// The fresh copy stays only where there was one before, since the viewer may
/// be showing that file: checking a whole library must not leave a second one
/// in the cache. After a failure none stays, as photo_manager writes straight
/// to the final name and would hand a copy cut off half way out as the
/// original from then on.
///
/// Before Android 10 it hands out the photo itself. That is always current,
/// and nothing but those copies is ever deleted.
Future<String?> galleryOriginalHash(
  GalleryAssetReader reader,
  String assetId, {
  required Future<String> Function() cacheDirectory,
}) async {
  final cache = await cacheDirectory();
  final prefix = 'pm_${assetId}_o_';
  final wasCached = await _deleteCopies(cache, prefix);
  var keep = false;
  try {
    final file = await reader.originFile(assetId);
    if (file == null) return null;
    // One without the other is a copy this cannot tell the age of.
    if (p.basename(file.path).startsWith(prefix) !=
        p.equals(p.dirname(file.path), cache)) {
      throw StateError('unexpected place for a photo library original');
    }
    final hash = (await sha256OfFile(file)).hash;
    keep = wasCached;
    return hash;
  } finally {
    if (!keep) await _deleteCopies(cache, prefix);
  }
}

/// Deletes the files in folder [cache] whose names start with [prefix], and
/// answers whether there were any.
Future<bool> _deleteCopies(String cache, String prefix) async {
  final folder = Directory(cache);
  if (!await folder.exists()) return false;
  final copies = [
    await for (final entry in folder.list(followLinks: false))
      if (entry is File && p.basename(entry.path).startsWith(prefix)) entry,
  ];
  for (final copy in copies) {
    await copy.delete();
  }
  return copies.isNotEmpty;
}
