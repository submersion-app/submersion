import 'dart:math' as math;

import 'package:flutter_scene/scene.dart' show Node;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_chart_camera.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_heading.dart';

void main() {
  void expectOffset(Offset actual, double dx, double dy) {
    expect(actual.dx, closeTo(dx, 1e-6));
    expect(actual.dy, closeTo(dy, 1e-6));
  }

  LakeHeading headingOf({required double yaw, required double pitch}) =>
      LakeHeading.of(LakeCameraController(yaw: yaw, pitch: pitch).forward);

  test('looking north, north is up and flattened by the tilt', () {
    final h = headingOf(
      yaw: LakeCameraController.northYaw,
      pitch: -math.pi / 4,
    );
    expect(h.bearing, closeTo(0, 1e-6));
    expectOffset(h.roseOffset(0), 0, -math.sin(math.pi / 4));
    expectOffset(h.roseOffset(math.pi / 2), 1, 0);
  });

  test('looking east, north is to the left', () {
    final h = LakeHeading.of(vm.Vector3(1, -1, 0).normalized());
    expect(h.bearing, closeTo(math.pi / 2, 1e-6));
    expectOffset(h.roseOffset(0), -1, 0);
  });

  test('a level or an upward look keeps the least tilt', () {
    for (final pitch in [0.0, 0.8]) {
      final h = headingOf(yaw: LakeCameraController.northYaw, pitch: pitch);
      expectOffset(h.roseOffset(0), 0, -math.sin(LakeHeading.minRoseTilt));
    }
  });

  test('the chart looks straight down with north up', () {
    final h = LakeHeading.of(
      LakeChartCameraController(position: vm.Vector3(0, 100, 0)).forward,
    );
    expectOffset(h.roseOffset(0), 0, -1);
  });

  group('turning north', () {
    void settle(LakeCameraController c) {
      Node().addComponent(c); // where the pose is written to
      for (var i = 0; i < 200; i++) {
        c
          ..advanceFlight(1 / 60)
          ..update(1 / 60);
      }
    }

    test('keeps the place and the tilt, the short way round', () {
      final c = LakeCameraController(
        position: vm.Vector3(10, 200, 30),
        yaw: math.pi + 1.2,
        pitch: -0.5,
      );
      final spot = c.lookedAt;
      c.turnNorth();
      expect(c.flying, isTrue);
      settle(c);
      expect(c.flying, isFalse);
      expect((c.lookedAt - spot).length, lessThan(0.1), reason: 'stays');
      expect(c.position.y, closeTo(200, 1e-3));
      expect(LakeHeading.of(c.forward).bearing, closeTo(0, 1e-3));
      expect(math.asin(c.forward.y), closeTo(-0.5, 1e-3));
    });

    test('looking almost level over water, the camera stays near', () {
      final c = LakeCameraController(
        position: vm.Vector3(0, 500, 0),
        yaw: math.pi + 1.5,
        pitch: -math.pi / 180,
      );
      final from = c.position;
      c.turnNorth();
      settle(c);
      // The view meets the water some 29 km away.
      expect((c.position - from).length, lessThan(8000));
      expect(LakeHeading.of(c.forward).bearing, closeTo(0, 1e-3));
    });

    test('keeps the spot in the middle where a bound cuts the circle', () {
      // From the north, looking south and down at a spot 1000 m away.
      LakeCameraController view({required double minZ, double yaw = 0.001}) =>
          LakeCameraController(
              position: vm.Vector3(0, 500, 700),
              yaw: yaw,
              pitch: -math.atan(0.5),
            )
            ..bounds = (
              minX: -900,
              maxX: 900,
              minZ: minZ,
              maxZ: 5000,
              maxY: 5000,
            );
      final c = view(minZ: -700);
      final spot = c.lookedAt;
      c.turnNorth();
      Node().addComponent(c);
      for (var i = 0; i < 200; i++) {
        c
          ..advanceFlight(1 / 60)
          ..update(1 / 60);
        final to = (spot - c.position).normalized();
        // The view follows a turn a little late.
        final least = i < 100 ? 0.98 : 0.9999;
        expect(to.dot(c.forward), greaterThan(least), reason: 'frame $i');
      }
      expect(c.position.y, closeTo(500, 1e-3), reason: 'no climb, no dive');
      expect(c.position.z, closeTo(-700, 0.5));
      expect(LakeHeading.of(c.forward).bearing, closeTo(0, 1e-3));
    });

    test('ends with the right tilt after passing right over the spot', () {
      // The spot is on the eastern edge, and the way there leads past it.
      final c = LakeCameraController(
        position: vm.Vector3(-0.5, 500, 1000),
        yaw: 0.005, // so the way round is the eastern one
        pitch: -math.atan(0.5),
      )..bounds = (minX: -1000, maxX: 0, minZ: -5000, maxZ: 5000, maxY: 5000);
      final spot = c.lookedAt;
      c.turnNorth();
      settle(c);
      expect(c.flying, isFalse);
      expect(math.asin(c.forward.y), closeTo(-math.atan(0.5), 2e-3));
      expect((c.lookedAt - spot).length, lessThan(5));
    });

    test('turns on the spot where circling would leave the lake', () {
      final c =
          LakeCameraController(
              position: vm.Vector3(900, 100, 0),
              yaw: math.pi + 1.5,
              pitch: -0.05,
            )
            ..groundAt = ((x, _) => x.abs() > 5000 ? 3000 : -50)
            ..bounds = (
              minX: -1000,
              maxX: 1000,
              minZ: -1000,
              maxZ: 1000,
              maxY: 5000,
            );
      c.turnNorth();
      settle(c);
      expect((c.position - vm.Vector3(900, 100, 0)).length, lessThan(1));
      expect(LakeHeading.of(c.forward).bearing, closeTo(0, 1e-3));
    });

    test('does nothing when the view faces north already', () {
      final c = LakeCameraController(yaw: LakeCameraController.northYaw)
        ..turnNorth();
      expect(c.flying, isFalse);
    });

    test('a drag takes the camera back', () {
      final c = LakeCameraController(yaw: 1)
        ..turnNorth()
        ..handleDragUpdate(const Offset(5, 0));
      expect(c.flying, isFalse);
    });

    test('the chart has nothing to turn', () {
      final c = LakeChartCameraController(position: vm.Vector3(0, 100, 0))
        ..turnNorth();
      expect(c.flying, isFalse);
    });
  });
}
