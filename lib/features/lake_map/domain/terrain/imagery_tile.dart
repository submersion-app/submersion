import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// The map tile a terrain tile drapes, and the part of it that covers the
/// terrain tile: texture coordinates `(u0, v0) + uv * scale`.
typedef ImageryTileRef = ({TileId tile, double u0, double v0, double scale});

/// The map tile draped over terrain tile [id] (issue #5327).
///
/// Terrain and map tiles share the Web Mercator XYZ grid, so up to the map's
/// [maxZoom] a terrain tile drapes the map tile with the same address. A
/// deeper terrain tile (the lake map refines past the map's finest zoom)
/// drapes its part of the ancestor at [maxZoom]: nothing may ask the tile
/// server past it (see `MapTileConfig.nativeMaxZoom`).
ImageryTileRef imageryTileFor(TileId id, {required int maxZoom}) {
  final dz = id.z - maxZoom;
  if (dz <= 0) return (tile: id, u0: 0, v0: 0, scale: 1);
  final mask = (1 << dz) - 1;
  final scale = 1 / (1 << dz);
  return (
    tile: TileId(maxZoom, id.x >> dz, id.y >> dz),
    u0: (id.x & mask) * scale,
    v0: (id.y & mask) * scale,
    scale: scale,
  );
}

/// Whether the map shows more on the children of terrain tile [id] than on
/// the tile itself: above the map's [maxZoom] each child drapes a map tile
/// of its own, at it and below they share the picture [id] already has.
bool imageryFinerThan(TileId id, {required int maxZoom}) => id.z < maxZoom;
