import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';

/// A lake view that rests draws again only when told: an input the camera
/// takes without telling would show nothing until the next one.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LakeCameraController camera;
  late int told;

  setUp(() {
    camera = LakeCameraController(position: vm.Vector3(0, 100, 0))
      ..viewportSize = const Size(400, 300)
      ..home = vm.Vector3(0, 200, 0);
    Node(name: 'camera').addComponent(camera);
    told = 0;
    camera.onInput = () => told++;
  });

  KeyDownEvent down(PhysicalKeyboardKey at, LogicalKeyboardKey key) =>
      KeyDownEvent(physicalKey: at, logicalKey: key, timeStamp: Duration.zero);

  final inputs = <String, void Function()>{
    'a drag': () => camera.handleDragUpdate(const Offset(5, 0)),
    'a map grab': () => camera
      ..grabPan = true
      ..handleDragUpdate(const Offset(5, 0)),
    'a pinch': () => camera.handleScaleUpdate(1.2, Offset.zero),
    'two fingers turning': () => camera.rotateMap(0.1),
    'the wheel': () => camera.handleScroll(-100),
    'a flying key': () => camera.handleKeyEvent(
      down(PhysicalKeyboardKey.keyW, LogicalKeyboardKey.keyW),
    ),
    'the Home key': () => camera.handleKeyEvent(
      down(PhysicalKeyboardKey.home, LogicalKeyboardKey.home),
    ),
    'a flight to a site': () => camera.flyTo(vm.Vector3(500, -10, 500)),
    'the start view button': () => camera.flyHome(),
  };
  for (final MapEntry(key: name, value: input) in inputs.entries) {
    test('$name is told', () {
      input();
      expect(told, isPositive);
    });
  }

  test('what the camera leaves to others is not', () {
    camera.scrollZooms = false; // the wheel scrolls the page
    camera.handleScroll(-100);
    camera.handleKeyEvent(
      down(PhysicalKeyboardKey.keyP, LogicalKeyboardKey.keyP),
    );
    expect(told, 0);
  });
}
