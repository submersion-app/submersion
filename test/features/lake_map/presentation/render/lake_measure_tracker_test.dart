import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart' show Node;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_chart_camera.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_measure_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_measure_tracker.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_pointer_input.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_scene_tools.dart';

void main() {
  final frame = LocalFrame(9.05, 47.05);
  late LakeSceneTools tools;
  late LakeMeasureTracker tracker;

  LakeSpot spot(double x, double z) {
    final (lon, lat) = frame.toGeo(x, z);
    return LakeSpot(longitude: lon, latitude: lat, elevationMeters: -20);
  }

  LakeChartCameraController chart() =>
      LakeChartCameraController(position: vm.Vector3(0, 360, 0))
        ..viewportSize = const Size(400, 600)
        ..groundAt = (_, _) => -20;

  setUp(() {
    tools = LakeSceneTools();
    tracker = LakeMeasureTracker(
      frame: frame,
      exaggeration: 1,
      groundOf: (_, _) => (height: -20, zoom: 12),
      tools: tools,
    );
  });
  tearDown(() {
    tracker.dispose();
    tools.dispose();
  });

  test('measuring starts at the tapped spot, which it takes over', () {
    tools.spot.value = spot(1, 2);
    tools.startMeasuring(spot(1, 2));
    expect(tools.spot.value, isNull);
    expect(tools.measure.value, LakeMeasure([spot(1, 2)]));
    tools.stopMeasuring();
    tools.editMeasure((m) => m.add(spot(3, 4)));
    expect(tools.measure.value, isNull, reason: 'nothing is measured');
  });

  test('a changed line forgets the distance looked up on the old one', () {
    tools
      ..startMeasuring(spot(0, 0))
      ..cursor.value = 12
      ..editMeasure((m) => m.add(spot(50, 0)));
    expect(tools.cursor.value, isNull);
  });

  test('places the line, its points and the spot looked up', () {
    final camera = chart();
    tracker.update(camera);
    expect(tracker.onScreen.value, LakeMeasureOnScreen.nothing);
    tools
      ..startMeasuring(spot(0, 0))
      ..editMeasure((m) => m.add(spot(50, 0)))
      ..cursor.value = 25;
    tracker.update(camera);
    final shown = tracker.onScreen.value;
    expect(shown.points, hasLength(2));
    expect(shown.points.first!.dx, closeTo(200, 1e-3));
    final perMeter = 1 / camera.metersPerPixel;
    expect(shown.points.last!.dx, closeTo(200 + 50 * perMeter, 1e-3));
    expect(shown.cursor!.dx, closeTo(200 + 25 * perMeter, 1e-3));
    expect(tools.profile.value.length, closeTo(50, 1e-3));
    tools.stopMeasuring();
    expect(tools.profile.value.stops, isEmpty, reason: 'at once');
    tracker.update(camera);
    expect(tracker.onScreen.value, LakeMeasureOnScreen.nothing);
  });

  test('a changed line and its profile belong together at once', () {
    tools.startMeasuring(spot(0, 0));
    for (var i = 1; i < 4; i++) {
      tools.editMeasure((m) => m.add(spot(i * 50, 0)));
      expect(tools.profile.value.stops, hasLength(i + 1));
    }
  });

  testWidgets('a point is dragged up and down in a page that scrolls', (
    tester,
  ) async {
    final scroll = ScrollController();
    final onScreen = ValueNotifier(
      const LakeMeasureOnScreen(points: [Offset(100, 100)]),
    );
    addTearDown(scroll.dispose);
    addTearDown(onScreen.dispose);
    final moves = <Offset>[];
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          controller: scroll,
          children: [
            SizedBox(
              height: 300,
              child: LakeMeasureLayer(
                onScreen: onScreen,
                onMove: (_, to) => moves.add(to),
              ),
            ),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    );
    await tester.timedDragFrom(
      const Offset(100, 100),
      const Offset(0, -60),
      const Duration(milliseconds: 200),
    );
    expect(moves.last.dy, closeTo(40, 1e-6));
    expect(scroll.offset, 0);
  });

  test('a part behind the camera is left out', () {
    final flight = LakeCameraController(
      position: vm.Vector3(0, 0, 0),
      yaw: LakeCameraController.northYaw,
    )..viewportSize = const Size(400, 600);
    tools
      ..startMeasuring(spot(0, -100))
      ..editMeasure((m) => m.add(spot(0, 100)));
    tracker.update(flight);
    expect(tracker.onScreen.value.points.first, isNull);
    expect(tracker.onScreen.value.points.last, isNotNull);
    expect(tracker.onScreen.value.line, contains(null));
  });

  testWidgets('a point is dragged without moving the camera', (tester) async {
    for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
      final camera = LakeCameraController(position: vm.Vector3(0, 100, 0));
      Node().addComponent(camera);
      final before = camera.forward;
      final onScreen = ValueNotifier(
        const LakeMeasureOnScreen(
          line: [Offset(100, 100), null, Offset(200, 200)],
          points: [Offset(100, 100), Offset(200, 200), null],
          cursor: Offset(150, 150),
        ),
      );
      final moves = <(int, Offset)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: LakePointerInput(
            key: ValueKey(kind),
            camera: camera,
            child: LakeMeasureLayer(
              onScreen: onScreen,
              onMove: (index, to) => moves.add((index, to)),
            ),
          ),
        ),
      );
      expect(find.text('2'), findsOneWidget);
      expect(find.text('3'), findsNothing);
      final drag = await tester.startGesture(
        const Offset(200, 200),
        kind: kind,
      );
      for (var i = 0; i < 6; i++) {
        await drag.moveBy(const Offset(10, 5));
      }
      await drag.up();
      await tester.pump();
      expect(moves.last.$1, 1, reason: '$kind');
      expect(moves.last.$2, const Offset(260, 230), reason: '$kind');
      expect(camera.forward, before, reason: '$kind');
      await tester.pumpWidget(const SizedBox.shrink());
      onScreen.dispose();
    }
  });
}
