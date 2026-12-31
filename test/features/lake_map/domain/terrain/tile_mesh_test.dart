import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/tile_cut.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh_pool.dart';

/// Terrarium RGBA, [n] x [n], elevation = column index (a ramp to the east).
Uint8List ramp(int n, {int x0 = 0}) {
  final out = Uint8List(n * n * 4);
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      final v = (x0 + x) + 32768.0;
      final o = (y * n + x) * 4;
      out[o] = v ~/ 256;
      out[o + 1] = v.floor() % 256;
      out[o + 2] = ((v - v.floor()) * 256).round();
      out[o + 3] = 255;
    }
  }
  return out;
}

/// Terrarium RGBA, [n] x [n], elevation from [at] (x east, y south).
Uint8List field(int n, double Function(int x, int y) at) {
  final out = Uint8List(n * n * 4);
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      final v = at(x, y) + 32768.0;
      final o = (y * n + x) * 4;
      out[o] = v ~/ 256;
      out[o + 1] = v.floor() % 256;
      out[o + 2] = ((v - v.floor()) * 256).round();
      out[o + 3] = 255;
    }
  }
  return out;
}

/// Terrarium RGBA of one constant elevation (NaN = no data).
Uint8List flat(int n, double elevation) {
  final out = Uint8List(n * n * 4);
  final v = elevation.isNaN ? 0.0 : elevation + 32768.0;
  for (var i = 0; i < n * n; i++) {
    out[i * 4] = v ~/ 256;
    out[i * 4 + 1] = v.floor() % 256;
    out[i * 4 + 2] = ((v - v.floor()) * 256).round();
    out[i * 4 + 3] = 255;
  }
  return out;
}

TileMeshJob job(
  Uint8List rgba,
  int size, {
  int pad = 0,
  int resolution = 64,
  double waterLevel = 0,
}) => TileMeshJob(
  rgba: rgba,
  size: size,
  groundSize: 100,
  resolution: resolution,
  waterLevel: waterLevel,
  exaggeration: 1,
  zoom: 19,
  pad: pad,
);

TileMeshData build(Uint8List rgba, int size, {int pad = 0}) =>
    buildTileMesh(job(rgba, size, pad: pad));

