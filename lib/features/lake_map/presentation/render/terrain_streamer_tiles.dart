part of 'terrain_streamer.dart';

// What the streamer keeps per tile: on screen, built and waiting for its
// upload, and the map imagery draped over it.

class _Live {
  _Live(
    this.node,
    this.vertices,
    this.triangles, [
    this.heights,
    this.size = 0,
    this.water,
    this.material,
    this.minY = 0,
    this.maxY = 0,
  ]) : terminal = true;

  /// A tile without a mesh; see [terminal].
  _Live.blank({required this.terminal})
    : node = null,
      water = null,
      material = null,
      vertices = 0,
      triangles = 0,
      heights = null,
      size = 0,
      minY = 0,
      maxY = 0;

  /// For a tile without a [node]: true when it has no data at all, so
  /// nothing below it is loaded either; false when its data is too thin to
  /// draw at this level, so finer tiles are (PR review).
  final bool terminal;

  /// Null for a tile without data.
  final Node? node;

  /// The map imagery is set on [material]; until then the tile draws its
  /// depth colours whatever the surface mode.
  bool hasImagery = false;

  /// That imagery, kept so that a rebuild of the tile starts with it.
  _Imagery? imagery;

  /// The tile's terrain material, to restyle it in place.
  final PreprocessedMaterial? material;

  /// Water surface node, only on tiles at the selector's water zoom (or a
  /// coarser stand-in): the surface is flat, so one coarse level covers the
  /// lake in a few draws, and terrain above it hides the part over the shore.
  final Node? water;
  final int vertices;
  final int triangles;
  final Float32List? heights;
  final int size;

  /// Terrain height range (local y) of a tile with data.
  final double minY;
  final double maxY;
}

class _Ready {
  _Ready(this.id, this.mesh, this.material, this.imagery, this.asked);
  final TileId id;

  /// What its fetch knew of when it started (see [TileRebuilds.asked]).
  final int asked;
  final TileMeshData mesh;
  final PreprocessedMaterial material;

  /// The map imagery fetched with the tile, null without.
  final _Imagery? imagery;
}

/// A map tile on the GPU and the part of it one terrain tile covers.
class _Imagery {
  _Imagery(this.texture, this.ref, this.generation);
  final Texture2D texture;
  final ImageryTileRef ref;

  /// The imagery source it came from (see `TerrainStreamer._generation`).
  final int generation;
}
