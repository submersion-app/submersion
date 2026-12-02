import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/pages/default_visible_metrics_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/core/constants/o2_cell_unit.dart';

/// Minimal SettingsNotifier stub that mutates in-memory state without touching
/// the database. Only the setters tapped by this test are implemented; every
/// other [SettingsNotifier] member falls through to [noSuchMethod] (never
/// invoked, since the page only takes tear-offs of the untapped setters).
class _StubSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _StubSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setShowAscentRateColors(bool value) async =>
      state = state.copyWith(showAscentRateColors: value);

  @override
  Future<void> setDefaultShowAscentRateLine(bool value) async =>
      state = state.copyWith(defaultShowAscentRateLine: value);

  @override
  Future<void> setDefaultShowPhotoMarkers(bool value) async =>
      state = state.copyWith(defaultShowPhotoMarkers: value);

  @override
  Future<void> setDefaultShowO2CellMv(bool value) async =>
      state = state.copyWith(defaultShowO2CellMv: value);

  @override
  Future<void> setDefaultShowCounterdiffusion(bool value) async =>
      state = state.copyWith(defaultShowCounterdiffusion: value);

  @override
  Future<void> setDefaultShowBuoyancy(bool value) async =>
      state = state.copyWith(defaultShowBuoyancy: value);

  @override
  Future<void> setDefaultShowAveloBuoyancy(bool value) async =>
      state = state.copyWith(defaultShowAveloBuoyancy: value);

  @override
  Future<void> setDefaultShowAveloGasRemaining(bool value) async =>
      state = state.copyWith(defaultShowAveloGasRemaining: value);

  @override
  Future<void> setDefaultShowComputerRmv(bool value) async =>
      state = state.copyWith(defaultShowComputerRmv: value);

  @override
  Future<void> setDefaultShowDecoZone(bool value) async =>
      state = state.copyWith(defaultShowDecoZone: value);

  @override
  Future<void> setDefaultShowTrim(bool value) async =>
      state = state.copyWith(defaultShowTrim: value);

  @override
  Future<void> setO2CellUnit(O2CellUnit value) async =>
      state = state.copyWith(o2CellUnit: value);

  @override
  Future<void> setCounterdiffusionShowAll(bool value) async =>
      state = state.copyWith(counterdiffusionShowAll: value);

  @override
  Future<void> setDefaultShowEstimatedTankPressure(bool value) async =>
      state = state.copyWith(defaultShowEstimatedTankPressure: value);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Widget buildPage(_StubSettingsNotifier notifier) {
    return ProviderScope(
      overrides: [settingsProvider.overrideWith((ref) => notifier)],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // Every finder below matches an English label, so pin the locale
        // rather than depend on the host machine's, which flutter_test
        // forwards.
        locale: Locale('en'),
        home: DefaultVisibleMetricsPage(),
      ),
    );
  }

  testWidgets('shows the renamed Ascent Rate toggle plus the new line toggle', (
    tester,
  ) async {
    await tester.pumpWidget(buildPage(_StubSettingsNotifier()));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Ascent Rate'),
      find.byType(Scrollable),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();

    // The chart-matching labels are present; the old "Ascent Rate Colors"
    // wording is gone.
    expect(find.text('Ascent Rate'), findsOneWidget);
    expect(find.text('Ascent Rate Line'), findsOneWidget);
    expect(find.text('Ascent Rate Colors'), findsNothing);
  });

  testWidgets('both ascent-rate toggles start off', (tester) async {
    await tester.pumpWidget(buildPage(_StubSettingsNotifier()));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Ascent Rate'),
      find.byType(Scrollable),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();

    final switches = tester
        .widgetList<SwitchListTile>(find.byType(SwitchListTile))
        .toList();
    SwitchListTile tileFor(String label) =>
        switches.firstWhere((s) => (s.title as Text).data == label);

    expect(tileFor('Ascent Rate').value, isFalse);
    expect(tileFor('Ascent Rate Line').value, isFalse);
  });

  testWidgets('tapping Ascent Rate Line enables the persisted default', (
    tester,
  ) async {
    final notifier = _StubSettingsNotifier();
    await tester.pumpWidget(buildPage(notifier));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Ascent Rate Line'),
      find.byType(Scrollable),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ascent Rate Line'));
    await tester.pumpAndSettle();

    expect(notifier.state.defaultShowAscentRateLine, isTrue);
  });

  testWidgets('tapping Ascent Rate enables velocity coloring', (tester) async {
    final notifier = _StubSettingsNotifier();
    await tester.pumpWidget(buildPage(notifier));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Ascent Rate'),
      find.byType(Scrollable),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ascent Rate'));
    await tester.pumpAndSettle();

    expect(notifier.state.showAscentRateColors, isTrue);
  });

  testWidgets('toggles Photo Markers default', (tester) async {
    await tester.pumpWidget(buildPage(_StubSettingsNotifier()));
    await tester.pumpAndSettle();

    final tile = find.widgetWithText(SwitchListTile, 'Photo Markers');
    // The list builds lazily; scroll the tile into the built range first.
    await tester.dragUntilVisible(
      tile,
      find.byType(Scrollable),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
  });

  testWidgets('toggles O2 cells default', (tester) async {
    await tester.pumpWidget(buildPage(_StubSettingsNotifier()));
    await tester.pumpAndSettle();

    final tile = find.widgetWithText(SwitchListTile, 'O2 cells');
    await tester.dragUntilVisible(
      tile,
      find.byType(Scrollable),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
  });

  testWidgets('toggles isobaric counterdiffusion default', (tester) async {
    // Issue #4530: the overlay is off until the diver turns it on here.
    await tester.pumpWidget(buildPage(_StubSettingsNotifier()));
    await tester.pumpAndSettle();

    final tile = find.widgetWithText(
      SwitchListTile,
      'Isobaric counterdiffusion',
    );
    await tester.dragUntilVisible(
      tile,
      find.byType(Scrollable),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
  });

  testWidgets('toggles buoyancy line default', (tester) async {
    // Issue #4593: the buoyancy line is off until the diver turns it on here.
    await tester.pumpWidget(buildPage(_StubSettingsNotifier()));
    await tester.pumpAndSettle();

    final tile = find.widgetWithText(SwitchListTile, 'Buoyancy');
    await tester.dragUntilVisible(
      tile,
      find.byType(Scrollable),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
  });

  testWidgets('estimated tank pressure starts on', (tester) async {
    // Issue #731: the estimate shipped always-on, so the preference preserves
    // that as its default.
    await tester.pumpWidget(buildPage(_StubSettingsNotifier()));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Estimated Cylinder Pressure'),
      find.byType(Scrollable),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();

    final tile = tester.widget<SwitchListTile>(
      find.ancestor(
        of: find.text('Estimated Cylinder Pressure'),
        matching: find.byType(SwitchListTile),
      ),
    );
    expect(tile.value, isTrue);
  });

  testWidgets('tapping Estimated Tank Pressure turns the estimate off', (
    tester,
  ) async {
    final notifier = _StubSettingsNotifier();
    await tester.pumpWidget(buildPage(notifier));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Estimated Cylinder Pressure'),
      find.byType(Scrollable),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Estimated Cylinder Pressure'));
    await tester.pumpAndSettle();

    expect(notifier.state.defaultShowEstimatedTankPressure, isFalse);
  });

  // Issue #4664: the three Avelo lines are off until the diver turns them on.
  for (final (label, read) in <(String, bool Function(AppSettings))>[
    ('Avelo buoyancy', (s) => s.defaultShowAveloBuoyancy),
    ('Gas remaining (Avelo)', (s) => s.defaultShowAveloGasRemaining),
    ('RMV (computer)', (s) => s.defaultShowComputerRmv),
  ]) {
    testWidgets('toggles the $label default', (tester) async {
      final notifier = _StubSettingsNotifier();
      await tester.pumpWidget(buildPage(notifier));
      await tester.pumpAndSettle();

      final tile = find.widgetWithText(SwitchListTile, label);
      await tester.dragUntilVisible(
        tile,
        find.byType(Scrollable),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);

      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(read(notifier.state), isTrue);
    });
  }

  // Issue #5098: the trim line is off until the diver turns it on.
  testWidgets('toggles the Trim default', (tester) async {
    final notifier = _StubSettingsNotifier();
    await tester.pumpWidget(buildPage(notifier));
    await tester.pumpAndSettle();

    final tile = find.widgetWithText(SwitchListTile, 'Trim');
    await tester.dragUntilVisible(
      tile,
      find.byType(Scrollable),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(notifier.state.defaultShowTrim, isTrue);
  });

  // Issue #5275: the deco zone is off until the diver turns it on.
  testWidgets('toggles the Deco zone default', (tester) async {
    final notifier = _StubSettingsNotifier();
    await tester.pumpWidget(buildPage(notifier));
    await tester.pumpAndSettle();

    final tile = find.widgetWithText(SwitchListTile, 'Deco zone');
    await tester.dragUntilVisible(
      tile,
      find.byType(Scrollable),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(notifier.state.defaultShowDecoZone, isTrue);
  });
}
