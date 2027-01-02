import 'dart:ui' show Size;

import 'package:submersion/features/media/data/resolvers/media_store_resolver.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media_store/data/kept_copies_lookup.dart';

/// Looks up the store-backed resolver for this device, or null when no media
/// store is attached. Deferred so building it (keychain read, store
/// construction) happens only when a row is confirmed uploaded, or is a
/// foreign row with a content hash the store may hold without a stamp.
typedef RemoteResolverLookup = Future<MediaStoreResolver?> Function();

/// Whether the row's synced stamps say the media store holds bytes for it.
///
/// A thumbnail request is satisfied by the thumb stamp alone because thumbs
/// upload before originals. The compressed stamp counts as confirmation in
/// its own right: an upload quality other than "original" uploads a rendition
/// and leaves [MediaItem.remoteUploadedAt] null permanently, so gating on the
/// original alone made every such photo unviewable on other devices even
/// though the store resolver can serve the rendition.
bool storeConfirmed(MediaItem item, {required bool thumbnail}) =>
    item.contentHash != null &&
    (item.remoteUploadedAt != null ||
        item.remoteCompressedUploadedAt != null ||
        (thumbnail && item.remoteThumbUploadedAt != null));

/// True on a thumbnail request, and on a full-size one for a thumb-only row
/// (a connector video, an Immich row), whose thumbnail stands in.
bool storeAsksThumbnail(MediaItem item, {required bool thumbnail}) =>
    thumbnail ||
    (item.sourceType == MediaSourceType.serviceConnector &&
        item.remoteThumbUploadedAt != null &&
        item.remoteUploadedAt == null &&
        item.remoteCompressedUploadedAt == null);

/// Whether the media store has only a thumbnail of [item], a photo library
/// item (issue #5815): it is all that is kept of it, or its full copy has
/// not been uploaded yet.
///
/// Apart from [storeAsksThumbnail], which sharing reads too: this thumbnail
/// may stand in for the photo on screen, never as the file handed on.
bool isLibraryThumbnailOnly(MediaItem item) =>
    item.sourceType == MediaSourceType.platformGallery &&
    item.contentHash != null &&
    item.remoteThumbUploadedAt != null &&
    item.remoteUploadedAt == null &&
    item.remoteCompressedUploadedAt == null;

/// Whether the photo library cannot give the full copy here, so that the
/// thumbnail may stand in. Not for one on its way, nor for one outside a
/// limited selection, whose page offers the way back to it.
bool _libraryCannotGive(UnavailableData native) => switch (native.kind) {
  UnavailableKind.fromOtherDevice ||
  UnavailableKind.notFound ||
  UnavailableKind.keptAsThumbnail => true,
  UnavailableKind.accessDenied => !native.limitedAccess,
  UnavailableKind.unauthenticated ||
  UnavailableKind.networkError ||
  UnavailableKind.signInRequired ||
  UnavailableKind.volumeOffline ||
  UnavailableKind.stillFetching => false,
};

/// The full verdict for one tile: what to draw and how it was reached.
class TileResolution {
  const TileResolution({
    required this.data,
    this.videoPosterMissing = false,
    this.documentRenderable = false,
    this.storeFallbackUsed = false,
    this.libraryThumbnail = false,
    this.nativeFailure,
  });

  final MediaSourceData data;

  /// The store holds this video but no poster was ever stamped, so the tile
  /// shows the movie icon rather than a failure.
  final bool videoPosterMissing;

  /// The store handed back a rendered page-1 poster for a document.
  final bool documentRenderable;

  /// Whether the store was consulted at all, including the case where the
  /// fallback was attempted and there was no store on this device to answer.
  final bool storeFallbackUsed;

  /// The store's thumbnail of a photo library item it holds no more of
  /// ([isLibraryThumbnailOnly]).
  final bool libraryThumbnail;

  /// The native source's failure, kept even when the store covered for it,
  /// because the orphan flag is about the origin.
  final UnavailableKind? nativeFailure;
}

/// The store-fallback decision `MediaItemView` makes for every tile, as a
/// pure object so tests and diagnostics can ask for a verdict without a
/// widget tree.
///
/// The store fallback only engages when the native source cannot produce
/// bytes on this device and the row is confirmed uploaded (see
/// [storeConfirmed]), or when the row is foreign (`fromOtherDevice`) with a
/// content hash but no stamps, which the store is then asked about directly
/// (spec 7.2). Other rows skip the runtime entirely. Any store failure keeps
/// the native placeholder.
class MediaTileResolver {
  MediaTileResolver({
    required MediaSourceResolverRegistry registry,
    required RemoteResolverLookup remote,
    RemoteResolverLookup? probeRemote,
    KeptFind? kept,
  }) : _registry = registry,
       _remote = remote,
       _probeRemote = probeRemote ?? remote,
       _kept = kept;

  final MediaSourceResolverRegistry _registry;
  final RemoteResolverLookup _remote;

  /// The lookup the store gate probe uses. Separate from [_remote] because
  /// in production that one builds the store runtime, which drains the
  /// transfer queue and may run a verify sweep: a probe answers a grid
  /// render and must write nothing (spec 7.2), so production passes a
  /// resolver built on the store adapter alone. Defaults to [_remote].
  final RemoteResolverLookup _probeRemote;

  /// This device's offline copy of an item (issue #5443), asked after the
  /// native source and before the store: it needs no store and no network.
  final KeptFind? _kept;

