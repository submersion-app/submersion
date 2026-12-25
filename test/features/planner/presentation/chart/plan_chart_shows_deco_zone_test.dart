import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart' show DiveMode;
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_resolver.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/planner/presentation/chart/plan_deco_zone_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';

/// Issue #5504: the planner's deco zone follows the dive log's switch, but
/// not a chart preset that a dive happened to load.
void main() {
  ChartPreset preset(String id, Set<ChartPresetSwitch> on) => ChartPreset(
    id: id,
    diverId: 'me',
    name: id,
    values: ChartPresetValues(
      switches: {for (final s in ChartPresetSwitch.values) s: on.contains(s)},
      rightAxisMetric: ProfileRightAxisMetric.temperature,
    ),
    rule: ChartPresetRule.none,
    sortOrder: 0,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  Future<ProviderContainer> container({
    required bool defaultShowsDecoZone,
    List<ChartPreset>? named = const [],
  }) async {
    final c = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          (ref) => MockSettingsNotifier(
            AppSettings(defaultShowDecoZone: defaultShowsDecoZone),
          ),
        ),
        chartPresetsProvider.overrideWith(
          (ref) async => named ?? await Completer<List<ChartPreset>>().future,
        ),
      ],
    );
    addTearDown(c.dispose);
    addTearDown(c.listen(profileLegendProvider, (_, _) {}).close);
    addTearDown(c.listen(planChartShowsDecoZoneProvider, (_, _) {}).close);
    await pumpEventQueue();
    return c;
  }

  test('follows the diver\'s default', () async {
    expect(
      (await container(
        defaultShowsDecoZone: true,
      )).read(planChartShowsDecoZoneProvider),
      isTrue,
    );
    expect(
      (await container(
        defaultShowsDecoZone: false,
      )).read(planChartShowsDecoZoneProvider),
      isFalse,
    );
  });

  test(
    'follows the dive log\'s own switch while Default is in effect',
    () async {
      final c = await container(defaultShowsDecoZone: false);

      c.read(profileLegendProvider.notifier).toggleDecoZone();

      expect(c.read(planChartShowsDecoZoneProvider), isTrue);
    },
  );

  test('keeps to Default while a dive\'s preset is loaded', () async {
    final c = await container(
      defaultShowsDecoZone: true,
      named: [
        preset('reef', {ChartPresetSwitch.temperature}),
      ],
    );

    c.read(profileLegendProvider.notifier).loadPreset('reef');

    expect(c.read(profileLegendProvider).showDecoZone, isFalse);
    expect(c.read(planChartShowsDecoZoneProvider), isTrue);
  });

  test('a preset with the deco zone does not switch it on either', () async {
    final c = await container(
      defaultShowsDecoZone: false,
      named: [
        preset('tech', {ChartPresetSwitch.decoZone}),
      ],
    );

    c.read(profileLegendProvider.notifier).loadPreset('tech');

    expect(c.read(planChartShowsDecoZoneProvider), isFalse);
  });

  test('keeps to Default while a dive\'s preset is being chosen', () async {
    final c = await container(defaultShowsDecoZone: true, named: null);

    c
        .read(profileLegendProvider.notifier)
        .announceDive(
          'gate',
          const ChartPresetDiveFacts(
            diveId: 'a',
            mode: DiveMode.oc,
            hasHelium: false,
          ),
        );

    expect(c.read(profileLegendProvider).presetPending, isTrue);
    expect(c.read(planChartShowsDecoZoneProvider), isTrue);
  });
}
