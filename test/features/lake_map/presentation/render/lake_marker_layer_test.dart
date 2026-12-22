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
}
