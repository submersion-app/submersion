import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/maps/presentation/widgets/map_interaction_options.dart';

/// A point along a two-finger gesture: how far apart the fingers have spread
/// relative to where they started, and how far the line between them has
/// twisted, both measured from the start of the gesture.
typedef _Waypoint = ({double scale, double twistDegrees});

void main() {
  Future<MapController> pumpMap(
    WidgetTester tester,
    InteractionOptions interactionOptions,
  ) async {
    final controller = MapController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              height: 400,
              child: FlutterMap(
                mapController: controller,
                options: MapOptions(
                  initialCenter: const LatLng(0, 0),
                  initialZoom: 5,
                  minZoom: 1,
                  maxZoom: 18,
                  interactionOptions: interactionOptions,
                ),
                children: const [],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return controller;
  }

  /// Interpolates a straight run of waypoints, so a gesture grows the way a
  /// real hand does instead of teleporting to its end state in one update.
  List<_Waypoint> ramp({
    required double toScale,
    required double toTwist,
    double fromScale = 1.0,
    double fromTwist = 0.0,
    int steps = 10,
  }) => [
    for (var step = 1; step <= steps; step++)
      (
        scale: fromScale + (toScale - fromScale) * step / steps,
        twistDegrees: fromTwist + (toTwist - fromTwist) * step / steps,
      ),
  ];

  /// Drives one continuous two-finger gesture through [waypoints]. The fingers
  /// stay symmetric about [center], so the focal point never moves and only
  /// the scale and twist under test can win the gesture race.
  Future<void> twoFingerGesture(
    WidgetTester tester,
    Offset center,
    List<_Waypoint> waypoints,
  ) async {
    const startRadius = 60.0;
    // Flutter derives ScaleUpdateDetails.rotation from atan2 of the line
    // between the pointers, which is discontinuous at +/- pi. Starting the
    // fingers on the vertical axis rather than the horizontal one keeps the
    // measurement away from that branch cut, so a 10 degree twist reads as 10
    // degrees instead of wrapping to -350.
    const startAngleDegrees = 90.0;

    Offset fingerOffset(_Waypoint waypoint) {
      final radians =
          (startAngleDegrees + waypoint.twistDegrees) * math.pi / 180;
      final radius = startRadius * waypoint.scale;
      return Offset(radius * math.cos(radians), radius * math.sin(radians));
    }

    final start = fingerOffset((scale: 1.0, twistDegrees: 0.0));
    final first = await tester.startGesture(center - start, pointer: 1);
    final second = await tester.startGesture(center + start, pointer: 2);
    await tester.pump();

    for (final waypoint in waypoints) {
      final offset = fingerOffset(waypoint);
      await first.moveTo(center - offset);
      await second.moveTo(center + offset);
      await tester.pump();
    }

    await first.up();
    await second.up();
    await tester.pump();
  }

  Offset mapCenter(WidgetTester tester) =>
      tester.getCenter(find.byType(FlutterMap));

  testWidgets('flutter_map defaults rotate on any twist while pinching', (
    tester,
  ) async {
    // Characterizes the upstream behaviour rotatableMapInteraction exists to
    // correct (issue #1067): InteractionOptions ships rotationThreshold: 20
    // but enableMultiFingerGestureRace: false, and with the race off that
    // threshold is never consulted, so a 10 degree wobble rotates the map.
    // This also proves the gesture below is capable of rotating a map, so the
    // next test cannot pass for the wrong reason.
    final controller = await pumpMap(tester, const InteractionOptions());

    await twoFingerGesture(
      tester,
      mapCenter(tester),
      ramp(toScale: 2.0, toTwist: 10),
    );

    expect(controller.camera.rotation.abs(), greaterThan(1.0));
  });

  group('rotatableMapInteraction', () {
    testWidgets('a pinch with an incidental twist does not rotate the map', (
      tester,
    ) async {
      final controller = await pumpMap(tester, rotatableMapInteraction);
      final startZoom = controller.camera.zoom;

      await twoFingerGesture(
        tester,
        mapCenter(tester),
        ramp(toScale: 2.0, toTwist: 10),
      );

      expect(controller.camera.rotation, 0.0);
      expect(controller.camera.zoom, greaterThan(startZoom));
    });

    testWidgets('a deliberate twist past the threshold rotates the map', (
      tester,
    ) async {
      final controller = await pumpMap(tester, rotatableMapInteraction);

      await twoFingerGesture(
        tester,
        mapCenter(tester),
        ramp(toScale: 1.0, toTwist: 45),
      );

      expect(controller.camera.rotation.abs(), greaterThan(1.0));
    });

    testWidgets('zooming still works after a twist has won the gesture', (
      tester,
    ) async {
      // Rotation deliberately hands the rest of the gesture back to zoom and
      // pan: once the twist is intentional, spreading the same two fingers
      // should still zoom. Only the reverse order is blocked.
      final controller = await pumpMap(tester, rotatableMapInteraction);
      final startZoom = controller.camera.zoom;

      await twoFingerGesture(tester, mapCenter(tester), [
        ...ramp(toScale: 1.0, toTwist: 45),
        ...ramp(fromScale: 1.0, fromTwist: 45, toScale: 1.8, toTwist: 45),
      ]);

      expect(controller.camera.rotation.abs(), greaterThan(1.0));
      expect(controller.camera.zoom, greaterThan(startZoom));
    });
  });

  group('lockedMapInteraction', () {
    /// Clicks the map off its centre (the angle from the centre is what the
    /// map turns to) with a Control key held, and returns its rotation.
    Future<double> controlClick(
      WidgetTester tester,
      MapController controller,
    ) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tapAt(
        tester.getCenter(find.byType(FlutterMap)) + const Offset(80, 40),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      return controller.camera.rotation;
    }

    // flutter_map turns a map to the cursor on a click or drag with a
    // Control key held, whatever its flags say.
    testWidgets('flutter_map defaults turn a locked map on a Control click', (
      tester,
    ) async {
      final controller = await pumpMap(
        tester,
        const InteractionOptions(flags: InteractiveFlag.none),
      );
      expect(await controlClick(tester, controller), isNot(0));
    });

    testWidgets('a Control click leaves a locked map unturned', (tester) async {
      final controller = await pumpMap(tester, lockedMapInteraction);
      expect(await controlClick(tester, controller), 0);
    });

    testWidgets('a Control drag leaves a locked map unturned', (tester) async {
      final controller = await pumpMap(tester, lockedMapInteraction);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      final drag = await tester.startGesture(
        tester.getCenter(find.byType(FlutterMap)) + const Offset(80, 0),
      );
      for (var i = 0; i < 5; i++) {
        await drag.moveBy(const Offset(0, 20));
        await tester.pump();
      }
      await drag.up();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(controller.camera.rotation, 0);
    });

    // The default keyboard options focus the map and pan it with the arrow
    // keys, whatever its flags say.
    testWidgets('the arrow keys leave a locked map where it is', (
      tester,
    ) async {
      Future<LatLng> afterArrows(InteractionOptions options) async {
        final controller = await pumpMap(tester, options);
        for (var i = 0; i < 3; i++) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
        }
        await tester.pumpAndSettle();
        return controller.camera.center;
      }

      expect(
        await afterArrows(
          const InteractionOptions(flags: InteractiveFlag.none),
        ),
        isNot(const LatLng(0, 0)),
      );
      await tester.pumpWidget(const SizedBox());
      expect(await afterArrows(lockedMapInteraction), const LatLng(0, 0));
    });

    test('is one instance, so map options built from it compare equal', () {
      expect(identical(lockedMapInteraction, lockedMapInteraction), isTrue);
      expect(
        MapOptions(interactionOptions: lockedMapInteraction),
        MapOptions(interactionOptions: lockedMapInteraction),
      );
    });

    // A locked map built with its own options would take the Control turn
    // and the arrow keys back.
    test('every locked map in lib/ uses it', () {
      const ownOptions = {
        // Builds its own locked options, as they carry a focus node it
        // owns; its card keeps pointers off it.
        'lib/features/dashboard/presentation/widgets/outing_sites_map.dart',
        // Where it is defined and documented.
        'lib/features/maps/presentation/widgets/map_interaction_options.dart',
        'lib/features/maps/presentation/widgets/locked_map_scroll_passthrough.dart',
      };
      final offenders = [
        for (final f in Directory('lib').listSync(recursive: true))
          if (f is File &&
              f.path.endsWith('.dart') &&
              !ownOptions.contains(p.posix.joinAll(p.split(f.path))) &&
              f.readAsStringSync().contains('InteractiveFlag.none'))
            f.path,
      ];
      expect(offenders, isEmpty);
    });
  });
}
