import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/cloud_identifier_source.dart';
import 'package:submersion/features/media/data/services/gallery_asset_reader.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';

/// What a look in this device's photo library proves about one photo.
enum LibraryPresence {
  /// This exact photo is in the library.
  present,

  /// The photo is there, but its file is not the one that was uploaded, so
  /// the uploaded copy may be the only one of what it was.
  changed,

  /// The whole library was open to look in, and the photo is not there.
  notFound,

  /// The library could not be searched in full, so nothing is proven.
  unknown,
}

/// Asks whether this device's photo library holds one exact photo, before
/// its full copy in the cloud is deleted (issue #5815).
///
/// Stricter than [AssetResolutionService], which also accepts a photo that
/// only looks alike (same name, second and size). That is good enough to
/// show, never to delete the last other copy on: here a photo linked by
/// another device counts only by the identifier Apple gives it.
///
/// Reads an original only on Android, where an edit may replace it. On Apple
/// that could download it from iCloud, and the unedited photo is kept anyway.
class LibraryPhotoCheck {
  LibraryPhotoCheck({
    required AssetResolutionService resolution,
    required GalleryAssetReader reader,
    required CloudIdentifierSource identifiers,
    required Future<PhotoPermissionStatus> Function() permission,
    required Future<String?> Function(String assetId) fileName,
    required Future<String?> Function(String assetId) contentHash,
  }) : _resolution = resolution,
       _reader = reader,
       _identifiers = identifiers,
       _permission = permission,
       _fileName = fileName,
       _contentHash = contentHash;

  final AssetResolutionService _resolution;
  final GalleryAssetReader _reader;
  final CloudIdentifierSource _identifiers;

  /// Reads the access in force; must never prompt.
  final Future<PhotoPermissionStatus> Function() _permission;

  /// The name the library has for an asset, or null when it has none.
  final Future<String?> Function(String assetId) _fileName;

  /// The hash of an asset's original as it is now, or null when it is gone.
  final Future<String?> Function(String assetId) _contentHash;

  final _log = LoggerService.forClass(
    LibraryPhotoCheck,
    category: LogCategory.media,
  );

  /// [rule] says which device this is and which library it has.
  ///
  /// Throws when the photo is there but its file could not be read, as on a
  /// phone with no room for the copy that takes: that is no matter of access,
  /// and may work later.
  Future<LibraryPresence> check(
    MediaItem item,
    LibraryThumbnailRule rule,
  ) async {
    final found = await _look(item, rule);
    return found == LibraryPresence.present &&
            rule.library == PhotoLibraryKind.android &&
            await _isNotWhatWasUploaded(item)
        ? LibraryPresence.changed
        : found;
  }

  /// Whether the photo is in the library, whatever its file holds now.
  Future<LibraryPresence> _look(
    MediaItem item,
    LibraryThumbnailRule rule,
  ) async {
    try {
      if (await _linkedHereAndPresent(item, rule) ||
          rule.library == PhotoLibraryKind.apple &&
              await _presentByIdentifier(item)) {
        return LibraryPresence.present;
      }
      return await _permission() == PhotoPermissionStatus.authorized
          ? LibraryPresence.notFound
          : LibraryPresence.unknown;
    } on Object catch (e, stackTrace) {
      _log.warning(
        'Could not look for media ${item.id} in the photo library',
        error: e,
        stackTrace: stackTrace,
      );
      return LibraryPresence.unknown;
    }
  }

  /// The stored id is this library's own, so on Apple it names the exact
  /// photo. Android hands an id out again when it rebuilds its media index,
  /// so there the photo must also have the name it was linked under.
  Future<bool> _linkedHereAndPresent(
    MediaItem item,
    LibraryThumbnailRule rule,
  ) async {
    final id = item.platformAssetId;
    return rule.isOwn(item.originDeviceId) &&
        id != null &&
        id.isNotEmpty &&
        await _reader.exists(id) &&
        (rule.library != PhotoLibraryKind.android ||
            item.originalFilename != null &&
                await _fileName(id) == item.originalFilename);
  }

  /// Whether the library's file is no longer the one [item]'s copy was made
  /// of, or no record says which that was. An Android gallery may save an
  /// edit over the original; Apple Photos keeps the unedited photo beside it.
  ///
  /// By the bytes, not by dates: an upload reads the photo well before it
  /// records its first copy, and an edit in between is older than that record.
  Future<bool> _isNotWhatWasUploaded(MediaItem item) async {
    final uploaded = item.contentHash;
    if (uploaded == null || uploaded.isEmpty) return true;
    final now = await _contentHash(item.platformAssetId!);
    if (now == null) throw StateError('the photo could not be read');
    return now != uploaded;
  }

  Future<bool> _presentByIdentifier(MediaItem item) async {
    final wanted = item.cloudAssetId;
    if (!_identifiers.isSupported || wanted == null || wanted.isEmpty) {
      return false;
    }
    final first = await _resolution.resolveAssetId(item);
    if (await _carries(first, wanted)) return true;
    // The cache may hold a look-alike, or a miss from before the photo
    // reached this device, so a search from scratch has the last word.
    return _carries(await _resolution.reresolve(item), wanted);
  }

  Future<bool> _carries(ResolutionResult found, String wanted) async {
    // Not a "no": the library would not answer.
    if (found.status == ResolutionStatus.accessDenied && !found.limitedAccess) {
      throw StateError('the photo library could not be searched');
    }
    final id = found.localAssetId;
    if (id == null) return false;
    final identifiers = await _identifiers.cloudIdentifiers([id]);
    return identifiers[id] == wanted && await _reader.exists(id);
  }
}
