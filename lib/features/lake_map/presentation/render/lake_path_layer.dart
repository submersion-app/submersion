import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_path_lines.dart';

/// Dive paths in the lake scene (issue #5327): one camera-facing line per
/// path, yellow near the surface to orange at the path's deepest point, as
/// in the seascape. The active path is wider and drawn last.
class LakePathLayer {
  LakePathLayer({
    required this.scene,
    required this.frame,
    required this.exaggeration,
  });

  final Scene scene;
  final LocalFrame frame;
  final double exaggeration;

  static final _shallow = vm.Vector4(0.992, 0.878, 0.278, 1); // #FDE047
  static final _deep = vm.Vector4(0.976, 0.451, 0.086, 1); // #F97316

  /// Line width in screen pixels.
  static const double width = 3;
  static const double activeWidth = 5;

  /// How far a line may leave out a point of its path, metres in the scene:
  /// below what a dive's recorded position is good for.
  static const double tolerance = 0.2;

  List<LakeOverlayPath> _paths = const [];
  final List<(Node, PolylineGeometry)> _lines = [];
  final LakeLineRefresh _refresh = LakeLineRefresh();
  bool _visible = true;

  /// Replaces the drawn paths; the same list again changes nothing.
  void set(List<LakeOverlayPath> paths) {
    if (identical(paths, _paths) || _sameAs(paths)) return;
    _paths = paths;
    _clear();
    // Active last, so it draws over the others where they cross.
    final ordered = [
      ...paths.where((p) => !p.active),
      ...paths.where((p) => p.active),
    ];
    for (final path in ordered) {
      final line = _line(path);
      if (line != null) _lines.add(line);
    }
    _refresh.reset();
  }

  bool _sameAs(List<LakeOverlayPath> paths) {
    if (paths.length != _paths.length) return false;
    for (var i = 0; i < paths.length; i++) {
      if (paths[i] != _paths[i]) return false;
    }
    return true;
  }

  set visible(bool value) {
    if (value == _visible) return;
    _visible = value;
    for (final (node, _) in _lines) {
      node.visible = value;
    }
  }

  /// How far above their place the lines are drawn. Seen straight from above
  /// that moves nothing on screen, but no ground hides them.
  double get lift => _lift;
  double _lift = 0;
  set lift(double value) {
    if (value == _lift) return;
    _lift = value;
    for (final (node, _) in _lines) {
      node.localTransform = _lifted;
    }
  }

  vm.Matrix4 get _lifted => vm.Matrix4.translationValues(0, _lift, 0);

  (Node, PolylineGeometry)? _line(LakeOverlayPath path) {
    final all = <vm.Vector3>[];
    for (final p in path.points) {
      final (x, z) = frame.toLocal(p.longitude, p.latitude);
      all.add(vm.Vector3(x, -p.depthMeters * exaggeration, z));
    }
    final points = <vm.Vector3>[];
    final depths = <double>[];
    vm.Vector3? last;
    for (final i in thinnedPathIndices(all, tolerance)) {
      final v = all[i];
      // Repeated points make a degenerate strip segment.
      if (last != null && last.distanceToSquared(v) < 1e-6) continue;
      points.add(v);
      depths.add(path.points[i].depthMeters);
      last = v;
    }
    if (points.length < 2) return null;
    final deepest = depths.fold<double>(0, math.max);
    final geometry = PolylineGeometry(
      points,
      width: path.active ? activeWidth : width,
      cap: PolylineCap.round,
      perVertexColor: [
        for (final d in depths)
          deepest <= 0 ? _shallow : _lerp(_shallow, _deep, d / deepest),
      ],
    );
    final material = UnlitMaterial()..vertexColorWeight = 1;
    final node = Node(name: 'path_${path.id}', mesh: Mesh(geometry, material))
      ..visible = _visible
      ..localTransform = _lifted;
    scene.add(node);
    return (node, geometry);
  }

  static vm.Vector4 _lerp(vm.Vector4 a, vm.Vector4 b, double t) =>
      a + (b - a) * t.clamp(0.0, 1.0);

  /// Turns the lines towards [camera]; call every frame before drawing. Does
  /// nothing while the view stands still.
  void update(Camera camera, ui.Size viewport) {
    if (!_visible || _lines.isEmpty) return;
    if (!_refresh.due(viewport, camera.getViewTransform)) return;
    for (final (_, geometry) in _lines) {
      geometry.updateForCamera(camera, viewport);
    }
  }

  void _clear() {
    for (final (node, _) in _lines) {
      scene.remove(node);
    }
    _lines.clear();
  }

  void dispose() => _clear();
}
