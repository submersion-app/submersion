import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_tile_source.dart';

/// What a terrain view draws, without saying where it comes from: a lake of
/// the lake pack is one such terrain.
///
/// Hosts build a new one on every build, and a view does not compare them:
/// it takes its tiles, zoom range and level from the one it starts with,
/// and its box from whichever one it holds. So a later one under the same
/// view key must describe the same terrain, and another terrain needs
/// another key (see [revision]).
class TerrainWorld {
  /// Throws an [ArgumentError] for a description that cannot be drawn, in
  /// every build mode: an empty view would say nothing about why.
  TerrainWorld({
    required this.id,
    required this.revision,
    required this.bounds,
    required this.waterLevelM,
    required this.rootZoom,
    required this.maxZoom,
    this.fineLevels = 2,
    this.ceilingM,
    required this.openTiles,
  }) {
    if (rootZoom > maxZoom) {
      throw ArgumentError.value(
        maxZoom,
        'maxZoom',
        'the finest zoom lies below the roots at $rootZoom',
      );
    }
    if (fineLevels < 0) {
      throw ArgumentError.value(
        fineLevels,
        'fineLevels',
        'virtual levels cannot be negative',
      );
    }
  }

  /// Names the place: a lake of the pack, or a spot at sea. A host puts it
  /// into the view's key, with [revision].
  final String id;

  /// Names the data drawn, not the place: a new value means every tile and
  /// the water level may differ.
  final String revision;

  /// The box the camera starts over and stays inside. A lake's root tiles
  /// cover it; a terrain that grows holds roots beyond it as well (see
  /// `TerrainTileSource.roots`).
  final LakeBbox bounds;

  /// The water surface, metres above sea level; depth is measured from it.
  final double waterLevelM;

  /// The zoom of the root tiles, the coarsest, which are always held.
  final int rootZoom;

  /// The finest zoom the tile source serves.
  final int maxZoom;

  /// Virtual levels below [maxZoom], cut from its tiles.
  final int fineLevels;

  /// The highest the camera may go, metres above the water; null leaves it
  /// to [bounds], as for a lake, whose box is all there is to see. A
  /// terrain that follows the camera has no whole to show: its box is only
  /// the camera's room, and from as high as that box would allow, what is
  /// loaded around the look point would be a speck.
  final double? ceilingM;

  /// Opens the tiles for one view, which keeps what it decoded to itself
  /// and closes them when it goes.
  final TerrainTileSource Function() openTiles;
}
