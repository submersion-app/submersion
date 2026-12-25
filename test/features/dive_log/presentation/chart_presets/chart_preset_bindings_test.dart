import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_legend_bindings.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_settings_bindings.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Every switch flipped from [values], and another right axis metric.
ChartPresetValues _flipped(ChartPresetValues values) => ChartPresetValues(
  switches: {for (final s in ChartPresetSwitch.values) s: !values[s]},
  rightAxisMetric: values.rightAxisMetric == ProfileRightAxisMetric.ndl
      ? ProfileRightAxisMetric.ppO2
      : ProfileRightAxisMetric.ndl,
);

void main() {
  group('settings', () {
    for (final s in ChartPresetSwitch.values) {
      test('${s.name} reads and writes its own field and no other', () {
        const base = AppSettings();

        final on = s.writeSetting(base, true);
        final off = s.writeSetting(base, false);

        expect(s.settingsValue(on), isTrue);
        expect(s.settingsValue(off), isFalse);
        for (final other in ChartPresetSwitch.values) {
          if (other == s) continue;
          expect(
            other.settingsValue(on),
            other.settingsValue(base),
            reason: other.name,
          );
          expect(
            other.settingsValue(off),
            other.settingsValue(base),
            reason: other.name,
          );
        }
      });
    }

    test('the built-in values are those of a new diver\'s settings', () {
      expect(
        chartPresetValuesOfSettings(const AppSettings()),
        builtInChartPresetValues,
      );
      expect(builtInChartPresetValues[ChartPresetSwitch.ndl], isTrue);
      expect(builtInChartPresetValues[ChartPresetSwitch.pressure], isTrue);
      expect(builtInChartPresetValues[ChartPresetSwitch.temperature], isTrue);
      expect(
        builtInChartPresetValues[ChartPresetSwitch.estimatedTankPressure],
        isTrue,
      );
      expect(builtInChartPresetValues[ChartPresetSwitch.gasTimeline], isFalse);
      expect(builtInChartPresetValues[ChartPresetSwitch.ppO2], isFalse);
      expect(
        builtInChartPresetValues.rightAxisMetric,
        ProfileRightAxisMetric.temperature,
      );
    });

    test('values written to settings read back, every switch flipped', () {
      final flipped = _flipped(builtInChartPresetValues);

      final written = settingsWithChartPresetValues(
        const AppSettings(),
        flipped,
      );

      expect(chartPresetValuesOfSettings(written), flipped);
      expect(written.defaultRightAxisMetric, flipped.rightAxisMetric);
    });

    test('writing values leaves the other settings alone', () {
      const base = AppSettings(depthUnit: DepthUnit.feet, gfLow: 45);

      final written = settingsWithChartPresetValues(
        base,
        _flipped(builtInChartPresetValues),
      );

      expect(written.depthUnit, DepthUnit.feet);
      expect(written.gfLow, 45);
      expect(written.defaultNdlSource, base.defaultNdlSource);
    });

    test('writing the values settings already hold changes nothing', () {
      const base = AppSettings();

      expect(
        identical(
          settingsWithChartPresetValues(
            base,
            chartPresetValuesOfSettings(base),
          ),
          base,
        ),
        isTrue,
      );
    });
  });

  group('chart state', () {
    for (final s in ChartPresetSwitch.values) {
      test('${s.name} reads and writes its own field and no other', () {
        const base = ProfileLegendState();

        final on = s.writeLegend(base, true);
        final off = s.writeLegend(base, false);

        expect(s.legendValue(on), isTrue);
        expect(s.legendValue(off), isFalse);
        for (final other in ChartPresetSwitch.values) {
          if (other == s) continue;
          expect(
            other.legendValue(on),
            other.legendValue(base),
            reason: other.name,
          );
          expect(
            other.legendValue(off),
            other.legendValue(base),
            reason: other.name,
          );
        }
      });
    }

    test('a new chart state has the new fields at their defaults', () {
      const state = ProfileLegendState();

      expect(state.presetId, kDefaultChartPresetId);
      expect(state.presetPending, isFalse);
      expect(state.presetRightAxisMetric, isNull);
      expect(state.showEstimatedTankPressure, isTrue);
    });

    test('the new fields count toward equality', () {
      const state = ProfileLegendState();

      expect(state.copyWith(presetId: 'x'), isNot(state));
      expect(state.copyWith(presetPending: true), isNot(state));
      expect(
        state.copyWith(presetRightAxisMetric: ProfileRightAxisMetric.ndl),
        isNot(state),
      );
      expect(state.copyWith(showEstimatedTankPressure: false), isNot(state));
      expect(state.copyWith(presetId: 'x').hashCode, isNot(state.hashCode));
    });

    final session = const ProfileLegendState().copyWith(
      rightAxisMetric: ProfileRightAxisMetric.sac,
      rightAxisHidden: true,
      showTankPressure: {'t1': false},
      ndlSource: MetricDataSource.calculated,
      showComputedEvents: false,
      showAnnotations: false,
      showPlannedProfile: false,
      zoomTimeOnly: true,
      sectionExpanded: {'markers': true},
    );

    test('loading a preset sets its switches, axis and id', () {
      final values = _flipped(
        chartPresetValuesOfLegend(
          session,
          fallbackAxis: ProfileRightAxisMetric.temperature,
        ),
      );

      final loaded = legendWithChartPreset(session, 'tech', values);

      expect(
        chartPresetValuesOfLegend(
          loaded,
          fallbackAxis: ProfileRightAxisMetric.temperature,
        ),
        values,
      );
      expect(loaded.presetId, 'tech');
      expect(loaded.presetRightAxisMetric, values.rightAxisMetric);
      expect(loaded.rightAxisMetric, isNull);
      expect(loaded.presetPending, isFalse);
    });

    test('loading a preset leaves what a preset does not hold', () {
      final loaded = legendWithChartPreset(
        session,
        'tech',
        builtInChartPresetValues,
      );

      expect(loaded.rightAxisHidden, isTrue);
      expect(loaded.showTankPressure, {'t1': false});
      expect(loaded.ndlSource, MetricDataSource.calculated);
      expect(loaded.showComputedEvents, isFalse);
      expect(loaded.showAnnotations, isFalse);
      expect(loaded.showPlannedProfile, isFalse);
      expect(loaded.zoomTimeOnly, isTrue);
      expect(loaded.sectionExpanded, {'markers': true});
    });

    test('the pending mask leaves the depth line only', () {
      final loaded = legendWithChartPreset(
        session,
        'tech',
        _flipped(
          builtInChartPresetValues,
        ).withSwitch(ChartPresetSwitch.estimatedTankPressure, true),
      );

      final masked = legendMaskedForPending(loaded);

      for (final s in ChartPresetSwitch.values) {
        expect(
          s.legendValue(masked),
          s == ChartPresetSwitch.estimatedTankPressure,
          reason: s.name,
        );
      }
      expect(masked.presetPending, isTrue);
      expect(masked.ndlSource, MetricDataSource.calculated);
      expect(masked.showTankPressure, {'t1': false});
      expect(masked.presetId, 'tech');
    });

    test('the switches held under a mask go back exactly', () {
      final held = legendWithChartPreset(
        session,
        'tech',
        _flipped(builtInChartPresetValues),
      ).copyWith(rightAxisMetric: ProfileRightAxisMetric.cns);

      final restored = legendWithSwitchesOf(legendMaskedForPending(held), held);

      expect(restored, held);
    });

    test('a source changed under the mask survives the restore', () {
      final held = legendWithChartPreset(
        session,
        'tech',
        builtInChartPresetValues,
      );
      final masked = legendMaskedForPending(
        held,
      ).copyWith(ndlSource: MetricDataSource.computer, showPpO2: true);

      final restored = legendWithSwitchesOf(masked, held);

      expect(restored.ndlSource, MetricDataSource.computer);
      expect(restored.showPpO2, held.showPpO2);
      expect(restored.presetPending, isFalse);
    });

    group('legendDiffersFromPreset', () {
      final values = _flipped(builtInChartPresetValues);
      final loaded = legendWithChartPreset(session, 'tech', values);

      test('is false right after a load', () {
        expect(legendDiffersFromPreset(loaded, values), isFalse);
      });

      test('is true after one toggle', () {
        expect(
          legendDiffersFromPreset(
            ChartPresetSwitch.sac.writeLegend(
              loaded,
              !values[ChartPresetSwitch.sac],
            ),
            values,
          ),
          isTrue,
        );
      });

      test('ignores a hidden right axis', () {
        expect(
          legendDiffersFromPreset(
            loaded.copyWith(rightAxisHidden: !loaded.rightAxisHidden),
            values,
          ),
          isFalse,
        );
      });

      test('is true when the session picked another axis metric', () {
        expect(
          legendDiffersFromPreset(
            loaded.copyWith(rightAxisMetric: ProfileRightAxisMetric.otu),
            values,
          ),
          isTrue,
        );
      });

      test('compares switches only when the state names no axis', () {
        final plain = [for (final s in ChartPresetSwitch.values) s].fold(
          const ProfileLegendState(),
          (state, s) => s.writeLegend(state, values[s]),
        );

        expect(legendDiffersFromPreset(plain, values), isFalse);
      });
    });

    test(
      'the effective right axis falls back to the preset, then settings',
      () {
        const none = ProfileLegendState();
        final preset = none.copyWith(
          presetRightAxisMetric: ProfileRightAxisMetric.ppO2,
        );
        final picked = preset.copyWith(
          rightAxisMetric: ProfileRightAxisMetric.sac,
        );

        expect(
          effectiveRightAxisMetricOf(none, ProfileRightAxisMetric.temperature),
          ProfileRightAxisMetric.temperature,
        );
        expect(
          effectiveRightAxisMetricOf(
            preset,
            ProfileRightAxisMetric.temperature,
          ),
          ProfileRightAxisMetric.ppO2,
        );
        expect(
          effectiveRightAxisMetricOf(
            picked,
            ProfileRightAxisMetric.temperature,
          ),
          ProfileRightAxisMetric.sac,
        );
        expect(
          effectiveRightAxisMetricOf(
            picked.copyWith(rightAxisHidden: true),
            ProfileRightAxisMetric.temperature,
          ),
          isNull,
        );
      },
    );
  });
}
