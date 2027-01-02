import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/insights/domain/map/map_view.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_panel.dart';
import 'package:submersion/features/insights/presentation/map/views/map_view_menu.dart';
import 'package:submersion/features/insights/presentation/pages/insights_map_page.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_view_providers.dart';

import '../../../../helpers/fake_hosts.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import 'insights_map_page_fixtures.dart';

/// Saved views on the page that owns the camera (issue #6431).
void main() {
  setUp(() async {
    await setUpTestDatabase();
    serveFakeHost('tile.openstreetmap.org');
  });
  tearDown(tearDownTestDatabase);

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  const egypt = MapViewCamera(
    latitude: 27.5,
    longitude: 34,
    zoom: 8,
    rotation: 20,
  );

  Future<MapController> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await mapPageOverrides(),
          mapViewDiverProvider.overrideWithValue('me'),
          insightsMapViewsReadProvider.overrideWith(
            (ref, diver) => [
              InsightsMapView(
                id: 'egypt',
                name: 'Egypt',
                setup: defaultMapViewSetup(),
                camera: egypt,
              ),
            ],
          ),
        ],
        child: const Scaffold(body: InsightsMapPage(embedded: true)),
      ),
    );
    await settle(tester);
    return tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
  }

  testWidgets('the View row heads the panel, above Your dives', (tester) async {
    await pumpPage(tester);
    final panel = find.byType(InsightsMapPanel);
    final view = find.descendant(of: panel, matching: find.byType(MapViewMenu));
    final dives = find.descendant(of: panel, matching: find.text('Your dives'));
    expect(
      tester.getBottomLeft(view).dy,
      lessThanOrEqualTo(tester.getTopLeft(dives).dy),
    );
  });

  testWidgets('picking a view eases the map to its place, turned as it was', (
    tester,
  ) async {
    final map = await pumpPage(tester);
    final before = map.camera.center;
    await tester.tap(find.byKey(const ValueKey('insights_map_view_menu')));
    await settle(tester);
    await tester.tap(find.text('Egypt'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(map.camera.center, isNot(before));
    expect(map.camera.center.latitude, isNot(closeTo(27.5, 0.01)));
    await settle(tester);
    expect(map.camera.center.latitude, closeTo(27.5, 0.01));
    expect(map.camera.center.longitude, closeTo(34, 0.01));
    expect(map.camera.zoom, closeTo(8, 0.01));
    expect(map.camera.rotation, closeTo(20, 0.01));
  });

  testWidgets('a view is saved from where the map looks', (tester) async {
    final map = await pumpPage(tester);
    map.moveAndRotate(const LatLng(12, -68), 9, 33);
    await settle(tester);
    final panel = tester.widget<InsightsMapPanel>(
      find.byType(InsightsMapPanel),
    );
    final camera = panel.readCamera();
    expect(camera.latitude, closeTo(12, 0.001));
    expect(camera.longitude, closeTo(-68, 0.001));
    expect((camera.zoom, camera.rotation), (9, 33));
  });
}
