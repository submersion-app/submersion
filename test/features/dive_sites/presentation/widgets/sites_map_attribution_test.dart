import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/dive_sites/presentation/widgets/sites_map_attribution.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_outline_layer.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../lake_map/presentation/lake_map_fixtures.dart';

void main() {
  const inTheLake = LatLng(47.05, 9.05);
  const addSite = ValueKey('addSite');
  late MapController controller;
  late int added;

  /// Pumps a phone-sized Sites map over the fixture lake, with the button
  /// that adds a site unless [addsSites] is false.
  Future<void> pumpMap(
    WidgetTester tester, {
    bool drawsLakes = true,
    bool known = true,
    bool addsSites = true,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(tester.view.reset);
    controller = MapController();
    addTearDown(controller.dispose);
    added = 0;
    await tester.pumpWidget(
      testApp(
        locale: locale,
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          lakeRendererAvailableProvider.overrideWithValue(drawsLakes),
          lakeLocatorProvider.overrideWith(
            () => FixedLakeCoverage(known ? lakeLocator(lakeManifest()) : null),
          ),
        ],
        child: Scaffold(
          floatingActionButton: addsSites
              ? FloatingActionButton.extended(
                  key: addSite,
                  onPressed: () => added++,
                  icon: const Icon(Icons.add),
                  // Wide enough: a letter of the test font is a square.
                  label: const Text('Add Site'),
                )
              : null,
          body: FlutterMap(
            mapController: controller,
            options: const MapOptions(
              initialCenter: inTheLake,
              initialZoom: 11,
            ),
            children: const [SitesMapAttribution()],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> credits(WidgetTester tester) => [
    for (final source
        in tester
            .widget<RichAttributionWidget>(find.byType(RichAttributionWidget))
            .attributions)
      (source as TextSourceAttribution).text,
  ];

  testWidgets('the lakes in view are credited after the map, as their '
      'sources word it', (tester) async {
    await pumpMap(tester);
    expect(credits(tester), [
      contains('OpenStreetMap'),
      'Survey A',
      'Survey B',
    ]);
    // A source's own credit often starts with a copyright sign; none is
    // added to it.
    expect(find.text('Survey A'), findsOneWidget);
  });

  testWidgets('the credit follows the map, and goes with the outlines', (
    tester,
  ) async {
    await pumpMap(tester);
    controller.move(const LatLng(27, 34), 11); // the Red Sea
    await tester.pumpAndSettle();
    expect(credits(tester), hasLength(1), reason: 'no lake in view');

    controller.move(inTheLake, LakeOutlineLayer.minZoom - 1);
    await tester.pumpAndSettle();
    expect(credits(tester), hasLength(1), reason: 'no lake is marked');

    controller.move(inTheLake, LakeOutlineLayer.minZoom);
    await tester.pumpAndSettle();
    expect(credits(tester), contains('Survey A'));
  });

  testWidgets('without outlines the map keeps its own credits', (tester) async {
    await pumpMap(tester, drawsLakes: false);
    expect(credits(tester), hasLength(1), reason: 'cannot draw the lakes');
    await tester.pumpWidget(const SizedBox());
    await pumpMap(tester, known: false);
    expect(credits(tester), hasLength(1), reason: 'no lake pack');
  });

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets('the credits open beside the button that adds a site, '
        'which used to cover them (${locale.languageCode})', (tester) async {
      await pumpMap(tester, locale: locale);
      final button = tester.getRect(find.byKey(addSite));
      final open = find.byIcon(Icons.info_outlined);
      expect(tester.getRect(open).overlaps(button), isFalse);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(added, 0);
      expect(find.byIcon(Icons.cancel_outlined), findsOneWidget);
      // The last line of a popup as wide as the screen ends above it.
      expect(
        tester.getRect(find.text('Survey B')).bottom,
        lessThanOrEqualTo(button.top),
      );
    });
  }

  testWidgets('without that button the credits keep their corner', (
    tester,
  ) async {
    await pumpMap(tester, addsSites: false);
    final open = tester.getRect(find.byIcon(Icons.info_outlined));
    expect(open.center.dx, greaterThan(300));
    expect(open.center.dy, greaterThan(740));
  });
}
