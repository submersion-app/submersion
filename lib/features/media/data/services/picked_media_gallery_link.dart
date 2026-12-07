import 'package:photo_manager/photo_manager.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

const _log = LoggerService('pickedMediaGalleryLink');

/// The MediaStore id a picked Android `content://` URI names, or null when
/// the URI names something else (issue #5400).
///
/// photo_manager keys an Android asset by its MediaStore `_ID`, so a pick
/// that carries one can be linked as a gallery row: durable, unlike the
/// copy file_picker makes in the app's cache, which the OS may clear.
///
/// Only forms whose number is that `_ID` are read: the media documents
/// provider's `image:`/`video:` documents, MediaStore's own URIs, the system
/// photo picker's on-device items and the Downloads provider's `msf:`
/// documents. Anything else (the Downloads provider's own row ids, a raw
/// path, a cloud photo, another app's provider) answers null, because a
/// number taken for an `_ID` it is not would link a different photo.
String? mediaStoreIdFromContentUri(Uri uri) {
  if (uri.scheme != 'content') return null;
  final segments = uri.pathSegments;
  if (segments.isEmpty) return null;
  final last = segments.last;
  switch (uri.authority) {
    case 'com.android.providers.media.documents':
      return _prefixedId(last, const ['image:', 'video:']);
    case 'com.android.providers.downloads.documents':
      return _prefixedId(last, const ['msf:']);
    case 'media':
      // Audio is in MediaStore too, but is no photo or video.
      if (segments.contains('audio')) return null;
      // The photo picker puts the provider of each item in the path: only
      // the on-device one serves MediaStore ids.
      final picker = segments.first.startsWith('picker');
      if (picker &&
          !segments.contains('com.android.providers.media.photopicker')) {
        return null;
      }
      return _digits(last);
  }
  return null;
}

String? _prefixedId(String document, List<String> prefixes) {
  for (final prefix in prefixes) {
    if (document.startsWith(prefix)) {
      return _digits(document.substring(prefix.length));
    }
  }
  return null;
}

final _allDigits = RegExp(r'^\d+$');

String? _digits(String value) => _allDigits.hasMatch(value) ? value : null;

/// The file name the photo library holds for an asset.
abstract class GalleryTitleLookup {
  /// The asset's file name, or null when the library does not return it (no
  /// access, a selection that leaves it out, or no such asset) or it is no
  /// photo or video.
  Future<String?> titleOf(String assetId);
}

/// [GalleryTitleLookup] over photo_manager, which answers on Android, iOS
/// and macOS only.
// coverage:ignore-start
class PhotoManagerTitleLookup implements GalleryTitleLookup {
  const PhotoManagerTitleLookup();

  @override
  Future<String?> titleOf(String assetId) async {
    final asset = await AssetEntity.fromId(assetId);
    // Audio and other files are in MediaStore too, under the same ids, but
    // a gallery row can only show a photo or a video.
    if (asset == null ||
        (asset.type != AssetType.image && asset.type != AssetType.video)) {
      return null;
    }
    return asset.titleAsync;
  }
}
// coverage:ignore-end

/// Finds the photo library asset an Android pick came from, so the pick is
/// linked there rather than to file_picker's cache copy (issue #5400).
class PickedMediaGalleryLink {
  const PickedMediaGalleryLink(this._lookup);

  final GalleryTitleLookup _lookup;

  /// The asset id for a pick of [name] at [contentUri], or null when the
  /// pick has to keep its file.
  ///
  /// The asset must be readable now and carry the same file name: an id the
  /// library cannot return would leave a row that reads nothing, and one
  /// reused for another file would link a stranger's photo.
  Future<String?> assetIdFor(Uri? contentUri, {required String name}) async {
    if (contentUri == null) return null;
    final id = mediaStoreIdFromContentUri(contentUri);
    if (id == null) return null;
    try {
      final title = await _lookup.titleOf(id);
      if (title == null) return null;
      return title.toLowerCase() == name.toLowerCase() ? id : null;
    } on Object catch (error) {
      _log.warning('Could not look up picked asset $id', error: error);
      return null;
    }
  }
}

/// [item] as a row on photo library asset [assetId]: what the Gallery tab
/// writes for the same photo. The cache copy and any bookmark are dropped,
/// since the library is now how the row reads its bytes.
MediaItem asGalleryRow(MediaItem item, String assetId) => item.copyWith(
  sourceType: MediaSourceType.platformGallery,
  platformAssetId: assetId,
  localPath: null,
  bookmarkRef: null,
  filePath: '',
);

/// Whether [path] is a copy file_picker made in the app's Android cache
/// (`<cache>/file_picker/<millis>/<name>`), which the OS may clear at any
/// time.
bool isPickerCacheCopy(String path) => path.contains('/cache/file_picker/');
