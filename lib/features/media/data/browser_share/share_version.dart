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
    this.sha256,
  });

  final String key;
  final String fileName;
  final String mimeType;

  /// Null when the store would not say.
  final int? sizeBytes;

  /// What an original's bytes hash to, in hex. Null for a smaller copy, which
  /// is stored under its original's hash.
  final String? sha256;
}

/// The copy of [item] that [store] can give: the original, or the smaller
/// copy when that is all it holds. Null when it holds neither.
///
/// A document has no smaller copy worth having (it would be a picture of
/// its first page), so for one it is the original or nothing.
///
/// Throws what the store throws when it cannot be asked. A store that
/// refuses to say whether it has the original (S3 answers 403, not 404, for
/// a missing object to a key that may not list the folder) may still have
/// the smaller copy, so that is looked for before the refusal is thrown.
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
  MediaStoreException? refusal;
  try {
    if (await store.head(originalKey) case final original?) {
      return ShareVersion(
        key: originalKey,
        fileName: item.shareFilename,
        mimeType: item.shareMimeType,
        sizeBytes: original.sizeBytes,
        sha256: hash,
      );
    }
  } on MediaStoreException catch (e) {
    // Any other fault says nothing about the original (S3 and Dropbox call a
    // brief 503 fatal): better to fail than to pass off the smaller copy.
    if (e.kind != MediaStoreErrorKind.auth) rethrow;
    refusal = e;
  }
  final smaller = item.mediaType == MediaType.document
      ? null
      : await _smallerCopy(item, hash, store, refusal);
  if (smaller == null && refusal != null) throw refusal;
  return smaller;
}

Future<ShareVersion?> _smallerCopy(
  MediaItem item,
  String hash,
  MediaObjectStore store,
  MediaStoreException? refusal,
) async {
  final extension = StoreKeys.renditionExtension(isVideo: item.isVideo);
  final renditionKey = StoreKeys.renditionKey(hash, ext: extension);
  final StoreObjectInfo? rendition;
  try {
    rendition = await store.head(renditionKey);
  } on MediaStoreException {
    // The first refusal is the one to tell of.
    if (refusal != null) return null;
    rethrow;
  }
  if (rendition == null) return null;
  return ShareVersion(
    key: renditionKey,
    fileName: p.setExtension(item.shareFilename, '.$extension'),
    mimeType: StoreKeys.contentTypeFor(extension),
    sizeBytes: rendition.sizeBytes,
  );
}
