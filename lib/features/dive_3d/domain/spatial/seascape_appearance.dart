import 'dart:convert';

import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';

/// How contour levels are chosen: nice unit-aware steps, or a user list.
enum SeascapeContourMode { auto, custom }

/// What the 3D terrain surface shows: the depth ramp, draped map imagery,
/// or imagery tinted by the ramp.
enum SeascapeSurfaceMode { depth, imagery, blend }

/// One user-defined contour level. Depth is stored in METERS regardless of
/// the display unit; [colorArgb] null means the standard contour ink.
class SeascapeContourLevel extends Equatable {
  final double depthMeters;
  final int? colorArgb;

  const SeascapeContourLevel({required this.depthMeters, this.colorArgb});

  Map<String, dynamic> toJson() => {
    'depthMeters': depthMeters,
    if (colorArgb != null) 'colorArgb': colorArgb,
  };

  static SeascapeContourLevel? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final depth = json['depthMeters'];
    if (depth is! num || !depth.isFinite || depth <= 0) return null;
    final color = json['colorArgb'];
    return SeascapeContourLevel(
      depthMeters: depth.toDouble(),
      colorArgb: color is int ? color : null,
    );
  }

  @override
  List<Object?> get props => [depthMeters, colorArgb];
}

/// The seascape terrain-appearance knobs (issue #1065): device-local view
/// preferences carried on AppSettings and threaded into the geometry
/// builders as plain data (crosses compute() isolates).
class SeascapeAppearance extends Equatable {
  /// Null = ramp spans the terrain's own depth range (legacy behavior).
  final double? rampMaxDepthMeters;
  final bool rampBanded;
  final SeascapeContourMode contourMode;
  final List<SeascapeContourLevel> customLevels;

  /// Cells steeper than this highlight as walls, slider range 5 to 90.
  final double wallAngleDeg;

  /// Whether the 2D maps drape the selected site's bathymetry (ramp +
  /// contours) as a translucent overlay. Synced per-diver like the rest.
  final bool mapDepthOverlay;

  /// The 3D terrain surface: depth ramp, map imagery, or a blend. Defaults to
  /// blend, which reads as terrain rather than a colour chart while keeping
  /// the depth ramp legible; the drape loads non-blocking, so a diver who is
  /// offline still gets the plain ramp until it lands.
  final SeascapeSurfaceMode surfaceMode;

  /// The [overlayToggles] switched on (issue #6202): one choice for every
  /// 3D terrain view, whether opened from a site, a dive or a track.
  final Set<SceneOverlay> visibleOverlays;

  /// Whether the overlay buttons below the 3D terrain views are unfolded.
  /// Null until the diver folds or unfolds them: the screen's size decides.
  final bool? overlayBarOpen;

  /// The overlays a diver can switch in the 3D terrain views.
  static const List<SceneOverlay> overlayToggles = [
    SceneOverlay.paths,
    SceneOverlay.markers,
    SceneOverlay.contours,
    SceneOverlay.steepWalls,
    SceneOverlay.features,
  ];

  /// Everything but the steep walls, until the diver chooses otherwise.
  static const Set<SceneOverlay> defaultVisibleOverlays = {
    SceneOverlay.paths,
    SceneOverlay.markers,
    SceneOverlay.contours,
    SceneOverlay.features,
  };

  const SeascapeAppearance({
    this.rampMaxDepthMeters,
    this.rampBanded = false,
    this.contourMode = SeascapeContourMode.auto,
    this.customLevels = const [],
    this.wallAngleDeg = 22.0,
    this.mapDepthOverlay = false,
    this.surfaceMode = SeascapeSurfaceMode.blend,
    this.visibleOverlays = defaultVisibleOverlays,
    this.overlayBarOpen,
  });

  /// This appearance with [overlay] switched on or off.
  SeascapeAppearance withOverlay(SceneOverlay overlay, {required bool on}) =>
      copyWith(
        visibleOverlays: on
            ? {...visibleOverlays, overlay}
            : {
                for (final o in visibleOverlays)
                  if (o != overlay) o,
              },
      );

  /// What shapes the terrain's geometry. The builders make every overlay and
  /// the views hide those switched off, so a provider that builds a scene
  /// selects this: switching an overlay, or folding the buttons away, then
  /// rebuilds nothing.
  SeascapeAppearance get forGeometry =>
      copyWith(visibleOverlays: defaultVisibleOverlays, overlayBarOpen: true);

