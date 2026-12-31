import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_active_filters_bar.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The site list's altitude chip (#5783): it names altitude, so it never
/// reads as the depth chip, and removing it clears both bounds.
void main() {
  Future<ProviderContainer> pump(
    WidgetTester tester,
    SiteFilterState filter, {
    AppSettings settings = const AppSettings(),
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier(settings)),
        siteFilterProvider.overrideWith((ref) => filter),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) =>
                  SiteActiveFiltersBar(filter: ref.watch(siteFilterProvider)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('a lower bound reads as altitude and up', (tester) async {
    await pump(tester, const SiteFilterState(minAltitude: 800));
    expect(find.text('Altitude 800m+'), findsOneWidget);
  });

  testWidgets('a range reads in the altitude unit', (tester) async {
    await pump(
      tester,
      const SiteFilterState(minAltitude: 800, maxAltitude: 2000),
      settings: const AppSettings(altitudeUnit: AltitudeUnit.feet),
    );
    expect(find.text('Altitude 2,625-6,562ft'), findsOneWidget);
  });

  testWidgets('an upper bound reads as up to', (tester) async {
    await pump(tester, const SiteFilterState(maxAltitude: -430));
    expect(find.text('Altitude up to -430m'), findsOneWidget);
  });

  testWidgets('removing the chip clears both bounds', (tester) async {
    final container = await pump(
      tester,
      const SiteFilterState(minAltitude: 800, maxAltitude: 2000, minDepth: 5),
    );
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(InputChip, 'Altitude 800-2,000m'),
        matching: find.byIcon(Icons.clear),
      ),
    );
    await tester.pumpAndSettle();
    final next = container.read(siteFilterProvider);
    expect((next.minAltitude, next.maxAltitude), (null, null));
    expect(next.minDepth, 5);
  });
}
