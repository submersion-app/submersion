import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart' show Node;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_chart_camera.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_measure_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_measure_tracker.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_pointer_input.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_scene_tools.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_app.dart';

void main() {
  final frame = LocalFrame(9.05, 47.05);
  final units = [
    unitFormatterProvider.overrideWithValue(const UnitFormatter(AppSettings())),
  ];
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

  test('the line breaks where the terrain is not loaded', () {
    final patchy = LakeMeasureTracker(
      frame: frame,
      exaggeration: 1,
      groundOf: (x, _) => x > 20 ? null : (height: -20, zoom: 12),
      tools: tools,
    );
    addTearDown(patchy.dispose);
    tools
      ..startMeasuring(spot(0, 0))
      ..editMeasure((m) => m.add(spot(50, 0)))
      ..cursor.value = 40;
    patchy.update(chart());
    final shown = patchy.onScreen.value;
    expect(shown.line.first, isNotNull);
    expect(shown.line.last, isNull);
    expect(shown.cursor, isNull);
    expect(shown.points, everyElement(isNotNull), reason: 'still to be moved');
  });

  test('a view that starts over keeps the finer heights along the line', () {
    tracker.dispose();
    LakeMeasureTracker view(double height, int zoom, {double steep = 1}) =>
        LakeMeasureTracker(
          frame: frame,
          exaggeration: steep,
          groundOf: (_, _) => (height: height * steep, zoom: zoom),
          tools: tools,
        );
    final close = view(-23.5, 15);
    tools
      ..startMeasuring(spot(0, 0))
      ..editMeasure((m) => m.add(spot(50, 0)));
    expect(tools.profile.value.greatestDepth, closeTo(23.5, 1e-6));
    close.dispose();
    final coarse = view(-20, 12, steep: 2)..update(chart());
    expect(tools.profile.value.greatestDepth, closeTo(23.5, 1e-6));
    coarse.dispose();
    // Equally fine terrain counts: it may be another release's.
    final renewed = view(-24, 15)..update(chart());
    expect(tools.profile.value.greatestDepth, closeTo(24, 1e-6));
    renewed.dispose();
    tools.stopMeasuring();
    tracker = view(-20, 12);
    tools
      ..startMeasuring(spot(0, 0))
      ..editMeasure((m) => m.add(spot(50, 0)));
    expect(
      tools.profile.value.greatestDepth,
      closeTo(20, 1e-6),
      reason: 'a new measurement starts afresh',
    );
  });

  test('measuring starts with the depth the tapped spot shows', () {
    final pin = LakeSpot(
      longitude: spot(0, 0).longitude,
      latitude: spot(0, 0).latitude,
      elevationMeters: -23.5,
    );
    // Read close up; the view draws coarse terrain by now.
    tools
      ..spotReading.spot = pin
      ..spotReading.zoom = 15
      ..startMeasuring(pin)
      ..editMeasure((m) => m.add(spot(50, 0)));
    tracker.update(chart());
    expect(tools.profile.value.stopElevations, [-23.5, -20]);
    // Another spot has nothing to take over.
    tools
      ..stopMeasuring()
      ..startMeasuring(spot(10, 0));
    expect(tools.profile.value.stopElevations, [-20]);
    // A spot read from coarser terrain than is drawn now is read again.
    tools
      ..stopMeasuring()
      ..spotReading.zoom = 9
      ..startMeasuring(pin);
    expect(tools.profile.value.stopElevations, [-20]);
  });

  test('a second tap on the same spot keeps the measurement going', () {
    tools
      ..startMeasuring(spot(0, 0))
      ..editMeasure((m) => m.add(spot(0, 0)));
    expect(tools.profile.value.stops, hasLength(2));
    tools.editMeasure((m) => m.add(spot(50, 0)));
    expect(tools.profile.value.stops, hasLength(3));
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
      testApp(
        overrides: units,
        child: ListView(
          controller: scroll,
          children: [
            SizedBox(
              height: 300,
              child: LakeMeasureLayer(
                onScreen: onScreen,
                onMove: (_, to) => moves.add(to),
                onMoveLevel: (_, _) {},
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

  test('the level line is above the points, at the highest one', () {
    final slope = LakeMeasureTracker(
      frame: frame,
      exaggeration: 2,
      groundOf: (x, _) => (height: x < 1 ? -40 : -100, zoom: 12),
      tools: tools,
    );
    addTearDown(slope.dispose);
    final camera = LakeCameraController(
      position: vm.Vector3(0, 100, -300),
      yaw: LakeCameraController.northYaw,
      pitch: -0.3,
    )..viewportSize = const Size(400, 600);
    tools
      ..startMeasuring(spot(0, 0))
      ..editMeasure((m) => m.add(spot(50, 0)));
    slope.update(camera);
    final shown = slope.onScreen.value;
    expect(shown.levels.first, shown.points.first);
    expect(shown.levels.last!.dy, lessThan(shown.points.last!.dy - 10));
    expect(shown.profile.drops.single, closeTo(30, 1e-6));

    // The handle leads back to the place it stands over.
    final (lon, lat) = slope.placeOnLevel(camera, shown.levels.last!)!;
    final (x, z) = frame.toLocal(lon, lat);
    expect(x, closeTo(50, 0.01));
    expect(z, closeTo(0, 0.01));
    expect(slope.placeOnLevel(camera, Offset.zero), isNull, reason: 'sky');
  });

  test('a dragged handle keeps to the height it was taken at', () {
    double ground(double x) => x > 80 ? -5 : -40;
    final shoal = LakeMeasureTracker(
      frame: frame,
      exaggeration: 1,
      groundOf: (x, _) => (height: ground(x), zoom: 12),
      tools: tools,
    );
    addTearDown(shoal.dispose);
    final camera = LakeCameraController(
      position: vm.Vector3(0, 100, -300),
      yaw: LakeCameraController.northYaw,
      pitch: -0.3,
    )..viewportSize = const Size(400, 600);
    tools
      ..startMeasuring(spot(0, 0))
      ..editMeasure((m) => m.add(spot(50, 0)));
    shoal
      ..update(camera)
      ..holdLevel();
    const finger = Offset(150, 380);
    final before = shoal.placeOnLevel(camera, finger);
    tools.editMeasure((m) => m.move(1, spot(100, 0)));
    shoal.update(camera);
    expect(shoal.placeOnLevel(camera, finger), before);
    shoal.holdLevel();
    expect(shoal.placeOnLevel(camera, finger), isNot(before));
  });

  testWidgets('a hidden handle takes no touch', (tester) async {
    final onScreen = ValueNotifier(
      const LakeMeasureOnScreen(
        points: [Offset(100, 100), Offset(200, 300)],
        levels: [Offset(100, 100), Offset(200, 275)],
      ),
    );
    addTearDown(onScreen.dispose);
    var levels = 0;
    await tester.pumpWidget(
      testApp(
        overrides: units,
        child: LakeMeasureLayer(
          onScreen: onScreen,
          onMove: (_, _) {},
          onMoveLevel: (_, _) => levels++,
        ),
      ),
    );
    final origin = tester.getTopLeft(find.byType(LakeMeasureLayer));
    await tester.dragFrom(origin + const Offset(200, 265), const Offset(30, 0));
    expect(levels, 0);
  });

  testWidgets('the spot above a point is dragged on its own', (tester) async {
    final onScreen = ValueNotifier(
      const LakeMeasureOnScreen(
        points: [Offset(100, 100), Offset(200, 300)],
        levels: [Offset(100, 100), Offset(200, 120)],
      ),
    );
    addTearDown(onScreen.dispose);
    final moves = <(int, Offset)>[], levels = <(int, Offset)>[];
    await tester.pumpWidget(
      testApp(
        overrides: units,
        child: LakeMeasureLayer(
          onScreen: onScreen,
          onMove: (index, to) => moves.add((index, to)),
          onMoveLevel: (index, to) {
            levels.add((index, to));
            // Its point comes along, right up to the level line.
            onScreen.value = LakeMeasureOnScreen(
              points: [const Offset(100, 100), to],
              levels: [const Offset(100, 100), to],
            );
          },
        ),
      ),
    );
    final origin = tester.getTopLeft(find.byType(LakeMeasureLayer));
    final drag = await tester.startGesture(origin + const Offset(200, 120));
    for (var i = 0; i < 4; i++) {
      await drag.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    await drag.up();
    expect(levels.last, (1, const Offset(240, 120)));
    expect(moves, isEmpty);
    // The highest point has nothing above it: there the point itself is taken.
    await tester.dragFrom(
      origin + const Offset(100, 100),
      const Offset(-30, 0),
    );
    expect(moves.last.$1, 0);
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
        testApp(
          overrides: units,
          child: LakePointerInput(
            key: ValueKey(kind),
            camera: camera,
            child: LakeMeasureLayer(
              onScreen: onScreen,
              onMove: (index, to) => moves.add((index, to)),
              onMoveLevel: (_, _) {},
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
