import 'package:submersion/core/services/sync/held_media_releaser.dart';
import 'package:submersion/features/media/data/immich/immich_media.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// The Immich items shown on dive pages, by id. Species results for one are
/// kept on this device only; accepting a species stores the item as a
/// linked row (the asset id, no file) through [ImmichLinker].
class ImmichShown {
  var _items = const <String, MediaItem>{};

  void remember(Iterable<MediaItem> items) =>
      _items = {..._items, for (final item in items) item.id: item};

  MediaItem? operator [](String id) => _items[id];
}

/// Stores an Immich item shown on a dive page, so a species tag can point
/// at it. Its species results then sync with it.
class ImmichLinker {
  ImmichLinker({
    required ImmichShown shown,
    required MediaRepository media,
    required HeldMediaReleaser releaser,
  }) : _shown = shown,
       _media = media,
       _releaser = releaser;

  final ImmichShown _shown;
  final MediaRepository _media;
  final HeldMediaReleaser _releaser;

  /// The stored row for [mediaId], or null when it is not an Immich item
  /// shown here.
  Future<MediaItem?> link(String mediaId) async {
    final item = _shown[mediaId];
    if (item == null || !isImmichItem(item)) return null;
    final stored = await _media.createMedia(item);
    // The results were left out of earlier exports while the item had no
    // row; stamp them again so the next export carries them.
    await _releaser.stampChildren(stored.id);
    return stored;
  }
}
