import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_texture.dart';

/// One custom contour of the lake terrain: depth in metres and its colour
/// (ARGB), or null for the standard ink.
typedef LakeContourLevel = ({double depthMeters, int? colorArgb});

/// How the lake terrain material draws contours, steep walls and the depth
/// ramp (issue #5327). Built from the diver's seascape appearance, so the
/// lake renderer follows the same settings as the site's seascape.
class LakeTerrainLook extends Equatable {
  const LakeTerrainLook({
    this.contours = true,
    this.contourMajorMeters = 25,
    this.contourMinorMeters = 5,
    this.levels = const [],
    this.wallAngleDeg = 0,
    this.rampMaxMeters = 0,
    this.rampBands = 0,
    this.surface = SeascapeSurfaceMode.depth,
  });

  /// The look of [appearance] with the overlays switched on or off.
  ///
  /// Automatic contours keep the lake map's own spacing, a line every 25 m
  /// and a fainter one every 5 m (100 ft and 20 ft for a diver in feet):
  /// the shader fades lines where they crowd, so one spacing suits a whole
  /// lake. Custom levels replace them; the material takes at most
  /// [maxLevels], the shallowest first.
  factory LakeTerrainLook.from(
    SeascapeAppearance appearance, {
    required bool contours,
    required bool walls,
    required bool feet,
  }) {
    final custom =
        appearance.contourMode == SeascapeContourMode.custom &&
        appearance.customLevels.isNotEmpty;
    final levels = custom
        ? ([...appearance.customLevels]
                ..sort((a, b) => a.depthMeters.compareTo(b.depthMeters)))
              .where((l) => l.depthMeters > 0)
              .take(maxLevels)
              .map((l) => (depthMeters: l.depthMeters, colorArgb: l.colorArgb))
              .toList()
        : const <LakeContourLevel>[];
    const foot = 0.3048;
    final banded = appearance.rampBanded;
    return LakeTerrainLook(
      contours: contours,
      contourMajorMeters: custom ? 0 : (feet ? 100 * foot : 25),
      contourMinorMeters: custom ? 0 : (feet ? 20 * foot : 5),
      levels: levels,
      wallAngleDeg: walls ? appearance.wallAngleDeg : 0,
      // Banded without a range: the whole ramp, in bands.
      rampMaxMeters:
          appearance.rampMaxDepthMeters ?? (banded ? lakeDepthRamp.last.$1 : 0),
      rampBands: banded ? bandCount : 0,
      surface: appearance.surfaceMode,
    );
  }

  /// Custom contour levels the material holds.
  static const int maxLevels = 8;

  /// Bands of a banded ramp, as in the seascape.
  static const int bandCount = 10;

  final bool contours;

  /// Automatic contour spacing in metres; 0 draws none of that kind.
  final double contourMajorMeters;
  final double contourMinorMeters;

  /// Custom contours, at most [maxLevels].
  final List<LakeContourLevel> levels;

  /// Ground steeper than this is highlighted; 0 = no highlight.
  final double wallAngleDeg;

  /// Depth of the deepest ramp colour; 0 = the baked ramp.
  final double rampMaxMeters;

  /// Bands of the ramp; 0 = a smooth ramp.
  final int rampBands;

  /// What covers the ground: depth colours, the map's imagery, or imagery on
  /// the shore and depth colours under water ([SeascapeSurfaceMode.blend]).
  final SeascapeSurfaceMode surface;

  /// Whether the tiles need the map imagery.
  bool get wantsImagery => surface != SeascapeSurfaceMode.depth;

  /// Depth of the deepest colour the terrain shows, for the legend.
  double get legendDeepestMeters =>
      rampMaxMeters > 0 ? rampMaxMeters : lakeDepthRamp.last.$1;

  @override
  List<Object?> get props => [
    contours,
    contourMajorMeters,
    contourMinorMeters,
    levels,
    wallAngleDeg,
    rampMaxMeters,
    rampBands,
    surface,
  ];
}
