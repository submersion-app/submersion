import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/estimated_tank_pressure_synthesizer.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/presentation/providers/chart_tank_pressures_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';

/// A chart state with estimated pressure set to [show], whatever the
/// diver's default.
class _Legend extends ProfileLegend {
  _Legend(this.show);

  final bool show;

  @override
  ProfileLegendState build() =>
      super.build().copyWith(showEstimatedTankPressure: show);
}

/// Whether a chart draws estimated cylinder pressure is its own chart
/// state's switch (issue #731, held by a chart preset since #5504), read
/// where the chart reads its series, so a chart with a state of its own
/// (Home, the planner) follows that state.
void main() {
  final dive = Dive(
    id: 'd1',
    dateTime: DateTime(2026, 1, 1),
    tanks: const [
      DiveTank(
        id: 't1',
        gasMix: GasMix(o2: 21),
        startPressure: 200,
        endPressure: 60,
      ),
    ],
    profile: const [
      DiveProfilePoint(timestamp: 0, depth: 0),
      DiveProfilePoint(timestamp: 1800, depth: 0),
    ],
  );

  /// Pumps one chart-like reader, optionally in a scope with its own chart
  /// state, and returns what it read.
  Future<EstimatedTankPressures?> read(
    WidgetTester tester, {
    bool defaultOn = true,
    bool? rootLegend,
    bool? scopedLegend,
  }) async {
    EstimatedTankPressures? seen;
    final Widget reader = Consumer(
      builder: (context, ref, _) {
        seen = watchChartTankSeries(ref, 'd1');
        return const SizedBox.shrink();
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => MockSettingsNotifier(
              AppSettings(defaultShowEstimatedTankPressure: defaultOn),
            ),
          ),
          if (rootLegend != null)
            profileLegendProvider.overrideWith(() => _Legend(rootLegend)),
          tankPressuresProvider(
            'd1',
          ).overrideWith((ref) async => <String, List<TankPressurePoint>>{}),
          diveProvider('d1').overrideWith((ref) async => dive),
          gasSwitchesProvider(
            'd1',
          ).overrideWith((ref) async => <GasSwitchWithTank>[]),
        ],
        child: scopedLegend == null
            ? reader
            : ProviderScope(
                overrides: [
                  profileLegendProvider.overrideWith(
                    () => _Legend(scopedLegend),
                  ),
                ],
                child: reader,
              ),
      ),
    );
    await tester.pumpAndSettle();
    return seen;
  }

  testWidgets('estimates are drawn by default', (tester) async {
    final series = await read(tester);

    expect(series!.estimatedTankIds, {'t1'});
  });

  testWidgets('none when the diver\'s default has them off', (tester) async {
    // Issue #731: with the switch off no estimated series reaches a chart,
    // so no legend chip, tooltip row or "(est.)" label appears anywhere.
    final series = await read(tester, defaultOn: false);

    expect(series!.estimatedTankIds, isEmpty);
    expect(series.pressures, isEmpty);
  });

  testWidgets('none when the preset in effect has them off', (tester) async {
    final series = await read(tester, rootLegend: false);

    expect(series!.estimatedTankIds, isEmpty);
  });

  testWidgets('a chart with its own state follows that state, not the dive '
      'log\'s', (tester) async {
    final series = await read(tester, rootLegend: false, scopedLegend: true);

    expect(series!.estimatedTankIds, {'t1'});
  });

  testWidgets('and keeps its own off when the dive log has them on', (
    tester,
  ) async {
    final series = await read(tester, rootLegend: true, scopedLegend: false);

    expect(series!.estimatedTankIds, isEmpty);
  });
}
