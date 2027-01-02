import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/pages/decompression_settings_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Minimal fake that only implements the state and the two setters exercised by
/// the ICD controls (issues #3121 and #6342). All other [SettingsNotifier] members
/// are unused in this test and are routed through [noSuchMethod].
class _FakeSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _FakeSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setIcdWarningsEnabled(bool value) async =>
      state = state.copyWith(icdWarningsEnabled: value);

  @override
  Future<void> setIcdNitrogenRiseLimitBar(double value) async =>
      state = state.copyWith(icdNitrogenRiseLimitBar: value);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  /// Renders the Decompression settings page under a GoRouter, as it is
  /// reached from Settings > Safety.
  Widget buildDecompressionWidget(ProviderContainer container) {
    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        GoRoute(
          path: '/settings',
          builder: (context, state) => const DecompressionSettingsPage(),
        ),
      ],
    );

    return UncontrolledProviderScope(
      container: container,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(400, 900)),
        child: MaterialApp.router(
          locale: const Locale('en'),
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
  }

  testWidgets('the ICD threshold is applied only on confirmation', (
    tester,
  ) async {
    final c = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => _FakeSettingsNotifier()),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(buildDecompressionWidget(c));
    await tester.pumpAndSettle();
    final tile = find.widgetWithIcon(ListTile, Icons.tune);
    await tester.scrollUntilVisible(
      tile,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    for (final confirm in [false, true]) {
      await tester.tap(tile);
      await tester.pumpAndSettle();
      final slider = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Slider),
      );
      await tester.tapAt(tester.getCenter(slider));
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).icdNitrogenRiseLimitBar, .5);
      await tester.tap(find.byType(confirm ? FilledButton : TextButton).last);
      await tester.pumpAndSettle();
      expect(
        c.read(settingsProvider).icdNitrogenRiseLimitBar,
        confirm ? 1.0 : .5,
      );
    }
  });

  testWidgets('the ICD warnings switch turns the setting off and back on', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => _FakeSettingsNotifier()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(buildDecompressionWidget(container));
    await tester.pumpAndSettle();

    final tile = find.widgetWithText(SwitchListTile, 'Warn on ICD risk');
    await tester.scrollUntilVisible(
      tile,
      100.0,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).icdWarningsEnabled, isFalse);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).icdWarningsEnabled, isTrue);
  });
}
