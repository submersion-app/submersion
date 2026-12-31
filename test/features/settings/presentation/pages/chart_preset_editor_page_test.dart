import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/app_enums.dart' show DiveMode;
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_labels.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_settings_bindings.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/pages/chart_preset_editor_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/view_only_lock.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/fake_chart_preset_repository.dart';
import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_providers.dart';

final _l10n = AppLocalizationsEn();

ChartPresetValues _values(
  Set<ChartPresetSwitch> on, {
  ProfileRightAxisMetric axis = ProfileRightAxisMetric.temperature,
}) => ChartPresetValues(
  switches: {for (final s in ChartPresetSwitch.values) s: on.contains(s)},
  rightAxisMetric: axis,
);

ChartPreset _preset(
  String id,
  String name, {
  Set<ChartPresetSwitch> on = const {},
  ChartPresetRule rule = ChartPresetRule.none,
  int sortOrder = 0,
  Map<String, dynamic> raw = const {},
}) => ChartPreset(
  id: id,
  diverId: 'me',
  name: name,
  values: _values(on),
  rule: rule,
  sortOrder: sortOrder,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  rawConfig: raw,
);

class _Opened {
  _Opened(this.repo, this.settings, this.router);
  final FakeChartPresetRepository repo;
  final MockSettingsNotifier settings;
  final GoRouter router;
}

