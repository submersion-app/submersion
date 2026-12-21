import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_outline_layer.dart';

import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

void main() {
  /// Pumps a map over the fixture lake; returns the lakes opened and the
  /// taps the map itself received.
  Future<({List<String> opened, List<LatLng> mapTaps})> pumpMap(
    WidgetTester tester,
    double zoom, {
    LatLng center = const LatLng(47.05, 9.05), // inside the fixture lake
    FixedLakeCoverage? coverage,
    MapController? controller,
  }) async {
    final opened = <String>[];
    final mapTaps = <LatLng>[];
    final manifest = lakeManifest();
    await tester.pumpWidget(
      testApp(
        // The test reads the English catalog's text.
        locale: const Locale('en'),
        overrides: [
          lakeLocatorProvider.overrideWith(
            () => coverage ?? FixedLakeCoverage(lakeLocator(manifest)),
          ),
        ],
        child: SizedBox(
          width: 400,
          height: 400,
          child: FlutterMap(
            mapController: controller,
            options: MapOptions(
              initialCenter: center,
              initialZoom: zoom,
              onTap: (_, point) => mapTaps.add(point),
            ),
            children: [LakeOutlineLayer(onOpen: (_, id) => opened.add(id))],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (opened: opened, mapTaps: mapTaps);
  }

  testWidgets('tapping a lake offers it, and the map still gets the tap', (
    tester,
  ) async {
    final taps = await pumpMap(tester, 11);
    expect(find.byType(PolygonLayer<String>), findsNWidgets(2));
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    // The map takes a single tap once the double-tap window has passed.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(taps.opened, isEmpty, reason: 'a tap alone never leaves the map');
    expect(taps.mapTaps, hasLength(1), reason: 'closing a selection works');
    expect(find.text('Testsee in 3D'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('lakeOutlineOpen')));
    await tester.pumpAndSettle();
    expect(taps.opened, ['ch-test']);
  });

  testWidgets('a tap beside the lakes takes the offer back', (tester) async {
    // The fixture lake's west edge (9.0 E) runs through the middle.
    await pumpMap(tester, 11, center: const LatLng(47.05, 9.0));
    final map = tester.getRect(find.byType(FlutterMap));
    await tester.tapAt(map.center + const Offset(100, 0)); // in the lake
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lakeOutlineOpen')), findsOneWidget);
    await tester.tapAt(map.center - const Offset(100, 0)); // on land
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lakeOutlineOpen')), findsNothing);
  });

  testWidgets('zooming in to where lakes are marked asks for the lake pack, '
      'which nothing else may have done yet', (tester) async {
    final coverage = _CountingCoverage();
    final controller = MapController();
    addTearDown(controller.dispose);
    await pumpMap(
      tester,
      LakeOutlineLayer.minZoom - 1,
      coverage: coverage,
      controller: controller,
    );
    expect(coverage.asked, 0, reason: 'no lake is marked at this zoom');

    controller.move(const LatLng(47.05, 9.05), LakeOutlineLayer.minZoom);
    await tester.pumpAndSettle();
    final asked = coverage.asked;
    expect(asked, isPositive);

    // The map stays open: a later move asks again, for a fetch that failed.
    controller.move(const LatLng(47.06, 9.05), LakeOutlineLayer.minZoom);
    await tester.pumpAndSettle();
    expect(coverage.asked, greaterThan(asked));
  });

  testWidgets('zoomed out, the lakes are not marked', (tester) async {
    await pumpMap(tester, LakeOutlineLayer.minZoom - 1);
    expect(find.byType(PolygonLayer<String>), findsNothing);
  });
}

/// No coverage known yet; counts the fetches asked for.
class _CountingCoverage extends FixedLakeCoverage {
  _CountingCoverage() : super(null);

  int asked = 0;

  @override
  void refreshIfDue() => asked++;
}
