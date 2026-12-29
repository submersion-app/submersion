import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_legend_bindings.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_settings_bindings.dart';

import 'profile_legend_presets_harness.dart';

/// How the chart state follows presets as they are stored: a save from the
/// chart, an edit in Settings or by sync, and a reset.
void main() {
  group('saving from the chart', () {
    test(
      'markSavedAs names the preset in effect and moves nothing else',
      () async {
        final h = LegendPresetsHarness(named: [namedPreset('mine')]);
        await h.show('gate', diveFacts('a'));
        h.notifier
          ..toggleSac()
          ..setRightAxisMetric(ProfileRightAxisMetric.sac);
        final before = h.state;

        h.notifier.markSavedAs('mine');

        expect(h.state, before.copyWith(presetId: 'mine'));
      },
    );

    test('the saved values arriving in the list reset nothing', () async {
      final h = LegendPresetsHarness(named: [namedPreset('mine')]);
      await h.show('gate', diveFacts('a'));
      h.notifier
        ..toggleSac()
        ..toggleTankPressure('t1');
      final saved = h.shownValues;

      h.setNamed([
        ChartPreset(
          id: 'mine',
          diverId: 'me',
          name: 'mine',
          values: saved,
          rule: ChartPresetRule.none,
          sortOrder: 0,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      ]);
      await h.settle();
      h.notifier.markSavedAs('mine');
      await h.settle();

      expect(h.state.showSac, isTrue);
      expect(h.state.showTankPressure, {'t1': false});
      expect(legendDiffersFromPreset(h.state, saved), isFalse);
    });

    test('replacing Default from the chart resets nothing', () async {
      final h = LegendPresetsHarness();
      await h.show('gate', diveFacts('a'));
      h.notifier
        ..toggleSac()
        ..toggleTankPressure('t1');
      final saved = h.shownValues;

      await h.settings.updateChartDefaults(
        (s) => settingsWithChartPresetValues(s, saved),
      );
      await h.settle();
      h.notifier.markSavedAs(kDefaultChartPresetId);
      await h.settle();

      expect(h.state.showSac, isTrue);
      expect(h.state.showTankPressure, {'t1': false});
    });
  });

  group('edits elsewhere', () {
    test(
      'a change to Default while it is in effect reloads the chart',
      () async {
        final h = LegendPresetsHarness();
        await h.show('gate', diveFacts('a'));
        h.notifier.toggleSac();

        await h.settings.updateChartDefaults(
          (s) => ChartPresetSwitch.gf.writeSetting(s, true),
        );
        await h.settle();

        expect(h.state.showGf, isTrue);
        expect(h.state.showSac, isFalse, reason: 'reset to the stored values');
      },
    );

    test(
      'a change to Default while another preset is in effect is ignored',
      () async {
        final h = LegendPresetsHarness(
          named: [
            namedPreset('ccr', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
          ],
        );
        await h.show('gate', diveFacts('a', mode: DiveMode.ccr));
        h.notifier.toggleSac();
        final toggled = h.state;

        await h.settings.updateChartDefaults(
          (s) => ChartPresetSwitch.gf.writeSetting(s, true),
        );
        await h.settle();

        expect(h.state, toggled);
      },
    );

    test('a change to the named preset in effect reloads the chart', () async {
      final h = LegendPresetsHarness(
        named: [
          namedPreset('ccr', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
        ],
      );
      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));
      h.notifier.toggleSac();

      h.setNamed([
        namedPreset(
          'ccr',
          on: {ChartPresetSwitch.ppO2, ChartPresetSwitch.cns},
          rule: ccrRule,
        ),
      ]);
      await h.settle();

      expect(h.state.presetId, 'ccr');
      expect(
        h.shownValues,
        presetValues({ChartPresetSwitch.ppO2, ChartPresetSwitch.cns}),
      );
    });

    test('a change to another preset leaves an edited chart alone', () async {
      final h = LegendPresetsHarness(
        named: [
          namedPreset('ccr', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
          namedPreset('other', on: {ChartPresetSwitch.gf}),
        ],
      );
      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));
      h.notifier.toggleSac();
      final toggled = h.state;

      h.setNamed([
        namedPreset('ccr', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
        namedPreset('other', on: {ChartPresetSwitch.gf, ChartPresetSwitch.otu}),
      ]);
      await h.settle();

      expect(h.state, toggled);
    });

    test(
      'the preset in effect being deleted resolves the dive again',
      () async {
        final h = LegendPresetsHarness(
          named: [
            namedPreset('ccr', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
            namedPreset('mine', on: {ChartPresetSwitch.heartRate}),
          ],
        );
        await h.show('gate', diveFacts('a', mode: DiveMode.ccr));
        h.notifier.loadPreset('mine');

        h.setNamed([
          namedPreset('ccr', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
        ]);
        await h.settle();

        expect(h.state.presetId, 'ccr');
        expect(h.shownValues, presetValues({ChartPresetSwitch.ppO2}));
      },
    );

    test(
      'a deleted preset on a chart no page is showing goes to Default',
      () async {
        final h = LegendPresetsHarness(
          named: [
            namedPreset('mine', on: {ChartPresetSwitch.heartRate}),
          ],
        );
        await h.settle();
        h.notifier.loadPreset('mine');
        expect(h.state.presetId, 'mine');

        h.setNamed(const []);
        await h.settle();

        expect(h.state.presetId, kDefaultChartPresetId);
        expect(h.shownValues, builtInChartPresetValues);
      },
    );

    test(
      'a deleted preset the dive called for falls back to Default',
      () async {
        final h = LegendPresetsHarness(
          named: [
            namedPreset('ccr', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
          ],
        );
        await h.show('gate', diveFacts('a', mode: DiveMode.ccr));

        h.setNamed(const []);
        await h.settle();

        expect(h.state.presetId, kDefaultChartPresetId);
        expect(h.shownValues, builtInChartPresetValues);
      },
    );

    test('a rule change resolves the dive on screen again', () async {
      final h = LegendPresetsHarness(
        named: [
          namedPreset('tech', on: {ChartPresetSwitch.ppO2}, rule: gaugeRule),
        ],
      );
      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));
      expect(h.state.presetId, kDefaultChartPresetId);

      h.setNamed([
        namedPreset('tech', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
      ]);
      await h.settle();

      expect(h.state.presetId, 'tech');
    });

    test('an order change resolves the dive on screen again', () async {
      final a = namedPreset('a', on: {ChartPresetSwitch.ppO2}, rule: ccrRule);
      final b = namedPreset('b', on: {ChartPresetSwitch.gf}, rule: ccrRule);
      final h = LegendPresetsHarness(named: [a, b]);
      await h.show('gate', diveFacts('x', mode: DiveMode.ccr));
      expect(h.state.presetId, 'a');

      h.setNamed([b, a]);
      await h.settle();

      expect(h.state.presetId, 'b');
    });

    test(
      'another diver\'s list replaces a preset that is not theirs',
      () async {
        final h = LegendPresetsHarness(
          named: [
            namedPreset('mine', on: {ChartPresetSwitch.heartRate}),
          ],
        );
        await h.show('gate', diveFacts('a'));
        h.notifier.loadPreset('mine');

        h.setNamed([
          namedPreset('theirs', on: {ChartPresetSwitch.gf}),
        ]);
        await h.settle();

        expect(h.state.presetId, kDefaultChartPresetId);
        expect(h.shownValues, builtInChartPresetValues);
      },
    );
  });

  group('reset', () {
    test('goes back to the stored values of the preset in effect', () async {
      final h = LegendPresetsHarness(
        named: [
          namedPreset('ccr', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
        ],
      );
      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));
      h.notifier
        ..toggleSac()
        ..setNdlSource(MetricDataSource.calculated);

      h.notifier.reset();
      await h.settle();

      expect(h.state.presetId, 'ccr');
      expect(h.shownValues, presetValues({ChartPresetSwitch.ppO2}));
      expect(h.state.ndlSource, MetricDataSource.computer);
    });
  });

  test(
    'a source default changing while waiting keeps the chart masked',
    () async {
      final h = LegendPresetsHarness(
        named: [
          namedPreset('deco', on: {ChartPresetSwitch.ceiling}, rule: decoRule),
        ],
      );
      await h.show('gate', diveFacts('a'));
      expect(h.state.presetPending, isTrue);

      await h.settings.setDefaultNdlSource(MetricDataSource.calculated);
      await h.settle();
      expect(h.state.presetPending, isTrue);
      expect(h.state.showCeiling, isFalse);

      h.verdicts['a']!.complete(true);
      await h.settle();

      expect(h.state.presetPending, isFalse);
      expect(h.state.presetId, 'deco');
      expect(h.state.ndlSource, MetricDataSource.calculated);
    },
  );
}
