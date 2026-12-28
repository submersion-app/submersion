import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/lake_map/domain/terrain/ground_height.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_measure_line.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_scene_tools.dart';

/// A measured line on the screen: its [line] over the terrain, broken where
/// it is null (behind the camera), its [points] and the spot looked up in the
/// cross-section.
@immutable
class LakeMeasureOnScreen {
  const LakeMeasureOnScreen({
    this.line = const [],
    this.points = const [],
    this.levels = const [],
    this.profile = LakeProfile.empty,
    this.cursor,
  });

  static const LakeMeasureOnScreen nothing = LakeMeasureOnScreen();

  final List<Offset?> line;
  final List<Offset?> points;

  /// The spots above [points] at the height of the highest one.
  final List<Offset?> levels;

  /// What was measured along the line.
  final LakeProfile profile;
  final Offset? cursor;

  @override
  bool operator ==(Object other) =>
      other is LakeMeasureOnScreen &&
      other.cursor == cursor &&
      other.profile == profile &&
      listEquals(other.levels, levels) &&
      listEquals(other.points, points) &&
      listEquals(other.line, line);

  @override
  int get hashCode => Object.hash(
    cursor,
    profile,
    Object.hashAll(levels),
    Object.hashAll(points),
    Object.hashAll(line),
  );
}

/// Lays the measurement of [tools] over the terrain a lake view draws (issue
/// #6221), reads the cross-section along it and follows the camera.
class LakeMeasureTracker {
  LakeMeasureTracker({
    required this.frame,
    required this.exaggeration,
    required this.groundOf,
    required this.tools,
  }) {
    tools.measure.addListener(_measureChanged);
    _measureChanged(startsOver: true);
  }

  final LocalFrame frame;
  final double exaggeration;

  /// The terrain drawn at a local point.
  final DrawnGround? Function(double x, double z) groundOf;
  final LakeSceneTools tools;

  final ValueNotifier<LakeMeasureOnScreen> onScreen = ValueNotifier(
    LakeMeasureOnScreen.nothing,
  );

  LakeMeasure? _measure;

  /// The height of the level line as it is drawn; null without a known one.
  double? _level;

  double? _heldLevel;

  /// Keeps the height for [placeOnLevel] while a handle is dragged: over
  /// higher ground the dragged point itself would lift the level line, and
  /// the same finger would mean another place.
  void holdLevel() => _heldLevel = _level;

  /// The place of the lake under screen point [at] of the level line's
  /// height, the one last held; null where the view does not meet it.
  (double longitude, double latitude)? placeOnLevel(
    LakeCameraController camera,
    Offset at,
  ) {
    final level = _heldLevel ?? _level;
    if (level == null) return null;
    final hit = camera.meetsLevel(at, level);
    return hit == null ? null : frame.toGeo(hit.x, hit.z);
  }

  LakeMeasureLine? _line;

  /// The spot whose depth was shown last, as finely as it was read: measuring
  /// starts there, and must not begin with another depth.
  ({LakeSpot spot, int zoom})? get _tapped {
    final reading = tools.spotReading;
    final spot = reading.spot;
    return spot == null || reading.zoom < 0
        ? null
        : (spot: spot, zoom: reading.zoom);
  }

  /// Reads a changed measurement at once rather than with the next frame,
  /// so its points and its profile always belong together. A view that
  /// [startsOver] takes on the heights an earlier one read.
  void _measureChanged({bool startsOver = false}) {
    final measure = tools.measure.value;
    if (!startsOver && identical(measure, _measure)) return;
    _measure = measure;
    final before = startsOver ? tools.line : _line;
    final line = _line = tools.line = measure == null
        ? null
        : LakeMeasureLine(
            measure,
            frame: frame,
            exaggeration: exaggeration,
            before: before,
            startsOver: startsOver,
            known: before == null ? _tapped : null,
          );
    line?.read(groundOf);
    tools.profile.value = line?.profile ?? LakeProfile.empty;
  }

  /// Follows the terrain and the camera; once per drawn frame.
  void update(LakeCameraController camera) {
    final line = _line;
    if (line == null) {
      onScreen.value = LakeMeasureOnScreen.nothing;
      return;
    }
    if (line.read(groundOf)) tools.profile.value = line.profile;
    // A point keeps its handle over terrain not loaded yet; the way along the
    // bottom breaks off there, as the cross-section does.
    Offset? at(double x, double z) =>
        camera.project(vm.Vector3(x, groundOf(x, z)?.height ?? 0, z));
    Offset? onBed(double x, double z) =>
        groundOf(x, z) == null ? null : at(x, z);
    final distance = tools.cursor.value;
    final cursor = distance == null ? null : line.pointAt(distance);
    final profile = tools.profile.value;
    final heights = profile.stopElevations.nonNulls;
    final level = _level = heights.isEmpty
        ? null
        : heights.reduce(math.max) * exaggeration;
    onScreen.value = LakeMeasureOnScreen(
      line: [for (final s in line.samples) onBed(s.x, s.z)],
      points: [for (final (x, z) in line.corners) at(x, z)],
      levels: [
        for (final (x, z) in line.corners)
          level == null ? null : camera.project(vm.Vector3(x, level, z)),
      ],
      profile: profile,
      cursor: cursor == null ? null : onBed(cursor.$1, cursor.$2),
    );
  }

  void dispose() {
    tools.measure.removeListener(_measureChanged);
    onScreen.dispose();
  }
}
