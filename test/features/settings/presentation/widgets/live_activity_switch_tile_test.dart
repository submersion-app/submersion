import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/safety/data/services/live_activity_store.dart';
import 'package:submersion/features/safety/data/services/surface_status_bridge.dart';
import 'package:submersion/features/safety/presentation/providers/surface_status_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/live_activity_switch_tile.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Future<void> pump(WidgetTester tester, LiveActivitySupport support) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          liveActivitySupportProvider.overrideWith((ref) async => support),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: LiveActivitySwitchTile()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('is absent where there are no Live Activities', (tester) async {
    await pump(tester, LiveActivitySupport.unsupported);
    expect(find.byType(SwitchListTile), findsNothing);
  });

  testWidgets('is off at first, and saves a tap', (tester) async {
    await pump(tester, LiveActivitySupport.on);
    expect(find.text('Live Activity after a dive'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
    expect(LiveActivityStore(prefs).enabled, isTrue);
  });

  testWidgets('says when iOS has them off, and still works', (tester) async {
    await pump(tester, LiveActivitySupport.offInSettings);
    expect(
      find.text('Live Activities are off for Submersion in iOS Settings'),
      findsOneWidget,
    );

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(LiveActivityStore(prefs).enabled, isTrue);
  });
}
