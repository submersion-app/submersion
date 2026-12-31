import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_terrain_look.dart';

/// The terrain material, built by flutter_scene's material hook from
/// `assets/materials/lake_terrain.fmat`.
const lakeTerrainMaterialPath = 'assets/materials/lake_terrain.fmat';

/// The shader's `imagery_mode` for a surface mode (see `lake_terrain.fmat`):
/// 0 depth colours, 1 imagery everywhere, 2 imagery on the shore only.
double imageryModeOf(SeascapeSurfaceMode mode) => switch (mode) {
  SeascapeSurfaceMode.depth => 0,
  SeascapeSurfaceMode.imagery => 1,
  SeascapeSurfaceMode.blend => 2,
};

/// Sets the material parameters of [look] (see `lake_terrain.fmat`).
void applyLakeTerrainLook(MaterialParameters params, LakeTerrainLook look) {
  // Four levels per vector; -1 marks an unused slot.
  double level(int i) =>
      i < look.levels.length ? look.levels[i].depthMeters : -1.0;
  vm.Vector4 levelsFrom(int start) => vm.Vector4(
    level(start),
    level(start + 1),
    level(start + 2),
    level(start + 3),
  );
  params
    ..setFloat('contour_strength', look.contours ? 1 : 0)
    ..setFloat('contour_major', look.contourMajorMeters)
    ..setFloat('contour_minor', look.contourMinorMeters)
    ..setVec4('levels_a', levelsFrom(0))
    ..setVec4('levels_b', levelsFrom(4))
    ..setFloat('wall_angle', look.wallAngleDeg)
    ..setFloat('ramp_max', look.rampMaxMeters)
    ..setFloat('ramp_bands', look.rampBands.toDouble());
  for (var i = 0; i < LakeTerrainLook.maxLevels; i++) {
    final argb = i < look.levels.length ? look.levels[i].colorArgb : null;
    params.setVec4(
      'level_color_$i',
      argb == null
          ? vm.Vector4.zero()
          : vm.Vector4(
              ((argb >> 16) & 0xff) / 255,
              ((argb >> 8) & 0xff) / 255,
              (argb & 0xff) / 255,
              ((argb >> 24) & 0xff) / 255,
            ),
    );
  }
}
