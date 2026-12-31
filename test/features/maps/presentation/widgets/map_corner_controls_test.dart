import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/maps/presentation/widgets/map_compass_button.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';
import 'package:submersion/features/maps/presentation/widgets/map_layers_button.dart';
import 'package:submersion/features/maps/presentation/widgets/my_location_button.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

void main() {
  Future<void> pumpControls(
    WidgetTester tester, {
    MapController? controller,
    ValueChanged<LatLng>? onLocated,
    Widget? layersButton,
    VoidCallback? onFitAll,
    Widget? moreButton,
    Axis direction = Axis.vertical,
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      testApp(
        locale: locale,
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        ],
        child: Stack(
          children: [
            FlutterMap(
              mapController: controller,
              options: const MapOptions(
                initialCenter: LatLng(0, 0),
                initialZoom: 5,
              ),
              children: const [],
            ),
            Positioned(
              top: 8,
              right: 8,
              child: MapCornerControls(
                controller: controller,
                onLocated: onLocated,
                layersButton: layersButton,
                onFitAll: onFitAll,
                moreButton: moreButton,
                direction: direction,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a layers button of the caller\'s own replaces the menu', (
    tester,
  ) async {
    await pumpControls(
      tester,
      layersButton: const MapRoundControl(
        child: Icon(Icons.tune, key: ValueKey('own_layers')),
      ),
    );

    expect(find.byKey(const ValueKey('own_layers')), findsOneWidget);
    expect(find.byType(MapLayersButton), findsNothing);
  });

  testWidgets('a fit-all callback adds a button that calls it', (tester) async {
    var fits = 0;
    await pumpControls(tester, onFitAll: () => fits++);

    expect(find.byType(MapLayersButton), findsOneWidget);
    await tester.tap(find.byTooltip('Fit All Sites'));
    await tester.pump();
    expect(fits, 1);
  });

  testWidgets('the fit-all button shows a focus frame, not the full-screen '
      'arrows', (tester) async {
    await pumpControls(tester, onFitAll: () {});

    expect(kFitAllIcon, Icons.center_focus_weak);
    expect(
      find.descendant(
        of: find.byTooltip('Fit All Sites'),
        matching: find.byIcon(Icons.center_focus_weak),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.zoom_out_map), findsNothing);
  });

  testWidgets('a button of the map\'s own sits above the compass', (
    tester,
  ) async {
    const own = ValueKey('own_button');
    await pumpControls(
      tester,
      controller: MapController(),
      onLocated: (_) {},
      moreButton: const Icon(Icons.view_in_ar, key: own),
    );

    final locate = tester.getRect(find.byType(MyLocationButton));
    final more = tester.getRect(find.byKey(own));
    final compass = tester.getRect(find.byType(MapCompassButton));
    expect(more.top, greaterThan(locate.bottom));
    // The compass is hidden while north-up: a slot below it would float.
    expect(compass.top, greaterThan(more.bottom));
  });

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets('in a row the layers button stays in the corner '
        '(${locale.languageCode})', (tester) async {
      const own = ValueKey('own_button');
      const more = Icon(Icons.view_in_ar, key: own);
      await pumpControls(tester, moreButton: more, locale: locale);
      final column = tester.getRect(find.byType(MapCornerControls));
      expect(column.height, MapCornerControls.extent(2));

      await pumpControls(
        tester,
        moreButton: more,
        direction: Axis.horizontal,
        locale: locale,
      );
      final row = tester.getRect(find.byType(MapCornerControls));
      final layers = tester.getRect(find.byType(MapLayersButton));
      expect(row.width, MapCornerControls.extent(2));
      expect(row.height, MapCornerControls.extent(1));
      expect(row.topRight, column.topRight);
      expect(layers.right, row.right);
      expect(tester.getRect(find.byKey(own)).right, lessThan(layers.left));
    });
  }

  testWidgets('no fit-all callback, no fit-all button', (tester) async {
    await pumpControls(tester);

    expect(find.byTooltip('Fit All Sites'), findsNothing);
  });

  testWidgets('without a controller shows only the map style button', (
    tester,
  ) async {
    await pumpControls(tester);

    expect(find.byType(MapLayersButton), findsOneWidget);
    expect(find.byType(MapCompassButton), findsNothing);
    expect(find.byType(MyLocationButton), findsNothing);
  });

  testWidgets('with a controller stacks the compass below the style button', (
    tester,
  ) async {
    await pumpControls(tester, controller: MapController());

    expect(find.byType(MapLayersButton), findsOneWidget);
    expect(find.byType(MapCompassButton), findsOneWidget);
    // The style button is always visible, so it takes the top slot; the
    // compass is hidden while north-up and must not leave a gap above it.
    expect(
      tester.getTopLeft(find.byType(MapLayersButton)).dy,
      lessThan(tester.getTopLeft(find.byType(MapCompassButton)).dy),
    );
  });

  testWidgets(
    'with onLocated puts Show my location between style and compass',
    (tester) async {
      await pumpControls(
        tester,
        controller: MapController(),
        onLocated: (_) {},
      );

      expect(find.byType(MyLocationButton), findsOneWidget);
      // Always visible, so it sits right under the style button; the compass,
      // hidden while north-up, keeps the bottom slot (#4808).
      final style = tester.getRect(find.byType(MapLayersButton));
      final locate = tester.getRect(find.byType(MyLocationButton));
      final compass = tester.getRect(find.byType(MapCompassButton));
      expect(locate.top, greaterThan(style.bottom));
      expect(compass.top, greaterThan(locate.bottom));
      expect(locate.size, style.size);
    },
  );
}
