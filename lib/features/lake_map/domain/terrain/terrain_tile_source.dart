import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// Where a terrain view gets its elevation tiles: Terrarium encoded pixels
/// by tile id, wherever they come from (an archive of the lake pack, or
/// depth grids resampled for the tile).
abstract interface class TerrainTileSource {
  /// The decoded tile, null only where the terrain has none. Throws when it
  /// cannot be read or does not decode; the next call reads it again.
  Future<DecodedTile?> decode(TileId id);

  /// Lets go of whatever decoded tiles it keeps.
  void clear();
}
