import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/data/services/profile_markers_service.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric.dart';
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric_color_overrides.dart';
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric_palette.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/active_legend_entries.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_colors.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_legend_config.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_metric_colors.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/cylinder_namer_fixture.dart';

const _tanks = [
  DiveTank(id: 'tank-1', name: 'D80', gasMix: GasMix(o2: 21), order: 0),
  DiveTank(id: 'tank-2', name: 'AL80', gasMix: GasMix(o2: 50), order: 1),
];

const _tankPressures = {
  'tank-1': [TankPressurePoint(tankId: 'tank-1', timestamp: 0, pressure: 200)],
  'tank-2': [TankPressurePoint(tankId: 'tank-2', timestamp: 0, pressure: 200)],
};

/// Builds the entries under a real localized context and hands them back.
Future<List<ActiveLegendEntry>> _entries(
  WidgetTester tester, {
  required ProfileLegendConfig config,
  required ProfileLegendState state,
  ProfileMetricColorOverrides overrides = ProfileMetricColorOverrides.none,
}) async {
  late List<ActiveLegendEntry> result;
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) {
          result = activeLegendEntries(
            context,
            config: config,
            cylinderNamer: testCylinderNamer(config.tanks ?? const []),
            state: state,
            palette: ProfileMetricPalette(
              overrides: overrides,
              temperatureAuto: Theme.of(context).colorScheme.tertiary,
            ),
          );
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return result;
}

