import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_world.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/archive_tile_decoder.dart';

/// The terrain of a lake of the lake pack: its box, its zoom range, its
/// reference level, and its archive's tiles read through [readTile].
///
/// [rejectTile] drops a tile's cached bytes that did not decode, so a retry
/// fetches them again.
TerrainWorld lakeTerrainOf(
  LakeWater water, {
  required TileBytesReader readTile,
  required TileBytesRejected rejectTile,
}) => TerrainWorld(
  id: water.id,
  revision: LakePackCoverage.revisionOf(water),
  bounds: water.bbox,
  waterLevelM: water.waterLevelM,
  rootZoom: water.minZoom,
  maxZoom: water.maxZoom,
  openTiles: () => ArchiveTileDecoder(
    readTile: readTile,
    rejectTile: rejectTile,
    maxZoom: water.maxZoom,
    roots: tilesCovering(
      water.bbox.west,
      water.bbox.south,
      water.bbox.east,
      water.bbox.north,
      water.minZoom,
    ),
  ),
);
