import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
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
    String name = 'Testsee',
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
            () =>
                coverage ??
                FixedLakeCoverage(lakeLocator(manifest, name: name)),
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
    expect(find.text('Lake map of Testsee'), findsOneWidget);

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

  testWidgets('moving the map keeps the outline layers, which project every '
      'lake again for a new widget', (tester) async {
    final controller = MapController();
    addTearDown(controller.dispose);
    await pumpMap(tester, 11, controller: controller);
    List<Widget> layers() =>
        tester.widgetList(find.byType(PolygonLayer<String>)).toList();
    Offset west() => MapCamera.of(
      tester.element(find.byType(PolygonLayer<String>).first),
    ).latLngToScreenOffset(const LatLng(47.05, 9.0));
    final before = layers();
    final edge = west();
    controller.move(const LatLng(47.05, 9.06), 11);
    await tester.pumpAndSettle();
    expect(layers()[0], same(before[0]));
    expect(layers()[1], same(before[1]));
    expect(west().dx, lessThan(edge.dx), reason: 'they follow the camera');
  });

  group('only the lakes around the view become map layers', () {
    /// A pack of lakes, each a tenth of a degree wide, by the longitude of
    /// its west edge.
    LakeLocator pack(Map<String, double> lakes) => LakeLocator(
      manifest: lakeManifest(
        waters: [for (final id in lakes.keys) lakeWater(id: id, name: id)],
      ),
      outlines: [
        for (final MapEntry(key: id, value: west) in lakes.entries)
          LakeOutline(
            waterId: id,
            name: id,
            polygons: [
              LakePolygon(
                outer: [
                  GeoPoint(47.0, west),
                  GeoPoint(47.0, west + 0.1),
                  GeoPoint(47.1, west + 0.1),
                  GeoPoint(47.1, west),
                  GeoPoint(47.0, west),
                ],
              ),
            ],
          ),
      ],
    );

    PolygonLayer<String> lakes(WidgetTester tester) => tester
        .widgetList<PolygonLayer<String>>(find.byType(PolygonLayer<String>))
        .last;
    List<String?> ids(WidgetTester tester) => [
      for (final p in lakes(tester).polygons) p.hitValue,
    ];

    testWidgets('a lake far away is left out until the map goes there', (
      tester,
    ) async {
      final controller = MapController();
      addTearDown(controller.dispose);
      await pumpMap(
        tester,
        11,
        coverage: FixedLakeCoverage(pack({'here': 9.0, 'far': 14.0})),
        controller: controller,
      );
      expect(ids(tester), ['here']);

      controller.move(const LatLng(47.05, 14.05), 11);
      await tester.pumpAndSettle();
      expect(ids(tester), ['far']);
      await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Lake map of far'), findsOneWidget);
    });

    testWidgets('with none around, nothing is drawn and a tap offers none', (
      tester,
    ) async {
      final controller = MapController();
      addTearDown(controller.dispose);
      await pumpMap(
        tester,
        11,
        coverage: FixedLakeCoverage(pack({'here': 9.0})),
        controller: controller,
      );
      final middle = tester.getCenter(find.byType(FlutterMap));
      await tester.tapAt(middle);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Lake map of here'), findsOneWidget);

      // The Red Sea: the lake tapped last must not stick to the pointer.
      controller.move(const LatLng(27, 34), 11);
      await tester.pumpAndSettle();
      expect(ids(tester), isEmpty);
      await tester.tapAt(middle);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('lakeOutlineOpen')), findsNothing);
    });

    testWidgets('a zoom level further in drops the lakes now out of reach', (
      tester,
    ) async {
      final controller = MapController();
      addTearDown(controller.dispose);
      await pumpMap(
        tester,
        10,
        coverage: FixedLakeCoverage(pack({'here': 9.0, 'near': 9.4})),
        controller: controller,
      );
      expect(ids(tester), ['here', 'near']);
      controller.move(const LatLng(47.05, 9.05), 14);
      await tester.pumpAndSettle();
      expect(ids(tester), ['here']);
    });
  });

  testWidgets('the button stays clear of the controls laid over the top '
      'corners, whatever the name', (tester) async {
    await pumpMap(
      tester,
      11,
      name: 'Lago di Lugano, Ceresio, bacino settentrionale e meridionale',
    );
    final map = tester.getRect(find.byType(FlutterMap));
    await tester.tapAt(map.center);
    // The map takes a single tap once the double-tap window has passed.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    final button = tester.getRect(
      find.byKey(const ValueKey('lakeOutlineOpen')),
    );
    // The pages' control card: 8 from the top, 48 dp buttons, padding 2 and
    // a card margin of 4 on both sides.
    expect(button.top - map.top, greaterThanOrEqualTo(8 + 48 + 2 * 2 + 2 * 4));
    // The round buttons under it: 8 from the edge, 48 wide.
    expect(map.right - button.right, greaterThanOrEqualTo(8 + 48));
    expect(button.left - map.left, greaterThanOrEqualTo(8 + 48));
    expect(tester.takeException(), isNull);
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
  void refreshIfDue({bool retryNow = false}) => asked++;
}
