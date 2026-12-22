import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_pointer_input.dart';

void main() {
  const centre = Offset(400, 300);

  Future<LakeCameraController> show(WidgetTester tester) async {
    final camera = LakeCameraController(position: vm.Vector3(0, 100, 0));
    Node(name: 'camera').addComponent(camera);
    await tester.pumpWidget(
      MaterialApp(
        home: LakePointerInput(
          camera: camera,
          child: const ColoredBox(
            color: Colors.black,
            child: SizedBox.expand(),
          ),
        ),
      ),
    );
    return camera;
  }

  testWidgets('the middle button grabs the map until it is released', (
    tester,
  ) async {
    final camera = await show(tester);
    final g = await tester.startGesture(
      centre,
      kind: PointerDeviceKind.mouse,
      buttons: kMiddleMouseButton,
    );
    expect(camera.grabPan, isTrue);
    expect(camera.zoomFocus, centre);
    await g.moveBy(const Offset(30, 0));
    expect(camera.zoomFocus, centre + const Offset(30, 0));
    await g.up();
    expect(camera.grabPan, isFalse);
  });

  testWidgets('the wheel zooms towards a hovering pointer', (tester) async {
    final camera = await show(tester);
    final mouse = TestPointer(9, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(const Offset(120, 80)));
    expect(camera.zoomFocus, const Offset(120, 80));
  });

  testWidgets('a pinch heads for the middle of the fingers', (tester) async {
    final camera = await show(tester);
    final a = await tester.startGesture(const Offset(300, 300));
    expect(camera.zoomFocus, isNull, reason: 'one finger only looks around');
    final b = await tester.startGesture(const Offset(500, 340));
    expect(camera.zoomFocus, const Offset(400, 320));
    await a.up();
    await b.up();
  });

  testWidgets('two fingers turn the map past the snap, and stop on lifting', (
    tester,
  ) async {
    final camera = await show(tester);
    final a = await tester.startGesture(centre - const Offset(100, 0));
    final b = await tester.startGesture(centre + const Offset(100, 0));
    Offset at(double degrees) =>
        centre + Offset.fromDirection(degrees * math.pi / 180, 100);

    await b.moveTo(at(4));
    expect(camera.rotating, isFalse, reason: 'fingers wobble');
    camera.update(1);
    final before = camera.forward.clone();
    for (var d = 10; d <= 60; d += 10) {
      await b.moveTo(at(d.toDouble()));
    }
    expect(camera.rotating, isTrue);
    camera.update(1);
    expect((camera.forward - before).length, greaterThan(0.05));

    await b.up();
    expect(camera.rotating, isFalse);
    await a.up();
  });
}
