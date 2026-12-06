import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media_store/data/kept_copy_store.dart';

/// A kept copy's answer for an item, or null when none is kept.
typedef KeptFind =
    Future<MediaSourceData?> Function(
      MediaItem item, {
      required bool thumbnail,
    });

/// Finds an item's offline copy on this device (issue #5443).
///
/// Needs no media store runtime: a kept copy must play with the store
/// detached, its credentials locked or the network gone, which is the whole
/// point of keeping it. Every reader asks here after its own source and
/// before the store.
class KeptCopiesLookup {
  KeptCopiesLookup({required Future<KeptCopyStore?> Function() store})
    : _find = _fromStore(store);

  /// A lookup that answers with [find], for tests and overrides.
  KeptCopiesLookup.fixed(KeptFind find) : _find = find;

  final KeptFind _find;

  /// The kept copy of [item], or null. A thumbnail request reads the kept
  /// thumbnail (a poster for a video or document), and a photo with none
  /// falls back to the kept photo itself. A full request reads the kept
  /// copy, unless it is a rendition older than the one the store now holds.
  /// Never throws.
  Future<MediaSourceData?> find(MediaItem item, {required bool thumbnail}) =>
      _find(item, thumbnail: thumbnail);

  static KeptFind _fromStore(Future<KeptCopyStore?> Function() store) =>
      (item, {required thumbnail}) async {
        final hash = item.contentHash;
        if (hash == null || hash.isEmpty) return null;
        try {
          final kept = await store();
          if (kept == null) return null;
          final isPhoto = item.mediaType == MediaType.photo;
          if (thumbnail) {
            final thumb = await kept.entry(hash, thumb: true);
            if (thumb != null) {
              return FileData(
                file: thumb.file,
                isPoster: !isPhoto,
                servedFrom: ServedFrom.storeCache,
                servedTier: ServedTier.thumbnail,
              );
            }
            if (!isPhoto) return null;
          }
          final full = await kept.entry(hash, thumb: false);
          if (full == null) return null;
          final version = full.sourceVersion;
          final storeVersion = item.remoteCompressedUploadedAt;
          if (version != null &&
              item.remoteUploadedAt == null &&
              storeVersion != null &&
              version < storeVersion.millisecondsSinceEpoch) {
            return null;
          }
          return FileData(
            file: full.file,
            servedFrom: ServedFrom.storeCache,
            servedTier: version == null
                ? ServedTier.original
                : ServedTier.rendition,
          );
        } on Object {
          return null;
        }
      };
}
