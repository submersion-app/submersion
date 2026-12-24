import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/constants/profile_zoom_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_legend_bindings.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_settings_bindings.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import 'profile_legend_presets_harness.dart';

void main() {
  group('a diver with no named presets', () {
    test('starts on Default, as the chart always has', () async {
      final h = LegendPresetsHarness();
      await h.settle();

      expect(h.state.presetId, kDefaultChartPresetId);
      expect(h.state.presetPending, isFalse);
      expect(h.shownValues, builtInChartPresetValues);
      expect(h.state.rightAxisMetric, isNull);
    });

    test('showing a dive changes nothing', () async {
      final h = LegendPresetsHarness();
      await h.settle();
      final before = h.state;

      await h.show('gate', diveFacts('a'));

      expect(h.state, before);
      expect(h.verdictReads, 0);
    });

    test('toggles carry over from dive to dive', () async {
      final h = LegendPresetsHarness();
      await h.show('gate', diveFacts('a'));
      h.notifier.toggleSac();
      h.notifier.setNdlSource(MetricDataSource.calculated);
      final toggled = h.state;

      await h.show('gate', diveFacts('b', mode: DiveMode.ccr));

      expect(h.state, toggled);
    });

    test('the chart is never thought to change for a new dive', () async {
      final h = LegendPresetsHarness();
      await h.settle();

      expect(h.notifier.wouldChangeFor(diveFacts('a')), isFalse);
    });
  });

  group('carry-over', () {
    final presets = [
      namedPreset('ccr', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
      namedPreset('gauge', on: {ChartPresetSwitch.meanDepth}, rule: gaugeRule),
    ];

    test('a fresh chart starts from the preset its dive calls for', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.settle();

      expect(
        h.notifier.wouldChangeFor(diveFacts('a', mode: DiveMode.ccr)),
        isTrue,
      );
      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));

      expect(h.state.presetId, 'ccr');
      expect(h.shownValues, presetValues({ChartPresetSwitch.ppO2}));
    });

    test('a dive calling for the same preset touches nothing', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));
      h.notifier.toggleSac();
      final toggled = h.state;

      expect(
        h.notifier.wouldChangeFor(diveFacts('b', mode: DiveMode.ccr)),
        isFalse,
      );
      await h.show('gate', diveFacts('b', mode: DiveMode.ccr));

      expect(h.state, toggled);
    });

    test('a dive calling for another preset loads it', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));
      h.notifier.toggleSac();

      await h.show('gate', diveFacts('b', mode: DiveMode.gauge));

      expect(h.state.presetId, 'gauge');
      expect(h.shownValues, presetValues({ChartPresetSwitch.meanDepth}));
    });

    test('a dive no rule matches goes back to Default', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));

      await h.show('gate', diveFacts('b'));

      expect(h.state.presetId, kDefaultChartPresetId);
      expect(h.shownValues, builtInChartPresetValues);
    });

    test('loading keeps what a preset does not hold', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.settle();
      h.notifier
        ..setNdlSource(MetricDataSource.calculated)
        ..toggleTankPressure('t1')
        ..toggleAnnotations()
        ..togglePlannedProfile()
        ..hideRightAxis()
        ..setZoomMode(ProfileZoomMode.timeOnly);
      final before = h.state;

      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));

      expect(h.state.ndlSource, MetricDataSource.calculated);
      expect(h.state.showTankPressure, before.showTankPressure);
      expect(h.state.showAnnotations, before.showAnnotations);
      expect(h.state.showPlannedProfile, before.showPlannedProfile);
      expect(h.state.rightAxisHidden, isTrue);
      expect(h.state.zoomTimeOnly, isTrue);
    });

    test('loading clears the session\'s own right axis pick', () async {
      final h = LegendPresetsHarness(
        named: [
          namedPreset(
            'ccr',
            on: {ChartPresetSwitch.ppO2},
            rule: ccrRule,
            axis: ProfileRightAxisMetric.ppO2,
          ),
        ],
      );
      await h.settle();
      h.notifier.setRightAxisMetric(ProfileRightAxisMetric.sac);

      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));

      expect(h.state.rightAxisMetric, isNull);
      expect(
        h.notifier.getEffectiveRightAxisMetric(),
        ProfileRightAxisMetric.ppO2,
      );
    });
  });

  group('waiting on a deco verdict', () {
    final presets = [
      namedPreset(
        'deco',
        on: {ChartPresetSwitch.ceiling, ChartPresetSwitch.tts},
        rule: decoRule,
      ),
    ];

    test('the chart draws depth only until the verdict lands', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.settle();

      expect(h.notifier.wouldChangeFor(diveFacts('a')), isTrue);
      await h.show('gate', diveFacts('a'));

      expect(h.state.presetPending, isTrue);
      expect(
        ChartPresetSwitch.values.where(
          (s) =>
              s != ChartPresetSwitch.estimatedTankPressure &&
              s.legendValue(h.state),
        ),
        isEmpty,
      );
      expect(h.verdictReads, 1);
    });

    test('a deco verdict loads the preset once', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.show('gate', diveFacts('a'));
      var writes = 0;
      addTearDown(
        h.container.listen(profileLegendProvider, (_, _) => writes++).close,
      );

      h.verdicts['a']!.complete(true);
      await h.settle();

      expect(h.state.presetPending, isFalse);
      expect(h.state.presetId, 'deco');
      expect(
        h.shownValues,
        presetValues({ChartPresetSwitch.ceiling, ChartPresetSwitch.tts}),
      );
      expect(writes, 1);
    });

    test('resolving to the preset already called for puts the toggles back '
        'exactly', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.settle();
      h.notifier
        ..toggleSac()
        ..setRightAxisMetric(ProfileRightAxisMetric.heartRate);
      final before = h.state;
      await h.show('gate', diveFacts('a'));
      expect(h.state, isNot(before));

      h.verdicts['a']!.complete(false);
      await h.settle();

      expect(h.state, before);
    });

    test('a dive with no verdict falls through to Default', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.show('gate', diveFacts('a'));

      h.verdicts['a']!.complete(null);
      await h.settle();

      expect(h.state.presetPending, isFalse);
      expect(h.state.presetId, kDefaultChartPresetId);
      expect(h.shownValues, builtInChartPresetValues);
    });

    test('a verdict that fails ends the wait the same way', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.show('gate', diveFacts('a'));

      h.verdicts['a']!.completeError(StateError('analysis failed'));
      await h.settle();

      expect(h.state.presetPending, isFalse);
      expect(h.state.presetId, kDefaultChartPresetId);
    });

    test('a rule earlier in the list wins without the verdict', () async {
      final h = LegendPresetsHarness(
        named: [
          namedPreset('ccr', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
          ...presets,
        ],
      );

      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));

      expect(h.state.presetPending, isFalse);
      expect(h.state.presetId, 'ccr');
      expect(h.verdictReads, 0);
    });

    test(
      'showing another dive drops the wait and restores the toggles',
      () async {
        final h = LegendPresetsHarness(
          named: [
            namedPreset(
              'deco-ccr',
              on: {ChartPresetSwitch.ceiling},
              rule: const ChartPresetRule(
                modes: {DiveMode.ccr},
                deco: DecoCondition.deco,
              ),
            ),
          ],
        );
        await h.settle();
        h.notifier.toggleSac();
        final before = h.state;
        await h.show('gate', diveFacts('a', mode: DiveMode.ccr));
        expect(h.state.presetPending, isTrue);

        await h.show('gate', diveFacts('b'));

        expect(h.state, before);
        h.verdicts['a']!.complete(true);
        await h.settle();
        expect(h.state, before, reason: 'the dropped wait must not load later');
      },
    );

    test(
      'a toggle made while waiting is overwritten, a source change kept',
      () async {
        final h = LegendPresetsHarness(named: presets);
        await h.show('gate', diveFacts('a'));

        h.notifier
          ..togglePpO2()
          ..setNdlSource(MetricDataSource.calculated);
        h.verdicts['a']!.complete(false);
        await h.settle();

        expect(h.state.showPpO2, isFalse);
        expect(h.state.ndlSource, MetricDataSource.calculated);
      },
    );

    test('the last surface leaving ends the wait', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.settle();
      final before = h.state;
      await h.show('gate', diveFacts('a'));

      h.notifier.releaseGate('gate');
      await h.settle();

      expect(h.state, before);
    });

    test(
      'a verdict that lands while a rebuild is due still ends the wait',
      () async {
        final h = LegendPresetsHarness(named: presets);
        await h.show('gate', diveFacts('a'));
        expect(h.state.presetPending, isTrue);

        // Reset invalidates the chart state, whose listeners are paused
        // until it rebuilds. The verdict lands in between, so nothing is
        // told of it.
        h.verdicts['a']!.complete(true);
        h.notifier.reset();
        await h.settle();

        expect(h.state.presetPending, isFalse);
        expect(h.state.presetId, 'deco');
        expect(h.state.showCeiling, isTrue);
      },
    );

    test(
      'a default changed during the wait shows when it ends on Default',
      () async {
        final h = LegendPresetsHarness(named: presets);
        await h.show('gate', diveFacts('a'));
        expect(h.state.presetPending, isTrue);

        await h.settings.updateChartDefaults(
          (s) => ChartPresetSwitch.gf.writeSetting(s, true),
        );
        await h.settle();
        expect(h.state.presetPending, isTrue);

        h.verdicts['a']!.complete(false);
        await h.settle();

        expect(h.state.presetPending, isFalse);
        expect(h.state.presetId, kDefaultChartPresetId);
        expect(h.state.showGf, isTrue);
      },
    );

    test(
      'a list change during a wait is not taken for a rule change later',
      () async {
        final h = LegendPresetsHarness(
          named: [
            ...presets,
            namedPreset('other', on: {ChartPresetSwitch.sac}),
          ],
        );
        await h.show('gate', diveFacts('a'));
        expect(h.state.presetPending, isTrue);

        // Another preset's switches change while the chart waits.
        h.setNamed([
          ...presets,
          namedPreset('other', on: {ChartPresetSwitch.gf}),
        ]);
        await h.settle();
        h.verdicts['a']!.complete(true);
        await h.settle();
        expect(h.state.presetId, 'deco');
        final reads = h.verdictReads;

        // And once more afterwards. No rule moved, so the dive on screen is
        // not resolved again and its verdict is not read again.
        h.setNamed([
          ...presets,
          namedPreset('other', on: {ChartPresetSwitch.cns}),
        ]);
        await h.settle();

        expect(h.verdictReads, reads);
        expect(h.state.presetPending, isFalse);
        expect(h.state.presetId, 'deco');
      },
    );
  });

  group('the preset list still loading', () {
    test('is waited for, then the dive\'s preset loads', () async {
      final h = LegendPresetsHarness(named: null);
      await h.settle();

      expect(
        h.notifier.wouldChangeFor(diveFacts('a', mode: DiveMode.ccr)),
        isTrue,
      );
      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));
      expect(h.state.presetPending, isTrue);

      h.setNamed([
        namedPreset('ccr', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
      ]);
      await h.settle();

      expect(h.state.presetPending, isFalse);
      expect(h.state.presetId, 'ccr');
    });

    test('a list that fails to load reads as no presets', () async {
      final h = LegendPresetsHarness();
      final failing = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          chartPresetsProvider.overrideWith(
            (ref) async => throw StateError('no database'),
          ),
        ],
      );
      addTearDown(failing.dispose);
      addTearDown(failing.listen(profileLegendProvider, (_, _) {}).close);
      await pumpEventQueue();
      final before = failing.read(profileLegendProvider);

      failing
          .read(profileLegendProvider.notifier)
          .announceDive('g', diveFacts('a'));
      await pumpEventQueue();

      expect(failing.read(profileLegendProvider), before);
      expect(before.presetPending, isFalse);
      expect(h.state.presetId, kDefaultChartPresetId);
    });
  });

  group('picking by hand', () {
    final presets = [
      namedPreset('ccr', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
      namedPreset('gauge', on: {ChartPresetSwitch.meanDepth}, rule: gaugeRule),
      namedPreset('mine', on: {ChartPresetSwitch.heartRate}),
    ];

    test('loads the preset now', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));

      h.notifier.loadPreset('mine');

      expect(h.state.presetId, 'mine');
      expect(h.shownValues, presetValues({ChartPresetSwitch.heartRate}));
    });

    test('carries over until a dive calls for a different preset', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));
      h.notifier.loadPreset('mine');

      await h.show('gate', diveFacts('b', mode: DiveMode.ccr));
      expect(h.state.presetId, 'mine');

      await h.show('gate', diveFacts('c', mode: DiveMode.gauge));
      expect(h.state.presetId, 'gauge');
    });

    test(
      'picking the preset in effect again reloads its stored values',
      () async {
        final h = LegendPresetsHarness(named: presets);
        await h.show('gate', diveFacts('a', mode: DiveMode.ccr));
        h.notifier.toggleSac();

        h.notifier.loadPreset('ccr');

        expect(h.shownValues, presetValues({ChartPresetSwitch.ppO2}));
      },
    );

    test('picking Default loads the diver\'s defaults', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.show('gate', diveFacts('a', mode: DiveMode.ccr));

      h.notifier.loadPreset(kDefaultChartPresetId);

      expect(h.state.presetId, kDefaultChartPresetId);
      expect(h.shownValues, builtInChartPresetValues);
    });

    test('a pick while waiting ends the wait', () async {
      final h = LegendPresetsHarness(
        named: [
          namedPreset('deco', on: {ChartPresetSwitch.ceiling}, rule: decoRule),
          ...presets,
        ],
      );
      await h.show('gate', diveFacts('a'));
      expect(h.state.presetPending, isTrue);

      h.notifier.loadPreset('mine');
      h.verdicts['a']!.complete(true);
      await h.settle();

      expect(h.state.presetPending, isFalse);
      expect(h.state.presetId, 'mine');
    });

    test('an id that names no preset loads Default', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.settle();

      h.notifier.loadPreset('gone');

      expect(h.state.presetId, kDefaultChartPresetId);
    });
  });

  group('resolved once per showing', () {
    final presets = [
      namedPreset('ccr', on: {ChartPresetSwitch.ppO2}, rule: ccrRule),
    ];

    test('a second surface on the same dive resolves nothing again', () async {
      final h = LegendPresetsHarness(named: presets);
      await h.show('page', diveFacts('a'));

      await h.show('fullscreen', diveFacts('a', mode: DiveMode.ccr));

      expect(h.state.presetId, kDefaultChartPresetId);
    });

    test(
      'a dive shown again after every surface left is resolved again',
      () async {
        final h = LegendPresetsHarness(named: presets);
        await h.show('page', diveFacts('a'));
        h.notifier.releaseGate('page');
        await h.settle();

        await h.show('page', diveFacts('a', mode: DiveMode.ccr));

        expect(h.state.presetId, 'ccr');
      },
    );

    test(
      'when the top surface leaves, the dive beneath is shown again',
      () async {
        final h = LegendPresetsHarness(named: presets);
        await h.show('list', diveFacts('a'));
        await h.show('pushed', diveFacts('b', mode: DiveMode.ccr));
        expect(h.state.presetId, 'ccr');

        h.notifier.releaseGate('pushed');
        await h.settle();

        expect(h.state.presetId, kDefaultChartPresetId);
      },
    );

    test(
      'a surface leaving while another shows the same dive does nothing',
      () async {
        final h = LegendPresetsHarness(named: presets);
        await h.show('page', diveFacts('a', mode: DiveMode.ccr));
        await h.show('fullscreen', diveFacts('a', mode: DiveMode.ccr));
        h.notifier.toggleSac();
        final toggled = h.state;

        h.notifier.releaseGate('fullscreen');
        await h.settle();

        expect(h.state, toggled);
      },
    );
  });
}
