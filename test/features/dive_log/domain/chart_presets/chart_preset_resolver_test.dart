import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_resolver.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';

final _values = ChartPresetValues(
  switches: {for (final s in ChartPresetSwitch.values) s: false},
  rightAxisMetric: ProfileRightAxisMetric.temperature,
);

ChartPreset _preset(String id, ChartPresetRule rule) => ChartPreset(
  id: id,
  diverId: 'd1',
  name: id,
  values: _values,
  rule: rule,
  sortOrder: 0,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

ChartPresetDiveFacts _facts({
  DiveMode mode = DiveMode.oc,
  bool hasHelium = false,
}) => ChartPresetDiveFacts(diveId: 'dive', mode: mode, hasHelium: hasHelium);

String? _resolved(ChartPresetResolution r) =>
    r is ChartPresetResolved ? r.presetId : null;

void main() {
  test('with no presets a dive calls for Default', () {
    final r = resolveChartPreset(const [], _facts(), DecoVerdict.loading);

    expect(_resolved(r), kDefaultChartPresetId);
  });

  test('the first match in list order wins', () {
    final presets = [
      _preset('a', const ChartPresetRule(modes: {DiveMode.ccr})),
      _preset('b', const ChartPresetRule(modes: {DiveMode.oc})),
      _preset('c', const ChartPresetRule(modes: {DiveMode.oc, DiveMode.ccr})),
    ];

    expect(
      _resolved(resolveChartPreset(presets, _facts(), DecoVerdict.none)),
      'b',
    );
    expect(
      _resolved(
        resolveChartPreset(
          presets,
          _facts(mode: DiveMode.ccr),
          DecoVerdict.none,
        ),
      ),
      'a',
    );
  });

  test('no match gives Default', () {
    final presets = [
      _preset('a', const ChartPresetRule(modes: {DiveMode.ccr})),
    ];

    expect(
      _resolved(resolveChartPreset(presets, _facts(), DecoVerdict.none)),
      kDefaultChartPresetId,
    );
  });

  test('a preset with no rule is never picked for a dive', () {
    final presets = [_preset('a', ChartPresetRule.none)];

    expect(
      _resolved(resolveChartPreset(presets, _facts(), DecoVerdict.deco)),
      kDefaultChartPresetId,
    );
  });

  test('an unreadable rule never matches', () {
    final presets = [_preset('a', const ChartPresetRule(unreadable: true))];

    expect(
      _resolved(resolveChartPreset(presets, _facts(), DecoVerdict.deco)),
      kDefaultChartPresetId,
    );
  });

  test('a rule with no mode picked matches every mode', () {
    final presets = [
      _preset('a', const ChartPresetRule(helium: HeliumCondition.withHelium)),
    ];

    for (final mode in DiveMode.values) {
      expect(
        _resolved(
          resolveChartPreset(
            presets,
            _facts(mode: mode, hasHelium: true),
            DecoVerdict.none,
          ),
        ),
        'a',
        reason: mode.name,
      );
    }
  });

  test('helium conditions follow the dive', () {
    final withHe = [
      _preset('he', const ChartPresetRule(helium: HeliumCondition.withHelium)),
    ];
    final withoutHe = [
      _preset(
        'air',
        const ChartPresetRule(helium: HeliumCondition.withoutHelium),
      ),
    ];

    expect(
      _resolved(resolveChartPreset(withHe, _facts(), DecoVerdict.none)),
      kDefaultChartPresetId,
    );
    expect(
      _resolved(
        resolveChartPreset(withHe, _facts(hasHelium: true), DecoVerdict.none),
      ),
      'he',
    );
    expect(
      _resolved(resolveChartPreset(withoutHe, _facts(), DecoVerdict.none)),
      'air',
    );
    expect(
      _resolved(
        resolveChartPreset(
          withoutHe,
          _facts(hasHelium: true),
          DecoVerdict.none,
        ),
      ),
      kDefaultChartPresetId,
    );
  });

  group('deco', () {
    final presets = [
      _preset('deco', const ChartPresetRule(deco: DecoCondition.deco)),
      _preset('rec', const ChartPresetRule(deco: DecoCondition.noDeco)),
    ];

    test('the verdict picks the preset', () {
      expect(
        _resolved(resolveChartPreset(presets, _facts(), DecoVerdict.deco)),
        'deco',
      );
      expect(
        _resolved(resolveChartPreset(presets, _facts(), DecoVerdict.noDeco)),
        'rec',
      );
    });

    test('a dive with no verdict matches neither', () {
      expect(
        _resolved(resolveChartPreset(presets, _facts(), DecoVerdict.none)),
        kDefaultChartPresetId,
      );
    });

    test('a deco rule reached while the verdict loads is pending', () {
      expect(
        resolveChartPreset(presets, _facts(), DecoVerdict.loading),
        isA<ChartPresetPending>(),
      );
    });

    test('a deco rule whose other conditions fail is not waited for', () {
      final list = [
        _preset(
          'ccr-deco',
          const ChartPresetRule(
            modes: {DiveMode.ccr},
            deco: DecoCondition.deco,
          ),
        ),
        _preset(
          'he-deco',
          const ChartPresetRule(
            helium: HeliumCondition.withHelium,
            deco: DecoCondition.deco,
          ),
        ),
      ];

      expect(
        _resolved(resolveChartPreset(list, _facts(), DecoVerdict.loading)),
        kDefaultChartPresetId,
      );
    });

    test('an earlier rule without deco wins without waiting', () {
      final list = [
        _preset('oc', const ChartPresetRule(modes: {DiveMode.oc})),
        ...presets,
      ];

      expect(
        _resolved(resolveChartPreset(list, _facts(), DecoVerdict.loading)),
        'oc',
      );
    });
  });

  group('the design\'s five dives', () {
    final presets = [
      _preset(
        'tech-ccr',
        const ChartPresetRule(
          modes: {DiveMode.ccr},
          helium: HeliumCondition.withHelium,
          deco: DecoCondition.deco,
        ),
      ),
      _preset(
        'reef',
        const ChartPresetRule(modes: {DiveMode.oc}, deco: DecoCondition.noDeco),
      ),
      _preset('gauge', const ChartPresetRule(modes: {DiveMode.gauge})),
    ];

    test('an OC no-deco reef dive', () {
      expect(
        _resolved(resolveChartPreset(presets, _facts(), DecoVerdict.noDeco)),
        'reef',
      );
    });

    test('a CCR trimix deco dive', () {
      expect(
        _resolved(
          resolveChartPreset(
            presets,
            _facts(mode: DiveMode.ccr, hasHelium: true),
            DecoVerdict.deco,
          ),
        ),
        'tech-ccr',
      );
    });

    test('a gauge dive, with no verdict needed', () {
      expect(
        _resolved(
          resolveChartPreset(
            presets,
            _facts(mode: DiveMode.gauge),
            DecoVerdict.loading,
          ),
        ),
        'gauge',
      );
    });

    test('a dive with no profile', () {
      expect(
        _resolved(resolveChartPreset(presets, _facts(), DecoVerdict.none)),
        kDefaultChartPresetId,
      );
    });
  });

  group('ChartPresetDiveFacts.of', () {
    Dive dive(List<DiveTank> tanks, {DiveMode mode = DiveMode.oc}) => Dive(
      id: 'x',
      dateTime: DateTime.utc(2026),
      diveMode: mode,
      tanks: tanks,
    );

    test('a dive with no tanks has no helium', () {
      final facts = ChartPresetDiveFacts.of(dive(const []));

      expect(facts.hasHelium, isFalse);
      expect(facts.diveId, 'x');
      expect(facts.mode, DiveMode.oc);
    });

    test('any tank with helium above zero counts', () {
      final facts = ChartPresetDiveFacts.of(
        dive(const [
          DiveTank(id: 't1'),
          DiveTank(id: 't2', gasMix: GasMix(o2: 18, he: 45)),
        ], mode: DiveMode.ccr),
      );

      expect(facts.hasHelium, isTrue);
      expect(facts.mode, DiveMode.ccr);
    });

    test('nitrox tanks have no helium', () {
      final facts = ChartPresetDiveFacts.of(
        dive(const [DiveTank(id: 't1', gasMix: GasMix(o2: 32))]),
      );

      expect(facts.hasHelium, isFalse);
    });

    test('facts compare by content', () {
      expect(_facts(), _facts());
      expect(_facts(), isNot(_facts(hasHelium: true)));
    });
  });
}
