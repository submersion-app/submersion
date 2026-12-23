import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/watch_companion/data/services/watch_link_service.dart';
import 'package:submersion/features/watch_companion/presentation/providers/watch_link_providers.dart';
import 'package:submersion/features/watch_companion/presentation/widgets/apple_watch_settings_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../helpers/mock_providers.dart';

/// The Apple Watch switch (issue #637): shown with a watch paired, and
/// bound to the diver who turns it on.
void main() {
  const paired = WatchLinkStatus(
    supported: true,
    paired: true,
    appInstalled: true,
  );

  Diver diver(String id, String name) => Diver(
    id: id,
    name: name,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    bool capable = true,
    WatchLinkStatus status = paired,
    String? bound,
    DateTime? lastPushed,
    AppSettings settings = const AppSettings(),
    String aName = 'Alex',
    Size? size,
  }) async {
    if (size != null) {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = size;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
    }
    SharedPreferences.setMockInitialValues({
      WatchLinkSettingsNotifier.prefsKey: ?bound,
    });
    final prefs = await SharedPreferences.getInstance();
    final pushed = ValueNotifier<DateTime?>(lastPushed);
    addTearDown(pushed.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(
            settingsNotifier: MockSettingsNotifier(settings),
          ),
          deviceCapabilitiesProvider.overrideWithValue(
            DeviceCapabilities.web.copyWith(watchCompanion: capable),
          ),
          watchLinkStatusProvider.overrideWith((ref) => Stream.value(status)),
          watchLinkSettingsProvider.overrideWith(
            (ref) => WatchLinkSettingsNotifier(
              prefs,
              diverExists: (_) async => true,
            ),
          ),
          watchLinkLastPushedProvider.overrideWithValue(pushed),
          allDiversProvider.overrideWith(
            (ref) async => [diver('a', aName), diver('b', 'Blake')],
          ),
        ].cast(),
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: AppleWatchSettingsSection()),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );
    await container.read(currentDiverIdProvider.notifier).setCurrentDiver('a');
    await tester.pumpAndSettle();
    return container;
  }

  bool switchIsOn(WidgetTester tester) =>
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

  testWidgets('shows nothing where there is no watch link', (tester) async {
    await pump(tester, capable: false);

    expect(find.byType(SwitchListTile), findsNothing);
  });

  testWidgets('shows nothing with no watch paired', (tester) async {
    await pump(
      tester,
      status: const WatchLinkStatus(
        supported: true,
        paired: false,
        appInstalled: false,
      ),
    );

    expect(find.byType(SwitchListTile), findsNothing);
  });

  testWidgets('is off, with no diver named, until it is turned on', (
    tester,
  ) async {
    await pump(tester);

    expect(switchIsOn(tester), isFalse);
    expect(find.text('Use with Apple Watch'), findsOneWidget);
    expect(find.textContaining('For:'), findsNothing);
    expect(find.text('A navigation aid, not a dive computer.'), findsOneWidget);
  });

  testWidgets('turning it on binds the current diver and names them', (
    tester,
  ) async {
    final container = await pump(tester);

    await tester.tap(find.text('Use with Apple Watch'));
    await tester.pumpAndSettle();

    expect(container.read(watchLinkSettingsProvider), 'a');
    expect(find.text('For: Alex'), findsOneWidget);
  });

  testWidgets('turning it off unbinds the diver', (tester) async {
    final container = await pump(tester, bound: 'a');

    await tester.tap(find.text('Use with Apple Watch'));
    await tester.pumpAndSettle();

    expect(container.read(watchLinkSettingsProvider), isNull);
    expect(find.textContaining('For:'), findsNothing);
  });

  testWidgets('names the bound diver, who need not be the active one', (
    tester,
  ) async {
    await pump(tester, bound: 'b');

    expect(find.text('For: Blake'), findsOneWidget);
    expect(switchIsOn(tester), isTrue);
  });

  testWidgets('says how to install the watch app when it is missing', (
    tester,
  ) async {
    await pump(
      tester,
      status: const WatchLinkStatus(
        supported: true,
        paired: true,
        appInstalled: false,
      ),
    );

    expect(
      find.text('Open the Watch app on your iPhone and install Submersion.'),
      findsOneWidget,
    );
  });

  testWidgets('says when the watch was last updated, in the diver clock', (
    tester,
  ) async {
    await pump(
      tester,
      bound: 'a',
      lastPushed: DateTime(2026, 12, 23, 14, 5),
      settings: const AppSettings(timeFormat: TimeFormat.twelveHour),
    );

    expect(find.textContaining('Watch updated'), findsOneWidget);
    expect(find.textContaining('2:05 PM'), findsOneWidget);
  });

  testWidgets('a 24 hour diver sees a 24 hour time', (tester) async {
    await pump(
      tester,
      bound: 'a',
      lastPushed: DateTime(2026, 12, 23, 14, 5),
      settings: const AppSettings(timeFormat: TimeFormat.twentyFourHour),
    );

    expect(find.textContaining('14:05'), findsOneWidget);
  });

  testWidgets('says nothing about an update while the link is off', (
    tester,
  ) async {
    await pump(tester, lastPushed: DateTime(2026, 12, 23, 14, 5));

    expect(find.textContaining('Watch updated'), findsNothing);
  });

  testWidgets('a long diver name fits a narrow phone', (tester) async {
    await pump(
      tester,
      bound: 'a',
      aName: 'Alexandria Montgomery-Featherstonehaugh the Third',
      lastPushed: DateTime(2026, 12, 23, 14, 5),
      size: const Size(320, 640),
    );

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Alexandria'), findsOneWidget);
  });
}