void main() {
  Future<_Opened> open(
    WidgetTester tester,
    String presetId, {
    List<ChartPreset> presets = const [],
    AppSettings settings = const AppSettings(),
    Size size = const Size(800, 5200),
    Object? listError,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final repo = FakeChartPresetRepository(presets);
    final notifier = MockSettingsNotifier(settings);
    final router = GoRouter(
      initialLocation: '/settings/chart-presets',
      routes: [
        GoRoute(
          path: '/settings/chart-presets',
          builder: (_, _) => const Scaffold(body: Text('the list')),
          routes: [
            GoRoute(
              path: ':presetId',
              builder: (_, state) => ChartPresetEditorPage(
                presetId: state.pathParameters['presetId']!,
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => notifier),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          chartPresetRepositoryProvider.overrideWithValue(repo),
          chartPresetsProvider.overrideWith(
            (ref) => listError != null
                ? Future.error(listError)
                : repo.getAll('me', builtIn: builtInChartPresetValues),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Pushed over the list, as the app does, so Back has somewhere to go.
    unawaited(router.push('/settings/chart-presets/$presetId'));
    await tester.pumpAndSettle();
    return _Opened(repo, notifier, router);
  }

  Finder switchFor(ChartPresetSwitch s) =>
      find.byKey(ValueKey('chart-preset-switch-${s.name}'));

  bool isOn(WidgetTester tester, ChartPresetSwitch s) =>
      tester.widget<SwitchListTile>(switchFor(s)).value;

  /// Another device renamed the preset [id] and the sync has landed.
  Future<void> renameElsewhere(
    WidgetTester tester,
    _Opened t,
    String id,
    String name,
  ) async {
    t.repo.presets = [
      for (final preset in t.repo.presets)
        preset.id == id ? preset.copyWith(name: name) : preset,
    ];
    ProviderScope.containerOf(
      tester.element(find.byType(ChartPresetEditorPage)),
    ).invalidate(chartPresetsProvider);
    await tester.pumpAndSettle();
  }

  group('Default', () {
    testWidgets('has no name, rule or Duplicate', (tester) async {
      await open(tester, kDefaultChartPresetId);

      expect(find.widgetWithText(AppBar, 'Default'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Use automatically'), findsNothing);
      expect(find.byTooltip('Duplicate'), findsNothing);
    });

    testWidgets('lists all 36 switches in five groups, in order', (
      tester,
    ) async {
      await open(tester, kDefaultChartPresetId);

      final shown = tester
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .map((tile) => (tile.key! as ValueKey<String>).value)
          .toList();
      expect(shown, [
        for (final s in ChartPresetSwitch.values)
          'chart-preset-switch-${s.name}',
      ]);
      final headers = [
        'Standard Metrics',
        'Decompression Metrics',
        'Gas Analysis Metrics',
        'Gradient Factor Metrics',
        'Markers and axis',
      ];
      var last = double.negativeInfinity;
      for (final header in headers) {
        final y = tester.getTopLeft(find.text(header)).dy;
        expect(y, greaterThan(last), reason: header);
        last = y;
      }
    });

    testWidgets('each switch shows the diver\'s default', (tester) async {
      await open(
        tester,
        kDefaultChartPresetId,
        settings: const AppSettings(
          defaultShowGtr: true,
          defaultShowEstimatedTankPressure: false,
          showMaxDepthMarker: false,
        ),
      );

      expect(isOn(tester, ChartPresetSwitch.gtr), isTrue);
      expect(isOn(tester, ChartPresetSwitch.estimatedTankPressure), isFalse);
      expect(isOn(tester, ChartPresetSwitch.maxDepthMarker), isFalse);
      expect(isOn(tester, ChartPresetSwitch.temperature), isTrue);
    });

    for (final s in [
      ChartPresetSwitch.gtr,
      ChartPresetSwitch.estimatedTankPressure,
      ChartPresetSwitch.lateGasSwitches,
      ChartPresetSwitch.gasTimeline,
      ChartPresetSwitch.ascentRateColors,
    ]) {
      testWidgets('toggling ${s.name} writes that default and no other', (
        tester,
      ) async {
        final t = await open(tester, kDefaultChartPresetId);
        final before = chartPresetValuesOfSettings(t.settings.state);

        await tester.tap(switchFor(s));
        await tester.pumpAndSettle();

        expect(
          chartPresetValuesOfSettings(t.settings.state),
          before.withSwitch(s, !before[s]),
        );
        expect(isOn(tester, s), !before[s]);
        expect(t.repo.presets, isEmpty);
      });
    }

    testWidgets('the right axis choice writes the default metric', (
      tester,
    ) async {
      final t = await open(tester, kDefaultChartPresetId);

      await tester.tap(find.byKey(const ValueKey('chart-preset-right-axis')));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .text(
              profileRightAxisMetricLabel(_l10n, ProfileRightAxisMetric.ppO2),
            )
            .last,
      );
      await tester.pumpAndSettle();

      expect(
        t.settings.state.defaultRightAxisMetric,
        ProfileRightAxisMetric.ppO2,
      );
    });

    testWidgets('the marker switches keep their explanations', (tester) async {
      await open(tester, kDefaultChartPresetId);

      expect(
        find.text(_l10n.settings_appearance_maxDepthMarker_subtitleFull),
        findsOneWidget,
      );
      expect(
        find.text(_l10n.settings_appearance_lateGasSwitches_subtitle),
        findsOneWidget,
      );
    });
  });

  group('a named preset', () {
    final tech = _preset(
      'a',
      'Tech CCR',
      on: {ChartPresetSwitch.ppO2},
      rule: const ChartPresetRule(modes: {DiveMode.ccr}),
    );

    testWidgets('shows its name, its rule and its switches', (tester) async {
      await open(tester, 'a', presets: [tech]);

      expect(find.widgetWithText(TextField, 'Tech CCR'), findsOneWidget);
      expect(find.text('Use automatically'), findsOneWidget);
      expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'CCR'))
            .selected,
        isTrue,
      );
      expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'OC'))
            .selected,
        isFalse,
      );
      expect(isOn(tester, ChartPresetSwitch.ppO2), isTrue);
      expect(isOn(tester, ChartPresetSwitch.temperature), isFalse);
      expect(find.text('Opens with dives that match: CCR.'), findsOneWidget);
    });

    testWidgets('a new name saves when submitted', (tester) async {
      final t = await open(tester, 'a', presets: [tech]);

      await tester.enterText(find.byType(TextField), '  Trimix  ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(t.repo.presets.single.name, 'Trimix');
      expect(find.widgetWithText(AppBar, 'Trimix'), findsOneWidget);
    });

    testWidgets('an empty name is refused and the old one kept', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [tech]);

      await tester.enterText(find.byType(TextField), '   ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(t.repo.presets.single.name, 'Tech CCR');
      expect(find.widgetWithText(TextField, 'Tech CCR'), findsOneWidget);
    });

    testWidgets('a switch tapped with a name still being typed keeps both', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [tech]);

      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Trimix');
      // One tap: the pointer going down outside the field commits the name,
      // the pointer coming up flips the switch, with no frame in between.
      await tester.tap(switchFor(ChartPresetSwitch.cns));
      await tester.pumpAndSettle();

      final saved = t.repo.presets.single;
      expect(saved.name, 'Trimix');
      expect(saved.values[ChartPresetSwitch.cns], isTrue);
      expect(find.widgetWithText(AppBar, 'Trimix'), findsOneWidget);
      expect(isOn(tester, ChartPresetSwitch.cns), isTrue);
    });

    testWidgets('two switches flipped in one frame are both saved', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [tech]);

      await tester.tap(switchFor(ChartPresetSwitch.cns));
      await tester.tap(switchFor(ChartPresetSwitch.otu));
      await tester.pumpAndSettle();

      final saved = t.repo.presets.single.values;
      expect(saved[ChartPresetSwitch.cns], isTrue);
      expect(saved[ChartPresetSwitch.otu], isTrue);
    });

    testWidgets('leaving the page while a change is written throws nothing', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [tech]);
      final write = Completer<void>();
      t.repo.hold = write.future;

      await tester.tap(switchFor(ChartPresetSwitch.cns));
      await tester.pump();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('the list'), findsOneWidget);

      write.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(t.repo.presets.single.values[ChartPresetSwitch.cns], isTrue);
    });

    testWidgets('a switch that fails to save goes back and says why', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [tech]);
      t.repo.fail = StateError('disk full');

      await tester.tap(switchFor(ChartPresetSwitch.cns));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(isOn(tester, ChartPresetSwitch.cns), isFalse);
      expect(find.textContaining('disk full'), findsOneWidget);

      // The page is still usable: the next change saves.
      t.repo.fail = null;
      await tester.tap(switchFor(ChartPresetSwitch.cns));
      await tester.pumpAndSettle();
      expect(t.repo.presets.single.values[ChartPresetSwitch.cns], isTrue);
      expect(isOn(tester, ChartPresetSwitch.cns), isTrue);
    });

    testWidgets('a name that fails to save goes back to the stored one', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [tech]);
      t.repo.fail = StateError('disk full');

      await tester.enterText(find.byType(TextField), 'Trimix');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(AppBar, 'Tech CCR'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Tech CCR'), findsOneWidget);
      expect(find.textContaining('disk full'), findsOneWidget);
    });

    testWidgets('a name still being typed is saved when the page is left', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [tech]);

      await tester.enterText(find.byType(TextField), '  Trimix ');
      // Left with no tap and no Enter: a back gesture, or a shortcut.
      t.router.pop();
      await tester.pumpAndSettle();

      expect(find.text('the list'), findsOneWidget);
      expect(t.repo.presets.single.name, 'Trimix');
    });

    testWidgets('leaving with the name emptied keeps the old name', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [tech]);

      await tester.enterText(find.byType(TextField), '   ');
      t.router.pop();
      await tester.pumpAndSettle();

      expect(t.repo.presets.single.name, 'Tech CCR');
    });

    testWidgets('a rename made on another device shows in the name field', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [tech]);

      await renameElsewhere(tester, t, 'a', 'Tech OC');

      expect(find.widgetWithText(AppBar, 'Tech OC'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Tech OC'), findsOneWidget);
    });

    testWidgets('leaving after a rename made on another device keeps it', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [tech]);
      await renameElsewhere(tester, t, 'a', 'Tech OC');

      t.router.pop();
      await tester.pumpAndSettle();

      expect(t.repo.presets.single.name, 'Tech OC');
    });

    testWidgets('a name being typed is kept through a rename made elsewhere', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [tech]);
      await tester.enterText(find.byType(TextField), 'Trimix');

      await renameElsewhere(tester, t, 'a', 'Tech OC');
      expect(find.widgetWithText(TextField, 'Trimix'), findsOneWidget);

      t.router.pop();
      await tester.pumpAndSettle();
      expect(t.repo.presets.single.name, 'Trimix');
    });

    testWidgets('a stored name over the limit is left alone by a visit', (
      tester,
    ) async {
      // A later version may allow more: opening the preset must not cut it.
      final long = 'W' * 45;
      final t = await open(tester, 'a', presets: [_preset('a', long)]);

      t.router.pop();
      await tester.pumpAndSettle();

      expect(t.repo.presets.single.name, long);
    });

    testWidgets('tapping the choice already selected writes nothing', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [tech]);

      // Helium is "Any" on this preset, and so is deco.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Any').first);
      await tester.pumpAndSettle();

      expect(t.repo.configWrites, 0);
      expect(t.repo.presets.single.rule, tech.rule);
    });

    testWidgets('a mode chip writes the rule at once', (tester) async {
      final t = await open(tester, 'a', presets: [tech]);

      await tester.tap(find.widgetWithText(FilterChip, 'SCR'));
      await tester.pumpAndSettle();

      expect(t.repo.presets.single.rule.modes, {DiveMode.ccr, DiveMode.scr});
      expect(
        find.text('Opens with dives that match: CCR, SCR.'),
        findsOneWidget,
      );
    });

    testWidgets('the helium and deco choices write the rule', (tester) async {
      final t = await open(tester, 'a', presets: [tech]);

      await tester.tap(find.widgetWithText(ChoiceChip, 'With helium'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Deco dives'));
      await tester.pumpAndSettle();

      expect(
        t.repo.presets.single.rule,
        const ChartPresetRule(
          modes: {DiveMode.ccr},
          helium: HeliumCondition.withHelium,
          deco: DecoCondition.deco,
        ),
      );
      expect(
        find.text('Opens with dives that match: CCR, With helium, Deco dives.'),
        findsOneWidget,
      );
    });

    testWidgets('with no condition it says it is picked by hand', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [tech]);

      await tester.tap(find.widgetWithText(FilterChip, 'CCR'));
      await tester.pumpAndSettle();

      expect(t.repo.presets.single.rule, ChartPresetRule.none);
      expect(
        find.text('Only used when you pick it on a chart.'),
        findsOneWidget,
      );
    });

    testWidgets('a switch writes the config and keeps unknown keys', (
      tester,
    ) async {
      final t = await open(
        tester,
        'a',
        presets: [
          _preset(
            'a',
            'Tech CCR',
            on: {ChartPresetSwitch.ppO2},
            raw: const {'v': 1, 'future': 7},
          ),
        ],
      );

      await tester.tap(switchFor(ChartPresetSwitch.cns));
      await tester.pumpAndSettle();

      final saved = t.repo.presets.single;
      expect(
        saved.values,
        _values({ChartPresetSwitch.ppO2, ChartPresetSwitch.cns}),
      );
      expect(saved.rawConfig['future'], 7);
      expect(isOn(tester, ChartPresetSwitch.cns), isTrue);
      expect(
        chartPresetValuesOfSettings(t.settings.state),
        builtInChartPresetValues,
      );
    });

    testWidgets('the right axis choice writes the preset', (tester) async {
      final t = await open(tester, 'a', presets: [tech]);

      await tester.tap(find.byKey(const ValueKey('chart-preset-right-axis')));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .text(
              profileRightAxisMetricLabel(_l10n, ProfileRightAxisMetric.ndl),
            )
            .last,
      );
      await tester.pumpAndSettle();

      expect(
        t.repo.presets.single.values.rightAxisMetric,
        ProfileRightAxisMetric.ndl,
      );
      expect(
        t.settings.state.defaultRightAxisMetric,
        ProfileRightAxisMetric.temperature,
      );
    });

    testWidgets('a rule from a newer version is shown as such and kept by a '
        'switch', (tester) async {
      final t = await open(
        tester,
        'a',
        presets: [
          _preset(
            'a',
            'Future',
            rule: const ChartPresetRule(unreadable: true),
            raw: const {
              'v': 2,
              'rule': {'site': 'reef'},
            },
          ),
        ],
      );

      expect(
        find.textContaining('newer version of Submersion'),
        findsOneWidget,
      );

      await tester.tap(switchFor(ChartPresetSwitch.sac));
      await tester.pumpAndSettle();

      expect(t.repo.presets.single.rule.unreadable, isTrue);
      expect(t.repo.presets.single.rawConfig['rule'], {'site': 'reef'});
    });

    testWidgets('setting a rule here replaces one from a newer version', (
      tester,
    ) async {
      final t = await open(
        tester,
        'a',
        presets: [
          _preset('a', 'Future', rule: const ChartPresetRule(unreadable: true)),
        ],
      );

      await tester.tap(find.widgetWithText(FilterChip, 'OC'));
      await tester.pumpAndSettle();

      expect(
        t.repo.presets.single.rule,
        const ChartPresetRule(modes: {DiveMode.oc}),
      );
      expect(find.textContaining('newer version of Submersion'), findsNothing);
    });

    testWidgets('Duplicate makes a copy after it, with no rule, and opens it', (
      tester,
    ) async {
      final t = await open(
        tester,
        'a',
        presets: [tech, _preset('b', 'Reef', sortOrder: 1)],
      );

      await tester.tap(find.byTooltip('Duplicate'));
      await tester.pumpAndSettle();

      expect(t.repo.presets.map((p) => p.name), [
        'Tech CCR',
        'Tech CCR copy',
        'Reef',
      ]);
      final copy = t.repo.presets[1];
      expect(copy.values, tech.values);
      expect(copy.rule, ChartPresetRule.none);
      expect(find.widgetWithText(TextField, 'Tech CCR copy'), findsOneWidget);
    });

    testWidgets('a duplicate of a 40-character name still fits the limit', (
      tester,
    ) async {
      final t = await open(tester, 'a', presets: [_preset('a', 'W' * 40)]);

      await tester.tap(find.byTooltip('Duplicate'));
      await tester.pumpAndSettle();

      expect(t.repo.presets[1].name.length, lessThanOrEqualTo(40));
      expect(t.repo.presets[1].name, endsWith('copy'));
    });

    testWidgets('a duplicate of an emoji name keeps whole characters', (
      tester,
    ) async {
      // One family emoji is one character on screen and seven code points.
      final family = String.fromCharCodes([
        0x1F468,
        0x200D,
        0x1F469,
        0x200D,
        0x1F467,
        0x200D,
        0x1F466,
      ]);
      final t = await open(tester, 'a', presets: [_preset('a', family * 38)]);

      await tester.tap(find.byTooltip('Duplicate'));
      await tester.pumpAndSettle();

      // Forty characters in all: 35 whole emoji, a space and "copy".
      expect(t.repo.presets[1].name, '${family * 35} copy');
    });

    testWidgets('Duplicate tapped twice makes one copy', (tester) async {
      final t = await open(tester, 'a', presets: [tech]);

      await tester.tap(find.byTooltip('Duplicate'));
      await tester.tap(find.byTooltip('Duplicate'), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(t.repo.presets.map((p) => p.name), ['Tech CCR', 'Tech CCR copy']);
    });

    testWidgets('a duplicate that fails to save says why', (tester) async {
      final t = await open(tester, 'a', presets: [tech]);
      t.repo.fail = StateError('disk full');

      await tester.tap(find.byTooltip('Duplicate'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(t.repo.presets, hasLength(1));
      expect(find.textContaining('disk full'), findsOneWidget);
      expect(find.widgetWithText(AppBar, 'Tech CCR'), findsOneWidget);
    });
  });

  testWidgets('a preset that is gone says so and offers the way back', (
    tester,
  ) async {
    await open(tester, 'gone');

    expect(find.text('This preset no longer exists.'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNothing);
  });

  group('in a view-only browser', () {
    setUp(() => ViewOnlyMode.instance.debugActive = true);
    tearDown(applyGlobalTestDefaults);

    testWidgets('Default shows its switches locked, and says why', (
      tester,
    ) async {
      final t = await open(tester, kDefaultChartPresetId);
      final before = t.settings.state;

      expect(find.byType(ViewOnlySettingsNote), findsOneWidget);
      await tester.tap(switchFor(ChartPresetSwitch.cns), warnIfMissed: false);
      await tester.tap(
        find.byKey(const ValueKey('chart-preset-right-axis')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();

      expect(t.settings.state, same(before));
      expect(find.byType(SwitchListTile), findsNWidgets(36));
    });

    testWidgets('a named preset is shown locked, with no Duplicate', (
      tester,
    ) async {
      final t = await open(
        tester,
        'a',
        presets: [
          _preset('a', 'Tech CCR', on: {ChartPresetSwitch.ppO2}),
        ],
      );

      expect(find.byType(ViewOnlySettingsNote), findsOneWidget);
      expect(find.byTooltip('Duplicate'), findsNothing);
      await tester.tap(switchFor(ChartPresetSwitch.cns), warnIfMissed: false);
      await tester.tap(
        find.widgetWithText(FilterChip, 'CCR'),
        warnIfMissed: false,
      );
      await tester.tap(find.byType(TextField), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(t.repo.configWrites, 0);
      expect(find.widgetWithText(AppBar, 'Tech CCR'), findsOneWidget);
    });
  });

  testWidgets('a list that fails to load says why, not that the preset is '
      'gone', (tester) async {
    await open(tester, 'a', listError: StateError('no diver'));

    expect(find.textContaining('no diver'), findsOneWidget);
    expect(find.text('This preset no longer exists.'), findsNothing);
  });

  for (final size in [const Size(360, 5600), const Size(1280, 5200)]) {
    testWidgets('a 40-character name and every condition fit ${size.width} '
        'wide', (tester) async {
      await open(
        tester,
        'a',
        size: size,
        presets: [
          _preset(
            'a',
            'W' * 40,
            on: ChartPresetSwitch.values.toSet(),
            rule: const ChartPresetRule(
              modes: {DiveMode.oc, DiveMode.ccr, DiveMode.scr, DiveMode.gauge},
              helium: HeliumCondition.withoutHelium,
              deco: DecoCondition.noDeco,
            ),
          ),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(SwitchListTile), findsNWidgets(36));
    });
  }
}
