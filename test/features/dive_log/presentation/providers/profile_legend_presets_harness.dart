import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_resolver.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_legend_bindings.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/insights/presentation/providers/dive_deco_verdict_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';

// What the chart state's preset tests share (issue #5504): presets, dives
// and a container whose preset list and deco verdicts the test controls.

ChartPresetValues presetValues(
  Set<ChartPresetSwitch> on, {
  ProfileRightAxisMetric axis = ProfileRightAxisMetric.temperature,
}) => ChartPresetValues(
  switches: {for (final s in ChartPresetSwitch.values) s: on.contains(s)},
  rightAxisMetric: axis,
);

ChartPreset namedPreset(
  String id, {
  Set<ChartPresetSwitch> on = const {},
  ChartPresetRule rule = ChartPresetRule.none,
  ProfileRightAxisMetric axis = ProfileRightAxisMetric.temperature,
  int sortOrder = 0,
}) => ChartPreset(
  id: id,
  diverId: 'me',
  name: id,
  values: presetValues(on, axis: axis),
  rule: rule,
  sortOrder: sortOrder,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

ChartPresetDiveFacts diveFacts(
  String id, {
  DiveMode mode = DiveMode.oc,
  bool helium = false,
}) => ChartPresetDiveFacts(diveId: id, mode: mode, hasHelium: helium);

const ccrRule = ChartPresetRule(modes: {DiveMode.ccr});
const gaugeRule = ChartPresetRule(modes: {DiveMode.gauge});
const decoRule = ChartPresetRule(deco: DecoCondition.deco);

/// The named presets the chart state reads; null while they load.
final namedPresetsForTest = StateProvider<List<ChartPreset>?>(
  (ref) => const [],
);

class LegendPresetsHarness {
  LegendPresetsHarness({
    List<ChartPreset>? named = const [],
    AppSettings settings = const AppSettings(),
  }) : settings = MockSettingsNotifier(settings) {
    container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => this.settings),
        namedPresetsForTest.overrideWith((ref) => named),
        chartPresetsProvider.overrideWith((ref) async {
          final list = ref.watch(namedPresetsForTest);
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
      container.read(namedPresetsForTest.notifier).state = list;

  ChartPresetValues get shownValues => chartPresetValuesOfLegend(
    state,
    fallbackAxis: ProfileRightAxisMetric.temperature,
  );
}
