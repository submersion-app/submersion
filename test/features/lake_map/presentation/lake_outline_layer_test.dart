import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_outline_layer.dart';

import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

void main() {
  Future<List<String>> pumpMap(WidgetTester tester, double zoom) async {
    final opened = <String>[];
    final manifest = lakeManifest();
    await tester.pumpWidget(
      testApp(
        overrides: [
          lakeLocatorProvider.overrideWith(
            (ref) async => lakeLocator(manifest),
          ),
        ],
        child: SizedBox(
          width: 400,
          height: 400,
          child: FlutterMap(
            options: MapOptions(
              // Inside the fixture lake (47.0-47.1 N, 9.0-9.1 E).
              initialCenter: const LatLng(47.05, 9.05),
              initialZoom: zoom,
            ),
            children: [LakeOutlineLayer(onOpen: (_, id) => opened.add(id))],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return opened;
  }

  testWidgets('from its zoom on, tapping a lake opens it', (tester) async {
    final opened = await pumpMap(tester, 11);
    expect(find.byType(PolygonLayer<String>), findsNWidgets(2));
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pumpAndSettle();
    expect(opened, ['ch-test']);
  });

  testWidgets('zoomed out, the lakes are not marked', (tester) async {
    await pumpMap(tester, LakeOutlineLayer.minZoom - 1);
    expect(find.byType(PolygonLayer<String>), findsNothing);
  });
}
