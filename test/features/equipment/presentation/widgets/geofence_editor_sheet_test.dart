import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/location_picker_map.dart';
import 'package:submersion/features/equipment/domain/services/geofence_radius_scale.dart';
import 'package:submersion/features/equipment/presentation/widgets/geofence_editor_sheet.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

void main() {
  DiveSite site() => const DiveSite(
    id: 'site-1',
    name: 'Breakwater',
    location: GeoPoint(36.62, -121.90),
  );

  testWidgets('save is disabled until a center is chosen', (tester) async {
    final overrides = await getBaseOverrides();
    overrides.add(sitesProvider.overrideWith((ref) async => <DiveSite>[]));

    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showGeofenceEditor(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final saveButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Save geofence'),
    );
    expect(saveButton.onPressed, isNull, reason: 'disabled without a center');
  });

  testWidgets('choosing a site anchors the center and enables save', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    overrides.add(sitesProvider.overrideWith((ref) async => [site()]));

    GeofenceDraft? result;
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showGeofenceEditor(context);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Pick the site from the dropdown; its coordinates become the center.
    await tester.tap(find.text('From dive site'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Breakwater').last);
    await tester.pumpAndSettle();

    // Center coordinates are now displayed and save is enabled.
    expect(find.textContaining('36.62000'), findsOneWidget);
    final saveButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Save geofence'),
    );
    expect(saveButton.onPressed, isNotNull);

    // Adjust the radius slider, then save and capture the returned draft.
    await tester.ensureVisible(find.byType(Slider));
    await tester.drag(find.byType(Slider), const Offset(40, 0));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.widgetWithText(FilledButton, 'Save geofence'),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save geofence'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.latitude, 36.62);
    expect(result!.longitude, -121.90);
    // Label auto-seeded from the site name.
    expect(result!.label, 'Breakwater');
  });

  testWidgets('seeds fields from an initial geofence draft', (tester) async {
    final overrides = await getBaseOverrides();
    overrides.add(sitesProvider.overrideWith((ref) async => <DiveSite>[]));

    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showGeofenceEditor(
              context,
              initial: const GeofenceDraft(
                latitude: 10.0,
                longitude: 20.0,
                label: 'Seeded',
                radiusMeters: 30000,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // The seeded center makes save immediately available.
    expect(find.textContaining('10.00000'), findsOneWidget);
    expect(find.text('Seeded'), findsOneWidget);
    final saveButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Save geofence'),
    );
    expect(saveButton.onPressed, isNotNull);
  });

  group('the map and the larger radius (issue #5380)', () {
    Future<GeofenceDraft? Function()> openSeeded(
      WidgetTester tester, {
      double radiusMeters = 30000,
    }) async {
      final overrides = await getBaseOverrides();
      overrides.add(sitesProvider.overrideWith((ref) async => <DiveSite>[]));
      GeofenceDraft? result;
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          // The assertions read English labels.
          locale: const Locale('en'),
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showGeofenceEditor(
                  context,
                  initial: GeofenceDraft(
                    latitude: 10.0,
                    longitude: 20.0,
                    radiusMeters: radiusMeters,
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return () => result;
    }

    Future<void> save(WidgetTester tester) async {
      final button = find.widgetWithText(FilledButton, 'Save geofence');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    testWidgets('the slider reaches 500 km', (tester) async {
      final result = await openSeeded(tester);

      final slider = find.byType(Slider);
      await tester.ensureVisible(slider);
      await tester.drag(slider, const Offset(2000, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('Radius: 500'), findsOneWidget);
      await save(tester);

      expect(result()!.radiusMeters, 500000);
    });

    testWidgets('the slider is logarithmic: its middle is about 16 km', (
      tester,
    ) async {
      final result = await openSeeded(tester);

      final slider = find.byType(Slider);
      await tester.ensureVisible(slider);
      await tester.tap(slider);
      await tester.pumpAndSettle();
      await save(tester);

      expect(result()!.radiusMeters, 16000);
    });

    testWidgets('the map draws the fence circle to scale', (tester) async {
      await openSeeded(tester);

      final circles = tester
          .widget<CircleLayer>(find.byType(CircleLayer))
          .circles;
      expect(circles, hasLength(1));
      expect(circles.single.point, const LatLng(10.0, 20.0));
      expect(circles.single.radius, 30000);
      expect(circles.single.useRadiusInMeter, isTrue);
    });

    testWidgets('dragging the edge handle outward grows the radius', (
      tester,
    ) async {
      final result = await openSeeded(tester);

      final handle = find.bySemanticsLabel('Drag to resize the radius');
      expect(handle, findsOneWidget);
      await tester.drag(handle, const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CircleLayer>(find.byType(CircleLayer))
            .circles
            .single
            .radius,
        greaterThan(30000),
      );
      await save(tester);

      expect(result()!.radiusMeters, greaterThan(30000));
      // Snapped to a round step.
      expect(result()!.radiusMeters % 1000, 0);
    });

    testWidgets('zoomed out past the circle, the handle steps aside', (
      tester,
    ) async {
      await openSeeded(tester, radiusMeters: 500);

      // A 500 m circle framed, then the map zoomed out to the world.
      final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
      map.mapController!.move(const LatLng(10, 20), 2);
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Drag to resize the radius'), findsNothing);
    });

    testWidgets('a screen reader can step the handle up and down', (
      tester,
    ) async {
      final result = await openSeeded(tester);

      final handle = find.semantics.byLabel('Drag to resize the radius');
      final node = tester.getSemantics(
        find.bySemanticsLabel('Drag to resize the radius'),
      );
      expect(node.value, contains('30'));
      tester.semantics.performAction(handle, SemanticsAction.increase);
      await tester.pumpAndSettle();
      final grown = tester
          .widget<CircleLayer>(find.byType(CircleLayer))
          .circles
          .single
          .radius;
      expect(grown, GeofenceRadiusScale.nudge(30000, up: true));

      tester.semantics.performAction(
        find.semantics.byLabel('Drag to resize the radius'),
        SemanticsAction.decrease,
      );
      await tester.pumpAndSettle();
      await save(tester);

      expect(
        result()!.radiusMeters,
        GeofenceRadiusScale.nudge(grown, up: false),
      );
    });

    testWidgets('dragging the edge handle inward shrinks the radius', (
      tester,
    ) async {
      final result = await openSeeded(tester);

      await tester.drag(
        find.bySemanticsLabel('Drag to resize the radius'),
        const Offset(-20, 0),
      );
      await tester.pumpAndSettle();
      await save(tester);

      expect(result()!.radiusMeters, lessThan(30000));
    });

    testWidgets('an inward drag keeps the handle down to a small circle', (
      tester,
    ) async {
      final result = await openSeeded(tester);

      // The fit centres the circle in the map, so the handle starts one
      // on-screen radius east of the map's centre.
      final start = tester.getCenter(
        find.bySemanticsLabel('Drag to resize the radius'),
      );
      final centre = tester.getCenter(find.byType(FlutterMap));
      final onScreenRadius = start.dx - centre.dx;
      const stopShort = 12.0;
      final gesture = await tester.startGesture(start);
      for (var dx = onScreenRadius; dx > stopShort; dx -= 4) {
        await gesture.moveBy(const Offset(-4, 0));
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
      await save(tester);

      // Well inside where the handle used to step aside (44 px out).
      expect(
        result()!.radiusMeters,
        lessThan(30000 * (stopShort + 8) / onScreenRadius),
      );
    });

    testWidgets('at 500 km the handle offers a screen reader only decrease', (
      tester,
    ) async {
      await openSeeded(tester, radiusMeters: 500000);

      final data = tester
          .getSemantics(find.bySemanticsLabel('Drag to resize the radius'))
          .getSemanticsData();
      expect(data.hasAction(SemanticsAction.increase), isFalse);
      expect(data.hasAction(SemanticsAction.decrease), isTrue);
    });

    testWidgets('at 500 m the handle offers a screen reader only increase', (
      tester,
    ) async {
      await openSeeded(tester, radiusMeters: 500);

      final data = tester
          .getSemantics(find.bySemanticsLabel('Drag to resize the radius'))
          .getSemanticsData();
      expect(data.hasAction(SemanticsAction.increase), isTrue);
      expect(data.hasAction(SemanticsAction.decrease), isFalse);
    });

    testWidgets('tapping the map sets the centre and enables save', (
      tester,
    ) async {
      final overrides = await getBaseOverrides();
      overrides.add(sitesProvider.overrideWith((ref) async => <DiveSite>[]));
      GeofenceDraft? result;
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          // The assertions read English labels.
          locale: const Locale('en'),
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showGeofenceEditor(context);
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(CircleLayer), findsNothing);

      await tester.tap(find.byType(FlutterMap));
      // A map tap waits out the double-tap window before it lands.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.byType(CircleLayer), findsOneWidget);
      // The first centre is framed, so the circle has room for its handle.
      expect(
        find.bySemanticsLabel('Drag to resize the radius'),
        findsOneWidget,
      );
      await save(tester);
      expect(result, isNotNull);
      expect(result!.radiusMeters, 15000);
    });

    Future<GeofenceDraft? Function()> openBlank(WidgetTester tester) async {
      final overrides = await getBaseOverrides();
      overrides.add(sitesProvider.overrideWith((ref) async => <DiveSite>[]));
      GeofenceDraft? result;
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          // The assertions read English labels.
          locale: const Locale('en'),
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showGeofenceEditor(context);
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return () => result;
    }

    testWidgets('Show my location centres the fence and frames it', (
      tester,
    ) async {
      final result = await openBlank(tester);

      // The corner control hands the device's fix to the map.
      tester
          .widget<MapCornerControls>(find.byType(MapCornerControls))
          .onLocated!(const LatLng(-8.27, 115.6));
      await tester.pumpAndSettle();

      final circle = tester
          .widget<CircleLayer>(find.byType(CircleLayer))
          .circles
          .single;
      expect(circle.point, const LatLng(-8.27, 115.6));
      // Framed: the circle has room for its handle.
      expect(
        find.bySemanticsLabel('Drag to resize the radius'),
        findsOneWidget,
      );
      await save(tester);
      expect(result()!.latitude, -8.27);
    });

    testWidgets('a dropped pin centres the fence and names it', (tester) async {
      final result = await openBlank(tester);

      await tester.tap(find.text('Drop a pin'));
      await tester.pumpAndSettle();
      expect(find.byType(LocationPickerMap), findsOneWidget);
      tester
          .state<NavigatorState>(find.byType(Navigator).last)
          .pop(
            const PickedLocation(
              latitude: 12.1,
              longitude: -68.9,
              place: PlaceLookup(locality: 'Kralendijk'),
            ),
          );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<CircleLayer>(find.byType(CircleLayer))
            .circles
            .single
            .point,
        const LatLng(12.1, -68.9),
      );
      expect(
        find.bySemanticsLabel('Drag to resize the radius'),
        findsOneWidget,
      );
      await save(tester);
      expect(result()!.label, 'Kralendijk');
      expect(result()!.longitude, -68.9);
    });
  });
}
