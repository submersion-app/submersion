import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_input.dart';
import 'package:vector_math/vector_math.dart' as vm;

/// Reproduces: after a middle-drag and/or a wheel zoom, a left drag must
/// still look around.
void main() {
  const center = Offset(400, 300);

  Future<LakeCameraController> setUp(WidgetTester tester) async {
    final fly = LakeCameraController(position: vm.Vector3(0, 100, 0));
    Node(name: 'camera').addComponent(fly);
    await tester.pumpWidget(
      MaterialApp(
        home: Listener(
          // Same wiring as LakeView in main.dart.
          onPointerDown: (e) =>
              fly.grabPan = (e.buttons & kMiddleMouseButton) != 0,
          onPointerMove: (e) =>
              fly.grabPan = (e.buttons & kMiddleMouseButton) != 0,
          onPointerHover: (_) => fly.grabPan = false,
          onPointerUp: (_) => fly.grabPan = false,
          onPointerCancel: (_) => fly.grabPan = false,
          child: CameraControls(
            controller: fly,
            child: const ColoredBox(
              color: Colors.black,
              child: SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    return fly;
  }

  Future<void> drag(WidgetTester tester, int buttons) async {
    final g = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
      buttons: buttons,
    );
    for (var i = 0; i < 5; i++) {
      await g.moveBy(const Offset(20, 10));
      await tester.pump();
    }
    await g.up();
    await tester.pump();
  }

  Future<void> wheel(WidgetTester tester) async {
    final mouse = TestPointer(9, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(center));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
    await tester.pump();
  }

  Future<void> expectLeftDragLooks(
    WidgetTester tester,
    LakeCameraController fly,
  ) async {
    fly.update(1.0);
    final f0 = fly.forward.clone();
    final p0 = fly.position.clone();
    await drag(tester, kPrimaryMouseButton);
    fly.update(1.0);
    expect((fly.position - p0).length, lessThan(1e-6), reason: 'moved');
    expect((fly.forward - f0).length, greaterThan(1e-3), reason: 'no look');
  }

  testWidgets('left drag alone', (tester) async {
    final fly = await setUp(tester);
    await expectLeftDragLooks(tester, fly);
  });

  testWidgets('left drag after wheel', (tester) async {
    final fly = await setUp(tester);
    await wheel(tester);
    await expectLeftDragLooks(tester, fly);
  });

  testWidgets('left drag after middle drag', (tester) async {
    final fly = await setUp(tester);
    await drag(tester, kMiddleMouseButton);
    expect(fly.grabPan, isFalse);
    await expectLeftDragLooks(tester, fly);
  });

  testWidgets('left drag after middle drag and wheel', (tester) async {
    final fly = await setUp(tester);
    await drag(tester, kMiddleMouseButton);
    await wheel(tester);
    await expectLeftDragLooks(tester, fly);
  });

  Future<void> trackpadZoom(WidgetTester tester) async {
    final pad = TestPointer(7, PointerDeviceKind.trackpad);
    await tester.sendEventToBinding(pad.panZoomStart(center));
    for (var i = 1; i <= 5; i++) {
      await tester.sendEventToBinding(
        pad.panZoomUpdate(center, scale: 1 + i * 0.1),
      );
      await tester.pump();
    }
    await tester.sendEventToBinding(pad.panZoomEnd());
    await tester.pump();
  }

  testWidgets('left drag after trackpad zoom', (tester) async {
    final fly = await setUp(tester);
    await trackpadZoom(tester);
    await expectLeftDragLooks(tester, fly);
  });

  testWidgets('left drag after middle drag and trackpad zoom', (tester) async {
    final fly = await setUp(tester);
    await drag(tester, kMiddleMouseButton);
    await trackpadZoom(tester);
    await expectLeftDragLooks(tester, fly);
  });

  testWidgets('switching from middle to left button mid-drag looks', (
    tester,
  ) async {
    final fly = await setUp(tester);
    final mouse = TestPointer(5, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      mouse.down(center, buttons: kMiddleMouseButton),
    );
    for (var i = 1; i <= 3; i++) {
      await tester.sendEventToBinding(
        mouse.move(center + Offset(20.0 * i, 0), buttons: kMiddleMouseButton),
      );
    }
    // Left pressed while middle still held, then middle released.
    await tester.sendEventToBinding(
      mouse.move(
        center + const Offset(80, 0),
        buttons: kMiddleMouseButton | kPrimaryMouseButton,
      ),
    );
    fly.update(1.0);
    final f0 = fly.forward.clone();
    final p0 = fly.position.clone();
    for (var i = 1; i <= 5; i++) {
      await tester.sendEventToBinding(
        mouse.move(
          center + Offset(80.0 + 20 * i, 10.0 * i),
          buttons: kPrimaryMouseButton,
        ),
      );
      await tester.pump();
    }
    await tester.sendEventToBinding(mouse.up());
    await tester.pump();
    fly.update(1.0);
    expect((fly.position - p0).length, lessThan(1e-6), reason: 'moved');
    expect((fly.forward - f0).length, greaterThan(1e-3), reason: 'no look');
  });

  testWidgets('middle drag moves the camera', (tester) async {
    final fly = await setUp(tester);
    final p0 = fly.position.clone();
    await drag(tester, kMiddleMouseButton);
    expect((fly.position - p0).length, greaterThan(1e-3));
  });

  testWidgets('two fingers moved together grab the map horizontally', (
    tester,
  ) async {
    final fly = await setUp(tester);
    final p0 = fly.position.clone();
    final f0 = fly.forward.clone();
    final a = await tester.startGesture(const Offset(300, 300));
    final b = await tester.startGesture(const Offset(500, 300));
    for (var i = 0; i < 5; i++) {
      await a.moveBy(const Offset(0, 20));
      await b.moveBy(const Offset(0, 20));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pump();
    fly.update(1.0);
    final moved = fly.position - p0;
    expect(moved.length, greaterThan(1.0), reason: 'no grab');
    expect(moved.y.abs(), lessThan(1e-6), reason: 'height changed');
    expect((fly.forward - f0).length, lessThan(1e-6), reason: 'view turned');
    // Fingers down: the ground comes towards the viewer, camera moves forward
    // (-Z at yaw 0).
    expect(moved.z, lessThan(0));
  });

  group('in a scrolling page', () {
    const overLake = Offset(400, 200);

    /// The lake as a card at the top of a page, as on the site page, or on a
    /// page of its own.
    Future<LakeCameraController> card(
      WidgetTester tester, {
      bool insideScrollingPage = true,
    }) async {
      final fly = LakeCameraController(position: vm.Vector3(0, 100, 0))
        ..scrollZooms = !insideScrollingPage;
      Node(name: 'camera').addComponent(fly);
      await tester.pumpWidget(
        MaterialApp(
          home: ListView(
            children: [
              SizedBox(
                height: 400,
                child: LakeCameraInput(
                  camera: fly,
                  insideScrollingPage: insideScrollingPage,
                  child: const ColoredBox(color: Colors.black),
                ),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      );
      return fly;
    }

    double scrolled(WidgetTester tester) =>
        tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;

    Future<void> trackpad(
      WidgetTester tester, {
      Offset step = Offset.zero,
      double zoomStep = 0,
    }) async {
      final pad = TestPointer(7, PointerDeviceKind.trackpad);
      await tester.sendEventToBinding(pad.panZoomStart(overLake));
      for (var i = 1; i <= 5; i++) {
        await tester.sendEventToBinding(
          pad.panZoomUpdate(
            overLake,
            pan: step * i.toDouble(),
            scale: 1 + i * zoomStep,
          ),
        );
        await tester.pump();
      }
      await tester.sendEventToBinding(pad.panZoomEnd());
      await tester.pumpAndSettle();
    }

    testWidgets('a trackpad swipe scrolls the page, however quick', (
      tester,
    ) async {
      final fly = await card(tester);
      final p0 = fly.position.clone();
      final f0 = fly.forward.clone();
      await trackpad(tester, step: const Offset(0, -40));
      fly.update(1);
      expect(scrolled(tester), greaterThan(0));
      expect((fly.position - p0).length, lessThan(1e-6));
      expect((fly.forward - f0).length, lessThan(1e-6));
    });

    testWidgets('a sideways trackpad swipe leaves the view alone', (
      tester,
    ) async {
      final fly = await card(tester);
      final p0 = fly.position.clone();
      await trackpad(tester, step: const Offset(40, 0));
      expect((fly.position - p0).length, lessThan(1e-6));
    });

    testWidgets('a trackpad pinch zooms towards the pointer', (tester) async {
      final fly = await card(tester);
      final p0 = fly.position.clone();
      await trackpad(tester, zoomStep: 0.1);
      expect((fly.position - p0).dot(fly.forward), greaterThan(1));
      expect(fly.zoomFocus, overLake);
      expect(scrolled(tester), 0);
    });

    testWidgets('one finger looks around, two zoom', (tester) async {
      final fly = await card(tester);
      fly.update(1);
      final f0 = fly.forward.clone();
      final p0 = fly.position.clone();
      final look = await tester.startGesture(overLake);
      for (var i = 0; i < 5; i++) {
        await look.moveBy(const Offset(30, 0));
        await tester.pump();
      }
      await look.up();
      await tester.pump();
      fly.update(1);
      expect((fly.forward - f0).length, greaterThan(1e-3));
      expect((fly.position - p0).length, lessThan(1e-6));

      final a = await tester.startGesture(const Offset(350, 200));
      final b = await tester.startGesture(const Offset(450, 200));
      for (var i = 0; i < 5; i++) {
        await a.moveBy(const Offset(-20, 0));
        await b.moveBy(const Offset(20, 0));
        await tester.pump();
      }
      await a.up();
      await b.up();
      await tester.pump();
      expect((fly.position - p0).length, greaterThan(1));
    });

    testWidgets('the wheel scrolls the page', (tester) async {
      final fly = await card(tester);
      final p0 = fly.position.clone();
      final mouse = TestPointer(9, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(mouse.hover(overLake));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
      await tester.pumpAndSettle();
      expect(scrolled(tester), greaterThan(0));
      expect((fly.position - p0).length, lessThan(1e-6));
    });

    testWidgets('the keys move the view only once it has the focus', (
      tester,
    ) async {
      final fly = await card(tester);
      final p0 = fly.position.clone();
      Future<void> forward() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
        fly.update(0.5);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
        fly.update(5);
      }

      await forward();
      expect((fly.position - p0).length, lessThan(1e-6));
      Focus.of(tester.element(find.byType(ColoredBox).last)).requestFocus();
      await tester.pump();
      await forward();
      expect((fly.position - p0).length, greaterThan(0.1));
      // Losing the focus lets go of a key still held.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      fly.update(5);
      final stopped = fly.position.clone();
      fly.update(1);
      expect((fly.position - stopped).length, lessThan(1e-6));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    });

    testWidgets('on its own page the view takes the trackpad swipe', (
      tester,
    ) async {
      final fly = await card(tester, insideScrollingPage: false);
      expect(find.byType(CameraControls), findsOneWidget);
      final p0 = fly.position.clone();
      await trackpad(tester, step: const Offset(0, -40));
      expect((fly.position - p0).length, greaterThan(1));
    });
  });

  LakeCameraController grabber({
    required double y,
    double pitch = 0,
    required double? Function(double, double) ground,
  }) {
    final fly =
        LakeCameraController(position: vm.Vector3(0, y, 0), pitch: pitch)
          ..viewportSize = const Size(800, 600)
          ..grabPan = true
          ..groundAt = ground;
    Node().addComponent(fly);
    return fly;
  }

  test('grab speed follows the clearance above the bed', () {
    // 20 m deep over a 70 m deep bed: 50 m clearance, 100 px pull
    // 50 / 600 * 1.2 * 100 = 10 m.
    final fly = grabber(y: -20, ground: (x, z) => -70.0);
    fly.handleDragUpdate(const Offset(0, 100));
    expect(fly.position.z, closeTo(-10, 0.01));
    expect(fly.position.y, closeTo(-20, 1e-6));
  });

  test('tilting the view does not change the grab speed', () {
    // A far slope ahead used to make a level view many times faster.
    double? ground(double x, double z) => z < -400 ? 10.0 : -70.0;
    final level = grabber(y: -20, ground: ground);
    final down = grabber(y: -20, pitch: -0.6, ground: ground);
    level.handleDragUpdate(const Offset(0, 100));
    down.handleDragUpdate(const Offset(0, 100));
    expect(level.position.z, closeTo(down.position.z, 0.01));
  });

  test('a step in the bed mid-gesture changes the speed only gently', () {
    var bed = -70.0;
    final fly = grabber(y: -20, ground: (x, z) => bed);
    fly.handleDragUpdate(const Offset(0, 100));
    final first = -fly.position.z;
    bed = -25; // clearance drops from 50 m to 15 m (floor)
    final z0 = fly.position.z;
    fly.handleDragUpdate(const Offset(0, 100));
    final second = z0 - fly.position.z;
    expect(second, greaterThan(first * 0.9));
  });

  test('grab from above uses height plus depth', () {
    // 100 m above a 50 m deep bed: 150 m, 100 px pull = 30 m.
    final fly = grabber(y: 100, pitch: -1.5, ground: (x, z) => -50.0);
    fly.handleDragUpdate(const Offset(0, 100));
    expect(fly.position.z, closeTo(-30, 0.01));
  });

  test('grab without terrain falls back to the height', () {
    final fly = grabber(y: -40, ground: (x, z) => null);
    fly.handleDragUpdate(const Offset(0, 100));
    expect(fly.position.z, closeTo(-8, 0.01)); // 40 / 600 * 1.2 * 100
  });

  group('zoom towards the fingers', () {
    LakeCameraController zoomer() {
      final fly = LakeCameraController(position: vm.Vector3(0, -30, 0))
        ..viewportSize = const Size(800, 600)
        ..groundAt = (x, z) => -130.0;
      Node().addComponent(fly);
      return fly;
    }

    test('focus in the middle goes straight ahead', () {
      final fly = zoomer()..zoomFocus = const Offset(400, 300);
      final dir = fly.rayThrough(fly.zoomFocus);
      expect((dir - fly.forward).length, lessThan(1e-6));
    });

    test('focus above, right, below-left turns the ray that way', () {
      final fly = zoomer();
      final up = fly.rayThrough(const Offset(400, 0));
      expect(up.y, greaterThan(0.3));
      final rightward = fly.rayThrough(const Offset(800, 300));
      expect(rightward.dot(fly.right), greaterThan(0.3));
      final downLeft = fly.rayThrough(const Offset(100, 550));
      expect(downLeft.y, lessThan(-0.3));
      expect(downLeft.dot(fly.right), lessThan(-0.3));
    });

    test('a spread with the fingers down-left glides down-left', () {
      final fly = zoomer()..zoomFocus = const Offset(100, 550);
      final p0 = fly.position.clone();
      final right = fly.right;
      fly.handleScaleUpdate(1.3, Offset.zero);
      final moved = fly.position - p0;
      expect(moved.y, lessThan(0));
      expect(moved.dot(right), lessThan(0));
      expect(moved.dot(fly.forward), greaterThan(0));
    });

    test('the wheel heads for the mouse pointer', () {
      final fly = zoomer()..zoomFocus = const Offset(800, 300);
      final p0 = fly.position.clone();
      fly.handleScroll(-100); // wheel forward
      expect((fly.position - p0).dot(fly.right), greaterThan(0));
    });

    /// 2 km above the water, looking down 26 degrees at the middle of the
    /// view, over a bed 50 m deep west of [edge] and nothing east of it.
    LakeCameraController high({double edge = double.infinity}) {
      final fly =
          LakeCameraController(position: vm.Vector3(0, 2000, 0), pitch: -0.45)
            ..viewportSize = const Size(800, 600)
            ..zoomFocus = const Offset(400, 300)
            ..groundAt = (x, z) => x < edge ? -50 : null;
      Node().addComponent(fly);
      return fly..update(1 / 60);
    }

    test('quick wheel notches stop short of the spot', () {
      final fly = high();
      final ray = fly.forward;
      final spot = fly.position + ray * ((-50 - fly.position.y) / ray.y);
      final first = (spot - fly.position).length;
      for (var i = 0; i < 12; i++) {
        fly.handleScroll(-100);
        fly.update(1 / 60);
        expect((spot - fly.position).dot(ray), greaterThan(0), reason: '$i');
      }
      expect((spot - fly.position).length, lessThan(first / 50));
      // Down at the bed, more notches glide on a few metres each.
      for (var i = 0; i < 12; i++) {
        fly.handleScroll(-100);
        fly.update(1 / 60);
      }
      expect((spot - fly.position).length, lessThan(first / 50));
    });

    test('one wide pinch does not pass the spot either', () {
      final fly = high();
      final ray = fly.forward;
      final spot = fly.position + ray * ((-50 - fly.position.y) / ray.y);
      fly.handleScaleUpdate(20, Offset.zero);
      expect((spot - fly.position).dot(ray), greaterThan(0));
    });

    test('towards empty ground it stays above the water level', () {
      final fly = high(edge: -1e9);
      for (var i = 0; i < 20; i++) {
        fly.handleScaleUpdate(2, Offset.zero);
        expect(fly.position.y, greaterThan(0), reason: '$i');
        fly.update(1 / 60);
      }
      expect(fly.position.y, greaterThanOrEqualTo(3 - 1e-3));
    });

    test('a single notch is as long as before', () {
      final fly = high();
      final p0 = fly.position;
      fly.handleScroll(-100);
      expect((fly.position - p0).length, closeTo(2050 * 0.3, 1));
    });
  });

  group('map grab in an oblique view', () {
    LakeCameraController oblique() {
      // 400 m above the water, looking down 17 degrees over a 100 m deep
      // lake: the spot in the middle of the screen is about 1.6 km away.
      final fly =
          LakeCameraController(position: vm.Vector3(0, 400, 0), pitch: -0.3)
            ..viewportSize = const Size(800, 600)
            ..grabPan = true
            ..groundAt = (x, z) => -100.0;
      Node().addComponent(fly);
      return fly;
    }

    test('a swipe down carries far, not 100 m', () {
      final fly = oblique()..zoomFocus = const Offset(400, 400);
      fly.handleDragUpdate(const Offset(0, 100));
      final moved = -fly.position.z; // forward is -Z at yaw 0
      // Clearance step: 500 m / 600 px * 1.2 * 100 px = 100 m.
      expect(moved, greaterThan(150));
      expect(moved, lessThanOrEqualTo(800.0 + 1e-6)); // at most eight times
      expect(fly.position.y, closeTo(400, 1e-6));
    });

    test('the spot under the finger stays under it', () {
      final fly = oblique()..zoomFocus = const Offset(400, 450);
      final before = fly.rayThrough(const Offset(400, 430));
      final t0 = (-100 - 400) / before.y;
      final spot = fly.position + before * t0;
      fly.handleDragUpdate(const Offset(0, 20)); // 430 -> 450
      final after = fly.rayThrough(const Offset(400, 450));
      final t1 = (-100 - 400) / after.y;
      final now = fly.position + after * t1;
      expect((now - spot).length, lessThan(5));
    });
  });

  group('two-finger rotation', () {
    LakeCameraController rotator() {
      final fly =
          LakeCameraController(position: vm.Vector3(0, 400, 0), pitch: -0.5)
            ..viewportSize = const Size(800, 600)
            ..groundAt = ((x, z) => -100.0)
            ..zoomFocus = const Offset(400, 300);
      Node().addComponent(fly);
      return fly;
    }

    vm.Vector3 spotUnderFocus(LakeCameraController fly) {
      final r = fly.rayThrough(fly.zoomFocus);
      final t = (-100 - fly.position.y) / r.y;
      return fly.position + r * t;
    }

    void settle(LakeCameraController fly) {
      for (var i = 0; i < 200; i++) {
        fly.update(0.05);
      }
    }

    test('the spot between the fingers stays put while the map turns', () {
      final fly = rotator();
      settle(fly);
      final spot = spotUnderFocus(fly);
      final f0 = fly.forward.clone();
      fly.rotateMap(0.4);
      settle(fly);
      expect((spotUnderFocus(fly) - spot).length, lessThan(2));
      expect(fly.forward.dot(f0), lessThan(0.97)); // the view turned
      expect(fly.position.y, closeTo(400, 1e-6));
    });

    test('opposite turns cancel out', () {
      final fly = rotator();
      settle(fly);
      final p0 = fly.position.clone();
      fly.rotateMap(0.4);
      fly.rotateMap(-0.4);
      settle(fly);
      expect((fly.position - p0).length, lessThan(0.01));
    });
  });

  group('projection', () {
    test('a point under the screen centre projects back onto it', () {
      final fly = LakeCameraController(
        position: vm.Vector3(0, 400, 0),
        pitch: -0.5,
      )..viewportSize = const Size(800, 600);
      Node().addComponent(fly);
      for (final p in const [
        Offset(400, 300),
        Offset(100, 550),
        Offset(780, 20),
      ]) {
        final r = fly.rayThrough(p);
        final world = fly.position + r * 250;
        final back = fly.project(world)!;
        expect((back - p).distance, lessThan(1e-3));
      }
    });

    test('a point behind the camera has no screen position', () {
      final fly = LakeCameraController(position: vm.Vector3(0, 10, 0))
        ..viewportSize = const Size(800, 600);
      Node().addComponent(fly);
      expect(fly.project(fly.position - fly.forward * 50), isNull);
    });
  });
}
