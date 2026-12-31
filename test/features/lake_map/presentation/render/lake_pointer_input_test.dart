import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_chart_camera.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_pointer_input.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_spot_input.dart';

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

  testWidgets('a moving pinch holds the chart spot between the fingers', (
    tester,
  ) async {
    final chart = LakeChartCameraController(position: vm.Vector3(0, 500, 0));
    Node(name: 'chart').addComponent(chart);
    await tester.pumpWidget(
      MaterialApp(
        home: LakePointerInput(
          camera: chart,
          child: const ColoredBox(
            color: Colors.black,
            child: SizedBox.expand(),
          ),
        ),
      ),
    );
    chart.groundAt = (_, _) => 0;
    final a = await tester.startGesture(const Offset(300, 300));
    final b = await tester.startGesture(const Offset(500, 300));
    // Past the slop, so that every move from here on reaches the camera.
    await b.moveBy(const Offset(60, 0));
    final held = chart.groundUnder(chart.zoomFocus!)!;
    final height = chart.position.y;
    for (var i = 0; i < 5; i++) {
      await a.moveBy(const Offset(10, 20));
      await b.moveBy(const Offset(40, 20));
    }
    expect(chart.position.y, lessThan(height));
    final now = chart.groundUnder(chart.zoomFocus!)!;
    expect((now - held).length, lessThan(1e-2));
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

  testWidgets('the tap input below leaves the turn and the pinch focus', (
    tester,
  ) async {
    final camera = LakeCameraController(position: vm.Vector3(0, 100, 0));
    Node(name: 'camera').addComponent(camera);
    await tester.pumpWidget(
      MaterialApp(
        home: LakePointerInput(
          camera: camera,
          // As LakeTerrainView builds it.
          child: LakeSpotInput(
            onPress: (_) {},
            onTap: () {},
            onHover: (_) {},
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    final a = await tester.startGesture(centre - const Offset(100, 0));
    final b = await tester.startGesture(centre + const Offset(100, 0));
    expect(camera.zoomFocus, centre);
    for (var d = 10; d <= 60; d += 10) {
      await b.moveTo(centre + Offset.fromDirection(d * math.pi / 180, 100));
    }
    expect(camera.rotating, isTrue);
    await a.up();
    await b.up();
  });

  group('over a dive site marker', () {
    Future<(LakeCameraController, int Function())> showMarker(
      WidgetTester tester,
    ) async {
      final camera = LakeCameraController(position: vm.Vector3(0, 100, 0));
      Node(name: 'camera').addComponent(camera);
      final positions = ValueNotifier<List<Offset?>>(const [centre]);
      addTearDown(positions.dispose);
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: LakePointerInput(
            camera: camera,
            // As LakeTerrainView builds it.
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Colors.black),
                LakeMarkerLayer(
                  markers: const [
                    LakeMarker(id: 'a', label: 'A', longitude: 9, latitude: 47),
                  ],
                  positions: positions,
                  builder: (_, _) => GestureDetector(
                    onTap: () => taps++,
                    child: const ColoredBox(
                      color: Colors.red,
                      child: SizedBox(width: 60, height: 60),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return (camera, () => taps);
    }

    const onMarker = Offset(400, 270);

    testWidgets('the wheel still zooms', (tester) async {
      final (camera, _) = await showMarker(tester);
      final before = camera.position;
      final mouse = TestPointer(9, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(mouse.hover(onMarker));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
      expect((camera.position - before).length, greaterThan(0.1));
    });

    testWidgets('a drag still looks around', (tester) async {
      final (camera, taps) = await showMarker(tester);
      camera.update(1);
      final before = camera.forward;
      await tester.dragFrom(onMarker, const Offset(120, 0));
      camera.update(1);
      expect((camera.forward - before).length, greaterThan(0.01));
      expect(taps(), 0);
    });

    testWidgets('a tap opens the site', (tester) async {
      final (_, taps) = await showMarker(tester);
      await tester.tapAt(onMarker);
      expect(taps(), 1);
    });
  });

  group('keyboard', () {
    Future<(LakeCameraController, int Function())> showPage(
      WidgetTester tester,
    ) async {
      final camera = LakeCameraController(position: vm.Vector3(0, 100, 0));
      Node(name: 'camera').addComponent(camera);
      var back = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: CallbackShortcuts(
            bindings: {
              for (final meta in [true, false])
                SingleActivator(
                  LogicalKeyboardKey.keyW,
                  meta: meta,
                  control: !meta,
                ): () =>
                    back++,
            },
            child: Scaffold(
              appBar: AppBar(
                actions: [
                  IconButton(onPressed: () {}, icon: const Icon(Icons.home)),
                ],
              ),
              body: LakePointerInput(
                camera: camera,
                child: const ColoredBox(
                  color: Colors.black,
                  child: SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return (camera, () => back);
    }

    /// How far a held W carries the camera.
    Future<double> fly(WidgetTester tester, LakeCameraController camera) async {
      final before = camera.position;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
      camera.update(0.1);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
      return (camera.position - before).length;
    }

    for (final modifier in [
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.metaLeft,
    ]) {
      testWidgets('${modifier.keyLabel} and W is the app shortcut', (
        tester,
      ) async {
        final (camera, back) = await showPage(tester);
        await tester.sendKeyDownEvent(modifier);
        expect(await fly(tester, camera), 0);
        await tester.sendKeyUpEvent(modifier);
        expect(back(), 1);
        expect(await fly(tester, camera), greaterThan(0));
      });
    }

    testWidgets('a modifier touched while flying leaves the page open', (
      tester,
    ) async {
      final (camera, back) = await showPage(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyW);
      }
      expect(back(), 0);
      final before = camera.position;
      camera.update(0.1);
      expect((camera.position - before).length, greaterThan(0));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
      // Pressed anew, it is the shortcut.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
      expect(back(), 1);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });

    testWidgets('a key held while the focus left no longer counts as flying', (
      tester,
    ) async {
      final (camera, back) = await showPage(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
      camera.releaseInput();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyW);
      expect(back(), 1);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });

    testWidgets('a click on the map brings the flying keys back', (
      tester,
    ) async {
      final (camera, _) = await showPage(tester);
      expect(await fly(tester, camera), greaterThan(0));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(await fly(tester, camera), 0, reason: 'the button has the focus');
      await tester.tapAt(centre);
      await tester.pump();
      expect(await fly(tester, camera), greaterThan(0));
    });
  });

  group('inside a scrolling page', () {
    Future<(LakeCameraController, ScrollController)> showCard(
      WidgetTester tester,
    ) async {
      final camera = LakeCameraController(position: vm.Vector3(0, 100, 0));
      Node(name: 'camera').addComponent(camera);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ListView(
            controller: scroll,
            children: [
              SizedBox(
                height: 400,
                child: LakePointerInput(
                  camera: camera,
                  insideScrollingPage: true,
                  child: const ColoredBox(color: Colors.black),
                ),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      );
      await tester.pump();
      return (camera, scroll);
    }

    Future<void> wheel(WidgetTester tester) async {
      final mouse = TestPointer(9, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(mouse.hover(const Offset(400, 200)));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
      await tester.pump();
    }

    testWidgets('the wheel scrolls the page, not the map', (tester) async {
      final (camera, scroll) = await showCard(tester);
      final before = camera.position;
      await wheel(tester);
      expect(scroll.offset, 100);
      expect((camera.position - before).length, 0);
    });

    testWidgets('with Ctrl held it zooms and the page stays', (tester) async {
      final (camera, scroll) = await showCard(tester);
      final before = camera.position;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await wheel(tester);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(scroll.offset, 0);
      expect((camera.position - before).length, greaterThan(0.1));
    });

    testWidgets('the keys stay with the page until the map is clicked', (
      tester,
    ) async {
      final (camera, _) = await showCard(tester);
      Future<double> fly() async {
        final before = camera.position;
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
        camera.update(0.1);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
        return (camera.position - before).length;
      }

      expect(await fly(), 0);
      await tester.tapAt(const Offset(400, 200));
      await tester.pump();
      expect(await fly(), greaterThan(0));
    });
  });
}
