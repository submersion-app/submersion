import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';

import '../../../../helpers/test_app.dart';
import 'map_layer_harness.dart';

MapMarkSpec _mark(String key, double lat, double lon, {String? text}) =>
    MapMarkSpec(
      key: key,
      point: LatLng(lat, lon),
      size: const Size.square(48),
      child: Text(text ?? 'mark $key'),
    );

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required List<MapMarkSpec> marks,
    required Object identity,
    MapMarkPlacement placement = MapMarkSlot.own,
  }) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: FlutterMap(
          options: const MapOptions(
            initialCenter: LatLng(0, 0),
            initialZoom: 3,
          ),
          children: [
            ClusteredMarksLayer(
              marks: marks,
              identity: identity,
              placement: placement,
              clusterBuilder: (context, keys) =>
                  Text('cluster ${(keys.toList()..sort()).join('+')}'),
            ),
          ],
        ),
      ),
    );
    await settleMap(tester);
  }

  testWidgets('two far marks draw two marks', (tester) async {
    final marks = [_mark('a', 0, -20), _mark('b', 0, 20)];
    await pump(tester, marks: marks, identity: marks);
    expect(find.text('mark a'), findsWidgets);
    expect(find.text('mark b'), findsWidgets);
    expect(find.textContaining('cluster'), findsNothing);
  });

  testWidgets('two marks at one point merge and the builder gets both keys', (
    tester,
  ) async {
    final marks = [_mark('a', 0, 0), _mark('b', 0, 0)];
    await pump(tester, marks: marks, identity: marks);
    expect(find.text('cluster a+b'), findsWidgets);
    expect(find.text('mark a'), findsNothing);
  });

  testWidgets('the same identity keeps the marker list', (tester) async {
    const identity = 'v1';
    await pump(tester, marks: [_mark('a', 0, 0)], identity: identity);
    await pump(
      tester,
      marks: [_mark('a', 0, 0, text: 'rebuilt')],
      identity: identity,
    );
    expect(find.text('mark a'), findsWidgets);
    expect(find.text('rebuilt'), findsNothing);
  });

  testWidgets('a new identity rebuilds the marker list', (tester) async {
    await pump(tester, marks: [_mark('a', 0, 0)], identity: 'v1');
    await pump(
      tester,
      marks: [_mark('a', 0, 0, text: 'rebuilt')],
      identity: 'v2',
    );
    expect(find.text('rebuilt'), findsWidgets);
    expect(find.text('mark a'), findsNothing);
  });

  testWidgets('a slot moves the mark off its position', (tester) async {
    final marks = [_mark('a', 0, 0)];
    await pump(tester, marks: marks, identity: 'own');
    final own = tester.getCenter(find.text('mark a').first);
    await pump(
      tester,
      marks: marks,
      identity: 'slot',
      placement: MapMarkSlot.records,
    );
    final slotted = tester.getCenter(find.text('mark a').first);
    // Above right of the position.
    expect(slotted.dx, greaterThan(own.dx));
    expect(slotted.dy, lessThan(own.dy));
  });

  testWidgets('no marks draw nothing', (tester) async {
    await pump(tester, marks: const [], identity: 'none');
    expect(tester.takeException(), isNull);
  });
}
