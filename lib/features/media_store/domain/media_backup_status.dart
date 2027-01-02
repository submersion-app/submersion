import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';

/// Source types whose items the upload pipeline will carry to a media
/// store. Shared with the pipeline so the tile badge and the pipeline can
/// never disagree about what is uploadable.
const Set<MediaSourceType> kUploadableSources = {
  MediaSourceType.platformGallery,
  MediaSourceType.localFile,
  MediaSourceType.serviceConnector,
};

/// Connector videos never download their original in v1 (Lightroom spec:
/// match + thumbnail only), and other connectors (Immich) keep all
/// originals, so the store carries only their thumb and the thumb stamp
/// marks them backed up.
///
/// A connector photo of no account (from before accounts) or of a
/// [lightroomAccountIds] account needs its original; one of any other
/// account, even a removed one, is thumb-only. So is a photo library item
/// that [library] covers: its original stays in the diver's own library
/// (issue #5815). SQL twin: MediaRepository._uploadDone.
bool isThumbOnlyMedia(
  MediaItem item, {
  Set<String> lightroomAccountIds = const {},
  LibraryThumbnailRule library = LibraryThumbnailRule.off,
}) {
  if (library.covers(item)) return true;
  if (item.sourceType != MediaSourceType.serviceConnector) return false;
  if (item.mediaType == MediaType.video) return true;
  return thumbOnlyAsksAccounts(item) &&
      !lightroomAccountIds.contains(item.connectorAccountId);
}

/// Whether [isThumbOnlyMedia]'s answer for [item] depends on which accounts
/// are Lightroom's: only a connector photo that names an account. A caller
/// that must query the accounts asks for no other item.
bool thumbOnlyAsksAccounts(MediaItem item) =>
    item.sourceType == MediaSourceType.serviceConnector &&
    item.mediaType != MediaType.video &&
    item.connectorAccountId != null;

/// Whether [item]'s stamps were made in a store other than [storeId]
/// (issue #3569): it names another store and still carries a stamp. With
/// no store named, nothing is elsewhere.
bool stampedElsewhere(MediaItem item, String? storeId) {
  final owner = item.remoteStoreId;
  return storeId != null &&
      owner != null &&
      owner != storeId &&
      (item.remoteUploadedAt != null ||
          item.remoteThumbUploadedAt != null ||
          item.remoteCompressedUploadedAt != null);
}

/// Whether a device attached to [storeId] takes over rows stamped in
/// another store (issue #3569): only when its store is the one the library
/// announces, or none is announced. A device left on an older store leaves
/// them alone, so two devices on different stores never trade a row.
bool takesOverStores(String? storeId, String? announcedStoreId) =>
    announcedStoreId == null || storeId == announcedStoreId;

/// [item] as the store [storeId] sees it (issue #3482): stamps made in
/// another store say nothing about this one, so they are dropped, with the
/// rendition facts they describe. Stamps naming no store predate the column
/// and stand, as do all stamps when no store is named.
MediaItem stampsInStore(MediaItem item, String? storeId) {
  final owner = item.remoteStoreId;
  if (storeId == null || owner == null || owner == storeId) return item;
  return item.copyWith(
    remoteUploadedAt: null,
    remoteThumbUploadedAt: null,
    remoteCompressedUploadedAt: null,
    compressedLevel: null,
    compressedSizeBytes: null,
  );
}

/// Whether [item] already exists in the attached media store, [storeId]
/// when known. Mirrors the pipeline's own dedup check so a tile never
/// reports "not backed up" for an item the pipeline would skip as already
/// uploaded.
///
/// An item [library] covers is done with any stamp at all: a full copy made
/// before its switch went on is more than enough, even without a thumbnail.
bool isBackedUp(
  MediaItem item, {
  String? storeId,
  Set<String> lightroomAccountIds = const {},
  LibraryThumbnailRule library = LibraryThumbnailRule.off,
}) {
  final seen = stampsInStore(item, storeId);
  if (library.covers(seen)) {
    return hasFullCopyStamp(seen) || seen.remoteThumbUploadedAt != null;
  }
  return isThumbOnlyMedia(seen, lightroomAccountIds: lightroomAccountIds)
      ? seen.remoteThumbUploadedAt != null
      : hasFullCopyStamp(seen);
}

/// Whether the store holds [item]'s own bytes, as an original or as the
/// compressed copy that stands in for it, and not just a thumbnail.
bool hasFullCopyStamp(MediaItem item) =>
    item.remoteUploadedAt != null || item.remoteCompressedUploadedAt != null;
