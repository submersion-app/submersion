import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/constants/profile_zoom_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_resolver.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_legend_bindings.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_settings_bindings.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/insights/presentation/providers/dive_deco_verdict_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';

ChartPresetValues _values(
  Set<ChartPresetSwitch> on, {
  ProfileRightAxisMetric axis = ProfileRightAxisMetric.temperature,
}) => ChartPresetValues(
  switches: {for (final s in ChartPresetSwitch.values) s: on.contains(s)},
  rightAxisMetric: axis,
);

ChartPreset _preset(
  String id, {
  Set<ChartPresetSwitch> on = const {},
  ChartPresetRule rule = ChartPresetRule.none,
  ProfileRightAxisMetric axis = ProfileRightAxisMetric.temperature,
  int sortOrder = 0,
}) => ChartPreset(
  id: id,
  diverId: 'me',
  name: id,
  values: _values(on, axis: axis),
  rule: rule,
  sortOrder: sortOrder,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

ChartPresetDiveFacts _dive(
  String id, {
  DiveMode mode = DiveMode.oc,
  bool helium = false,
}) => ChartPresetDiveFacts(diveId: id, mode: mode, hasHelium: helium);

const _ccr = ChartPresetRule(modes: {DiveMode.ccr});
const _gauge = ChartPresetRule(modes: {DiveMode.gauge});
const _deco = ChartPresetRule(deco: DecoCondition.deco);

/// The named presets the chart state reads; null while they load.
final _named = StateProvider<List<ChartPreset>?>((ref) => const []);

class _Harness {
  _Harness({
    List<ChartPreset>? named = const [],
    AppSettings settings = const AppSettings(),
  }) : settings = MockSettingsNotifier(settings) {
    container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => this.settings),
        _named.overrideWith((ref) => named),
        chartPresetsProvider.overrideWith((ref) async {
          final list = ref.watch(_named);
          if (list == null) return Completer<List<ChartPreset>>().future;
          return list;
        }),
        diveDecoVerdictProvider.overrideWith((ref, diveId) {
          verdictReads++;
          return (verdicts[diveId] ??= Completer<bool?>()).future;
        }),
      ],
    );
    addTearDown(container.dispose);
    // Keep the autoDispose provider alive, like a mounted chart would.
    addTearDown(container.listen(profileLegendProvider, (_, _) {}).close);
  }

  final MockSettingsNotifier settings;
  late final ProviderContainer container;
  final verdicts = <String, Completer<bool?>>{};
  var verdictReads = 0;

  ProfileLegend get notifier => container.read(profileLegendProvider.notifier);
  ProfileLegendState get state => container.read(profileLegendProvider);

  /// Lets the preset list load and every listener run.
  Future<void> settle() async {
    await pumpEventQueue();
    await container.pump();
    await pumpEventQueue();
  }

  Future<void> show(Object gate, ChartPresetDiveFacts facts) async {
    notifier.announceDive(gate, facts);
    await settle();
  }

  void setNamed(List<ChartPreset>? list) =>
      container.read(_named.notifier).state = list;

  ChartPresetValues get shownValues => chartPresetValuesOfLegend(
    state,
    fallbackAxis: ProfileRightAxisMetric.temperature,
  );
}