  SeascapeAppearance copyWith({
    double? rampMaxDepthMeters,
    bool clearRampMax = false,
    bool? rampBanded,
    SeascapeContourMode? contourMode,
    List<SeascapeContourLevel>? customLevels,
    double? wallAngleDeg,
    bool? mapDepthOverlay,
    SeascapeSurfaceMode? surfaceMode,
    Set<SceneOverlay>? visibleOverlays,
    bool? overlayBarOpen,
  }) => SeascapeAppearance(
    rampMaxDepthMeters: clearRampMax
        ? null
        : (rampMaxDepthMeters ?? this.rampMaxDepthMeters),
    rampBanded: rampBanded ?? this.rampBanded,
    contourMode: contourMode ?? this.contourMode,
    customLevels: customLevels ?? this.customLevels,
    wallAngleDeg: wallAngleDeg ?? this.wallAngleDeg,
    mapDepthOverlay: mapDepthOverlay ?? this.mapDepthOverlay,
    surfaceMode: surfaceMode ?? this.surfaceMode,
    visibleOverlays: visibleOverlays ?? this.visibleOverlays,
    overlayBarOpen: overlayBarOpen ?? this.overlayBarOpen,
  );

  String encode() => jsonEncode({
    if (rampMaxDepthMeters != null) 'rampMaxDepthMeters': rampMaxDepthMeters,
    'rampBanded': rampBanded,
    'contourMode': contourMode.name,
    'customLevels': [for (final l in customLevels) l.toJson()],
    'wallAngleDeg': wallAngleDeg,
    'mapDepthOverlay': mapDepthOverlay,
    'surfaceMode': surfaceMode.name,
    'overlays': {
      for (final o in overlayToggles) o.name: visibleOverlays.contains(o),
    },
    if (overlayBarOpen != null) 'overlayBarOpen': overlayBarOpen,
  });

  /// Defensive decode: any missing or malformed field falls back to its
  /// default so a corrupt pref can never break the seascape.
  factory SeascapeAppearance.decode(String? raw) {
    if (raw == null || raw.isEmpty) return const SeascapeAppearance();
    Object? parsed;
    try {
      parsed = jsonDecode(raw);
    } on FormatException {
      return const SeascapeAppearance();
    }
    if (parsed is! Map<String, dynamic>) return const SeascapeAppearance();
    const defaults = SeascapeAppearance();
    final ramp = parsed['rampMaxDepthMeters'];
    final banded = parsed['rampBanded'];
    final mode = parsed['contourMode'];
    final levels = parsed['customLevels'];
    final wall = parsed['wallAngleDeg'];
    final overlayFlag = parsed['mapDepthOverlay'];
    final surface = parsed['surfaceMode'];
    final overlays = parsed['overlays'];
    final barOpen = parsed['overlayBarOpen'];
    return SeascapeAppearance(
      rampMaxDepthMeters: (ramp is num && ramp.isFinite && ramp > 0)
          ? ramp.toDouble()
          : null,
      rampBanded: banded is bool ? banded : defaults.rampBanded,
      contourMode: mode == SeascapeContourMode.custom.name
          ? SeascapeContourMode.custom
          : SeascapeContourMode.auto,
      customLevels: levels is List
          ? [for (final e in levels) ?SeascapeContourLevel.fromJson(e)]
          : defaults.customLevels,
      wallAngleDeg: (wall is num && wall.isFinite)
          ? wall.toDouble().clamp(5.0, 90.0)
          : defaults.wallAngleDeg,
      mapDepthOverlay: overlayFlag is bool
          ? overlayFlag
          : defaults.mapDepthOverlay,
      surfaceMode:
          SeascapeSurfaceMode.values.asNameMap()[surface] ??
          defaults.surfaceMode,
      visibleOverlays: overlays is Map<String, dynamic>
          ? {
              for (final o in overlayToggles)
                if (switch (overlays[o.name]) {
                  final bool on => on,
                  _ => defaults.visibleOverlays.contains(o),
                })
                  o,
            }
          : defaults.visibleOverlays,
      overlayBarOpen: barOpen is bool ? barOpen : null,
    );
  }

  @override
  List<Object?> get props => [
    rampMaxDepthMeters,
    rampBanded,
    contourMode,
    customLevels,
    wallAngleDeg,
    mapDepthOverlay,
    surfaceMode,
    visibleOverlays,
    overlayBarOpen,
  ];
}
