import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/app_enums.dart' show DiveMode;
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_resolver.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_legend_bindings.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_menu_row.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_settings_bindings.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/chart_options_dialog.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_legend_config.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/presentation/providers/dive_deco_verdict_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/cylinder_namer_fixture.dart';
import '../../../../helpers/fake_chart_preset_repository.dart';
import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_providers.dart';

ChartPresetValues _values(Set<ChartPresetSwitch> on) => ChartPresetValues(
  switches: {for (final s in ChartPresetSwitch.values) s: on.contains(s)},
  rightAxisMetric: ProfileRightAxisMetric.temperature,
);

ChartPreset _preset(
  String id,
  String name, {
  Set<ChartPresetSwitch> on = const {},
  ChartPresetRule rule = ChartPresetRule.none,
  int sortOrder = 0,
}) => ChartPreset(
  id: id,
  diverId: 'me',
  name: name,
  values: _values(on),
  rule: rule,
  sortOrder: sortOrder,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

final _two = [
  _preset('tech', 'Tech CCR', on: {ChartPresetSwitch.ppO2}),
  _preset('reef', 'Reef', on: {ChartPresetSwitch.temperature}, sortOrder: 1),
];

class _Opened {
  _Opened(this.container, this.repo, this.settings);
  final ProviderContainer container;
  final FakeChartPresetRepository repo;
  final MockSettingsNotifier settings;

  ProfileLegend get legend => container.read(profileLegendProvider.notifier);
  ProfileLegendState get state => container.read(profileLegendProvider);
}

void main() {
  /// Opens the chart options over a page, as the chart's legend does.
  Future<_Opened> open(
    WidgetTester tester, {
    List<ChartPreset> presets = const [],
    ChartPresetSurface surface = ChartPresetSurface.full,
    Size size = const Size(800, 900),
    bool verdictLoading = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final repo = FakeChartPresetRepository(presets);
    final settings = MockSettingsNotifier();
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => settings),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
        chartPresetRepositoryProvider.overrideWithValue(repo),
        chartPresetsProvider.overrideWith(
          (ref) => repo.getAll('me', builtIn: builtInChartPresetValues),
        ),
        chartPresetSurfaceProvider.overrideWithValue(surface),
        if (verdictLoading)
          diveDecoVerdictProvider.overrideWith(
            (ref, diveId) => Completer<bool?>().future,
          ),
      ],
    );
    addTearDown(container.dispose);
    // The chart keeps its state alive while its options are open.
    addTearDown(container.listen(profileLegendProvider, (_, _) {}).close);
    await container.read(chartPresetsProvider.future);

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierColor: Colors.transparent,
                  useSafeArea: false,
                  builder: (_) => ChartOptionsDialog(
                    config: const ProfileLegendConfig(
                      hasTemperatureData: true,
                      hasPpO2Data: true,
                    ),
                    cylinderNamer: testCylinderNamer(),
                    showPresetRow: true,
                    anchorOffset: Offset(size.width - 60, 0),
                    anchorSize: const Size(40, 40),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/chart-presets',
          builder: (context, state) => const Text('presets page'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return _Opened(container, repo, settings);
  }

  Finder row() => find.byType(ChartPresetMenuRow);
  Finder inRow(Finder f) => find.descendant(of: row(), matching: f);

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('chart-preset-row')));
    await tester.pumpAndSettle();
  }

  Finder menuItem(String text) =>
      find.widgetWithText(PopupMenuItem<String>, text);

  testWidgets('the row names the preset in effect', (tester) async {
    final t = await open(tester, presets: _two);

    expect(inRow(find.text('Default')), findsOneWidget);

    t.legend.loadPreset('tech');
    await tester.pumpAndSettle();

    expect(inRow(find.text('Tech CCR')), findsOneWidget);
    expect(inRow(find.text('edited')), findsNothing);
  });

  testWidgets('"edited" shows after a toggle and goes when the preset is '
      'picked again', (tester) async {
    final t = await open(tester, presets: _two);
    t.legend.loadPreset('tech');
    await tester.pumpAndSettle();

    t.legend.toggleSac();
    await tester.pumpAndSettle();
    expect(inRow(find.text('edited')), findsOneWidget);

    await openMenu(tester);
    await tester.tap(menuItem('Tech CCR'));
    await tester.pumpAndSettle();

    expect(inRow(find.text('edited')), findsNothing);
    expect(t.state.showSac, isFalse);
  });

  testWidgets('a hidden right axis does not count as edited', (tester) async {
    final t = await open(tester, presets: _two);

    t.legend.hideRightAxis();
    await tester.pumpAndSettle();

    expect(inRow(find.text('edited')), findsNothing);
  });

  testWidgets('the menu lists the presets, Default last, then the actions', (
    tester,
  ) async {
    final t = await open(tester, presets: _two);
    t.legend.loadPreset('reef');
    await tester.pumpAndSettle();

    await openMenu(tester);

    final items = tester
        .widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>))
        .map((item) => item.value)
        .toList();
    expect(items, [
      'preset:tech',
      'preset:reef',
      'preset:$kDefaultChartPresetId',
      'save',
      'manage',
    ]);
    expect(
      find.descendant(of: menuItem('Reef'), matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: menuItem('Tech CCR'),
        matching: find.byIcon(Icons.check),
      ),
      findsNothing,
    );
    expect(menuItem('Save current view'), findsOneWidget);
    expect(menuItem('Manage presets'), findsOneWidget);
  });

  testWidgets('picking a preset loads it', (tester) async {
    final t = await open(tester, presets: _two);

    await openMenu(tester);
    await tester.tap(menuItem('Tech CCR'));
    await tester.pumpAndSettle();

    expect(t.state.presetId, 'tech');
    expect(t.state.showPpO2, isTrue);
    expect(t.state.showTemperature, isFalse);
    expect(inRow(find.text('Tech CCR')), findsOneWidget);
  });

  testWidgets('picking Default loads the diver\'s defaults', (tester) async {
    final t = await open(tester, presets: _two);
    t.legend.loadPreset('tech');
    await tester.pumpAndSettle();

    await openMenu(tester);
    await tester.tap(menuItem('Default'));
    await tester.pumpAndSettle();

    expect(t.state.presetId, kDefaultChartPresetId);
    expect(
      chartPresetValuesOfLegend(
        t.state,
        fallbackAxis: ProfileRightAxisMetric.temperature,
      ),
      builtInChartPresetValues,
    );
  });

  testWidgets('Save current view opens the save dialog', (tester) async {
    await open(tester, presets: _two);

    await openMenu(tester);
    await tester.tap(menuItem('Save current view'));
    await tester.pumpAndSettle();

    expect(find.byType(RadioGroup<bool>), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
  });

  testWidgets('Manage presets closes the dialog and opens the page', (
    tester,
  ) async {
    await open(tester, presets: _two);

    await openMenu(tester);
    await tester.tap(menuItem('Manage presets'));
    await tester.pumpAndSettle();

    expect(find.text('presets page'), findsOneWidget);
    expect(find.byType(ChartOptionsDialog), findsNothing);
  });

  testWidgets('a window that writes nothing lists the presets only', (
    tester,
  ) async {
    await open(tester, presets: _two, surface: ChartPresetSurface.listOnly);

    await openMenu(tester);

    expect(menuItem('Tech CCR'), findsOneWidget);
    expect(menuItem('Default'), findsOneWidget);
    expect(menuItem('Save current view'), findsNothing);
    expect(menuItem('Manage presets'), findsNothing);
  });

  testWidgets('a view-only browser picks presets and saves none', (
    tester,
  ) async {
    ViewOnlyMode.instance.debugActive = true;
    addTearDown(applyGlobalTestDefaults);
    final t = await open(tester, presets: _two);
    await openMenu(tester);

    // Saving would write the logbook, which a view-only browser cannot.
    expect(menuItem('Save current view'), findsNothing);
    expect(menuItem('Manage presets'), findsOneWidget);

    await tester.tap(menuItem('Tech CCR'));
    await tester.pumpAndSettle();
    expect(t.state.presetId, 'tech');
  });

  testWidgets('a chart that keeps its own lines has no preset row', (
    tester,
  ) async {
    await open(tester, presets: _two, surface: ChartPresetSurface.none);

    expect(find.byKey(const ValueKey('chart-preset-row')), findsNothing);
    expect(find.byType(ChartOptionsDialog), findsOneWidget);
  });

  testWidgets('while the preset is being chosen the row says so', (
    tester,
  ) async {
    final t = await open(
      tester,
      verdictLoading: true,
      presets: [
        _preset(
          'deco',
          'Deco',
          on: {ChartPresetSwitch.ceiling},
          rule: const ChartPresetRule(deco: DecoCondition.deco),
        ),
      ],
    );

    t.legend.announceDive(
      'gate',
      const ChartPresetDiveFacts(
        diveId: 'a',
        mode: DiveMode.oc,
        hasHelium: false,
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(t.state.presetPending, isTrue);
    expect(inRow(find.text('Choosing preset')), findsOneWidget);
    expect(inRow(find.text('edited')), findsNothing);
    expect(inRow(find.byType(CircularProgressIndicator)), findsOneWidget);
  });

  testWidgets('thirty long-named presets fit the menu on a phone', (
    tester,
  ) async {
    await open(
      tester,
      size: const Size(360, 640),
      presets: [
        for (var i = 0; i < 30; i++)
          _preset('p$i', '${'W' * 37}$i'.padRight(40, 'W'), sortOrder: i),
      ],
    );

    await openMenu(tester);

    expect(tester.takeException(), isNull);
    final menu = tester.getRect(find.byType(PopupMenuItem<String>).first);
    expect(menu.left, greaterThanOrEqualTo(0));
    expect(menu.right, lessThanOrEqualTo(360));
    await tester.scrollUntilVisible(
      menuItem('Manage presets'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(SingleChildScrollView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(tester.takeException(), isNull);
    expect(menuItem('Manage presets'), findsOneWidget);
  });
}
