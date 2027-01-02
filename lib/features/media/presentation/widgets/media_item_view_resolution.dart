part of 'media_item_view.dart';

// What a lookup hands MediaItemView to draw, split out to keep
// media_item_view.dart under the 800-line cap.

/// What [_MediaItemViewState._resolve] produced.
///
/// [videoPosterMissing] separates "this video has no poster frame here" from
/// the missing-media reading [MediaSourceData] would otherwise force: the
/// store holds the item, it simply has no still image to draw, and pulling
/// the video down to discover that is exactly what the resolver declines to
/// do. Carried alongside the data rather than folded into it so the resolver
/// contract stays a plain "bytes or a reason".
///
/// [documentRenderable] marks a document resolution whose bytes are an
/// IMAGE rather than the document itself — a page-1 render, produced either
/// locally by [PdfThumbnailService] or by the upload pipeline and served
/// back as the store's THUMB. Every other document resolution (local
/// original, store original) is raw document bytes that Image widgets
/// cannot decode, and draws the placeholder instead.
///
/// [storeFallbackUsed] records that the row's own source could not produce
/// bytes here and the media store was asked to cover. No resolver can report
/// this: it is a fact about the SEQUENCE of attempts rather than about any
/// single one, and it is what lets the info panel say "the photo library
/// lookup failed" instead of merely "served from cloud".
///
/// [nativeFailure] is why the row's OWN source could not produce bytes, or
/// null when it did. Deliberately separate from [data], which is what ended
/// up on screen: when the store covers for a dead origin, `data` is bytes and
/// carries no failure at all, so anything reasoning about whether the ORIGIN
/// still exists has to read this instead. `MediaItem.isOrphaned` is exactly
/// such a fact, and driving it from `data` would clear the flag every time
/// the cloud successfully covered for a missing local file.
typedef _Resolution = ({
  MediaSourceData data,
  bool videoPosterMissing,
  bool documentRenderable,
  bool storeFallbackUsed,

  /// The store has no more of this photo library item (issue #5815).
  bool libraryThumbnail,
  UnavailableKind? nativeFailure,
});
