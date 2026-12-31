import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_codec.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';

/// Built-in values for the tests: every switch off but NDL, axis temperature.
final _builtIn = ChartPresetValues(
  switches: {
    for (final s in ChartPresetSwitch.values) s: s == ChartPresetSwitch.ndl,
  },
  rightAxisMetric: ProfileRightAxisMetric.temperature,
);

void main() {
  test('decodes the stored form of the design', () {
    final decoded = decodeChartPresetConfig(
      '{"v":1,"values":{"temperature":true,"ppO2":false},'
      '"rightAxisMetric":"ppO2",'
      '"rule":{"modes":["ccr"],"helium":"with","deco":"deco"}}',
      builtIn: _builtIn,
    );

    expect(decoded.values[ChartPresetSwitch.temperature], isTrue);
    expect(decoded.values[ChartPresetSwitch.ppO2], isFalse);
    expect(decoded.values[ChartPresetSwitch.ndl], isTrue);
    expect(decoded.values[ChartPresetSwitch.heartRate], isFalse);
    expect(decoded.values.switches, hasLength(36));
    expect(decoded.values.rightAxisMetric, ProfileRightAxisMetric.ppO2);
    expect(decoded.rule.modes, {DiveMode.ccr});
    expect(decoded.rule.helium, HeliumCondition.withHelium);
    expect(decoded.rule.deco, DecoCondition.deco);
    expect(decoded.rule.unreadable, isFalse);
  });

  test('a missing switch reads as the built-in value', () {
    final decoded = decodeChartPresetConfig(
      '{"v":1,"values":{}}',
      builtIn: _builtIn,
    );

    expect(decoded.values, _builtIn);
    expect(decoded.rule, ChartPresetRule.none);
  });

  test('unknown keys survive a rewrite', () {
    final first = decodeChartPresetConfig(
      '{"v":1,"values":{"temperature":true,"futureLine":true},"future":7,'
      '"rule":{}}',
      builtIn: _builtIn,
    );

    final rewritten = encodeChartPresetConfig(
      first.values.withSwitch(ChartPresetSwitch.sac, true),
      first.rule,
      raw: first.raw,
    );
    final json = jsonDecode(rewritten) as Map<String, dynamic>;

    expect(json['future'], 7);
    expect((json['values'] as Map)['futureLine'], isTrue);
    expect((json['values'] as Map)['sac'], isTrue);
    expect((json['values'] as Map)['temperature'], isTrue);
  });

  test('an unknown rightAxisMetric reads as the built-in one', () {
    final decoded = decodeChartPresetConfig(
      '{"v":1,"values":{},"rightAxisMetric":"tissueNoise"}',
      builtIn: _builtIn,
    );

    expect(decoded.values.rightAxisMetric, ProfileRightAxisMetric.temperature);
  });

  group('a right axis metric from a newer build', () {
    const stored =
        '{"v":2,"values":{"temperature":true},'
        '"rightAxisMetric":"futureMetric","rule":{}}';

    test('is marked, and drawn with the built-in one', () {
      final decoded = decodeChartPresetConfig(stored, builtIn: _builtIn);

      expect(decoded.values.axisUnreadable, isTrue);
      expect(decoded.values.rightAxisMetric, _builtIn.rightAxisMetric);
    });

    test('is kept through a write that leaves the axis alone', () {
      final decoded = decodeChartPresetConfig(stored, builtIn: _builtIn);

      final rewritten = encodeChartPresetConfig(
        decoded.values.withSwitch(ChartPresetSwitch.sac, true),
        const ChartPresetRule(modes: {DiveMode.oc}),
        raw: decoded.raw,
      );

      final json = jsonDecode(rewritten) as Map<String, dynamic>;
      expect(json['rightAxisMetric'], 'futureMetric');
      expect((json['values'] as Map)['sac'], isTrue);
    });

    test('is replaced once the diver picks an axis', () {
      final decoded = decodeChartPresetConfig(stored, builtIn: _builtIn);

      // Even the very metric it was being drawn with: the pick is theirs.
      final picked = decoded.values.withRightAxisMetric(
        _builtIn.rightAxisMetric,
      );
      final rewritten = encodeChartPresetConfig(
        picked,
        ChartPresetRule.none,
        raw: decoded.raw,
      );

      expect(picked.axisUnreadable, isFalse);
      expect(picked, isNot(decoded.values));
      expect(
        (jsonDecode(rewritten) as Map<String, dynamic>)['rightAxisMetric'],
        _builtIn.rightAxisMetric.name,
      );
    });

    test('a metric this build knows is not marked', () {
      final decoded = decodeChartPresetConfig(
        '{"v":1,"values":{},"rightAxisMetric":"ndl"}',
        builtIn: _builtIn,
      );

      expect(decoded.values.axisUnreadable, isFalse);
      expect(decoded.values.rightAxisMetric, ProfileRightAxisMetric.ndl);
    });
  });

  group('a rule this build cannot read never matches', () {
    for (final (name, rule) in [
      ('an unknown key', '{"modes":["oc"],"site":"reef"}'),
      ('an unknown mode', '{"modes":["oc","futureMode"]}'),
      ('an unknown helium value', '{"helium":"some"}'),
      ('an unknown deco value', '{"deco":"maybe"}'),
      ('modes of the wrong type', '{"modes":"oc"}'),
    ]) {
      test(name, () {
        final decoded = decodeChartPresetConfig(
          '{"v":1,"values":{},"rule":$rule}',
          builtIn: _builtIn,
        );

        expect(decoded.rule.unreadable, isTrue);
        expect(decoded.rule.isEmpty, isFalse);
      });
    }
  });

  test('an unreadable rule is written back as it was stored', () {
    final first = decodeChartPresetConfig(
      '{"v":1,"values":{},"rule":{"modes":["oc"],"site":"reef"}}',
      builtIn: _builtIn,
    );

    final json =
        jsonDecode(
              encodeChartPresetConfig(first.values, first.rule, raw: first.raw),
            )
            as Map<String, dynamic>;

    expect(json['rule'], {
      'modes': ['oc'],
      'site': 'reef',
    });
  });

  group('a config that cannot be read', () {
    for (final (name, text) in [
      ('text that is not JSON', 'not json at all'),
      ('a JSON array', '[1,2,3]'),
      ('values of the wrong type', '{"v":1,"values":[true],"rule":7}'),
      ('a switch that is not a bool', '{"v":1,"values":{"ndl":"yes"}}'),
      ('an empty string', ''),
    ]) {
      test('$name reads as built-in values', () {
        final decoded = decodeChartPresetConfig(text, builtIn: _builtIn);

        expect(decoded.values, _builtIn);
      });
    }

    test('text that is not JSON has no rule', () {
      final decoded = decodeChartPresetConfig('nope', builtIn: _builtIn);

      expect(decoded.rule, ChartPresetRule.none);
      expect(decoded.raw, isEmpty);
    });

    test('a rule that is not an object is unreadable', () {
      final decoded = decodeChartPresetConfig(
        '{"v":1,"values":{},"rule":7}',
        builtIn: _builtIn,
      );

      expect(decoded.rule.unreadable, isTrue);
    });
  });

  test('encode writes v 1 and only the conditions that are set', () {
    final json =
        jsonDecode(encodeChartPresetConfig(_builtIn, ChartPresetRule.none))
            as Map<String, dynamic>;

    expect(json['v'], 1);
    expect(json['rule'], <String, dynamic>{});
    expect(json['rightAxisMetric'], 'temperature');
    expect(json['values'], hasLength(36));
  });

  test('a full rule round-trips', () {
    const rule = ChartPresetRule(
      modes: {DiveMode.ccr, DiveMode.scr},
      helium: HeliumCondition.withoutHelium,
      deco: DecoCondition.noDeco,
    );

    final decoded = decodeChartPresetConfig(
      encodeChartPresetConfig(_builtIn, rule),
      builtIn: _builtIn,
    );

    expect(decoded.rule, rule);
  });

  test('a rule edited after an unreadable one drops the stored rule', () {
    final first = decodeChartPresetConfig(
      '{"v":1,"values":{},"rule":{"site":"reef"}}',
      builtIn: _builtIn,
    );

    final json =
        jsonDecode(
              encodeChartPresetConfig(
                first.values,
                const ChartPresetRule(modes: {DiveMode.oc}),
                raw: first.raw,
              ),
            )
            as Map<String, dynamic>;

    expect(json['rule'], {
      'modes': ['oc'],
    });
  });

  test('storage keys are unique and there are 36', () {
    expect(ChartPresetSwitch.values, hasLength(36));
    expect(
      ChartPresetSwitch.values.map((s) => s.storageKey).toSet(),
      hasLength(36),
    );
  });
}