  /// [checksOrigin] false asks a resolver that looks at the original behind
  /// a cached thumbnail not to ([UncheckedThumbnailResolver]).
  Future<TileResolution> resolve(
    MediaItem item, {
    required bool thumbnail,
    required Size thumbnailTarget,
    bool checksOrigin = true,
  }) async {
    final resolver = _registry.resolverFor(item.sourceType);
    final native = switch (resolver) {
      _ when !thumbnail => await resolver.resolve(item),
      final UncheckedThumbnailResolver unchecked when !checksOrigin =>
        await unchecked.resolveThumbnailUnchecked(
          item,
          target: thumbnailTarget,
        ),
      // A resolver that keeps its own tile thumbnails serves them here
      // (issue #5332); resolveThumbnail stays what the upload paths read.
      final TileThumbnailResolver tiles => await tiles.resolveTileThumbnail(
        item,
        target: thumbnailTarget,
      ),
      _ => await resolver.resolveThumbnail(item, target: thumbnailTarget),
    };
    if (native is! UnavailableData) {
      return TileResolution(data: native);
    }
    final nativeFailure = native.kind;
    // [thumbnail] keeps saying what was asked.
    var storeThumb = storeAsksThumbnail(item, thumbnail: thumbnail);
    final thumbnailOnly = isLibraryThumbnailOnly(item);
    final kept = await _kept?.call(item, thumbnail: storeThumb);
    if (kept != null) {
      return TileResolution(
        data: kept,
        documentRenderable: thumbnail && _isPoster(kept),
        storeFallbackUsed: true,
        nativeFailure: nativeFailure,
      );
    }
    if (!storeConfirmed(item, thumbnail: storeThumb)) {
      // A foreign row whose stamps have not reached this device (late, or
      // lost in a merge) may still be in the store this device is attached
      // to (media sync program spec 7.2). Only fromOtherDevice: notFound is
      // the linking device's own verdict that the bytes are gone.
      if (nativeFailure == UnavailableKind.fromOtherDevice &&
          item.contentHash != null) {
        final probed = await _probe(item, native, thumbnail: storeThumb);
        if (!thumbnailOnly || probed.data is! UnavailableData) return probed;
      }
      if (!thumbnailOnly || !_libraryCannotGive(native)) {
        return TileResolution(data: native, nativeFailure: nativeFailure);
      }
      // The full copy is nowhere this device can read it: its thumbnail
      // stands in (issue #5815).
      storeThumb = true;
    }
    try {
      final remote = await _remote();
      if (remote == null) {
        // The row's stamps say the bytes exist somewhere, but nothing here
        // can reach them, so the native placeholder is the honest answer.
        return TileResolution(
          data: native,
          storeFallbackUsed: true,
          nativeFailure: nativeFailure,
        );
      }
      final served = await remote.tryResolveRemote(item, thumbnail: storeThumb);
      if (served != null) {
        return TileResolution(
          data: served,
          // A thumbnail request whose thumb object is missing degrades to the
          // ORIGINAL, and for a document that original is the PDF. Only the
          // store knows which it handed back, and isPoster is how it says so.
          documentRenderable: thumbnail && _isPoster(served),
          storeFallbackUsed: true,
          libraryThumbnail: thumbnailOnly,
          nativeFailure: nativeFailure,
        );
      }
      // The movie tile claims something specific: this video has no poster
      // frame. Shown only when the store holds the item, no thumb was ever
      // stamped, and the resolver therefore declined to download the whole
      // video just to draw an icon.
      return TileResolution(
        data: native,
        videoPosterMissing:
            thumbnail && item.isVideo && item.remoteThumbUploadedAt == null,
        storeFallbackUsed: true,
        nativeFailure: nativeFailure,
      );
    } catch (_) {
      return TileResolution(
        data: native,
        storeFallbackUsed: true,
        nativeFailure: nativeFailure,
      );
    }
  }

  /// Asks the attached store directly for a row its stamps say nothing
  /// about ([MediaStoreResolver.tryResolveProbed]). Any miss or failure
  /// keeps the native placeholder, exactly as the confirmed path does.
  Future<TileResolution> _probe(
    MediaItem item,
    UnavailableData native, {
    required bool thumbnail,
  }) async {
    final nativeFailure = native.kind;
    try {
      final remote = await _probeRemote();
      if (remote == null) {
        // The fallback was attempted, with no store here to answer: the same
        // verdict the confirmed path gives, per storeFallbackUsed's contract.
        return TileResolution(
          data: native,
          storeFallbackUsed: true,
          nativeFailure: nativeFailure,
        );
      }
      final served = await remote.tryResolveProbed(item, thumbnail: thumbnail);
      if (served == null) {
        return TileResolution(
          data: native,
          storeFallbackUsed: true,
          nativeFailure: nativeFailure,
        );
      }
      return TileResolution(
        data: served,
        documentRenderable: thumbnail && _isPoster(served),
        storeFallbackUsed: true,
        nativeFailure: nativeFailure,
      );
    } catch (_) {
      return TileResolution(
        data: native,
        storeFallbackUsed: true,
        nativeFailure: nativeFailure,
      );
    }
  }
}

/// Whether [served] is a decodable stand-in for a row that is not itself an
/// image ([FileData.isPoster]). A browser's store fetches serve bytes (issue
/// #4121), so both kinds carry it.
bool _isPoster(MediaSourceData served) => switch (served) {
  FileData(:final isPoster) => isPoster,
  BytesData(:final isPoster) => isPoster,
  _ => false,
};
