import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/pages/section_appearance_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// Settings > Appearance > Trips: the Automatic trip photo switch (issue
/// #6062).
void main() {
  Future<MockSettingsNotifier> pump(
    WidgetTester tester,
    String section, {
    AppSettings settings = const AppSettings(),
  }) async {
    await tester.binding.setSurfaceSize(const Size(400, 4000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final notifier = MockSettingsNotifier(settings);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SectionAppearancePage(sectionKey: section),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return notifier;
  }

  final tile = find.widgetWithText(SwitchListTile, 'Automatic trip photo');

  testWidgets('sits under Trip Details and is on by default', (tester) async {
    await pump(tester, 'trips');
    expect(find.text('Trip Details'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    expect(
      find.text(
        "Show one of the trip's photos at the top of its page until you "
        'choose a cover photo',
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows a stored off', (tester) async {
    await pump(
      tester,
      'trips',
      settings: const AppSettings(autoTripCover: false),
    );
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
  });

  testWidgets('turns the setting off and on', (tester) async {
    final notifier = await pump(tester, 'trips');
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(notifier.state.autoTripCover, isFalse);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(notifier.state.autoTripCover, isTrue);
  });

  testWidgets('no other section has it', (tester) async {
    for (final section in ['dives', 'sites', 'buddies', 'equipment']) {
      await pump(tester, section);
      expect(tile, findsNothing, reason: section);
    }
  });
}
