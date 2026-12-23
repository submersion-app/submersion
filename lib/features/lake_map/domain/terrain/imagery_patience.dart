/// Whether new terrain tiles still wait for their map tiles.
///
/// Terrain that waits a moment usually appears with its imagery instead of
/// switching over right after. But a waiting tile holds one of the few fetch
/// places, so on a connection where map tiles hang, every tile of the view
/// would wait in turn, terrain that is on the device included. So one map
/// tile that misses the wait ends it for all, until map tiles load within
/// [limit] again.
class ImageryPatience {
  ImageryPatience(this.limit);

  /// The longest a terrain tile waits for its map tile.
  final Duration limit;

  bool _slow = false;

  /// Whether a new terrain tile waits for its map tile.
  bool get waits => !_slow;

  /// A map tile did not arrive within [limit].
  void missed() => _slow = true;

  /// A map tile loaded in [took]. One the map does not have, or that failed,
  /// says nothing about the time a tile takes: leave it out.
  void loaded(Duration took) => _slow = took > limit;

  /// Another map source: nothing is known of its speed.
  void reset() => _slow = false;
}
