import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart' show DiveMode;
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_resolver.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_gate.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';

/// Counts what the gate tells the chart state.
class _SpyLegend extends ProfileLegend {
  final announced = <String>[];
  var released = 0;

  @override
  void announceDive(Object gate, ChartPresetDiveFacts facts) {
    announced.add(facts.diveId);
    super.announceDive(gate, facts);
  }

  @override
  void releaseGate(Object gate) {
    released++;
    super.releaseGate(gate);
  }
}

/// Stands in for the chart: shows the preset in effect, and has a State so
/// a remount would show.
class _Chart extends ConsumerStatefulWidget {
  const _Chart();

  @override
  ConsumerState<_Chart> createState() => _ChartState();
}

class _ChartState extends ConsumerState<_Chart> {
  @override
  Widget build(BuildContext context) {
    final legend = ref.watch(profileLegendProvider);
    return Text(
      '${legend.presetId} ppO2=${legend.showPpO2}',
      textDirection: TextDirection.ltr,
    );
  }
}

Dive _dive(String id, {DiveMode mode = DiveMode.oc}) =>
    Dive(id: id, dateTime: DateTime.utc(2026), diveMode: mode);

final _ccr = ChartPreset(
  id: 'ccr',
  diverId: 'me',
  name: 'CCR',
  values: ChartPresetValues(
    switches: {
      for (final s in ChartPresetSwitch.values) s: s == ChartPresetSwitch.ppO2,
    },
    rightAxisMetric: ProfileRightAxisMetric.ppO2,
  ),
  rule: const ChartPresetRule(modes: {DiveMode.ccr}),
  sortOrder: 0,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  /// A container whose preset list has already loaded, as it has in the app
  /// by the time a dive page opens.
  Future<ProviderContainer> container({
    List<ChartPreset> named = const [],
    ChartPresetSurface surface = ChartPresetSurface.full,
  }) async {
    final c = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        chartPresetsProvider.overrideWith((ref) async => named),
        chartPresetSurfaceProvider.overrideWithValue(surface),
        profileLegendProvider.overrideWith(_SpyLegend.new),
      ],
    );
    addTearDown(c.dispose);
    await c.read(chartPresetsProvider.future);
    return c;
  }

  Widget host(ProviderContainer c, List<Dive> dives) =>
      UncontrolledProviderScope(
        container: c,
        child: Column(
          children: [
            for (final (index, dive) in dives.indexed)
              ChartPresetGate(
                key: ValueKey('gate-$index'),
                dive: dive,
                child: const _Chart(),
              ),
          ],
        ),
      );

  _SpyLegend spy(ProviderContainer c) =>
      c.read(profileLegendProvider.notifier) as _SpyLegend;

  bool visible(WidgetTester tester) => tester
      .widget<Visibility>(find.byType(Visibility, skipOffstage: false))
      .visible;

  testWidgets('with no named presets the chart shows on the first frame', (
    tester,
  ) async {
    final c = await container();

    await tester.pumpWidget(host(c, [_dive('a')]));

    expect(visible(tester), isTrue);
    expect(find.text('default ppO2=false'), findsOneWidget);
    expect(spy(c).announced, ['a'], reason: 'announced after the frame');
    await tester.pump();
    expect(visible(tester), isTrue);
  });

  testWidgets('a dive calling for another preset is held for one frame', (
    tester,
  ) async {
    final c = await container(named: [_ccr]);

    await tester.pumpWidget(host(c, [_dive('a', mode: DiveMode.ccr)]));

    expect(visible(tester), isFalse);
    expect(find.byType(_Chart, skipOffstage: false), findsOneWidget);

    await tester.pump();

    expect(visible(tester), isTrue);
    expect(find.text('ccr ppO2=true'), findsOneWidget);
  });

  testWidgets('the chart is not remounted by the hold', (tester) async {
    final c = await container(named: [_ccr]);
    await tester.pumpWidget(host(c, [_dive('a', mode: DiveMode.ccr)]));
    final held = tester.state(find.byType(_Chart, skipOffstage: false));

    await tester.pump();

    expect(tester.state(find.byType(_Chart)), same(held));
  });

  testWidgets('another dive calling for the same preset is never hidden', (
    tester,
  ) async {
    final c = await container(named: [_ccr]);
    await tester.pumpWidget(host(c, [_dive('a', mode: DiveMode.ccr)]));
    await tester.pump();

    await tester.pumpWidget(host(c, [_dive('b', mode: DiveMode.ccr)]));

    expect(visible(tester), isTrue);
    await tester.pump();
    expect(spy(c).announced, ['a', 'b']);
    expect(find.text('ccr ppO2=true'), findsOneWidget);
  });

  testWidgets('a dive calling for a different preset is held, then shown', (
    tester,
  ) async {
    final c = await container(named: [_ccr]);
    await tester.pumpWidget(host(c, [_dive('a', mode: DiveMode.ccr)]));
    await tester.pump();

    await tester.pumpWidget(host(c, [_dive('b')]));

    expect(visible(tester), isFalse);
    await tester.pump();
    expect(visible(tester), isTrue);
    expect(find.text('default ppO2=false'), findsOneWidget);
  });

  testWidgets('the same dive rebuilt with new details is not announced again', (
    tester,
  ) async {
    final c = await container(named: [_ccr]);
    await tester.pumpWidget(host(c, [_dive('a')]));
    await tester.pump();

    await tester.pumpWidget(host(c, [_dive('a', mode: DiveMode.ccr)]));
    await tester.pump();

    expect(spy(c).announced, ['a']);
    expect(find.text('default ppO2=false'), findsOneWidget);
  });

  testWidgets('two surfaces on one dive resolve it once', (tester) async {
    final c = await container(named: [_ccr]);
    final dive = _dive('a', mode: DiveMode.ccr);

    await tester.pumpWidget(host(c, [dive, dive]));
    await tester.pump();

    expect(find.text('ccr ppO2=true'), findsNWidgets(2));
    expect(c.read(profileLegendProvider).presetId, 'ccr');
  });

  testWidgets('a surface that keeps its own lines never announces', (
    tester,
  ) async {
    final c = await container(named: [_ccr], surface: ChartPresetSurface.none);

    await tester.pumpWidget(host(c, [_dive('a', mode: DiveMode.ccr)]));
    await tester.pump();

    expect(find.byType(Visibility), findsNothing);
    expect(spy(c).announced, isEmpty);
    expect(find.text('default ppO2=false'), findsOneWidget);
  });

  testWidgets('a list-only surface resolves like a full one', (tester) async {
    final c = await container(
      named: [_ccr],
      surface: ChartPresetSurface.listOnly,
    );

    await tester.pumpWidget(host(c, [_dive('a', mode: DiveMode.ccr)]));
    await tester.pump();

    expect(find.text('ccr ppO2=true'), findsOneWidget);
  });

  group('isAbove', () {
    Future<bool> above(
      WidgetTester tester,
      ChartPresetSurface surface, {
      bool gated = true,
    }) async {
      final c = await container(named: [_ccr], surface: surface);
      late bool result;
      final probe = Builder(
        builder: (context) {
          result = ChartPresetGate.isAbove(context);
          return const SizedBox.shrink();
        },
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: gated
              ? ChartPresetGate(dive: _dive('a'), child: probe)
              : probe,
        ),
      );
      await tester.pump();
      return result;
    }

    testWidgets('a chart under a gate that picks presets says so', (
      tester,
    ) async {
      expect(await above(tester, ChartPresetSurface.full), isTrue);
    });

    testWidgets('so does one under a list-only gate', (tester) async {
      expect(await above(tester, ChartPresetSurface.listOnly), isTrue);
    });

    testWidgets('a chart that keeps its own lines does not', (tester) async {
      expect(await above(tester, ChartPresetSurface.none), isFalse);
    });

    testWidgets('nor does a chart with no gate at all', (tester) async {
      expect(
        await above(tester, ChartPresetSurface.full, gated: false),
        isFalse,
      );
    });
  });

  testWidgets('leaving the screen releases the gate', (tester) async {
    final c = await container(named: [_ccr]);
    // Keeps the chart state alive past the gate, as another reader would.
    addTearDown(c.listen(profileLegendProvider, (_, _) {}).close);
    await tester.pumpWidget(host(c, [_dive('a', mode: DiveMode.ccr)]));
    await tester.pump();
    final legend = spy(c);

    await tester.pumpWidget(host(c, const []));
    await tester.pump();

    expect(legend.released, 1);
  });
}
