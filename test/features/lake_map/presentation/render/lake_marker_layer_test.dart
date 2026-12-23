import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';

void main() {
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
}