void main() {
  group('activeLegendEntries', () {
    testWidgets('leaves out hidden computer lines of the active source '
        '(#5299)', (tester) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          hasNdlData: true,
          hasTtsData: true,
          hiddenActiveComputerMetrics: {ComputerMetric.tts},
        ),
        state: const ProfileLegendState(showNdl: true, showTts: true),
      );
      final labels = entries.map((e) => e.label);

      expect(labels, contains('NDL'));
      expect(labels, isNot(contains('TTS')));
    });

    testWidgets('leaves out hidden deco stops of the active source (#5288)', (
      tester,
    ) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          hasDecoStopCurve: true,
          hidesActiveDecoStops: true,
        ),
        state: const ProfileLegendState(),
      );

      expect(entries.map((e) => e.label), isNot(contains('Deco stops')));
    });

    testWidgets('calls the ceiling calculated under the computer\'s stops '
        '(#2552)', (tester) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          hasCeilingCurve: true,
          hasDecoStopCurve: true,
          labelCeilingAsCalculated: true,
        ),
        state: const ProfileLegendState(),
      );

      expect(entries.map((e) => e.label), [
        'Depth',
        'Deco stops',
        'Ceiling (calc)',
      ]);
      expect(entries.last.color, ProfileMetricColors.ceiling);
    });

    testWidgets('a chosen colour reaches its entry (issue #3012)', (
      tester,
    ) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(hasPpO2Data: true),
        state: const ProfileLegendState(showPpO2: true),
        overrides: ProfileMetricColorOverrides.none.withColor(
          ProfileMetric.ppO2,
          const Color(0xFFE040FB),
        ),
      );
      expect(
        entries.singleWhere((e) => e.label == 'ppO2').color,
        const Color(0xFFE040FB),
      );
    });

    testWidgets('a chosen pressure colour colours a single tank, not '
        'several', (tester) async {
      final overrides = ProfileMetricColorOverrides.none.withColor(
        ProfileMetric.pressure,
        const Color(0xFF00E676),
      );
      final single = await _entries(
        tester,
        config: ProfileLegendConfig(
          hasMultiTankPressure: true,
          tanks: [_tanks.first],
          tankPressures: {'tank-1': _tankPressures['tank-1']!},
        ),
        state: const ProfileLegendState(showPressure: true),
        overrides: overrides,
      );
      expect(single.map((e) => e.color), contains(const Color(0xFF00E676)));

      final several = await _entries(
        tester,
        config: const ProfileLegendConfig(
          hasMultiTankPressure: true,
          tanks: _tanks,
          tankPressures: _tankPressures,
        ),
        state: const ProfileLegendState(showPressure: true),
        overrides: overrides,
      );
      expect(
        several.map((e) => e.color),
        isNot(contains(const Color(0xFF00E676))),
      );
    });

    testWidgets('numbers each cylinder as the cylinder card does (#5500)', (
      tester,
    ) async {
      // A stage without a transmitter listed first: the two back-gas
      // cylinders after it, which go by their numbers (no name, role or
      // size), are 2 and 3 on the card, so they are 2 and 3 here too.
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          hasMultiTankPressure: true,
          tanks: [
            DiveTank(id: 'stage', role: TankRole.stage),
            DiveTank(id: 'right', order: 1),
            DiveTank(id: 'left', order: 2),
          ],
          tankPressures: {
            'left': [
              TankPressurePoint(tankId: 'left', timestamp: 0, pressure: 200),
            ],
            'right': [
              TankPressurePoint(tankId: 'right', timestamp: 0, pressure: 210),
            ],
          },
        ),
        state: const ProfileLegendState(showPressure: true),
      );

      expect(
        entries.map((e) => e.label),
        containsAllInOrder(['Cylinder 2 (Air)', 'Cylinder 3 (Air)']),
      );
    });

    testWidgets('lists only metrics that are both available and switched on', (
      tester,
    ) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          hasTemperatureData: true,
          hasHeartRateData: true,
          hasCeilingCurve: true,
          hasTtsData: true,
        ),
        state: const ProfileLegendState(
          showTemperature: true,
          showHeartRate: false,
          showCeiling: true,
          showTts: true,
        ),
      );

      expect(entries.map((e) => e.label), ['Depth', 'Temp', 'Ceiling', 'TTS']);
    });

    testWidgets('ignores switched-on metrics the dive has no data for', (
      tester,
    ) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(),
        state: const ProfileLegendState(showTts: true, showGtr: true),
      );

      // Depth is always drawn, so it is always listed; nothing else qualifies.
      expect(entries.map((e) => e.label), ['Depth']);
    });

    testWidgets('colours each entry like its line on the chart', (
      tester,
    ) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          hasCeilingCurve: true,
          hasTtsData: true,
          hasGasSwitches: true,
          hasMaxDepthMarker: true,
        ),
        state: const ProfileLegendState(
          showCeiling: true,
          showTts: true,
          showGasSwitchMarkers: true,
          showMaxDepthMarker: true,
        ),
      );

      final byLabel = {for (final e in entries) e.label: e.color};
      expect(byLabel['Ceiling'], ProfileMetricColors.ceiling);
      expect(byLabel['TTS'], ProfileMetricColors.tts);
      expect(byLabel['Gas Switches'], GasColors.nitrox);
      expect(byLabel['Max Depth'], ProfileMetricColors.maxDepth);
    });

    testWidgets('uses one entry per visible tank on multi-tank dives, '
        'not the single Pressure entry', (tester) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          hasPressureData: true,
          hasMultiTankPressure: true,
          tanks: _tanks,
          tankPressures: _tankPressures,
          estimatedTankIds: {'tank-2'},
        ),
        state: const ProfileLegendState(
          showPressure: true,
          showTankPressure: {'tank-1': true, 'tank-2': true},
        ),
      );

      final labels = entries.map((e) => e.label).toList();
      expect(labels, isNot(contains('Pressure')));
      expect(labels, contains('D80 (Air)'));
      expect(labels, contains('AL80 (EAN50) (est.)'));
      expect(
        entries.firstWhere((e) => e.label == 'D80 (Air)').color,
        GasColors.forGasMix(const GasMix(o2: 21)),
      );
    });

    testWidgets('drops a tank the user has hidden', (tester) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          hasMultiTankPressure: true,
          tanks: _tanks,
          tankPressures: _tankPressures,
        ),
        state: const ProfileLegendState(
          showTankPressure: {'tank-1': true, 'tank-2': false},
        ),
      );

      expect(entries.map((e) => e.label), ['Depth', 'D80 (Air)']);
    });

    testWidgets('shows a tank with no recorded preference when the Pressure '
        'default is on', (tester) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          hasMultiTankPressure: true,
          tanks: _tanks,
          tankPressures: _tankPressures,
        ),
        state: const ProfileLegendState(showPressure: true),
      );

      // Depth plus the two tanks.
      expect(entries, hasLength(3));
    });

    testWidgets('hides a tank with no recorded preference when the Pressure '
        'default is off (issue #1999)', (tester) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          hasMultiTankPressure: true,
          tanks: _tanks,
          tankPressures: _tankPressures,
        ),
        state: const ProfileLegendState(
          showPressure: false,
          showTankPressure: {'tank-2': true},
        ),
      );

      expect(entries.map((e) => e.label), ['Depth', 'AL80 (EAN50)']);
    });

    testWidgets('leaves out the gas strip and display behaviour', (
      tester,
    ) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(hasGasData: true),
        state: const ProfileLegendState(
          showGas: true,
          metricsFollowViewport: true,
        ),
      );

      // Neither has a single line colour, so neither earns a dash. Depth is
      // the only entry left.
      expect(entries.map((e) => e.label), ['Depth']);
    });

    testWidgets('O2 cells are offered for cells that report only ppO2', (
      tester,
    ) async {
      // A Subsurface or UDDF import carries the cells in bar and no
      // millivolts at all; gating the chip on millivolts hid it entirely.
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(hasO2CellData: true),
        state: const ProfileLegendState(showO2Cells: true),
      );

      expect(entries.map((e) => e.label), contains('O2 cells'));
    });

    testWidgets('O2 cells stay out of the legend with no cell data', (
      tester,
    ) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(),
        state: const ProfileLegendState(showO2Cells: true),
      );

      expect(entries.map((e) => e.label), isNot(contains('O2 cells')));
    });
  });

  group('metric colours match what the chart draws', () {
    test('the pressure-threshold swatch is the marker colour', () {
      // The chart calls ProfileMarker.getColor() with no tank colours, so
      // thresholds are drawn in the first entry of its default tank palette.
      // The legend swatch previously used Deep Orange 900 and matched
      // nothing on the chart.
      const marker = ProfileMarker(
        type: ProfileMarkerType.pressureOneThird,
        timestamp: 0,
        depth: 0,
        tankIndex: 0,
      );
      expect(ProfileMetricColors.pressureMarkers, marker.getColor());
    });
  });

  group('activeLegendEntries on multi-source dives', () {
    const overlay = LegendOverlaySource(
      name: 'Suunto',
      metrics: {LegendMetric.depth, LegendMetric.ceiling, LegendMetric.tts},
    );

    testWidgets('lists depth once per source, active source first', (
      tester,
    ) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          activeSourceName: 'Perdix',
          overlays: [overlay],
        ),
        // Ceiling is on by default and the overlay has one; turn it off so
        // only the depth entries remain.
        state: const ProfileLegendState(showCeiling: false),
      );

      expect(entries.map((e) => e.label), ['Depth · Perdix', 'Depth · Suunto']);
      expect(entries[0].color, ProfileMetricColors.depth);
      expect(entries[1].color, overlayTint(ProfileMetricColors.depth, 0));
    });

    testWidgets('follows each active metric with the overlays that draw it', (
      tester,
    ) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          activeSourceName: 'Perdix',
          overlays: [overlay],
          hasCeilingCurve: true,
          hasTtsData: true,
          hasNdlData: true,
        ),
        state: const ProfileLegendState(
          showCeiling: true,
          showTts: true,
          showNdl: true,
        ),
      );

      expect(entries.map((e) => e.label), [
        'Depth · Perdix',
        'Depth · Suunto',
        'Ceiling · Perdix',
        'Ceiling · Suunto',
        // The overlay has no NDL data, so only the active source is listed.
        'NDL · Perdix',
        'TTS · Perdix',
        'TTS · Suunto',
      ]);
      expect(
        entries.firstWhere((e) => e.label == 'TTS · Suunto').color,
        overlayTint(ProfileMetricColors.tts, 0),
      );
    });

    testWidgets('a switched-off metric hides every source\'s entry', (
      tester,
    ) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          activeSourceName: 'Perdix',
          overlays: [overlay],
          hasCeilingCurve: true,
        ),
        state: const ProfileLegendState(showCeiling: false),
      );

      expect(entries.map((e) => e.label), ['Depth · Perdix', 'Depth · Suunto']);
    });

    testWidgets('lists an overlay trace even when the active source lacks '
        'that metric', (tester) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          activeSourceName: 'Perdix',
          overlays: [overlay],
          hasTtsData: false,
        ),
        state: const ProfileLegendState(showTts: true),
      );

      final labels = entries.map((e) => e.label).toList();
      expect(labels, contains('TTS · Suunto'));
      expect(labels, isNot(contains('TTS · Perdix')));
    });

    testWidgets('leaves active-source-only metrics unsuffixed', (tester) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          activeSourceName: 'Perdix',
          overlays: [overlay],
          hasHeartRateData: true,
        ),
        state: const ProfileLegendState(showHeartRate: true),
      );

      expect(entries.map((e) => e.label), contains('Heart Rate'));
    });

    testWidgets(
      'leaves the active source unsuffixed when its name is unknown',
      (tester) async {
        final entries = await _entries(
          tester,
          config: const ProfileLegendConfig(overlays: [overlay]),
          state: const ProfileLegendState(showCeiling: false),
        );

        expect(entries.map((e) => e.label), ['Depth', 'Depth · Suunto']);
      },
    );

    testWidgets('marks only the sources whose ceiling is calculated under the '
        'computer\'s stops (#2552)', (tester) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          activeSourceName: 'Perdix',
          hasCeilingCurve: true,
          labelCeilingAsCalculated: true,
          overlays: [
            LegendOverlaySource(
              name: 'Suunto',
              metrics: {LegendMetric.ceiling},
              labelCeilingAsCalculated: true,
            ),
            LegendOverlaySource(name: 'Teric', metrics: {LegendMetric.ceiling}),
          ],
        ),
        state: const ProfileLegendState(),
      );

      expect(entries.map((e) => e.label), [
        'Depth · Perdix',
        'Ceiling (calc) · Perdix',
        'Ceiling (calc) · Suunto',
        'Ceiling · Teric',
      ]);
    });

    testWidgets('tints a second overlay one step lighter than the first', (
      tester,
    ) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          overlays: [
            overlay,
            LegendOverlaySource(name: 'Teric', metrics: {LegendMetric.depth}),
          ],
        ),
        state: const ProfileLegendState(showCeiling: false),
      );

      expect(entries.map((e) => e.label), [
        'Depth',
        'Depth · Suunto',
        'Depth · Teric',
      ]);
      expect(entries[2].color, overlayTint(ProfileMetricColors.depth, 1));
    });

    testWidgets('uses the overlay\'s own colour when it is not tinted by '
        'metric', (tester) async {
      final entries = await _entries(
        tester,
        config: const ProfileLegendConfig(
          overlays: [
            LegendOverlaySource(
              name: 'Plan',
              metrics: {LegendMetric.depth},
              tintByMetric: false,
              color: Colors.purple,
            ),
          ],
        ),
        state: const ProfileLegendState(),
      );

      expect(entries.last.label, 'Depth · Plan');
      expect(entries.last.color, Colors.purple);
    });
  });
}
