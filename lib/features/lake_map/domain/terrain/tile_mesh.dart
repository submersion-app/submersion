import 'dart:math' as math;
import 'dart:typed_data';

import 'package:submersion/features/lake_map/domain/terrain/terrain_texture.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart'
    show terrariumElevation;

/// CPU-side mesh for one terrain tile, plain typed data so it can cross an
/// isolate boundary.
class TileMeshData {
  TileMeshData({
    required this.positions,
    required this.normals,
    required this.indices,
    required this.texCoords,
    required this.waterPositions,
    required this.waterIndices,
    required this.heightGrid,
    required this.gridSize,
    required this.texture,
    required this.textureSize,
    required this.minY,
    required this.maxY,
    required this.buildMicros,
    required this.hasData,
  });

  final Float32List positions;
  final Float32List normals;
  final Uint16List indices;
  final Float32List texCoords;

  /// The same grid flattened to the water surface (y = 0), drawn with the
  /// tile's [indices]: a surface exactly over the surveyed lake, no rectangle
  /// over the shore.
  final Float32List waterPositions;

  /// Triangles of [waterPositions] that lie over terrain below the water
  /// surface; shore terrain above the surface gets no water.
  final Uint16List waterIndices;

  /// Vertex heights (y, NaN = no data), row-major from the north-west,
  /// [gridSize] x [gridSize]; kept per live tile for ground queries.
  final Float32List heightGrid;
  final int gridSize;

  /// Baked map texture (sRGB RGBA): depth colours, hillshade and shoreline
  /// from the full-resolution heights, so the coarse mesh still shows every
  /// metre of relief. Contour lines are drawn by the terrain material, the
  /// same at every level of detail.
  final Uint8List texture;
  final int textureSize;
  final double minY;
  final double maxY;
  final int buildMicros;

  /// Whether any pixel of the tile holds data. A mesh can be [isEmpty]
  /// while this is true: a strip of survey pixels too narrow for a cell at
  /// this level of detail. Finer tiles may still draw it, so such a tile
  /// is not the end of its branch (PR review).
  final bool hasData;

  bool get isEmpty => indices.isEmpty;
}

class TileMeshJob {
  TileMeshJob({
    required this.rgba,
    required this.size,
    required this.groundSize,
    required this.resolution,
    required this.waterLevel,
    required this.exaggeration,
    required this.zoom,
    this.pad = 0,
  });

  /// Straight RGBA, Terrarium encoded, [size] x [size].
  final Uint8List rgba;
  final int size;

  /// Border pixels around the tile in [rgba]: the tile covers the inner
  /// `size - 2 * pad` pixels, the border only feeds interpolation and
  /// shading, so cut-outs of a parent tile meet without seams.
  final int pad;

  /// Tile edge length on the ground, metres.
  final double groundSize;

  /// Quads per tile edge.
  final int resolution;

  /// Reference water surface, metres above sea level (becomes y = 0).
  final double waterLevel;
  final double exaggeration;
  final int zoom;

  /// Most quads per edge: indices are 16 bit, and the grid plus its four
  /// skirts must stay within them.
  static const maxResolution = 250;

  /// Throws [ArgumentError] for a job that cannot be meshed, so a bad tile
  /// fails loudly instead of reading outside its pixels.
  void validate() {
    if (resolution < 1 || resolution > maxResolution) {
      throw ArgumentError.value(resolution, 'resolution', 'out of range');
    }
    if (pad < 0 || size - 2 * pad < 1) {
      throw ArgumentError.value(pad, 'pad', 'leaves no inner pixels');
    }
    if (rgba.length != size * size * 4) {
      throw ArgumentError.value(rgba.length, 'rgba', 'not size x size RGBA');
    }
  }
}

