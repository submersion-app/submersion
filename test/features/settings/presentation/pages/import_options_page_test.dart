// Issue #3482: the import preferences moved off the Data page onto their own
// Import options page under Advanced.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_site_linker_provider.dart';
import 'package:submersion/features/dive_sites/domain/matching/site_match_sensitivity.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/pages/import_options_page.dart';
import 'package:submersion/features/settings/presentation/widgets/import_preferences_group.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

void main() {
  Future<void> pumpPage(
    WidgetTester tester, {
    MockSettingsNotifier? settings,
  }) async {
    await tester.pumpWidget(
      testApp(
        overrides: await getBaseOverrides(settingsNotifier: settings),
        child: const ImportOptionsPage(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the three import controls', (tester) async {
    await pumpPage(tester);

    expect(find.text('Import options'), findsOneWidget);
    expect(find.byType(ImportPreferencesGroup), findsOneWidget);
    expect(find.text('Auto site matching'), findsOneWidget);
    expect(find.text('Cylinder pressure at surfacing'), findsOneWidget);
    expect(find.text('Tag imports automatically'), findsOneWidget);
  });

  testWidgets('choosing a site matching level records the preference', (
    tester,
  ) async {
    final settings = MockSettingsNotifier();
    await pumpPage(tester, settings: settings);
    // Strict for a new diver, with the reach of the automatic site link
    // (issue #5967).
    expect(settings.state.siteMatchSensitivity, SiteMatchSensitivity.strict);

    await tester.tap(find.text('Strict (100 m)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Relaxed (300 m)').last);
    await tester.pumpAndSettle();

    expect(settings.state.siteMatchSensitivity, SiteMatchSensitivity.relaxed);
  });

  testWidgets('the levels show their distance in the diver\'s unit', (
    tester,
  ) async {
    final settings = MockSettingsNotifier(
      const AppSettings(distanceUnit: DistanceUnit.miles),
    );
    await pumpPage(tester, settings: settings);

    expect(find.textContaining('Strict (3'), findsOneWidget);
    expect(find.textContaining(' m)'), findsNothing);
  });

  testWidgets('the automatic site link is on and can be turned off', (
    tester,
  ) async {
    final settings = MockSettingsNotifier();
    await pumpPage(tester, settings: settings);
    expect(settings.state.autoAssignSiteOnDownload, isTrue);
    expect(settings.state.usePhoneLocationForSite, isTrue);

    final toggle = find.text('Assign dive site automatically');
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(settings.state.autoAssignSiteOnDownload, isFalse);
  });

  group('phone location switch', () {
    Future<void> pumpOn(
      WidgetTester tester, {
      required bool phone,
      MockSettingsNotifier? settings,
    }) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...await getBaseOverrides(settingsNotifier: settings),
            phoneLocationAvailableProvider.overrideWithValue(phone),
          ],
          child: const ImportOptionsPage(),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('is hidden where there is no phone receiver', (tester) async {
      await pumpOn(tester, phone: false);
      expect(find.text('Use phone location'), findsNothing);
    });

    testWidgets('records the choice on a phone', (tester) async {
      final settings = MockSettingsNotifier();
      await pumpOn(tester, phone: true, settings: settings);

      final toggle = find.text('Use phone location');
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(settings.state.usePhoneLocationForSite, isFalse);
    });

    testWidgets('is disabled while the automatic link is off', (tester) async {
      final settings = MockSettingsNotifier(
        const AppSettings(autoAssignSiteOnDownload: false),
      );
      await pumpOn(tester, phone: true, settings: settings);

      final tile = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Use phone location'),
      );
      expect(tile.onChanged, isNull);
    });
  });
}
