import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/map_tile_config.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/maps/data/noaa_chart_wms.dart';
import 'package:submersion/features/maps/presentation/widgets/chart_overlay_layers.dart';
import 'package:submersion/features/maps/presentation/pages/region_picker_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/map_credits_clearance.dart';
import '../../../../helpers/mock_providers.dart';

void main() {
  final credits = [
    MapTileConfig.attribution(MapStyle.openStreetMap),
    kNoaaChartCredit,
    kSeamarkCredit,
  ];

  Future<void> pumpPage(
    WidgetTester tester,
    Size size, {
    String language = 'en',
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
          home: const RegionPickerPage(),
        ),
      ),
    );
    // Fixed pumps: the map's tile layer never settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  for (final MapEntry(key: name, value: size) in kMapCreditsViewports.entries) {
    for (final language in ['en', 'ar']) {
      testWidgets(
        'credits can be read while moving the map ($name, $language)',
        (tester) async {
          await pumpPage(tester, size, language: language);
          await expectMapCreditsReadable(tester, credits);
        },
      );

      testWidgets(
        'credits can be read with a region drawn ($name, $language)',
        (tester) async {
          await pumpPage(tester, size, language: language);
          // Select mode puts a gesture layer over the whole map.
          await tester.tap(find.byIcon(Icons.crop_free));
          await tester.pump();
          await tester.dragFrom(
            Offset(size.width / 2 - 60, size.height / 2 - 20),
            const Offset(120, 60),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          final select = tester.widget<FilledButton>(find.byType(FilledButton));
          expect(select.onPressed, isNotNull, reason: 'no region was drawn');

          await expectMapCreditsReadable(tester, credits);
        },
      );
    }
  }

  testWidgets('a phone on its side leaves every control uncovered', (
    tester,
  ) async {
    await pumpPage(tester, const Size(780, 360), statusBar: 24);

    final creditsButton = tester.getRect(
      find.ancestor(
        of: find.byIcon(Icons.info_outlined),
        matching: find.byType(IconButton),
      ),
    );
    for (final icon in [Icons.add, Icons.remove]) {
      final zoom = tester.getRect(
        find.ancestor(
          of: find.byIcon(icon),
          matching: find.byType(FloatingActionButton),
        ),
      );
      expect(creditsButton.overlaps(zoom), isFalse, reason: '$zoom');
    }
    await expectMapCreditsReadable(tester, credits);
  });
}
