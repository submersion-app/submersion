import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/lake_map/domain/terrain/ground_height.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_chart_camera.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_spot_tracker.dart';

extension on LakeSpotTracker {
  void touch(LakeCameraController camera, Offset at) => this
    ..press(camera, at)
    ..tap();
}

void main() {
  const size = Size(400, 600);
  final frame = LocalFrame(9.05, 47.05);
  late ValueNotifier<LakeSpot?> spot;
  late LakeSpotReading reading;
  DrawnGround? ground;

  setUp(() {
    spot = ValueNotifier(null);
    reading = LakeSpotReading();
    ground = (height: -80, zoom: 12);
  });
  tearDown(() => spot.dispose());

  LakeSpotTracker tracker({double exaggeration = 1}) {
    final t = LakeSpotTracker(
      frame: frame,
      exaggeration: exaggeration,
      groundOf: (_, _) => ground,
      spot: spot,
      reading: reading,
    );
    addTearDown(t.dispose);
    return t;
  }

  LakeCameraController flight({double pitch = -0.6}) =>
      LakeCameraController(
          position: vm.Vector3(0, 100, -200),
          yaw: math.pi,
          pitch: pitch,
        )
        ..viewportSize = size
        ..groundAt = (_, _) => ground?.height;

  test('a local point and its coordinates are each other reversed', () {
    final (lon, lat) = frame.toGeo(1234, -567);
    final (x, z) = frame.toLocal(lon, lat);
    expect(x, closeTo(1234, 1e-3));
    expect(z, closeTo(-567, 1e-3));
  });

  test('a tap reads the depth there and shows on the same screen point', () {
    final t = tracker();
    final camera = flight();
    const at = Offset(260, 330);
    t.touch(camera, at);
    expect(spot.value!.elevationMeters, closeTo(-80, 1e-6));
    expect(spot.value!.aboveWater, isFalse);
    t.update(camera);
    expect((t.pinned.value!.at - at).distance, lessThan(0.5));
  });

  test('a tap is where the press was, whatever the view did since', () {
    final t = tracker();
    final camera = flight();
    const at = Offset(260, 330);
    t.press(camera, at);
    final touched = t.pressed;
    t
      ..press(flight(pitch: 0.9), const Offset(200, 10))
      ..tap();
    expect(spot.value, isNull, reason: 'the last press was on the sky');
    t.press(camera, at);
    camera.position = vm.Vector3(50, 100, -200);
    t.tap();
    expect(spot.value, touched);
  });

  test('a place of the lake has the depth below it', () {
    final (lon, lat) = frame.toGeo(30, 40);
    final t = tracker(exaggeration: 2);
    final over = t.spotOver(lon, lat);
    expect((over.longitude, over.latitude), (lon, lat));
    expect(over.elevationMeters, closeTo(-40, 1e-6));
    ground = null;
    expect(t.spotOver(lon, lat).elevationMeters, 0);
  });

  test('the chart reads the spot under the finger too', () {
    final t = tracker();
    final chart = LakeChartCameraController(position: vm.Vector3(0, 360, 0))
      ..viewportSize = size
      ..groundAt = (_, _) => ground?.height;
    const at = Offset(90, 420);
    t
      ..touch(chart, at)
      ..update(chart);
    expect(spot.value!.elevationMeters, closeTo(-80, 1e-6));
    expect((t.pinned.value!.at - at).distance, lessThan(0.5));
  });

  test('an exaggerated terrain still gives the true depth', () {
    final t = tracker(exaggeration: 2)..touch(flight(), const Offset(200, 300));
    expect(spot.value!.elevationMeters, closeTo(-40, 1e-6));
    expect(t.pinned.value, isNull, reason: 'placed with the next frame');
  });

  test('a tap on the sky leaves the spot where it is', () {
    final t = tracker()..touch(flight(), const Offset(200, 300));
    final before = spot.value;
    t.touch(flight(pitch: 0.9), const Offset(200, 10));
    expect(spot.value, before);
    ground = null;
    t.touch(flight(), const Offset(200, 300));
    expect(spot.value, before);
  });

  test('the depth sharpens with finer tiles and stays after them', () {
    final camera = flight();
    final t = tracker()..touch(camera, const Offset(200, 300));
    ground = (height: -83.5, zoom: 15);
    t.update(camera);
    expect(spot.value!.elevationMeters, closeTo(-83.5, 1e-6));
    ground = (height: -80, zoom: 12);
    t.update(camera);
    expect(spot.value!.elevationMeters, closeTo(-83.5, 1e-6));
  });

  test('a pinned spot follows the terrain when its tile is built again', () {
    // At sea a tile is cut anew when a neighbouring depth grid arrives: the
    // same zoom, another height. A lake's tiles never change.
    final t = tracker(), camera = flight();
    ground = (height: -10, zoom: 15);
    t.touch(camera, size.center(Offset.zero));
    expect(spot.value!.elevationMeters, -10);
    ground = (height: -12, zoom: 15);
    t.update(camera);
    expect(spot.value!.elevationMeters, -12);
    // The camera moved away and a coarser tile stands in: the depth read
    // from the finer one stays.
    ground = (height: -8, zoom: 13);
    t.update(camera);
    expect(spot.value!.elevationMeters, -12);
    // Back at the same zoom with the height it has: nothing to change.
    ground = (height: -12, zoom: 15);
    final before = spot.value;
    t.update(camera);
    expect(spot.value, same(before));
  });

  test('a view that starts over keeps the finer depth it was given', () {
    final camera = flight();
    ground = (height: -83.5, zoom: 15);
    tracker().touch(camera, const Offset(200, 300));
    // Rebuilt twice as steep, and first with a coarse tile again.
    ground = (height: -160, zoom: 12);
    final again = tracker(exaggeration: 2)..update(camera);
    expect(spot.value!.elevationMeters, closeTo(-83.5, 1e-6));
    // Equally fine terrain counts: it may be another release's.
    ground = (height: -168, zoom: 15);
    again.update(camera);
    expect(spot.value!.elevationMeters, closeTo(-84, 1e-6));
    ground = (height: -160, zoom: 12);
    tracker(exaggeration: 2)
      ..update(camera)
      ..update(camera);
    expect(spot.value!.elevationMeters, closeTo(-84, 1e-6));
    // Another spot has nothing to keep.
    spot.value = LakeSpot(
      longitude: spot.value!.longitude,
      latitude: spot.value!.latitude + 1e-5,
      elevationMeters: -1,
    );
    tracker(exaggeration: 2).update(camera);
    expect(spot.value!.elevationMeters, closeTo(-80, 1e-6));
  });

  test('a spot out of view is not drawn, and comes back', () {
    final camera = flight();
    final t = tracker()
      ..touch(camera, const Offset(200, 300))
      ..update(camera);
    expect(t.pinned.value, isNotNull);
    final away = LakeCameraController(position: vm.Vector3(0, 100, -200))
      ..viewportSize = size;
    t.update(away);
    expect(t.pinned.value, isNull);
    expect(spot.value, isNotNull);
    t.update(camera);
    expect(t.pinned.value, isNotNull);
  });

  test('the pointer reads along without placing anything', () {
    final camera = flight();
    final t = tracker()..hover(camera, const Offset(200, 300));
    expect(t.hovered.value!.spot.elevationMeters, closeTo(-80, 1e-6));
    expect(spot.value, isNull);
    // The camera moves on under a resting pointer.
    ground = (height: -30, zoom: 12);
    t.update(camera);
    expect(t.hovered.value!.spot.elevationMeters, closeTo(-30, 1e-6));
    t.hover(camera, null);
    expect(t.hovered.value, isNull);
  });

  test('land is above the water', () {
    ground = (height: 12, zoom: 12);
    tracker().touch(flight(), const Offset(200, 300));
    expect(spot.value!.aboveWater, isTrue);
  });
}
