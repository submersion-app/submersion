import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/linked_gallery_assets.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/picked_media_gallery_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// The file names this device's photo library holds, for assets and rows
/// that came without one (issue #6293). photo_manager leaves an Apple
/// photo's name out of a query, as reading it is slow, and an import stores
/// the photo without it.
///
/// Never asks for access: reading an asset makes the system prompt when
/// access was never decided, and a scan may run in the background. Whatever
/// goes wrong, the name is just not known.
class GalleryTitles implements GalleryTitleLookup {
  GalleryTitles({
    required PhotoPickerService picker,
    required GalleryTitleLookup library,
    required LinkedAssetResolver resolve,
  }) : _picker = picker,
       _library = library,
       _resolve = resolve;

  final PhotoPickerService _picker;
  final GalleryTitleLookup _library;

  /// Finds a row's photo on this device, where its synced id names nothing
  /// when another device linked it.
  final LinkedAssetResolver _resolve;

  static final _log = LoggerService.forClass(GalleryTitles);

  @override
  Future<String?> titleOf(String assetId) =>
      _orNull(() => _library.titleOf(assetId));

  /// The name of the photo the gallery row [row] stands for, or null.
  Future<String?> ofRow(MediaItem row) async {
    final syncedId = row.platformAssetId;
    if (syncedId == null) return null;
    return _orNull(() async {
      final title = await _library.titleOf(syncedId);
      if (title != null) return title;
      final found = await _resolve(row);
      final localId = found.localAssetId;
      if (found.status != ResolutionStatus.resolved ||
          localId == null ||
          localId == syncedId) {
        return null;
      }
      return _library.titleOf(localId);
    });
  }

  Future<String?> _orNull(Future<String?> Function() read) async {
    try {
      if (!_picker.supportsGalleryBrowsing) return null;
      final access = await _picker.currentPermission();
      if (access != PhotoPermissionStatus.authorized &&
          access != PhotoPermissionStatus.limited) {
        return null;
      }
      return await read();
    } on Object catch (e, stackTrace) {
      _log.warning(
        'Could not read a photo name from the library',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }
}
