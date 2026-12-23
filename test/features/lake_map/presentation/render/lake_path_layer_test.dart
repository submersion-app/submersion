import 'dart:ui';

import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/presentation/render/lake_path_layer.dart';

void main() {
  test('the lines turn with the view and rest while it does', () {
    // A new camera each time, as the view asks for one every frame.
    Camera camera({double x = 0}) => PerspectiveCamera(
      position: vm.Vector3(x, 100, 0),
      target: vm.Vector3(x, 0, 100),
    );
    const phone = Size(400, 800);
    final view = LakeLineView();
    expect(view.moved(camera(), phone), isTrue);
    expect(view.moved(camera(), phone), isFalse);
    expect(view.moved(camera(x: 0.5), phone), isTrue);
    expect(view.moved(camera(x: 0.5), const Size(800, 400)), isTrue);
    expect(view.moved(camera(x: 0.5), const Size(800, 400)), isFalse);
    // Lines set since were never turned.
    view.reset();
    expect(view.moved(camera(x: 0.5), const Size(800, 400)), isTrue);
  });
}
