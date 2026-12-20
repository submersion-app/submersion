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
  const azimuth = 315 * math.pi / 180; // light from the north-west
  const relief = 2.0; // exaggerate slopes in the shading only
  final cosZ = math.cos(zenith), sinZ = math.sin(zenith);
  final inv2p = relief / (2 * pixel);

  for (var y = 0; y < n; y++) {
    final up = y > 0 ? y - 1 : y, dn = y < n - 1 ? y + 1 : y;
    for (var x = 0; x < n; x++) {
      final i = y * n + x;
      final o = i * 4;
      final e = heights[i];
      if (e.isNaN) continue; // alpha stays 0
      final lf = x > 0 ? x - 1 : x, rt = x < n - 1 ? x + 1 : x;
      var eL = heights[y * n + lf], eR = heights[y * n + rt];
      var eU = heights[up * n + x], eD = heights[dn * n + x];
      final edge =
          (eL.isNaN || eR.isNaN || eU.isNaN || eD.isNaN) &&
          x > 0 &&
          y > 0 &&
          x < n - 1 &&
          y < n - 1;
      if (eL.isNaN) eL = e;
      if (eR.isNaN) eR = e;
      if (eU.isNaN) eU = e;
      if (eD.isNaN) eD = e;

      final depth = level - e;
      var (r, g, bl) = _rampSrgb(depth);
      double k;
      if (edge) {
        (r, g, bl) = (0.15, 0.22, 0.25);
        k = 1;
      } else {
        final dzdx = (eR - eL) * inv2p;
        final dzdy = (eU - eD) * inv2p;
        final slope = math.atan(math.sqrt(dzdx * dzdx + dzdy * dzdy));
        // Compass bearing of the downslope (dzdy is north minus south), so
        // the light comes from the north-west like the material's.
        final aspect = math.atan2(-dzdx, -dzdy);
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
(double, double, double) _rampSrgb(double depth) {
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
