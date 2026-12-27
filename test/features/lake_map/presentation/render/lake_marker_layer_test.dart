import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart' show CameraControls, Node;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';

LakeMarker _marker(
  String id, {
  LakeMarkerKind kind = LakeMarkerKind.site,
  double? depthMeters = 0,
}) => LakeMarker(
  id: id,
  label: id,
  longitude: 9.05,
  latitude: 47.05,
  depthMeters: depthMeters,
  kind: kind,
);

void main() {
  group('placement', () {
    final frame = LocalFrame(9.05, 47.05);

    /// The height each of [markers] is placed at, over a bed at [ground].
    List<double> heights(List<LakeMarker> markers, double? ground) {
      final out = <double>[];
      LakeMarkerPlacement(markers, frame: frame, exaggeration: 2).project((p) {
        out.add(p.y);
        return Offset.zero;
      }, groundAt: (_, _) => ground);
      return out;
    }

    test('a recorded depth counts, exaggerated like the terrain', () {
      expect(heights([_marker('a'), _marker('b', depthMeters: 18)], -80), [
        0,
        -36,
      ]);
    });

    test('a marker without a depth stands on the bed', () {
      final wreck = [_marker('wreck', depthMeters: null)];
      expect(heights(wreck, -80), [-80]);
      expect(heights(wreck, null), [0], reason: 'terrain not loaded yet');
      expect(heights(wreck, 12), [0], reason: 'on land');
    });

    test('a marker behind the camera has no position', () {
      final at = LakeMarkerPlacement(
        [_marker('a')],
        frame: frame,
        exaggeration: 1,
      ).project((_) => null, groundAt: (_, _) => null);
      expect(at, [null]);
    });
  });

  group('in the camera controls', () {
    const middle = Offset(400, 300);

    /// The layer as the lake view builds it, over a stand-in for the scene.
    Future<
      ({LakeCameraController camera, List<String> opened, List<String> near})
    >
    pumpLayer(
      WidgetTester tester,
      Map<LakeMarker, Offset?> markers, {
      bool features = true,
    }) async {
      final camera = LakeCameraController(position: vm.Vector3(0, 100, 0));
      Node(name: 'camera').addComponent(camera);
      final positions = ValueNotifier(markers.values.toList());
      addTearDown(positions.dispose);
      final opened = <String>[];
      final near = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: CameraControls(
            controller: camera,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Colors.black),
                LakeMarkerLayer(
                  markers: markers.keys.toList(),
                  positions: positions,
                  onFeatureTap: features ? (m) => near.add(m.id) : null,
                  builder: (_, marker) => GestureDetector(
                    onTap: () => opened.add(marker.id),
                    child: ColoredBox(
                      color: Colors.white,
                      child: SizedBox.square(
                        key: ValueKey(marker.id),
                        dimension: 20,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return (camera: camera, opened: opened, near: near);
    }

    testWidgets('a marker stands with its bottom centre on its spot', (
      tester,
    ) async {
      await pumpLayer(tester, {_marker('a'): middle, _marker('gone'): null});
      final rect = tester.getRect(find.byKey(const ValueKey('a')));
      expect(rect.bottomCenter, middle);
      expect(find.byKey(const ValueKey('gone')), findsNothing);
    });

    testWidgets('a drag that starts on a marker still turns the camera, and '
        'a tap opens the marker', (tester) async {
      final layer = await pumpLayer(tester, {_marker('a'): middle});
      final marker = find.byKey(const ValueKey('a'));
      layer.camera.update(1);
      final before = layer.camera.forward.clone();
      await tester.drag(marker, const Offset(120, 40));
      await tester.pump();
      layer.camera.update(1);
      expect((layer.camera.forward - before).length, greaterThan(1e-3));
      expect(layer.opened, isEmpty);

      await tester.tap(marker);
      expect(layer.opened, ['a']);
    });

    testWidgets('the wheel over a marker still zooms', (tester) async {
      final layer = await pumpLayer(tester, {_marker('a'): middle});
      final before = layer.camera.position.clone();
      final mouse = TestPointer(9, PointerDeviceKind.mouse);
      final at = tester.getCenter(find.byKey(const ValueKey('a')));
      await tester.sendEventToBinding(mouse.hover(at));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
      await tester.pump();
      layer.camera.update(1);
      expect((layer.camera.position - before).length, greaterThan(1e-3));
    });

    testWidgets('a tap beside a feature opens the nearest one', (tester) async {
      LakeMarker feature(String id) =>
          _marker(id, kind: LakeMarkerKind.feature);
      final layer = await pumpLayer(tester, {
        feature('mooring'): middle,
        feature('wreck'): middle + const Offset(50, 0),
        _marker('site'): middle + const Offset(0, 100),
      });
      // The middle of the mooring's glyph, which stands on its spot.
      final glyph = tester.getCenter(find.byKey(const ValueKey('mooring')));

      await tester.tapAt(glyph + const Offset(18, 0));
      expect(layer.near, ['mooring']);
      // Within reach of both: the closer one.
      await tester.tapAt(glyph + const Offset(30, 0));
      expect(layer.near, ['mooring', 'wreck']);
      // Right on the glyph it is the marker's own tap, once.
      await tester.tapAt(glyph);
      expect(layer.opened, ['mooring']);
      expect(layer.near, hasLength(2));
      // Out of reach, and beside a site, whose label is large enough.
      await tester.tapAt(glyph - const Offset(30, 0));
      await tester.tapAt(middle + const Offset(20, 90));
      expect(layer.near, hasLength(2));
      expect(layer.opened, hasLength(1));
    });

    testWidgets('without a feature handler there are no touch areas', (
      tester,
    ) async {
      final layer = await pumpLayer(tester, {
        _marker('wreck', kind: LakeMarkerKind.feature): middle,
      }, features: false);
      await tester.tapAt(middle + const Offset(18, -10));
      expect(layer.near, isEmpty);
      expect(layer.opened, isEmpty);
    });
  });

  testWidgets('markers stand on their spot, follow it and leave the screen', (
    tester,
  ) async {
    const markers = [
      LakeMarker(id: 'a', label: 'A', longitude: 9, latitude: 47),
      LakeMarker(id: 'b', label: 'B', longitude: 9, latitude: 47),
    ];
    final positions = ValueNotifier<List<Offset?>>(const [
      Offset(100, 200),
      null,
    ]);
    addTearDown(positions.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: LakeMarkerLayer(
          markers: markers,
          positions: positions,
          builder: (_, m) =>
              SizedBox(key: ValueKey(m.id), width: 40, height: 20),
        ),
      ),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('a'))).bottomCenter,
      const Offset(100, 200),
    );
    expect(find.byKey(const ValueKey('b')), findsNothing);

    // One position more than there are markers: sites changed meanwhile.
    positions.value = const [null, Offset(300, 250), Offset(1, 1)];
    await tester.pump();
    expect(find.byKey(const ValueKey('a')), findsNothing);
    expect(
      tester.getRect(find.byKey(const ValueKey('b'))).bottomCenter,
      const Offset(300, 250),
    );
  });

  test('a spot far outside the view has no marker', () {
    const view = Size(400, 300);
    expect(
      LakeMarkerLayer.onScreen(const [
        Offset(200, 150),
        null, // behind the eye
        Offset(-40, 150), // half of its label still shows
        Offset(200, 340), // below the view, its label in it
        Offset(-900, 150),
        Offset(200, 5000),
        Offset(double.infinity, 150),
      ], view),
      const [
        Offset(200, 150),
        null,
        Offset(-40, 150),
        Offset(200, 340),
        null,
        null,
        null,
      ],
    );
  });

  testWidgets('a marker stays itself when one before it leaves', (
    tester,
  ) async {
    const markers = [
      LakeMarker(id: 'a', label: 'A', longitude: 9, latitude: 47),
      LakeMarker(id: 'b', label: 'B', longitude: 9, latitude: 47),
    ];
    final positions = ValueNotifier<List<Offset?>>(const [
      Offset(100, 200),
      Offset(300, 250),
    ]);
    addTearDown(positions.dispose);
    final tapped = <String>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: LakeMarkerLayer(
          markers: markers,
          positions: positions,
          builder: (_, m) => GestureDetector(
            onTap: () => tapped.add(m.id),
            child: Container(
              width: 40,
              height: 20,
              color: const Color(0xFF000000),
            ),
          ),
        ),
      ),
    );
    // A finger on B, while A leaves the view.
    final finger = await tester.startGesture(const Offset(300, 240));
    positions.value = const [null, Offset(300, 250)];
    await tester.pump();
    await finger.up();
    expect(tapped, ['b']);
  });

  test('a finger on a glyph or its name means the marker', () {
    const markers = [
      LakeMarker(id: 'a', label: 'A', longitude: 9, latitude: 47),
      LakeMarker(id: 'b', label: 'B', longitude: 9, latitude: 47),
      LakeMarker(id: 'c', label: 'C', longitude: 9, latitude: 47),
    ];
    const at = [Offset(100, 100), Offset(130, 100), null];
    String? id(Offset p) => LakeMarkerLayer.markerAt(p, markers, at)?.id;
    expect(id(const Offset(100, 100)), 'a');
    expect(id(const Offset(98, 70)), 'a');
    expect(id(const Offset(125, 80)), 'b', reason: 'the nearer one');
    expect(id(const Offset(100, 120)), isNull);
    expect(id(const Offset(100, 30)), isNull);
    expect(id(const Offset(200, 100)), isNull);
  });

  test('a finger means a dot only right on it, and a long name all along', () {
    LakeMarker marker(LakeMarkerKind kind, String label) => LakeMarker(
      id: 'm',
      label: label,
      longitude: 9,
      latitude: 47,
      kind: kind,
    );
    bool hit(LakeMarker m, Offset d) =>
        LakeMarkerLayer.markerAt(d, [m], const [Offset.zero]) != null;
    for (final kind in [LakeMarkerKind.pathMarker, LakeMarkerKind.diver]) {
      expect(hit(marker(kind, 'Turn'), const Offset(6, 6)), isTrue);
      expect(hit(marker(kind, 'Turn'), const Offset(0, -40)), isFalse);
    }
    final wreck = marker(LakeMarkerKind.feature, 'Wreck');
    expect(hit(wreck, const Offset(0, -10)), isTrue);
    expect(hit(wreck, const Offset(0, -40)), isFalse);
    final site = marker(LakeMarkerKind.site, 'The old boat house');
    expect(hit(site, const Offset(60, -34)), isTrue);
    expect(hit(site, const Offset(60, -10)), isFalse, reason: 'by the pin');
    expect(hit(site, const Offset(100, -34)), isFalse);
  });
}
