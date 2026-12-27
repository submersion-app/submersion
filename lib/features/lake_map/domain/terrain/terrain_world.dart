import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_tile_source.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// What a terrain view draws, without saying where it comes from: a lake of
/// the lake pack is one such terrain.
///
/// A view reads it once, when it starts. Hosts build a new one on every
/// build, so it is not compared: another terrain needs another view key
/// (see [revision]).
class TerrainWorld {
  const TerrainWorld({
    required this.revision,
    required this.bounds,
    required this.waterLevelM,
    required this.rootZoom,
    required this.maxZoom,
    this.fineLevels = 2,
    required this.openTiles,
  }) : assert(rootZoom <= maxZoom, 'the finest zoom lies below the roots'),
       assert(fineLevels >= 0, 'virtual levels cannot be negative');

  /// Names the data drawn: a new value means every tile and the water level
  /// may differ, so a host puts it into the view's key.
  final String revision;

  /// The box the terrain fills: the camera starts over it and stays inside
  /// it, and the root tiles cover it.
  final LakeBbox bounds;

  /// The water surface, metres above sea level; depth is measured from it.
  final double waterLevelM;

  /// The zoom of the coarsest tiles, which are always held.
  final int rootZoom;

  /// The finest zoom the tile source serves.
  final int maxZoom;

  /// Virtual levels below [maxZoom], cut from its tiles.
  final int fineLevels;

  /// Opens the tiles for one view, which keeps what it decoded to itself.
  final TerrainTileSource Function() openTiles;

  /// The tiles covering [bounds] at [rootZoom].
  List<TileId> get roots => tilesCovering(
    bounds.west,
    bounds.south,
    bounds.east,
    bounds.north,
    rootZoom,
  );
}
