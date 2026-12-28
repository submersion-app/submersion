import 'dart:math' as math;
import 'dart:typed_data';

import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// The distance from a grid's edge over which it gives way to a neighbour.
/// Lattice squares share about 1.3 km north to south, so two of them ramp
/// into each other across most of what they share.
const double kSeaBlendMeters = 1000;

/// Pixels along the edge of a sea tile, its border not counted. At zoom 13
/// a pixel is at most 38 m, finer than a base square's 67 m cells.
const int kSeaTilePixels = 128;

/// The least share a grid has in a mean with others of its kind, so that a
/// point on its very edge still has one.
const double _leastShare = 1e-3;

/// The depth [grids] give at a point, NaN where none of them measured it.
///
/// Grids of one rank are averaged, each weighted by how far inside its
/// footprint the point lies (up to [blendMeters]), so two neighbours ramp
/// from one to the other across what they share: they may come from
/// sources with different vertical references. A grid of a higher rank
/// (see [SeaGrid.rank]) replaces the lesser ones inside its footprint and
/// gives way to them over the last stretch before its edge: [blendMeters],
/// or for a patch an eighth of its shorter side if that is less, since a
/// 1 km patch faded over a kilometre would never show more than half of
/// itself.
///
/// Only measured values enter: a point one grid measured keeps exactly
/// that grid's depth, and a point none measured stays empty.
double seaDepthAt(
  List<SeaGrid> grids,
  double latitude,
  double longitude, {
  double blendMeters = kSeaBlendMeters,
}) => _depthAt(_byRank(grids), latitude, longitude, blendMeters);

List<SeaGrid> _byRank(List<SeaGrid> grids) =>
    [...grids]..sort((a, b) => a.rank.compareTo(b.rank));

/// [seaDepthAt] for grids already in the order of their rank.
double _depthAt(
  List<SeaGrid> ranked,
  double latitude,
  double longitude,
  double blendMeters,
) {
  var out = double.nan;
  var i = 0;
  while (i < ranked.length) {
    final rank = ranked[i].rank;
    var shares = 0.0, weighted = 0.0, top = 0.0, only = 0.0;
    var count = 0;
    for (; i < ranked.length && ranked[i].rank == rank; i++) {
      final grid = ranked[i];
      final depth = grid.depthAt(latitude, longitude);
      if (depth.isNaN) continue;
      final fade = grid.kind == SeaGridKind.patch
          ? math.min(blendMeters, grid.shortSideMeters / 8)
          : blendMeters;
      final inside = grid.insetMeters(latitude, longitude) / fade;
      final share = inside.clamp(_leastShare, 1.0);
      shares += share;
      weighted += share * depth;
      if (inside > top) top = inside;
      only = depth;
      count++;
    }
    if (count == 0) continue;
    final depth = count == 1 ? only : weighted / shares;
    out = out.isNaN || top >= 1 ? depth : out + (depth - out) * top;
  }
  return out;
}

/// Terrain tile [id] cut from [grids]: Terrarium elevation, `-depth`
/// metres, [pixels] along each edge and one border pixel around them
/// (`DecodedTile.pad` 1). Null where no grid measured anything under the
/// tile itself.
///
/// A pixel is placed by its index on the whole globe, not within the tile,
/// so the tiles either side of an edge sample the very same points for
/// their border and their neighbour's edge, and meet without a step.
DecodedTile? seaTileFrom(
  TileId id,
  List<SeaGrid> grids, {
  int pixels = kSeaTilePixels,
  double blendMeters = kSeaBlendMeters,
}) {
  if (grids.isEmpty) return null;
  final size = pixels + 2;
  final step = tileMercSize(id.z) / pixels;
  final longitudes = Float64List(size), latitudes = Float64List(size);
  for (var i = 0; i < size; i++) {
    longitudes[i] = mercXToLon((id.x * pixels + i - 0.5) * step - kOrigin);
    latitudes[i] = mercYToLat(kOrigin - (id.y * pixels + i - 0.5) * step);
  }
  final ranked = _byRank(grids);
  final rgba = Uint8List(size * size * 4);
  var any = false;
  for (var y = 0; y < size; y++) {
    final inRow = y > 0 && y <= pixels;
    for (var x = 0; x < size; x++) {
      final depth = _depthAt(ranked, latitudes[y], longitudes[x], blendMeters);
      if (depth.isNaN) continue;
      writeTerrarium(rgba, (y * size + x) * 4, -depth);
      if (inRow && x > 0 && x <= pixels) any = true;
    }
  }
  return any ? DecodedTile(rgba, size, pad: 1) : null;
}