void main() {
  group('a diver with no named presets', () {
    test('starts on Default, as the chart always has', () async {
      final h = _Harness();
      await h.settle();

      expect(h.state.presetId, kDefaultChartPresetId);
      expect(h.state.presetPending, isFalse);
      expect(h.shownValues, builtInChartPresetValues);
      expect(h.state.rightAxisMetric, isNull);
    });

    test('showing a dive changes nothing', () async {
      final h = _Harness();
      await h.settle();
      final before = h.state;

      await h.show('gate', _dive('a'));

      expect(h.state, before);
      expect(h.verdictReads, 0);
    });

    test('toggles carry over from dive to dive', () async {
      final h = _Harness();
      await h.show('gate', _dive('a'));
      h.notifier.toggleSac();
      h.notifier.setNdlSource(MetricDataSource.calculated);
      final toggled = h.state;

      await h.show('gate', _dive('b', mode: DiveMode.ccr));

      expect(h.state, toggled);
    });

    test('the chart is never thought to change for a new dive', () async {
      final h = _Harness();
      await h.settle();

      expect(h.notifier.wouldChangeFor(_dive('a')), isFalse);
    });
  });

  group('carry-over', () {
    final presets = [
      _preset('ccr', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
      _preset('gauge', on: {ChartPresetSwitch.meanDepth}, rule: _gauge),
    ];

    test('a fresh chart starts from the preset its dive calls for', () async {
      final h = _Harness(named: presets);
      await h.settle();

      expect(h.notifier.wouldChangeFor(_dive('a', mode: DiveMode.ccr)), isTrue);
      await h.show('gate', _dive('a', mode: DiveMode.ccr));

      expect(h.state.presetId, 'ccr');
      expect(h.shownValues, _values({ChartPresetSwitch.ppO2}));
    });

    test('a dive calling for the same preset touches nothing', () async {
      final h = _Harness(named: presets);
      await h.show('gate', _dive('a', mode: DiveMode.ccr));
      h.notifier.toggleSac();
      final toggled = h.state;

      expect(
        h.notifier.wouldChangeFor(_dive('b', mode: DiveMode.ccr)),
        isFalse,
      );
      await h.show('gate', _dive('b', mode: DiveMode.ccr));

      expect(h.state, toggled);
    });

    test('a dive calling for another preset loads it', () async {
      final h = _Harness(named: presets);
      await h.show('gate', _dive('a', mode: DiveMode.ccr));
      h.notifier.toggleSac();

      await h.show('gate', _dive('b', mode: DiveMode.gauge));

      expect(h.state.presetId, 'gauge');
      expect(h.shownValues, _values({ChartPresetSwitch.meanDepth}));
    });

    test('a dive no rule matches goes back to Default', () async {
      final h = _Harness(named: presets);
      await h.show('gate', _dive('a', mode: DiveMode.ccr));

      await h.show('gate', _dive('b'));

      expect(h.state.presetId, kDefaultChartPresetId);
      expect(h.shownValues, builtInChartPresetValues);
    });

    test('loading keeps what a preset does not hold', () async {
      final h = _Harness(named: presets);
      await h.settle();
      h.notifier
        ..setNdlSource(MetricDataSource.calculated)
        ..toggleTankPressure('t1')
        ..toggleAnnotations()
        ..togglePlannedProfile()
        ..hideRightAxis()
        ..setZoomMode(ProfileZoomMode.timeOnly);
      final before = h.state;

      await h.show('gate', _dive('a', mode: DiveMode.ccr));

      expect(h.state.ndlSource, MetricDataSource.calculated);
      expect(h.state.showTankPressure, before.showTankPressure);
      expect(h.state.showAnnotations, before.showAnnotations);
      expect(h.state.showPlannedProfile, before.showPlannedProfile);
      expect(h.state.rightAxisHidden, isTrue);
      expect(h.state.zoomTimeOnly, isTrue);
    });

    test('loading clears the session\'s own right axis pick', () async {
      final h = _Harness(
        named: [
          _preset(
            'ccr',
            on: {ChartPresetSwitch.ppO2},
            rule: _ccr,
            axis: ProfileRightAxisMetric.ppO2,
          ),
        ],
      );
      await h.settle();
      h.notifier.setRightAxisMetric(ProfileRightAxisMetric.sac);

      await h.show('gate', _dive('a', mode: DiveMode.ccr));

      expect(h.state.rightAxisMetric, isNull);
      expect(
        h.notifier.getEffectiveRightAxisMetric(),
        ProfileRightAxisMetric.ppO2,
      );
    });
  });

  group('waiting on a deco verdict', () {
    final presets = [
      _preset(
        'deco',
        on: {ChartPresetSwitch.ceiling, ChartPresetSwitch.tts},
        rule: _deco,
      ),
    ];

    test('the chart draws depth only until the verdict lands', () async {
      final h = _Harness(named: presets);
      await h.settle();

      expect(h.notifier.wouldChangeFor(_dive('a')), isTrue);
      await h.show('gate', _dive('a'));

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
      final h = _Harness(named: presets);
      await h.show('gate', _dive('a'));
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
        _values({ChartPresetSwitch.ceiling, ChartPresetSwitch.tts}),
      );
      expect(writes, 1);
    });

    test('resolving to the preset already called for puts the toggles back '
        'exactly', () async {
      final h = _Harness(named: presets);
      await h.settle();
      h.notifier
        ..toggleSac()
        ..setRightAxisMetric(ProfileRightAxisMetric.heartRate);
      final before = h.state;
      await h.show('gate', _dive('a'));
      expect(h.state, isNot(before));

      h.verdicts['a']!.complete(false);
      await h.settle();

      expect(h.state, before);
    });

    test('a dive with no verdict falls through to Default', () async {
      final h = _Harness(named: presets);
      await h.show('gate', _dive('a'));

      h.verdicts['a']!.complete(null);
      await h.settle();

      expect(h.state.presetPending, isFalse);
      expect(h.state.presetId, kDefaultChartPresetId);
      expect(h.shownValues, builtInChartPresetValues);
    });

    test('a verdict that fails ends the wait the same way', () async {
      final h = _Harness(named: presets);
      await h.show('gate', _dive('a'));

      h.verdicts['a']!.completeError(StateError('analysis failed'));
      await h.settle();

      expect(h.state.presetPending, isFalse);
      expect(h.state.presetId, kDefaultChartPresetId);
    });

    test('a rule earlier in the list wins without the verdict', () async {
      final h = _Harness(
        named: [
          _preset('ccr', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
          ...presets,
        ],
      );

      await h.show('gate', _dive('a', mode: DiveMode.ccr));

      expect(h.state.presetPending, isFalse);
      expect(h.state.presetId, 'ccr');
      expect(h.verdictReads, 0);
    });

    test(
      'showing another dive drops the wait and restores the toggles',
      () async {
        final h = _Harness(
          named: [
            _preset(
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
        await h.show('gate', _dive('a', mode: DiveMode.ccr));
        expect(h.state.presetPending, isTrue);

        await h.show('gate', _dive('b'));

        expect(h.state, before);
        h.verdicts['a']!.complete(true);
        await h.settle();
        expect(h.state, before, reason: 'the dropped wait must not load later');
      },
    );

    test(
      'a toggle made while waiting is overwritten, a source change kept',
      () async {
        final h = _Harness(named: presets);
        await h.show('gate', _dive('a'));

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
      final h = _Harness(named: presets);
      await h.settle();
      final before = h.state;
      await h.show('gate', _dive('a'));

      h.notifier.releaseGate('gate');
      await h.settle();

      expect(h.state, before);
    });
  });

  group('the preset list still loading', () {
    test('is waited for, then the dive\'s preset loads', () async {
      final h = _Harness(named: null);
      await h.settle();

      expect(h.notifier.wouldChangeFor(_dive('a', mode: DiveMode.ccr)), isTrue);
      await h.show('gate', _dive('a', mode: DiveMode.ccr));
      expect(h.state.presetPending, isTrue);

      h.setNamed([
        _preset('ccr', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
      ]);
      await h.settle();

      expect(h.state.presetPending, isFalse);
      expect(h.state.presetId, 'ccr');
    });

    test('a list that fails to load reads as no presets', () async {
      final h = _Harness();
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
          .announceDive('g', _dive('a'));
      await pumpEventQueue();

      expect(failing.read(profileLegendProvider), before);
      expect(before.presetPending, isFalse);
      expect(h.state.presetId, kDefaultChartPresetId);
    });
  });

  group('picking by hand', () {
    final presets = [
      _preset('ccr', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
      _preset('gauge', on: {ChartPresetSwitch.meanDepth}, rule: _gauge),
      _preset('mine', on: {ChartPresetSwitch.heartRate}),
    ];

    test('loads the preset now', () async {
      final h = _Harness(named: presets);
      await h.show('gate', _dive('a', mode: DiveMode.ccr));

      h.notifier.loadPreset('mine');

      expect(h.state.presetId, 'mine');
      expect(h.shownValues, _values({ChartPresetSwitch.heartRate}));
    });

    test('carries over until a dive calls for a different preset', () async {
      final h = _Harness(named: presets);
      await h.show('gate', _dive('a', mode: DiveMode.ccr));
      h.notifier.loadPreset('mine');

      await h.show('gate', _dive('b', mode: DiveMode.ccr));
      expect(h.state.presetId, 'mine');

      await h.show('gate', _dive('c', mode: DiveMode.gauge));
      expect(h.state.presetId, 'gauge');
    });

    test(
      'picking the preset in effect again reloads its stored values',
      () async {
        final h = _Harness(named: presets);
        await h.show('gate', _dive('a', mode: DiveMode.ccr));
        h.notifier.toggleSac();

        h.notifier.loadPreset('ccr');

        expect(h.shownValues, _values({ChartPresetSwitch.ppO2}));
      },
    );

    test('picking Default loads the diver\'s defaults', () async {
      final h = _Harness(named: presets);
      await h.show('gate', _dive('a', mode: DiveMode.ccr));

      h.notifier.loadPreset(kDefaultChartPresetId);

      expect(h.state.presetId, kDefaultChartPresetId);
      expect(h.shownValues, builtInChartPresetValues);
    });

    test('a pick while waiting ends the wait', () async {
      final h = _Harness(
        named: [
          _preset('deco', on: {ChartPresetSwitch.ceiling}, rule: _deco),
          ...presets,
        ],
      );
      await h.show('gate', _dive('a'));
      expect(h.state.presetPending, isTrue);

      h.notifier.loadPreset('mine');
      h.verdicts['a']!.complete(true);
      await h.settle();

      expect(h.state.presetPending, isFalse);
      expect(h.state.presetId, 'mine');
    });

    test('an id that names no preset loads Default', () async {
      final h = _Harness(named: presets);
      await h.settle();

      h.notifier.loadPreset('gone');

      expect(h.state.presetId, kDefaultChartPresetId);
    });
  });

  group('resolved once per showing', () {
    final presets = [
      _preset('ccr', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
    ];

    test('a second surface on the same dive resolves nothing again', () async {
      final h = _Harness(named: presets);
      await h.show('page', _dive('a'));

      await h.show('fullscreen', _dive('a', mode: DiveMode.ccr));

      expect(h.state.presetId, kDefaultChartPresetId);
    });

    test(
      'a dive shown again after every surface left is resolved again',
      () async {
        final h = _Harness(named: presets);
        await h.show('page', _dive('a'));
        h.notifier.releaseGate('page');
        await h.settle();

        await h.show('page', _dive('a', mode: DiveMode.ccr));

        expect(h.state.presetId, 'ccr');
      },
    );

    test(
      'when the top surface leaves, the dive beneath is shown again',
      () async {
        final h = _Harness(named: presets);
        await h.show('list', _dive('a'));
        await h.show('pushed', _dive('b', mode: DiveMode.ccr));
        expect(h.state.presetId, 'ccr');

        h.notifier.releaseGate('pushed');
        await h.settle();

        expect(h.state.presetId, kDefaultChartPresetId);
      },
    );

    test(
      'a surface leaving while another shows the same dive does nothing',
      () async {
        final h = _Harness(named: presets);
        await h.show('page', _dive('a', mode: DiveMode.ccr));
        await h.show('fullscreen', _dive('a', mode: DiveMode.ccr));
        h.notifier.toggleSac();
        final toggled = h.state;

        h.notifier.releaseGate('fullscreen');
        await h.settle();

        expect(h.state, toggled);
      },
    );
  });

  group('saving from the chart', () {
    test(
      'markSavedAs names the preset in effect and moves nothing else',
      () async {
        final h = _Harness(named: [_preset('mine')]);
        await h.show('gate', _dive('a'));
        h.notifier
          ..toggleSac()
          ..setRightAxisMetric(ProfileRightAxisMetric.sac);
        final before = h.state;

        h.notifier.markSavedAs('mine');

        expect(h.state, before.copyWith(presetId: 'mine'));
      },
    );

    test('the saved values arriving in the list reset nothing', () async {
      final h = _Harness(named: [_preset('mine')]);
      await h.show('gate', _dive('a'));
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
      final h = _Harness();
      await h.show('gate', _dive('a'));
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
        final h = _Harness();
        await h.show('gate', _dive('a'));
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
        final h = _Harness(
          named: [
            _preset('ccr', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
          ],
        );
        await h.show('gate', _dive('a', mode: DiveMode.ccr));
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
      final h = _Harness(
        named: [
          _preset('ccr', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
        ],
      );
      await h.show('gate', _dive('a', mode: DiveMode.ccr));
      h.notifier.toggleSac();

      h.setNamed([
        _preset(
          'ccr',
          on: {ChartPresetSwitch.ppO2, ChartPresetSwitch.cns},
          rule: _ccr,
        ),
      ]);
      await h.settle();

      expect(h.state.presetId, 'ccr');
      expect(
        h.shownValues,
        _values({ChartPresetSwitch.ppO2, ChartPresetSwitch.cns}),
      );
    });

    test('a change to another preset leaves an edited chart alone', () async {
      final h = _Harness(
        named: [
          _preset('ccr', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
          _preset('other', on: {ChartPresetSwitch.gf}),
        ],
      );
      await h.show('gate', _dive('a', mode: DiveMode.ccr));
      h.notifier.toggleSac();
      final toggled = h.state;

      h.setNamed([
        _preset('ccr', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
        _preset('other', on: {ChartPresetSwitch.gf, ChartPresetSwitch.otu}),
      ]);
      await h.settle();

      expect(h.state, toggled);
    });

    test(
      'the preset in effect being deleted resolves the dive again',
      () async {
        final h = _Harness(
          named: [
            _preset('ccr', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
            _preset('mine', on: {ChartPresetSwitch.heartRate}),
          ],
        );
        await h.show('gate', _dive('a', mode: DiveMode.ccr));
        h.notifier.loadPreset('mine');

        h.setNamed([
          _preset('ccr', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
        ]);
        await h.settle();

        expect(h.state.presetId, 'ccr');
        expect(h.shownValues, _values({ChartPresetSwitch.ppO2}));
      },
    );

    test(
      'a deleted preset on a chart no page is showing goes to Default',
      () async {
        final h = _Harness(
          named: [
            _preset('mine', on: {ChartPresetSwitch.heartRate}),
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
        final h = _Harness(
          named: [
            _preset('ccr', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
          ],
        );
        await h.show('gate', _dive('a', mode: DiveMode.ccr));

        h.setNamed(const []);
        await h.settle();

        expect(h.state.presetId, kDefaultChartPresetId);
        expect(h.shownValues, builtInChartPresetValues);
      },
    );

    test('a rule change resolves the dive on screen again', () async {
      final h = _Harness(
        named: [
          _preset('tech', on: {ChartPresetSwitch.ppO2}, rule: _gauge),
        ],
      );
      await h.show('gate', _dive('a', mode: DiveMode.ccr));
      expect(h.state.presetId, kDefaultChartPresetId);

      h.setNamed([
        _preset('tech', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
      ]);
      await h.settle();

      expect(h.state.presetId, 'tech');
    });

    test('an order change resolves the dive on screen again', () async {
      final a = _preset('a', on: {ChartPresetSwitch.ppO2}, rule: _ccr);
      final b = _preset('b', on: {ChartPresetSwitch.gf}, rule: _ccr);
      final h = _Harness(named: [a, b]);
      await h.show('gate', _dive('x', mode: DiveMode.ccr));
      expect(h.state.presetId, 'a');

      h.setNamed([b, a]);
      await h.settle();

      expect(h.state.presetId, 'b');
    });

    test(
      'another diver\'s list replaces a preset that is not theirs',
      () async {
        final h = _Harness(
          named: [
            _preset('mine', on: {ChartPresetSwitch.heartRate}),
          ],
        );
        await h.show('gate', _dive('a'));
        h.notifier.loadPreset('mine');

        h.setNamed([
          _preset('theirs', on: {ChartPresetSwitch.gf}),
        ]);
        await h.settle();

        expect(h.state.presetId, kDefaultChartPresetId);
        expect(h.shownValues, builtInChartPresetValues);
      },
    );
  });

  group('reset', () {
    test('goes back to the stored values of the preset in effect', () async {
      final h = _Harness(
        named: [
          _preset('ccr', on: {ChartPresetSwitch.ppO2}, rule: _ccr),
        ],
      );
      await h.show('gate', _dive('a', mode: DiveMode.ccr));
      h.notifier
        ..toggleSac()
        ..setNdlSource(MetricDataSource.calculated);

      h.notifier.reset();
      await h.settle();

      expect(h.state.presetId, 'ccr');
      expect(h.shownValues, _values({ChartPresetSwitch.ppO2}));
      expect(h.state.ndlSource, MetricDataSource.computer);
    });
  });

  test(
    'a source default changing while waiting keeps the chart masked',
    () async {
      final h = _Harness(
        named: [
          _preset('deco', on: {ChartPresetSwitch.ceiling}, rule: _deco),
        ],
      );
      await h.show('gate', _dive('a'));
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
