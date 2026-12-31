import 'dart:math' as math;
import 'dart:typed_data';

import 'package:submersion/features/lake_map/domain/terrain/tile_mesh.dart'
    show TileMeshJob;

/// Bakes the map look into an sRGB texture from the full-resolution heights.
/// Written as flat loops over typed arrays (no per-pixel closures): it runs
/// once per tile on a worker and must stay cheap on phones.
Uint8List bakeTerrainTexture(Float32List heights, int n, TileMeshJob job) {
  final out = Uint8List(n * n * 4);
  final pixel = job.groundSize / (n - 2 * job.pad); // metres per texel
  final level = job.waterLevel;
  const zenith = 45 * math.pi / 180;
  // Light from the north-west: 315 degrees on the compass is 135 degrees as
  // a math angle (counter-clockwise from east), the angle the aspect below
  // is measured in.
  const azimuth = 135 * math.pi / 180;
  const relief = 2.0; // exaggerate slopes in the shading only
  final cosZ = math.cos(zenith), sinZ = math.sin(zenith);
  final perMetre = relief / pixel;

  for (var y = 0; y < n; y++) {
    final up = y > 0 ? y - 1 : y, dn = y < n - 1 ? y + 1 : y;
    for (var x = 0; x < n; x++) {
      final i = y * n + x;
      final o = i * 4;
      final e = heights[i];
      if (e.isNaN) continue; // alpha stays 0
      final lf = x > 0 ? x - 1 : x, rt = x < n - 1 ? x + 1 : x;
      final rawL = heights[y * n + lf], rawR = heights[y * n + rt];
      final rawU = heights[up * n + x], rawD = heights[dn * n + x];
      final edge =
          (rawL.isNaN || rawR.isNaN || rawU.isNaN || rawD.isNaN) &&
          x > 0 &&
          y > 0 &&
          x < n - 1 &&
          y < n - 1;
      // A missing neighbour (the tile border or no data) takes this pixel's
      // height, and the slope is then taken over the one pixel left, not
      // two: halving it drew a light seam along every tile border.
      final eL = rawL.isNaN ? e : rawL, eR = rawR.isNaN ? e : rawR;
      final eU = rawU.isNaN ? e : rawU, eD = rawD.isNaN ? e : rawD;
      final spanX =
          (lf == x || rawL.isNaN ? 0 : 1) + (rt == x || rawR.isNaN ? 0 : 1);
      final spanY =
          (up == y || rawU.isNaN ? 0 : 1) + (dn == y || rawD.isNaN ? 0 : 1);

      final depth = level - e;
      var (r, g, bl) = lakeRampSrgb(depth);
      double k;
      if (edge) {
        (r, g, bl) = (0.15, 0.22, 0.25);
        k = 1;
      } else {
        final dzdx = spanX == 0 ? 0.0 : (eR - eL) * perMetre / spanX;
        // Image rows run southward, so this is south minus north: the
        // convention the aspect formula and the azimuth above expect.
        final dzdy = spanY == 0 ? 0.0 : (eD - eU) * perMetre / spanY;
        final slope = math.atan(math.sqrt(dzdx * dzdx + dzdy * dzdy));
        final aspect = math.atan2(dzdy, -dzdx);
        final shade =
            cosZ * math.cos(slope) +
            sinZ * math.sin(slope) * math.cos(azimuth - aspect);
        k = 0.55 + 0.6 * (shade < 0 ? 0 : (shade > 1 ? 1 : shade));
      }
      out[o] = (r * k * 255).clamp(0, 255).toInt();
      out[o + 1] = (g * k * 255).clamp(0, 255).toInt();
      out[o + 2] = (bl * k * 255).clamp(0, 255).toInt();
      out[o + 3] = 255;
    }
  }
  return out;
}

/// Land colour by height above the water surface: meadow, forest, rock.
(double, double, double) _landSrgb(double height) {
  const stops = <(double, double, double, double)>[
    (0, 0.80, 0.78, 0.62),
    (3, 0.56, 0.66, 0.42),
    (300, 0.40, 0.52, 0.32),
    (900, 0.55, 0.52, 0.42),
    (1600, 0.74, 0.72, 0.69),
  ];
  for (var i = 1; i < stops.length; i++) {
    final a = stops[i - 1], c = stops[i];
    if (height <= c.$1) {
      final t = (height - a.$1) / (c.$1 - a.$1);
      return (
        a.$2 + (c.$2 - a.$2) * t,
        a.$3 + (c.$3 - a.$3) * t,
        a.$4 + (c.$4 - a.$4) * t,
      );
    }
  }
  final last = stops.last;
  return (last.$2, last.$3, last.$4);
}

/// Stops of the lake depth colours: (depth in metres, sRGB red, green, blue,
/// each 0 to 1). The terrain material (`lake_terrain.fmat`) repeats them for
/// steep faces, and the lake map legend draws them.
const lakeDepthRamp = <(double, double, double, double)>[
  (0, 0.78, 0.93, 0.88),
  (5, 0.58, 0.86, 0.84),
  (20, 0.31, 0.70, 0.79),
  (60, 0.17, 0.45, 0.67),
  (120, 0.08, 0.25, 0.48),
  (250, 0.04, 0.13, 0.31),
];

/// Bathymetric colour ramp in sRGB, interpolated between stops (depth in m).
(double, double, double) lakeRampSrgb(double depth) {
  if (depth < 0) return _landSrgb(-depth);
  const stops = lakeDepthRamp;
  for (var i = 1; i < stops.length; i++) {
    final a = stops[i - 1], c = stops[i];
    if (depth <= c.$1) {
      final t = (depth - a.$1) / (c.$1 - a.$1);
      return (
        a.$2 + (c.$2 - a.$2) * t,
        a.$3 + (c.$3 - a.$3) * t,
        a.$4 + (c.$4 - a.$4) * t,
      );
    }
  }
  final last = stops.last;
  return (last.$2, last.$3, last.$4);
}
