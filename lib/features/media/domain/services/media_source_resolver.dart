import 'dart:ui' show Size;

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';

/// Resolves a [MediaItem] of a particular [sourceType] to displayable data.
///
/// Each [MediaSourceType] is handled by a single concrete implementation.
/// The [MediaSourceResolverRegistry] dispatches `MediaItem`s to the
/// resolver registered for their `sourceType`.
///
/// Implementations must:
///   * Be cheap to construct — they're held as singletons by the registry.
///   * Never throw from [resolve]; return [UnavailableData] on any failure.
///   * Be safe to call concurrently for different items.
abstract class MediaSourceResolver {
  /// The [MediaSourceType] this resolver handles.
  MediaSourceType get sourceType;

  /// Whether this resolver can read [item] on the current device.
  ///
  /// Returns `false` when [MediaItem.originDeviceId] points to a different
  /// device for source types whose pointer is device-local (filesystem
  /// paths, iOS bookmarks, Android persistable URIs, service connector
  /// accounts not yet signed in here).
  bool canResolveOnThisDevice(MediaItem item);

  /// Resolves [item] to a displayable handle.
  ///
  /// Never throws — returns an [UnavailableData] with a reason on failure
  /// so the UI can render the appropriate placeholder.
  Future<MediaSourceData> resolve(MediaItem item);

  /// Resolves a thumbnail-sized representation of [item].
  ///
  /// The default implementation returns the same handle as [resolve];
  /// resolvers with native thumbnail APIs (e.g., photo_manager) override.
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => resolve(item);

  /// Performs a lightweight existence check against [item]'s source.
  ///
  /// Used by the user-triggered scan and (for filesystem sources) during
  /// display when read attempts fail.
  Future<VerifyResult> verify(MediaItem item);
}

/// A resolver whose [MediaSourceResolver.resolve] serves a rendition (the
/// viewer's size) and that can also fetch the original, for sharing and
/// export. The original is fetched on each call and never cached: the
/// cache pools hold the rendition under the row's hash.
abstract interface class OriginalBytesResolver {
  /// The original of [item], or the rendition where there is no other.
  /// Never throws, as [MediaSourceResolver.resolve].
  Future<MediaSourceData> resolveOriginal(MediaItem item);
}

/// A resolver that serves thumbnails from a cache of its own and looks at
/// the original afterwards, writing down on the row whether it is there.
///
/// That write syncs. A photo the app picked itself is asked for through
/// here instead, so showing it changes nothing (issue #6062). The look is
/// left out rather than its finding dropped: it is taken once a session, and
/// the next ordinary tile still gets to.
abstract interface class UncheckedThumbnailResolver {
  /// The thumbnail a tile of [item] would get, about [target] pixels, with
  /// no look at the original behind it.
  /// Never throws, as [MediaSourceResolver.resolve].
  Future<MediaSourceData> resolveThumbnailUnchecked(
    MediaItem item, {
    required Size target,
  });
}

/// A resolver with its own way to serve a grid tile's thumbnail, which
/// differs from [MediaSourceResolver.resolveThumbnail] (issue #5332).
///
/// The tile asks through [resolveTileThumbnail]; the upload paths keep
/// asking [MediaSourceResolver.resolveThumbnail], whose answer they turn
/// into the store's thumbnail and compressed rendition, so a cache kept for
/// drawing tiles does not change what they read.
abstract interface class TileThumbnailResolver {
  /// A thumbnail of [item] for a grid tile, about [target] pixels.
  /// Never throws, as [MediaSourceResolver.resolve].
  Future<MediaSourceData> resolveTileThumbnail(
    MediaItem item, {
    required Size target,
  });
}

/// A resolver that holds on to the thumbnails it has read, for as long as
/// the app runs.
///
/// An upload that finds a photo edited lets go of them before it makes the
/// store's thumbnail (issue #5815). That one is kept under the hash of the
/// edited bytes and never sent again, so it must not show the old ones.
abstract interface class HeldThumbnailsResolver {
  /// Drops what is held for [item]; the next request reads its source.
  void forgetThumbnails(MediaItem item);
}
