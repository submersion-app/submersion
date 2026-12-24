import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart' show DiveMode;
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_legend_bindings.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_settings_bindings.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/save_chart_view_dialog.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_chart_preset_repository.dart';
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
  _Opened(this.container, this.repo, this.settings);
  final ProviderContainer container;
  final FakeChartPresetRepository repo;
  final MockSettingsNotifier settings;

  ProfileLegend get legend => container.read(profileLegendProvider.notifier);
  ProfileLegendState get state => container.read(profileLegendProvider);
  ChartPresetValues get shown => chartPresetValuesOfLegend(
    state,
    fallbackAxis: ProfileRightAxisMetric.temperature,
  );
}

void main() {
  Future<_Opened> harness(
    WidgetTester tester, {
    List<ChartPreset> presets = const [],
    String? diverId = 'me',
  }) async {
    final repo = FakeChartPresetRepository(presets);
    final settings = MockSettingsNotifier();
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => settings),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => diverId),
        chartPresetRepositoryProvider.overrideWithValue(repo),
        chartPresetsProvider.overrideWith(
          (ref) => repo.getAll('me', builtIn: builtInChartPresetValues),
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(container.listen(profileLegendProvider, (_, _) {}).close);
    await container.read(chartPresetsProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showSaveChartViewDialog(context),
                child: const Text('save view'),
              ),
            ),
          ),
        ),
      ),
    );
    return _Opened(container, repo, settings);
  }

  Future<void> openDialog(WidgetTester tester) async {
    await tester.tap(find.text('save view'));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('saving as new makes a preset of the whole chart, with no rule, '
      'at the end', (tester) async {
    final t = await harness(tester, presets: [_preset('a', 'First')]);
    t.legend
      ..toggleSac()
      ..togglePpHe()
      ..toggleTankPressure('t1');
    final before = t.state;
    final shown = t.shown;

    await openDialog(tester);
    await tester.enterText(find.byType(TextField), '  My view ');
    await save(tester);

    final created = t.repo.presets.last;
    expect(t.repo.presets.map((p) => p.name), ['First', 'My view']);
    expect(created.values, shown);
    expect(created.values[ChartPresetSwitch.ppHe], isTrue);
    expect(created.rule, ChartPresetRule.none);
    expect(t.state, before.copyWith(presetId: created.id));
    expect(legendDiffersFromPreset(t.state, created.values), isFalse);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Enter in the name field saves', (tester) async {
    final t = await harness(tester);

    await openDialog(tester);
    await tester.enterText(find.byType(TextField), 'My view');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(t.repo.presets.single.name, 'My view');
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a second submit while the first is being written saves once', (
    tester,
  ) async {
    final t = await harness(tester);
    await openDialog(tester);
    await tester.enterText(find.byType(TextField), 'Wreck');

    // The keyboard's submit, twice before the first write has landed.
    final submit = tester
        .widget<TextField>(find.byType(TextField))
        .onSubmitted!;
    submit('Wreck');
    submit('Wreck');
    await tester.pumpAndSettle();

    expect(t.repo.presets.map((p) => p.name), ['Wreck']);
  });

  testWidgets('Enter pressed twice saves one preset', (tester) async {
    final t = await harness(tester);

    await openDialog(tester);
    await tester.enterText(find.byType(TextField), 'Wreck');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(t.repo.presets.map((p) => p.name), ['Wreck']);
  });

  testWidgets('with no diver to save for it closes and saves nothing', (
    tester,
  ) async {
    final t = await harness(tester, diverId: null);

    await openDialog(tester);
    await tester.enterText(find.byType(TextField), 'My view');
    await save(tester);

    expect(t.repo.presets, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('an empty name is refused', (tester) async {
    final t = await harness(tester);

    await openDialog(tester);
    await save(tester);

    expect(find.text('Enter a name'), findsOneWidget);
    expect(t.repo.presets, isEmpty);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('replace preselects the preset in effect', (tester) async {
    final t = await harness(
      tester,
      presets: [_preset('a', 'First'), _preset('b', 'Second', sortOrder: 1)],
    );
    t.legend.loadPreset('b');
    await tester.pumpAndSettle();

    await openDialog(tester);
    await tester.tap(find.text('Replace a preset'));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
          .value,
      'b',
    );
  });

  testWidgets('replacing keeps the target\'s name, rule and unknown keys', (
    tester,
  ) async {
    const rule = ChartPresetRule(modes: {DiveMode.ccr});
    final t = await harness(
      tester,
      presets: [
        _preset(
          'a',
          'Tech',
          on: {ChartPresetSwitch.ppO2},
          rule: rule,
          raw: const {'v': 1, 'future': 7},
        ),
      ],
    );
    t.legend.loadPreset('a');
    t.legend.toggleCns();
    await tester.pumpAndSettle();
    final before = t.state;

    await openDialog(tester);
    await tester.tap(find.text('Replace a preset'));
    await tester.pumpAndSettle();
    await save(tester);

    final saved = t.repo.presets.single;
    expect(saved.name, 'Tech');
    expect(saved.rule, rule);
    expect(saved.rawConfig['future'], 7);
    expect(saved.values, t.shown);
    expect(saved.values[ChartPresetSwitch.cns], isTrue);
    expect(t.state, before);
    expect(legendDiffersFromPreset(t.state, saved.values), isFalse);
  });

  group('replacing a preset whose axis a newer version stored', () {
    ChartPreset newer() => _preset('a', 'Tech').copyWith(
      values: ChartPresetValues(
        switches: _values({ChartPresetSwitch.ppO2}).switches,
        rightAxisMetric: ProfileRightAxisMetric.temperature,
        axisUnreadable: true,
      ),
      rawConfig: const {'v': 2, 'rightAxisMetric': 'futureMetric'},
    );

    Future<_Opened> replace(
      WidgetTester tester, {
      void Function(_Opened t)? before,
    }) async {
      final t = await harness(tester, presets: [newer()]);
      t.legend.loadPreset('a');
      t.legend.toggleCns();
      before?.call(t);
      await tester.pumpAndSettle();
      await openDialog(tester);
      await tester.tap(find.text('Replace a preset'));
      await tester.pumpAndSettle();
      await save(tester);
      return t;
    }

    testWidgets('keeps that axis when the diver picked none on the chart', (
      tester,
    ) async {
      final t = await replace(tester);

      final saved = t.repo.presets.single.values;
      expect(saved[ChartPresetSwitch.cns], isTrue);
      expect(saved.axisUnreadable, isTrue);
    });

    testWidgets('takes the axis the diver picked on the chart', (tester) async {
      final t = await replace(
        tester,
        before: (t) => t.legend.setRightAxisMetric(ProfileRightAxisMetric.ndl),
      );

      final saved = t.repo.presets.single.values;
      expect(saved.axisUnreadable, isFalse);
      expect(saved.rightAxisMetric, ProfileRightAxisMetric.ndl);
    });
  });

  testWidgets('Default can be replaced, in one settings write', (tester) async {
    final t = await harness(tester, presets: [_preset('a', 'First')]);
    t.legend
      ..toggleGf()
      ..toggleTankPressure('t1');
    final before = t.state;
    final shown = t.shown;
    var writes = 0;
    t.settings.addListener((_) => writes++, fireImmediately: false);

    await openDialog(tester);
    await tester.tap(find.text('Replace a preset'));
    await tester.pumpAndSettle();
    await save(tester);

    expect(chartPresetValuesOfSettings(t.settings.state), shown);
    expect(t.settings.state.defaultShowGf, isTrue);
    expect(writes, 1);
    expect(t.repo.presets.single.values, _values({}));
    expect(t.state, before);
    expect(t.state.showTankPressure, {'t1': false});
  });

  testWidgets('another preset can be picked to replace', (tester) async {
    final t = await harness(
      tester,
      presets: [_preset('a', 'First'), _preset('b', 'Second', sortOrder: 1)],
    );
    t.legend.toggleSac();

    await openDialog(tester);
    await tester.tap(find.text('Replace a preset'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second').last);
    await tester.pumpAndSettle();
    await save(tester);

    expect(t.repo.presets[1].values, t.shown);
    expect(t.repo.presets[0].values, _values({}));
    expect(t.state.presetId, 'b');
  });

  testWidgets('a write that fails leaves the dialog usable', (tester) async {
    final t = await harness(tester);
    t.repo.fail = StateError('disk full');

    await openDialog(tester);
    await tester.enterText(find.byType(TextField), 'Mine');
    await save(tester);

    expect(find.textContaining('disk full'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(t.state.presetId, kDefaultChartPresetId);

    t.repo.fail = null;
    await save(tester);

    expect(t.repo.presets.single.name, 'Mine');
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('closing the dialog while it saves still finishes the save', (
    tester,
  ) async {
    final t = await harness(tester);
    final write = Completer<void>();
    t.repo.hold = write.future;

    await openDialog(tester);
    await tester.enterText(find.byType(TextField), 'Mine');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    // Dismissed by a tap outside the dialog.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    write.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(t.repo.presets.single.name, 'Mine');
    expect(t.state.presetId, t.repo.presets.single.id);
  });

  testWidgets('Cancel saves nothing', (tester) async {
    final t = await harness(tester);
    final before = t.state;

    await openDialog(tester);
    await tester.enterText(find.byType(TextField), 'Nope');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(t.repo.presets, isEmpty);
    expect(t.state, before);
  });
}
