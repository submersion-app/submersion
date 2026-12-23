import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_path_line.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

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

  List<LakeOverlayPath> _paths = const [];
  final List<(Node, PolylineGeometry)> _lines = [];
  final LakeLineView _view = LakeLineView();
  bool _visible = true;

  /// Replaces the drawn paths; the same list again changes nothing.
  void set(List<LakeOverlayPath> paths) {
    if (identical(paths, _paths) || _sameAs(paths)) return;
    _paths = paths;
    _clear();
    _view.reset();
    // Active last, so it draws over the others where they cross.
    final ordered = [
      ...paths.where((p) => !p.active),
      ...paths.where((p) => p.active),
    ];
    for (final path in ordered) {
      final line = _line(path);
      if (line != null) _lines.add(line);
    }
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

  (Node, PolylineGeometry)? _line(LakeOverlayPath path) {
    final line = lakePathLine(path, frame: frame, exaggeration: exaggeration);
    if (line.length < 2) return null;
    final deepest = line.fold<double>(0, (d, p) => math.max(d, p.depth));
    final geometry = PolylineGeometry(
      [for (final p in line) vm.Vector3(p.x, p.y, p.z)],
      width: path.active ? activeWidth : width,
      cap: PolylineCap.round,
      perVertexColor: [
        for (final p in line)
          deepest <= 0 ? _shallow : _lerp(_shallow, _deep, p.depth / deepest),
      ],
    );
    final material = UnlitMaterial()..vertexColorWeight = 1;
    final node = Node(name: 'path_${path.id}', mesh: Mesh(geometry, material))
      ..visible = _visible;
    scene.add(node);
    return (node, geometry);
  }

  static vm.Vector4 _lerp(vm.Vector4 a, vm.Vector4 b, double t) =>
      a + (b - a) * t.clamp(0.0, 1.0);

  /// Turns the lines towards [camera]; call every frame before drawing.
  /// Costs nothing while the view stands still: a turn computes every line
  /// anew on the UI thread and uploads it.
  void update(Camera camera, ui.Size viewport) {
    if (!_visible || _lines.isEmpty || !_view.moved(camera, viewport)) return;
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

/// The view the lines were last turned towards.
class LakeLineView {
  (vm.Matrix4, ui.Size)? _last;

  /// Whether [camera] or [viewport] changed since the last call.
  bool moved(Camera camera, ui.Size viewport) {
    final view = (camera.getViewTransform(viewport), viewport);
    if (view == _last) return false;
    _last = view;
    return true;
  }

  /// Makes the next view count as a new one, for lines not turned yet.
  void reset() => _last = null;
}
