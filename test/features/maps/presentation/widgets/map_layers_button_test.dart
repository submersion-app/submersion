import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/features/maps/presentation/widgets/map_layers_button.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

void main() {
  late MockSettingsNotifier notifier;

  Future<void> pumpButton(
    WidgetTester tester, {
    MapStyle initial = MapStyle.openStreetMap,
    Size? surface,
  }) async {
    if (surface != null) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = surface;
      addTearDown(tester.view.reset);
    }
    notifier = MockSettingsNotifier(
      const AppSettings().copyWith(mapStyle: initial),
    );
    await tester.pumpWidget(
      // Pinned to English so the label finders are deterministic.
      testApp(
        locale: const Locale('en'),
        overrides: [settingsProvider.overrideWith((ref) => notifier)],
        child: const Align(
          alignment: Alignment.topRight,
          child: MapLayersButton(),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byType(MapLayersButton));
    await tester.pumpAndSettle();
  }

  ListTile basemapTile(WidgetTester tester, String label) =>
      tester.widget<ListTile>(
        find.ancestor(of: find.text(label), matching: find.byType(ListTile)),
      );

  testWidgets('shows a layers button labelled for screen readers', (
    tester,
  ) async {
    await pumpButton(tester);

    expect(find.byIcon(Icons.layers_outlined), findsOneWidget);
    expect(find.byTooltip('Map layers'), findsOneWidget);
  });

  testWidgets('lists the four basemaps with the current one selected', (
    tester,
  ) async {
    await pumpButton(tester, initial: MapStyle.openTopoMap);
    await openMenu(tester);

    expect(find.text('Basemap'), findsOneWidget);
    for (final label in [
      'Street Map',
      'Topographic',
      'Satellite',
      'Nautical',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(basemapTile(tester, 'Topographic').selected, isTrue);
    expect(basemapTile(tester, 'Street Map').selected, isFalse);
  });

  testWidgets('choosing a basemap saves it and keeps the menu open', (
    tester,
  ) async {
    await pumpButton(tester);
    await openMenu(tester);

    await tester.tap(find.text('Nautical'));
    await tester.pumpAndSettle();

    expect(notifier.state.mapStyle, MapStyle.nautical);
    expect(basemapTile(tester, 'Nautical').selected, isTrue);
  });

  testWidgets('lists the chart overlays with what each one shows', (
    tester,
  ) async {
    await pumpButton(tester);
    await openMenu(tester);

    expect(find.text('Chart overlays'), findsOneWidget);
    expect(find.text('Seamarks'), findsOneWidget);
    expect(find.text('Buoys, lights and wrecks'), findsOneWidget);
    expect(find.text('NOAA charts'), findsOneWidget);
    expect(find.text('US waters only'), findsOneWidget);
    expect(find.text('Depth contours'), findsOneWidget);
    expect(find.text('Zoom in near the coast'), findsOneWidget);
  });

  testWidgets('each overlay switch saves its own setting', (tester) async {
    await pumpButton(tester);
    await openMenu(tester);

    await tester.tap(find.text('Seamarks'));
    await tester.pumpAndSettle();
    expect(notifier.state.mapSeamarks, isTrue);
    expect(notifier.state.mapNoaaCharts, isFalse);

    await tester.tap(find.text('NOAA charts'));
    await tester.pumpAndSettle();
    expect(notifier.state.mapNoaaCharts, isTrue);

    await tester.tap(find.text('Depth contours'));
    await tester.pumpAndSettle();
    expect(notifier.state.seascapeAppearance.mapDepthOverlay, isTrue);

    await tester.tap(find.text('Seamarks'));
    await tester.pumpAndSettle();
    expect(notifier.state.mapSeamarks, isFalse);
  });

  testWidgets('the menu fits a narrow phone', (tester) async {
    await pumpButton(tester, surface: const Size(340, 800));
    await openMenu(tester);

    final width = tester
        .getSize(find.byKey(const ValueKey('map_layers_menu')))
        .width;
    expect(width, 308); // 340 less the 32 px screen margin
  });

  testWidgets('the menu scrolls on a short landscape phone', (tester) async {
    await pumpButton(tester, surface: const Size(800, 360));
    await openMenu(tester);

    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('Zoom in near the coast'),
      100,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('map_layers_menu')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Zoom in near the coast'), findsOneWidget);
  });
}
