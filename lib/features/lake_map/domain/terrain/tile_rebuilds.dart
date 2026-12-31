import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// Which tiles were built from data their source has since changed, and so
/// are to be built again.
///
/// A tile's fetch and mesh take a while, and the data can change under way.
/// So a fetch takes [asked] when it starts and hands it back in [landed]: a
/// tile is up to date again only if its fetch started after the last change
/// to it. Otherwise it stays out of date, and is fetched once more.
class TileRebuilds {
  int _changes = 0;

  /// Out of date tiles, with the count of the change that made them so.
  final Map<TileId, int> _stale = {};

  /// What a fetch that starts now knows of; pass it to [landed].
  int get asked => _changes;

  /// The data under [tiles] changed.
  void mark(Iterable<TileId> tiles) {
    _changes++;
    for (final id in tiles) {
      _stale[id] = _changes;
    }
  }

  bool isStale(TileId id) => _stale.containsKey(id);

  /// Whether any tile is out of date.
  bool get any => _stale.isNotEmpty;

  /// A fetch of [id] that started at [asked] has landed.
  void landed(TileId id, int asked) {
    final since = _stale[id];
    if (since != null && since <= asked) _stale.remove(id);
  }

  /// [id] is no longer held; true when it was out of date.
  bool forget(TileId id) => _stale.remove(id) != null;
}
