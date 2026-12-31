import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/haptic_feedback_tile.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// Renders the Haptics group of the Notifications settings on its own.
Future<MockSettingsNotifier> _pumpGroup(WidgetTester tester) async {
  final notifier = MockSettingsNotifier(const AppSettings());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [settingsProvider.overrideWith((ref) => notifier)],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(child: HapticFeedbackSettingsGroup()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return notifier;
}

void main() {
  group('Haptics group in Notifications (issue #5715)', () {
    Finder hapticTile() => find.ancestor(
      of: find.text('Haptic feedback'),
      matching: find.byType(SwitchListTile),
    );

    testWidgets('has a Haptics header over the switch', (tester) async {
      await _pumpGroup(tester);

      expect(find.text('Haptics'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Haptics')).dy,
        lessThan(tester.getTopLeft(hapticTile()).dy),
      );
    });

    testWidgets('is on by default and turns haptics off', (tester) async {
      final notifier = await _pumpGroup(tester);

      expect(tester.widget<SwitchListTile>(hapticTile()).value, isTrue);

      await tester.tap(hapticTile());
      await tester.pumpAndSettle();

      expect(notifier.state.hapticFeedbackEnabled, isFalse);
      expect(tester.widget<SwitchListTile>(hapticTile()).value, isFalse);
    });

    testWidgets('shows on iOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await _pumpGroup(tester);

      expect(hapticTile(), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    ]) {
      testWidgets('is hidden, header and all, on ${platform.name}', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        await _pumpGroup(tester);

        expect(find.text('Haptics'), findsNothing);
        expect(find.text('Haptic feedback'), findsNothing);
        debugDefaultTargetPlatformOverride = null;
      });
    }
  });

  group('notificationsSectionSubtitle', () {
    testWidgets('names haptics on a phone', (tester) async {
      late String subtitle;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              subtitle = notificationsSectionSubtitle(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(subtitle, 'Service reminders & haptics');
    });

    testWidgets('leaves haptics out where there are none', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      late String subtitle;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              subtitle = notificationsSectionSubtitle(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(subtitle, 'Service reminders');
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
