import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/map_tile_config.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/location_picker_map.dart';
import 'package:submersion/features/maps/data/noaa_chart_wms.dart';
import 'package:submersion/features/maps/presentation/widgets/chart_overlay_layers.dart';
import 'package:submersion/features/maps/presentation/widgets/map_credits_button.dart';
import 'package:submersion/features/maps/presentation/widgets/map_layers_button.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_hosts.dart';
import '../../../../helpers/map_credits_clearance.dart';
import '../../../../helpers/map_picker_shell.dart';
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
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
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

  Finder myLocation() => find.ancestor(
    of: find.byIcon(Icons.my_location),
    matching: find.byType(FloatingActionButton),
  );

  for (final MapEntry(key: name, value: (size, bars))
      in kLowMapWindows.entries) {
    testWidgets('no control covers another inside the app: $name', (
      tester,
    ) async {
      await pumpMapPickerInShell(
        tester,
        const LocationPickerMap(initialLocation: site),
        size: size,
        systemBars: bars,
      );
      expectNoOverlap(tester, {
        'layers': find.byType(MapLayersButton),
        'credits': find.byType(MapCreditsButton),
        'my location': myLocation(),
      });
      await expectMapCreditsReadable(tester, credits);
    });
  }

  for (final (size, textScale) in const [
    (Size(360, 490), 1.3),
    (Size(360, 490), 2.0),
    (Size(360, 520), 2.0),
    (Size(320, 568), 2.0),
  ]) {
    testWidgets('large text keeps the coordinates card off the credits '
        '(${size.width.round()}x${size.height.round()}, $textScale)', (
      tester,
    ) async {
      await pumpMapPickerInShell(
        tester,
        const LocationPickerMap(initialLocation: site),
        size: size,
        systemBars: const EdgeInsets.only(top: 24, bottom: 24),
        textScale: textScale,
      );
      expect(find.byType(MapCreditsButton).hitTestable(), findsOneWidget);
      expect(find.byType(MapLayersButton).hitTestable(), findsOneWidget);

      // The longitude is the last thing on the card: it can still be read.
      await tester.ensureVisible(find.textContaining('34.26'));
      await tester.pump();
      expect(find.textContaining('34.26').hitTestable(), findsOneWidget);
    });
  }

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
