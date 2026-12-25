import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';

ChartPresetValues _values(Set<ChartPresetSwitch> on) => ChartPresetValues(
  switches: {for (final s in ChartPresetSwitch.values) s: on.contains(s)},
  rightAxisMetric: ProfileRightAxisMetric.temperature,
);

void main() {
  test('shownCount counts the switches that are on', () {
    final values = _values({ChartPresetSwitch.ndl, ChartPresetSwitch.gf});

    expect(values.shownCount, 2);
  });

  test('values compare by content', () {
    expect(_values({ChartPresetSwitch.ndl}), _values({ChartPresetSwitch.ndl}));
    expect(
      _values({ChartPresetSwitch.ndl}).hashCode,
      _values({ChartPresetSwitch.ndl}).hashCode,
    );
    expect(
      _values({ChartPresetSwitch.ndl}),
      isNot(_values({ChartPresetSwitch.gf})),
    );
    expect(
      _values({}).withRightAxisMetric(ProfileRightAxisMetric.ndl),
      isNot(_values({})),
    );
  });

  test('withSwitch changes one switch and leaves the original', () {
    final before = _values({});

    final after = before.withSwitch(ChartPresetSwitch.sac, true);

    expect(after[ChartPresetSwitch.sac], isTrue);
    expect(before[ChartPresetSwitch.sac], isFalse);
    expect(after.shownCount, 1);
  });

  test('every group holds its switches in page order', () {
    List<ChartPresetSwitch> of(ChartPresetGroup g) => [
      for (final s in ChartPresetSwitch.values)
        if (s.group == g) s,
    ];

    expect(of(ChartPresetGroup.standard), hasLength(12));
    expect(of(ChartPresetGroup.decompression), hasLength(10));
    expect(of(ChartPresetGroup.gasAnalysis), hasLength(6));
    expect(of(ChartPresetGroup.gradientFactor), hasLength(3));
    expect(of(ChartPresetGroup.markers), [
      ChartPresetSwitch.maxDepthMarker,
      ChartPresetSwitch.pressureMarkers,
      ChartPresetSwitch.gasSwitchMarkers,
      ChartPresetSwitch.lateGasSwitches,
      ChartPresetSwitch.gasTimeline,
    ]);
  });

  group('validChartPresetName', () {
    test('an empty or blank name is refused', () {
      expect(validChartPresetName(''), isNull);
      expect(validChartPresetName('   '), isNull);
    });

    test('a name is trimmed', () {
      expect(validChartPresetName('  Tech CCR '), 'Tech CCR');
    });

    test('a name longer than 40 characters is cut to 40', () {
      expect(validChartPresetName('x' * 50), 'x' * 40);
    });

    // One family emoji is one character on screen, and to the name fields'
    // limit, but seven code points.
    final family = String.fromCharCodes([
      0x1F468,
      0x200D,
      0x1F469,
      0x200D,
      0x1F467,
      0x200D,
      0x1F466,
    ]);

    test('40 characters of several code points each are kept whole', () {
      expect(validChartPresetName(family * 40), family * 40);
    });

    test('the cut falls between characters, never inside one', () {
      expect(validChartPresetName(family * 41), family * 40);
    });
  });

  group('ChartPresetRule', () {
    test('a rule with no condition is empty', () {
      expect(ChartPresetRule.none.isEmpty, isTrue);
      expect(const ChartPresetRule(modes: {}).isEmpty, isTrue);
    });

    test('any one condition makes it a rule', () {
      expect(const ChartPresetRule(modes: {DiveMode.oc}).isEmpty, isFalse);
      expect(
        const ChartPresetRule(helium: HeliumCondition.withHelium).isEmpty,
        isFalse,
      );
      expect(const ChartPresetRule(deco: DecoCondition.deco).isEmpty, isFalse);
    });

    test('rules compare by content', () {
      // Built at run time, in the other order, so it is a different set
      // object from the const one it is compared with.
      final reversed = <DiveMode>{DiveMode.ccr}..add(DiveMode.oc);
      expect(
        const ChartPresetRule(modes: {DiveMode.oc, DiveMode.ccr}),
        ChartPresetRule(modes: reversed),
      );
      expect(
        const ChartPresetRule(modes: {DiveMode.oc}),
        isNot(const ChartPresetRule(modes: {DiveMode.ccr})),
      );
    });

    test('copyWith replaces one condition', () {
      const rule = ChartPresetRule(modes: {DiveMode.oc});

      final next = rule.copyWith(deco: DecoCondition.noDeco);

      expect(next.modes, {DiveMode.oc});
      expect(next.deco, DecoCondition.noDeco);
    });
  });

  test('a preset with the Default id is the Default', () {
    ChartPreset preset(String id) => ChartPreset(
      id: id,
      diverId: 'd1',
      name: 'n',
      values: _values({}),
      rule: ChartPresetRule.none,
      sortOrder: 0,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

    expect(preset(kDefaultChartPresetId).isDefault, isTrue);
    expect(preset('abc').isDefault, isFalse);
    expect(preset('abc').copyWith(name: 'm').name, 'm');
  });
}
