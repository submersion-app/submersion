import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/map_tile_config.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/location_picker_map.dart';
import 'package:submersion/features/maps/data/noaa_chart_wms.dart';
import 'package:submersion/features/maps/presentation/widgets/chart_overlay_layers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_hosts.dart';
import '../../../../helpers/map_credits_clearance.dart';
import '../../../../helpers/mock_providers.dart';

void main() {
  final credits = [
    MapTileConfig.attribution(MapStyle.openStreetMap),
    kNoaaChartCredit,
    kSeamarkCredit,
  ];

  // As on a device without a network.
  setUp(() {
    serveFakeHost('nominatim.openstreetmap.org');
    serveFakeHost('tile.openstreetmap.org');
  });

  Future<void> pumpPage(
    WidgetTester tester,
    Size size, {
    String language = 'en',
    LatLng? picked,
    double statusBar = 0,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.view.padding = FakeViewPadding(top: statusBar);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: await getBaseOverrides(
          settingsNotifier: MockSettingsNotifier(
            const AppSettings(mapNoaaCharts: true, mapSeamarks: true),
          ),
        ),
        child: MaterialApp(
          locale: Locale(language),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: LocationPickerMap(initialLocation: picked),
        ),
      ),
    );
    // Fixed pumps: the map's tile layer never settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  const site = LatLng(27.73, 34.26);

  for (final MapEntry(key: name, value: size) in kMapCreditsViewports.entries) {
    for (final language in ['en', 'ar']) {
      for (final (state, picked) in [
        ('nothing picked', null),
        ('a place picked', site),
      ]) {
        testWidgets('credits can be read with $state ($name, $language)', (
          tester,
        ) async {
          await pumpPage(tester, size, language: language, picked: picked);
          await expectMapCreditsReadable(tester, credits);
        });
      }
    }
  }

  testWidgets('a phone on its side leaves the credits button uncovered', (
    tester,
  ) async {
    await pumpPage(tester, const Size(780, 360), picked: site, statusBar: 24);
    await expectMapCreditsReadable(tester, credits);
  });

  testWidgets('closing the credits does not pick a place', (tester) async {
    await pumpPage(tester, const Size(360, 780));
    await expectMapCreditsReadable(tester, credits);

    await tester.tapAt(const Offset(60, 500));
    // Past the wait for a double tap, after which the map reports a tap.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text(kSeamarkCredit), findsNothing);
    expect(find.byIcon(Icons.location_on), findsNothing);
  });
}
