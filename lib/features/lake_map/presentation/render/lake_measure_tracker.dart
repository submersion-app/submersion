import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';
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
    this.cursor,
  });

  static const LakeMeasureOnScreen nothing = LakeMeasureOnScreen();

  final List<Offset?> line;
  final List<Offset?> points;
  final Offset? cursor;

  @override
  bool operator ==(Object other) =>
      other is LakeMeasureOnScreen &&
      other.cursor == cursor &&
      listEquals(other.points, points) &&
      listEquals(other.line, line);

  @override
  int get hashCode =>
      Object.hash(cursor, Object.hashAll(points), Object.hashAll(line));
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
    _measureChanged();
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
  LakeMeasureLine? _line;

  /// Reads a changed measurement at once rather than with the next frame,
  /// so its points and its profile always belong together.
  void _measureChanged() {
    final measure = tools.measure.value;
    if (identical(measure, _measure)) return;
    _measure = measure;
    final line = _line = measure == null
        ? null
        : LakeMeasureLine(
            measure,
            frame: frame,
            exaggeration: exaggeration,
            before: _line,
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
    Offset? at(double x, double z) =>
        camera.project(vm.Vector3(x, groundOf(x, z)?.height ?? 0, z));
    final distance = tools.cursor.value;
    final cursor = distance == null ? null : line.pointAt(distance);
    onScreen.value = LakeMeasureOnScreen(
      line: [for (final s in line.samples) at(s.x, s.z)],
      points: [for (final (x, z) in line.corners) at(x, z)],
      cursor: cursor == null ? null : at(cursor.$1, cursor.$2),
    );
  }

  void dispose() {
    tools.measure.removeListener(_measureChanged);
    onScreen.dispose();
  }
}