/// Decodes Terrarium RGBA and builds a heightfield mesh in local metres with
/// the tile's north-west corner at the origin (+X east, -Z south). Cells
/// without data are left out, so a lake-bed-only tile has a lake-shaped mesh.
TileMeshData buildTileMesh(TileMeshJob job) {
  job.validate();
  final watch = Stopwatch()..start();
  final n = job.size;
  final heights = Float32List(n * n);
  final rgba = job.rgba;
  for (var i = 0; i < n * n; i++) {
    final o = i * 4;
    // A fully transparent pixel is no data whatever its colour, as for the
    // bathymetry grid read from the same archive.
    heights[i] = rgba[o + 3] == 0
        ? double.nan
        : terrariumElevation(rgba[o], rgba[o + 1], rgba[o + 2]);
  }

  final pad = job.pad;
  final inner = n - 2 * pad;
  double sample(double u, double v) {
    // Edge-aligned: vertex at u = 0 / 1 sits on the tile border.
    final fx = (pad + u * inner - 0.5).clamp(0.0, n - 1.0);
    final fy = (pad + v * inner - 0.5).clamp(0.0, n - 1.0);
    final x0 = fx.floor();
    final y0 = fy.floor();
    final x1 = math.min(x0 + 1, n - 1);
    final y1 = math.min(y0 + 1, n - 1);
    final tx = fx - x0;
    final ty = fy - y0;
    final h00 = heights[y0 * n + x0];
    final h10 = heights[y0 * n + x1];
    final h01 = heights[y1 * n + x0];
    final h11 = heights[y1 * n + x1];
    if (h00.isNaN || h10.isNaN || h01.isNaN || h11.isNaN) {
      // Near a data edge: the height of the nearest pixel, NaN when that
      // pixel has no data. Taking another corner would stretch the mesh up
      // to a pixel past the data, over texels the texture leaves clear.
      return heights[fy.round() * n + fx.round()];
    }
    final top = h00 + (h10 - h00) * tx;
    final bottom = h01 + (h11 - h01) * tx;
    return top + (bottom - top) * ty;
  }

  final r = job.resolution;
  final stride = r + 1;
  final count = stride * stride;
  final ys = Float32List(count);
  for (var iz = 0; iz < stride; iz++) {
    for (var ix = 0; ix < stride; ix++) {
      final e = sample(ix / r, iz / r);
      ys[iz * stride + ix] = e.isNaN
          ? double.nan
          : (e - job.waterLevel) * job.exaggeration;
    }
  }

  // Skirts: every border vertex gets a copy hanging below it, joined by a
  // strip of triangles, so the gaps between neighbouring tiles of different
  // detail levels are covered instead of showing the background.
  final skirtCount = 4 * stride;
  final total = count + skirtCount;
  final positions = Float32List(total * 3);
  final normals = Float32List(total * 3);
  final texCoords = Float32List(total * 2);
  final cell = job.groundSize / r;
  var minY = double.infinity;
  var maxY = double.negativeInfinity;

  double yOf(int ix, int iz) =>
      ix < 0 || iz < 0 || ix > r || iz > r ? double.nan : ys[iz * stride + ix];

  // Slope from vertex a to vertex b, the neighbours on either side of one
  // whose own height is [here]. A neighbour past the tile border or without
  // data takes [here], and the slope is then taken over the one cell left,
  // not two: halving it drew a lighting seam along every tile border.
  double slope(int ax, int az, int bx, int bz, double here) {
    final a = yOf(ax, az), b = yOf(bx, bz);
    final span = (a.isNaN ? 0 : 1) + (b.isNaN ? 0 : 1);
    if (span == 0) return 0;
    return ((b.isNaN ? here : b) - (a.isNaN ? here : a)) / (span * cell);
  }

  for (var iz = 0; iz < stride; iz++) {
    for (var ix = 0; ix < stride; ix++) {
      final i = iz * stride + ix;
      final y = ys[i];
      final yy = y.isNaN ? 0.0 : y;
      positions[i * 3] = ix * cell;
      positions[i * 3 + 1] = yy;
      positions[i * 3 + 2] = -iz * cell;
      texCoords[i * 2] = ix / r;
      texCoords[i * 2 + 1] = iz / r;
      if (!y.isNaN) {
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
      final dx = slope(ix - 1, iz, ix + 1, iz, yy);
      // iz grows southward (-Z), so north is iz - 1.
      final dz = slope(ix, iz + 1, ix, iz - 1, yy);
      final len = math.sqrt(dx * dx + 1 + dz * dz);
      normals[i * 3] = -dx / len;
      normals[i * 3 + 1] = 1 / len;
      normals[i * 3 + 2] = -dz / len;
    }
  }

  final indices = <int>[];
  final waterIndices = <int>[];
  // 0.3 m below the surface, in mesh units.
  final wet = -0.3 * job.exaggeration;
  for (var iz = 0; iz < r; iz++) {
    for (var ix = 0; ix < r; ix++) {
      final i0 = iz * stride + ix;
      final i1 = i0 + 1;
      final i2 = i0 + stride;
      final i3 = i2 + 1;
      final a = ys[i0].isNaN, b = ys[i1].isNaN;
      final c = ys[i2].isNaN, d = ys[i3].isNaN;
      // Front faces point up (+Y) in this +X east / +Z north frame; verified
      // with a top-down capture (the opposite order culls the lake bed).
      if (!a && !c && !b) {
        indices.addAll([i0, i1, i2]);
        if (_wet(ys[i0], ys[i1], ys[i2], wet)) {
          waterIndices.addAll([i0, i1, i2]);
        }
      }
      if (!b && !c && !d) {
        indices.addAll([i1, i3, i2]);
        if (_wet(ys[i1], ys[i3], ys[i2], wet)) {
          waterIndices.addAll([i1, i3, i2]);
        }
      }
    }
  }

  // The steps between levels of detail grow with the exaggeration, so the
  // skirt does too (never shallower than at exaggeration one).
  final skirtDepth = math.max(cell, 2.0) * math.max(job.exaggeration, 1.0);
  final edges = <List<int>>[
    [for (var ix = 0; ix < stride; ix++) ix], // north
    [for (var ix = 0; ix < stride; ix++) r * stride + ix], // south
    [for (var iz = 0; iz < stride; iz++) iz * stride], // west
    [for (var iz = 0; iz < stride; iz++) iz * stride + r], // east
  ];
  var next = count;
  for (final edge in edges) {
    final first = next;
    for (final i in edge) {
      final k = next++;
      positions[k * 3] = positions[i * 3];
      positions[k * 3 + 1] = positions[i * 3 + 1] - skirtDepth;
      positions[k * 3 + 2] = positions[i * 3 + 2];
      for (var c = 0; c < 3; c++) {
        normals[k * 3 + c] = normals[i * 3 + c];
      }
      texCoords[k * 2] = texCoords[i * 2];
      texCoords[k * 2 + 1] = texCoords[i * 2 + 1];
    }
    for (var j = 0; j < edge.length - 1; j++) {
      final a = edge[j], b = edge[j + 1];
      if (ys[a].isNaN || ys[b].isNaN) continue;
      final sa = first + j, sb = first + j + 1;
      // Both windings: the strip is seen from either side of the tile.
      indices.addAll([a, sa, b, b, sa, sb, a, b, sa, b, sb, sa]);
    }
  }

  return TileMeshData(
    positions: positions,
    normals: normals,
    indices: Uint16List.fromList(indices),
    texCoords: texCoords,
    waterPositions: _flatten(positions),
    waterIndices: Uint16List.fromList(waterIndices),
    heightGrid: ys,
    gridSize: stride,
    texture: _crop(bakeTerrainTexture(heights, n, job), n, pad),
    textureSize: inner,
    minY: minY.isFinite ? minY : 0,
    maxY: maxY.isFinite ? maxY : 0,
    buildMicros: watch.elapsedMicroseconds,
    hasData: _anyData(heights, n, pad),
  );
}

/// Whether a pixel of the tile itself (the border left out) has a height.
bool _anyData(Float32List heights, int n, int pad) {
  for (var y = pad; y < n - pad; y++) {
    for (var x = pad; x < n - pad; x++) {
      if (!heights[y * n + x].isNaN) return true;
    }
  }
  return false;
}

/// The inner `(n - 2 * pad)` square of an `n` x `n` RGBA image.
Uint8List _crop(Uint8List rgba, int n, int pad) {
  if (pad == 0) return rgba;
  final m = n - 2 * pad;
  final out = Uint8List(m * m * 4);
  for (var y = 0; y < m; y++) {
    final from = ((y + pad) * n + pad) * 4;
    out.setRange(y * m * 4, (y + 1) * m * 4, rgba, from);
  }
  return out;
}

/// Any corner clearly below the surface (terrain-model water reads as about
/// zero, so a small tolerance keeps the plane off it). [limit] is that
/// tolerance in exaggerated mesh units.
bool _wet(double a, double b, double c, double limit) =>
    a < limit || b < limit || c < limit;

Float32List _flatten(Float32List positions) {
  final out = Float32List.fromList(positions);
  for (var i = 1; i < out.length; i += 3) {
    out[i] = 0;
  }
  return out;
}
