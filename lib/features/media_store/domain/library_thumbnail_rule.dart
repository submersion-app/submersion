import 'package:equatable/equatable.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/domain/media_backup_status.dart';

/// The two photo libraries an item can be linked from. Each has its own
/// "only keep thumbnails" switch (issue #5815).
enum PhotoLibraryKind { apple, android }

/// Reads the rule in force now.
typedef LibraryThumbnailRuleReader = Future<LibraryThumbnailRule> Function();

/// Which photo library items keep only a thumbnail in the media store
/// (issue #5815).
///
/// The one answer the upload step, the counts, the badge and the menus
/// share. SQL twin: `coveredByLibraryRule`.
class LibraryThumbnailRule extends Equatable {
  const LibraryThumbnailRule({
    this.apple = false,
    this.android = false,
    this.deviceId,
    this.library,
  });

  /// Both switches off: every item uploads in full.
  static const off = LibraryThumbnailRule();

  /// The Apple Photos switch, shared by the user's devices.
  final bool apple;

  /// The Android photo library switch, shared by the user's devices.
  final bool android;

  /// This device, or null when it is not known.
  final String? deviceId;

  /// This device's own photo library, or null when it has none.
  final PhotoLibraryKind? library;

  bool get isOff => !apple && !android;

  /// The switch this device shows and obeys for its own items.
  bool get ownIsOn => switch (library) {
    PhotoLibraryKind.apple => apple,
    PhotoLibraryKind.android => android,
    null => false,
  };

  /// Whether [originDeviceId] names this device, and it has a library.
  bool isOwn(String? originDeviceId) =>
      library != null && deviceId != null && originDeviceId == deviceId;

  /// Whether [item] keeps only a thumbnail in the store.
  ///
  /// An item linked elsewhere names its library only through the identifier
  /// Apple gives it. Without one it may be an Android photo or an Apple one
  /// never identified, so either switch covers it: uploading a full copy
  /// the user switched off is the worse mistake, and it can be undone by
  /// turning the switch off.
  bool covers(MediaItem item) {
    if (isOff || item.sourceType != MediaSourceType.platformGallery) {
      return false;
    }
    if (isOwn(item.originDeviceId)) return ownIsOn;
    if (item.cloudAssetId?.isNotEmpty ?? false) return apple;
    return true;
  }

  /// Whether [item]'s original being gone from this phone is no problem:
  /// Google Photos frees up space by removing it, and the thumbnail stays
  /// in the attached store, [storeId] when known. An Apple library never
  /// does that, so there it is a real loss.
  ///
  /// Not while that store still holds a full copy: the item then shows as in
  /// the cloud only, and a device keeping offline copies must know that it
  /// no longer has this one.
  bool excusesMissing(MediaItem item, {String? storeId}) {
    if (library != PhotoLibraryKind.android || !android || !covers(item)) {
      return false;
    }
    final seen = stampsInStore(item, storeId);
    return seen.remoteThumbUploadedAt != null && !hasFullCopyStamp(seen);
  }

  @override
  List<Object?> get props => [apple, android, deviceId, library];
}
