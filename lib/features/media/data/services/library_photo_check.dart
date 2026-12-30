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
/// Reads no original, so nothing is downloaded from iCloud to answer.
class LibraryPhotoCheck {
  LibraryPhotoCheck({
    required AssetResolutionService resolution,
    required GalleryAssetReader reader,
    required CloudIdentifierSource identifiers,
    required Future<PhotoPermissionStatus> Function() permission,
    required PhotoLibraryKind library,
    required String? deviceId,
  }) : _resolution = resolution,
       _reader = reader,
       _identifiers = identifiers,
       _permission = permission,
       _library = library,
       _deviceId = deviceId;

  final AssetResolutionService _resolution;
  final GalleryAssetReader _reader;
  final CloudIdentifierSource _identifiers;

  /// Reads the access in force; must never prompt.
  final Future<PhotoPermissionStatus> Function() _permission;
  final PhotoLibraryKind _library;
  final String? _deviceId;

  final _log = LoggerService.forClass(
    LibraryPhotoCheck,
    category: LogCategory.media,
  );

  Future<LibraryPresence> check(MediaItem item) async {
    try {
      if (await _linkedHereAndPresent(item) ||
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

  /// The stored id is this library's own, so it names the exact photo.
  Future<bool> _linkedHereAndPresent(MediaItem item) async {
    final id = item.platformAssetId;
    return _deviceId != null &&
        item.originDeviceId == _deviceId &&
        id != null &&
        id.isNotEmpty &&
        await _reader.exists(id);
  }

  Future<bool> _presentByIdentifier(MediaItem item) async {
    final wanted = item.cloudAssetId;
    if (_library != PhotoLibraryKind.apple ||
        !_identifiers.isSupported ||
        wanted == null ||
        wanted.isEmpty) {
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