void main() {
  group('a tile with too little data for a triangle', () {
    // A coarse tile samples 64 cells across 256 pixels: a narrow strip of
    // survey pixels gives no complete cell, and so no triangle. It must
    // still say it holds data, so the finer tiles that can draw the strip
    // are loaded (PR review).
    test('says it has data when a strip of pixels has some', () {
      final rgba = flat(256, double.nan);
      final strip = flat(1, 400);
      for (var y = 0; y < 256; y++) {
        rgba.setRange((y * 256 + 100) * 4, (y * 256 + 101) * 4, strip);
      }
      final mesh = build(rgba, 256);
      expect(mesh.isEmpty, isTrue);
      expect(mesh.hasData, isTrue);
    });

    test('says it has none when no pixel has any', () {
      final mesh = build(flat(256, double.nan), 256);
      expect(mesh.isEmpty, isTrue);
      expect(mesh.hasData, isFalse);
    });
  });

  test('padded cut-out meets its neighbour without a height step', () {
    // Parent columns 63..128: the second quarter (64..127) plus one border
    // pixel each side, as the streamer cuts a tile two levels down.
    final child = build(ramp(66, x0: 63), 66, pad: 1);
    final g = child.gridSize;
    // West edge sits on the pixel border 63|64, east edge on 127|128.
    expect(child.heightGrid[0], closeTo(63.5, 1e-3));
    expect(child.heightGrid[g - 1], closeTo(127.5, 1e-3));
    expect(child.textureSize, 64);
    expect(child.texture.length, 64 * 64 * 4);
  });

  test('unpadded tile keeps its texture size', () {
    final tile = build(ramp(256), 256);
    expect(tile.textureSize, 256);
    expect(tile.heightGrid[0], closeTo(0, 1e-3)); // clamped at the edge
  });

  test('a tile without data is empty', () {
    final tile = build(flat(16, double.nan), 16);
    expect(tile.isEmpty, isTrue);
    expect(tile.minY, 0);
    expect(tile.maxY, 0);
  });

  test('a transparent pixel is no data, whatever its colour', () {
    // The bathymetry grid skips such pixels of the same archive; meshed,
    // they became opaque ground and drew a water surface over it.
    final rgba = flat(16, -10);
    for (var i = 3; i < rgba.length; i += 4) {
      rgba[i] = 0;
    }
    final tile = build(rgba, 16);
    expect(tile.isEmpty, isTrue);
  });

  test('a lake bed gets a water surface, dry land does not', () {
    final lake = buildTileMesh(job(flat(16, -20), 16, resolution: 8));
    expect(lake.waterIndices, isNotEmpty);
    for (var i = 1; i < lake.waterPositions.length; i += 3) {
      expect(lake.waterPositions[i], 0); // the surface is flat
    }
    final land = buildTileMesh(job(flat(16, 50), 16, resolution: 8));
    expect(land.waterIndices, isEmpty);
    expect(land.indices, isNotEmpty);
  });

  test('a vertex at a data edge takes its nearest pixel, data or not', () {
    // 4 x 4 tile, the west column has no data.
    final rgba = flat(4, 10);
    for (var y = 0; y < 4; y++) {
      final o = y * 4 * 4;
      rgba[o] = 0;
      rgba[o + 1] = 0;
      rgba[o + 2] = 0;
    }
    final tile = buildTileMesh(job(rgba, 4, resolution: 2));
    // Vertex (1, 0) lies between columns 1 and 2: both have data.
    expect(tile.heightGrid[1], closeTo(10, 1e-3));
    // Vertex (0, 0) is nearest to column 0, which has no data: the mesh does
    // not reach past the data even though column 1 has some.
    expect(tile.heightGrid[0].isNaN, isTrue);
  });

  test('the wet tolerance is 0.3 m whatever the exaggeration', () {
    TileMeshData at(double elevation, double exaggeration) => buildTileMesh(
      TileMeshJob(
        rgba: flat(8, elevation),
        size: 8,
        groundSize: 100,
        resolution: 4,
        waterLevel: 0,
        exaggeration: exaggeration,
        zoom: 19,
      ),
    );
    expect(at(-0.25, 3).waterIndices, isEmpty);
    expect(at(-0.5, 3).waterIndices, isNotEmpty);
    expect(at(-0.5, 0.5).waterIndices, isNotEmpty);
  });

  test('a border vertex is lit like the interior: no seam at the edge', () {
    // A padded ramp rising evenly to the east: every vertex has the same
    // slope, the ones on the tile border included.
    final tile = build(ramp(34, x0: -1), 34, pad: 1);
    final g = tile.gridSize;
    double tiltAt(int ix) => tile.normals[((g ~/ 2) * g + ix) * 3];
    final inner = tiltAt(g ~/ 2);
    expect(inner, lessThan(-0.1)); // tilted away from the rising east
    expect(tiltAt(0), closeTo(inner, 1e-6));
    expect(tiltAt(g - 1), closeTo(inner, 1e-6));
  });

  group('baked texture', () {
    // Land far above the water has one colour, so only the shading varies.
    int shadeAt(Uint8List rgba, int n, int x, int y) {
      final tile = buildTileMesh(job(rgba, n, resolution: 8));
      return tile.texture[(y * tile.textureSize + x) * 4];
    }

    test('a border texel is shaded like the interior', () {
      final rgba = field(64, (x, y) => 2000.0 + x);
      expect(shadeAt(rgba, 64, 0, 32), shadeAt(rgba, 64, 32, 32));
      expect(shadeAt(rgba, 64, 63, 32), shadeAt(rgba, 64, 32, 32));
      expect(shadeAt(rgba, 64, 32, 0), shadeAt(rgba, 64, 32, 32));
    });

    test('the light comes from the north-west', () {
      int shade(double Function(int x, int y) at) =>
          shadeAt(field(32, at), 32, 16, 16);
      final facingWest = shade((x, y) => 2000.0 + x); // rises to the east
      final facingEast = shade((x, y) => 2100.0 - x);
      final facingNorth = shade((x, y) => 2000.0 + y); // rises to the south
      final facingSouth = shade((x, y) => 2100.0 - y);
      expect(facingWest, greaterThan(facingEast));
      expect(facingNorth, greaterThan(facingSouth));
    });
  });

  test('skirts deepen with the vertical exaggeration', () {
    double skirtDepth(double exaggeration) {
      final tile = buildTileMesh(
        TileMeshJob(
          rgba: flat(8, 10),
          size: 8,
          groundSize: 100,
          resolution: 4,
          waterLevel: 0,
          exaggeration: exaggeration,
          zoom: 19,
        ),
      );
      // The first skirt vertex hangs below grid vertex 0.
      const gridVertices = 5 * 5;
      return tile.positions[1] - tile.positions[gridVertices * 3 + 1];
    }

    expect(skirtDepth(1), closeTo(25, 1e-6)); // one cell of 100 m / 4
    expect(skirtDepth(3), closeTo(75, 1e-6));
  });

  test('every index points at an existing vertex, skirts included', () {
    final tile = buildTileMesh(job(ramp(32), 32, resolution: 16));
    final vertices = tile.positions.length ~/ 3;
    expect(vertices, 17 * 17 + 4 * 17);
    expect(tile.indices.every((i) => i < vertices), isTrue);
    expect(tile.normals.length, tile.positions.length);
    expect(tile.texCoords.length, vertices * 2);
  });

  test('rejects jobs that cannot be meshed', () {
    expect(
      () => buildTileMesh(job(ramp(8), 8, resolution: 0)),
      throwsArgumentError,
    );
    expect(
      () => buildTileMesh(job(ramp(8), 8, resolution: 251)),
      throwsArgumentError,
    );
    expect(() => buildTileMesh(job(ramp(8), 8, pad: 4)), throwsArgumentError);
    expect(() => buildTileMesh(job(Uint8List(10), 8)), throwsArgumentError);
  });

  group('cutTile', () {
    test('cuts the quarter with a repeated border', () {
      final (rgba, edge) = cutTile(ramp(256), 256, 2, 1, 0);
      expect(edge, 66);
      expect(rgba.length, 66 * 66 * 4);
      // Border pixel 63, then 64..127, then 128: the ramp value is the column.
      int column(int x) => rgba[x * 4] * 256 + rgba[x * 4 + 1] - 32768;
      expect(column(0), 63);
      expect(column(1), 64);
      expect(column(64), 127);
      expect(column(65), 128);
    });

    test('repeats the parent edge at the outer border', () {
      final (rgba, _) = cutTile(ramp(256), 256, 2, 0, 0);
      int column(int x) => rgba[x * 4] * 256 + rgba[x * 4 + 1] - 32768;
      expect(column(0), 0); // clamped
      expect(column(1), 0);
    });

    test('a padded parent gives its real neighbours as the border', () {
      // 6 x 6 with pad 1: the inner 4 x 4 is the tile. Red holds the column.
      final parent = Uint8List(6 * 6 * 4);
      for (var y = 0; y < 6; y++) {
        for (var x = 0; x < 6; x++) {
          parent[(y * 6 + x) * 4] = x;
        }
      }
      final (west, edge) = cutTile(parent, 6, 1, 0, 0, pad: 1);
      expect(edge, 4);
      expect([for (var x = 0; x < 4; x++) west[x * 4]], [0, 1, 2, 3]);
      final (east, _) = cutTile(parent, 6, 1, 1, 0, pad: 1);
      expect([for (var x = 0; x < 4; x++) east[x * 4]], [2, 3, 4, 5]);
      // The inner pixels, not the padded edge, must be enough to cut.
      expect(
        () => cutTile(Uint8List(3 * 3 * 4), 3, 1, 0, 0, pad: 1),
        throwsArgumentError,
      );
    });

    test('rejects a cut outside the split or below one pixel', () {
      expect(() => cutTile(ramp(256), 256, 2, 4, 0), throwsRangeError);
      expect(() => cutTile(ramp(256), 256, 0, 0, 0), throwsArgumentError);
      expect(() => cutTile(ramp(4), 4, 3, 0, 0), throwsArgumentError);
      expect(() => cutTile(Uint8List(3), 256, 1, 0, 0), throwsArgumentError);
    });
  });

  test('the worker pool builds the same mesh as a direct call', () async {
    final pool = await TileMeshPool.start(2);
    addTearDown(pool.close);
    final j = job(ramp(32), 32, resolution: 8);
    final viaPool = await runTileMeshJob(j, pool);
    final direct = buildTileMesh(j);
    expect(viaPool.positions, direct.positions);
    expect(viaPool.indices, direct.indices);
    expect(pool.pending, 0);
  });

  test('a bad job fails its own call and the worker keeps serving', () async {
    final pool = await TileMeshPool.start(1);
    addTearDown(pool.close);
    final bad = TileMeshJob(
      rgba: Uint8List(4),
      size: 8,
      groundSize: 100,
      resolution: 8,
      waterLevel: 0,
      exaggeration: 1,
      zoom: 19,
    );
    await expectLater(pool.run(bad), throwsArgumentError);
    final good = await pool.run(job(ramp(16), 16, resolution: 4));
    expect(good.isEmpty, isFalse);
  });

  test('a pool needs at least one worker', () async {
    await expectLater(TileMeshPool.start(0), throwsArgumentError);
  });

  test('a worker that dies is replaced, and a job waits for it', () async {
    // Unreplaced, a one-worker pool refused every later build.
    final pool = await TileMeshPool.start(1);
    addTearDown(pool.close);
    await pool.debugKillWorker(0);
    final tile = await pool.run(job(ramp(16), 16, resolution: 4));
    expect(tile.isEmpty, isFalse);
  });

  test('workers are replaced only up to the limit', () async {
    final pool = await TileMeshPool.start(1, maxRespawns: 0);
    addTearDown(pool.close);
    await pool.debugKillWorker(0);
    await expectLater(pool.run(job(ramp(8), 8)), throwsStateError);
  });

  test('a replacement that dies at start-up fails jobs, not hangs', () async {
    // Its spawn waited for a handshake that never came, so a job waiting
    // for the replacement waited for good.
    final pool = await TileMeshPool.start(1);
    addTearDown(pool.close);
    pool.debugReplacementsDieAtStart = true;
    await pool.debugKillWorker(0);
    await expectLater(
      pool.run(job(ramp(8), 8)).timeout(const Duration(seconds: 20)),
      throwsStateError,
    );
  });

  test('a replacement that failed to start is tried again', () async {
    // Out of memory at start-up passes: left dead in its slot, a one-worker
    // pool refused every later build with respawns still to spare.
    final pool = await TileMeshPool.start(1);
    addTearDown(pool.close);
    pool.debugReplacementsDieAtStart = true;
    await pool.debugKillWorker(0);
    await expectLater(pool.run(job(ramp(8), 8)), throwsStateError);
    pool.debugReplacementsDieAtStart = false;
    final tile = await pool.run(job(ramp(16), 16, resolution: 4));
    expect(tile.isEmpty, isFalse);
  });

  test('a closed pool refuses new jobs', () async {
    final pool = await TileMeshPool.start(1);
    pool.close();
    await expectLater(pool.run(job(ramp(8), 8)), throwsStateError);
  });

  test('a pool with no live worker left hands its jobs to an isolate of '
      'their own', () async {
    // The pool lives as long as the app: once its workers are gone, every
    // tile would otherwise fail until a restart.
    final pool = await TileMeshPool.start(1);
    pool.close();
    expect(pool.alive, isFalse);
    final tile = await runTileMeshJob(job(ramp(16), 16, resolution: 4), pool);
    expect(tile.isEmpty, isFalse);
  });

  test('without a pool the job still runs off the UI isolate', () async {
    final tile = await runTileMeshJob(job(ramp(16), 16, resolution: 4));
    expect(tile.isEmpty, isFalse);
  });
}
