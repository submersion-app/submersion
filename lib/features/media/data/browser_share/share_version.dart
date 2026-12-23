import 'package:path/path.dart' as p;

import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// The stored copy of an item a browser downloads (issue #4169), and the
/// name and type it goes out under: the store itself names a file by its
/// content hash.
class ShareVersion {
  const ShareVersion({
    required this.key,
    required this.fileName,
    required this.mimeType,
    required this.sizeBytes,
  });

  final String key;
  final String fileName;
  final String mimeType;

  /// Null when the store would not say.
  final int? sizeBytes;
}

/// The copy of [item] that [store] can give: the original, or the smaller
/// copy when that is all it holds. Null when it holds neither.
///
/// A document has no smaller copy worth having (it would be a picture of
/// its first page), so for one it is the original or nothing. Throws what
/// the store throws when it cannot be asked.
Future<ShareVersion?> findShareVersion(
  MediaItem item,
  MediaObjectStore store,
) async {
  final hash = item.contentHash;
  if (hash == null) return null;
  final originalKey = StoreKeys.objectKey(
    hash,
    extension: StoreKeys.extensionFor(item.originalFilename),
  );
  if (await store.head(originalKey) case final original?) {
    return ShareVersion(
      key: originalKey,
      fileName: item.shareFilename,
      mimeType: item.shareMimeType,
      sizeBytes: original.sizeBytes,
    );
  }
  if (item.mediaType == MediaType.document) return null;
  final extension = StoreKeys.renditionExtension(isVideo: item.isVideo);
  final renditionKey = StoreKeys.renditionKey(hash, ext: extension);
  if (await store.head(renditionKey) case final rendition?) {
    return ShareVersion(
      key: renditionKey,
      fileName: p.setExtension(item.shareFilename, '.$extension'),
      mimeType: StoreKeys.contentTypeFor(extension),
      sizeBytes: rendition.sizeBytes,
    );
  }
  return null;
}
