import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/trend_gap_threshold.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/appearance_settings_tiles.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

late SharedPreferences _prefs;

/// Renders [AppearanceGeneralTiles] under a router whose /settings/themes
/// stub stands in for the theme gallery.
Future<MockSettingsNotifier> _pumpGeneralTiles(
  WidgetTester tester, {
  AppSettings settings = const AppSettings(),
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 2000));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final notifier = MockSettingsNotifier(settings);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: ListView(
            children: [AppearanceGeneralTiles(onLanguageTap: () {})],
          ),
        ),
      ),
      GoRoute(
        path: '/settings/themes',
        builder: (_, _) => const Scaffold(body: Text('theme gallery')),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => notifier),
        sharedPreferencesProvider.overrideWithValue(_prefs),
      ],
      child: MaterialApp.router(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return notifier;
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  group('Chart overlay switches', () {
    testWidgets('show the saved state of each overlay', (tester) async {
      await _pumpGeneralTiles(
        tester,
        settings: const AppSettings().copyWith(mapSeamarks: true),
      );

      SwitchListTile tile(String title) => tester.widget<SwitchListTile>(
        find.ancestor(
          of: find.text(title),
          matching: find.byType(SwitchListTile),
        ),
      );
      expect(tile('Seamarks').value, isTrue);
      expect(tile('NOAA charts').value, isFalse);
      expect(tile('Depth contours').value, isFalse);
      expect(find.text('Buoys, lights and wrecks'), findsOneWidget);
      expect(find.text('US waters only'), findsOneWidget);
      expect(find.text('Zoom in near the coast'), findsOneWidget);
    });

    testWidgets('save the same settings the layers menu does', (tester) async {
      final notifier = await _pumpGeneralTiles(tester);

      await tester.tap(find.text('NOAA charts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Depth contours'));
      await tester.pumpAndSettle();

      expect(notifier.state.mapNoaaCharts, isTrue);
      expect(notifier.state.mapSeamarks, isFalse);
      expect(notifier.state.seascapeAppearance.mapDepthOverlay, isTrue);
    });

    testWidgets('Map Style offers Nautical', (tester) async {
      await _pumpGeneralTiles(tester);
      await tester.tap(find.text('Street Map').first);
      await tester.pumpAndSettle();
      expect(find.text('Nautical').last, findsOneWidget);
    });
  });

  group('AppearanceGeneralTiles', () {
    testWidgets('has no country flags switch: each section has its own', (
      tester,
    ) async {
      await _pumpGeneralTiles(tester);
      expect(find.text('Country flags'), findsNothing);
    });

    testWidgets('the trend gaps tile shows the threshold and saves a pick', (
      tester,
    ) async {
      final notifier = await _pumpGeneralTiles(tester);
      final tile = find.byKey(const ValueKey('settings-trend-gaps'));

      expect(find.text('Collapse gaps in trend charts'), findsOneWidget);
      expect(
        find.descendant(of: tile, matching: find.text('1 year')),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(of: tile, matching: find.text('1 year')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('2 years').last);
      await tester.pumpAndSettle();

      expect(notifier.state.trendGapThreshold, TrendGapThreshold.years2);
    });

    testWidgets('Color Theme opens the theme gallery', (tester) async {
      await _pumpGeneralTiles(tester);

      await tester.tap(find.text('Color Theme'));
      await tester.pumpAndSettle();

      expect(find.text('theme gallery'), findsOneWidget);
    });

    for (final (presetId, name) in [
      ('submersion', 'Submersion'),
      ('console', 'Console'),
      ('tropical', 'Tropical'),
      ('minimalist', 'Minimalist'),
      ('deep', 'Deep'),
    ]) {
      testWidgets('names the $presetId theme in the Color Theme subtitle', (
        tester,
      ) async {
        await _pumpGeneralTiles(
          tester,
          settings: AppSettings(themePresetId: presetId),
        );

        final tile = tester.widget<ListTile>(
          find.ancestor(
            of: find.text('Color Theme'),
            matching: find.byType(ListTile),
          ),
        );
        expect((tile.subtitle! as Text).data, name);
      });
    }

    // Semantics(selected) already announces the selected row. A label on its
    // check mark said so a second time, in the language list's wording, whose
    // translations agree with the word for language (French "Sélectionnée").
    testWidgets('the selected light/dark row is announced once', (
      tester,
    ) async {
      await _pumpGeneralTiles(
        tester,
        settings: const AppSettings(themeMode: ThemeMode.dark),
      );

      final check = tester.widget<Icon>(find.byIcon(Icons.check));
      expect(check.semanticLabel, isNull);
      expect(
        find.ancestor(
          of: find.text('Dark'),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.selected == true,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('tapping a light/dark row saves that mode', (tester) async {
      final notifier = await _pumpGeneralTiles(tester);

      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();

      expect(notifier.state.themeMode, ThemeMode.dark);
    });

    testWidgets('choosing a map style saves it', (tester) async {
      final notifier = await _pumpGeneralTiles(tester);

      await tester.tap(find.byType(DropdownButton<MapStyle>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Topographic').last);
      await tester.pumpAndSettle();

      expect(notifier.state.mapStyle, MapStyle.openTopoMap);
    });
  });

  group('Haptic feedback switch (issue #5715)', () {
    Finder hapticTile() => find.ancestor(
      of: find.text('Haptic feedback'),
      matching: find.byType(SwitchListTile),
    );

    testWidgets('is on by default and turns haptics off', (tester) async {
      final notifier = await _pumpGeneralTiles(tester);

      expect(tester.widget<SwitchListTile>(hapticTile()).value, isTrue);

      await tester.tap(hapticTile());
      await tester.pumpAndSettle();

      expect(notifier.state.hapticFeedbackEnabled, isFalse);
      expect(tester.widget<SwitchListTile>(hapticTile()).value, isFalse);
    });

    testWidgets('shows on iOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await _pumpGeneralTiles(tester);

      expect(hapticTile(), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    ]) {
      testWidgets('is hidden on ${platform.name}', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        await _pumpGeneralTiles(tester);

        expect(find.text('Haptic feedback'), findsNothing);
        debugDefaultTargetPlatformOverride = null;
      });
    }
  });
}
