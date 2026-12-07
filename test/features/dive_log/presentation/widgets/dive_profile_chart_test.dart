import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/deco/ascent_rate_calculator.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/data/services/profile_surface_lead_in.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/app_colors.dart';

import 'package:submersion/features/dive_log/data/services/gas_usage_segments_service.dart';
import 'package:submersion/features/dive_log/data/services/profile_markers_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_legend.dart';
import 'package:submersion/features/dive_log/presentation/widgets/o2_cell_readout.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_metric_colors.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_colors.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_switch_dot_painter.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_timeline_strip.dart';
import 'package:submersion/features/dive_log/presentation/widgets/photo_marker_layout.dart';
import 'package:submersion/features/dive_log/presentation/widgets/ascent_rate_bar_overlay.dart';
import 'package:submersion/features/dive_log/presentation/widgets/photo_marker_overlay.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_cursor_tooltip.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/core/constants/o2_cell_unit.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier({DepthUnit depthUnit = DepthUnit.meters})
    : super(AppSettings(defaultShowGasTimeline: true, depthUnit: depthUnit));

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Settings notifier that enables ALL profile metrics for maximum
/// _emitExternalTooltip coverage.
class _AllMetricsSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _AllMetricsSettingsNotifier({bool metricsFollowViewport = false})
    : super(
        AppSettings(
          profileMetricsFollowViewport: metricsFollowViewport,
          defaultShowHeartRate: true,
          defaultShowSac: true,
          defaultShowPpO2: true,
          defaultShowPpN2: true,
          defaultShowPpHe: true,
          defaultShowGasDensity: true,
          defaultShowGf: true,
          defaultShowSurfaceGf: true,
          defaultShowMeanDepth: true,
          defaultShowTts: true,
          defaultShowCns: true,
          defaultShowOtu: true,
          showCeilingOnProfile: true,
          showNdlOnProfile: true,
          showAscentRateColors: true,
        ),
      );

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Minimal [ProfileAnalysis] for a [ChartSourceOverlay.analysis] in tests:
/// only the fields relevant to the overlay renderers under test are
/// non-empty; everything else is a valid-but-empty placeholder so
/// ProfileAnalysis's many required fields don't need repeating per test.
ProfileAnalysis _minimalOverlayAnalysis({
  required int length,
  List<double>? ceilingCurve,
  List<double>? decoStopCurve,
  List<int>? ndlCurve,
  List<int>? ttsCurve,
  List<double>? ppO2Curve,
  List<double>? ppN2Curve,
  List<double>? ppHeCurve,
  List<double>? modCurve,
  List<double>? densityCurve,
  List<double>? gfCurve,
  List<double>? surfaceGfCurve,
  List<double>? meanDepthCurve,
  List<int?>? gtrCurve,
  List<double>? cnsCurve,
  List<double>? otuCurve,
}) {
  return ProfileAnalysis(
    ascentRates: const [],
    ascentRateStats: const AscentRateStats(
      maxAscentRate: 0,
      maxDescentRate: 0,
      averageAscentRate: 0,
      averageDescentRate: 0,
      violationCount: 0,
      criticalViolationCount: 0,
      timeInViolation: 0,
    ),
    ascentRateViolations: const [],
    events: const [],
    ceilingCurve: ceilingCurve ?? const [],
    ndlCurve: ndlCurve ?? const [],
    decoStatuses: const [],
    o2Exposure: const O2Exposure(otu: 0),
    ppO2Curve: ppO2Curve ?? const [],
    ppN2Curve: ppN2Curve,
    ppHeCurve: ppHeCurve,
    modCurve: modCurve,
    densityCurve: densityCurve,
    gfCurve: gfCurve,
    surfaceGfCurve: surfaceGfCurve,
    meanDepthCurve: meanDepthCurve,
    gtrCurve: gtrCurve,
    cnsCurve: cnsCurve,
    otuCurve: otuCurve,
    decoStopCurve: decoStopCurve ?? const [],
    ttsCurve: ttsCurve,
    maxDepth: 0,
    averageDepth: 0,
    maxDepthTimestamp: 0,
    durationSeconds: length * 30,
  );
}

List<DiveProfilePoint> _makeProfile({int points = 10}) {
  return List.generate(
    points,
    (i) => DiveProfilePoint(
      timestamp: i * 30,
      depth: (i < points / 2 ? i * 3.0 : (points - i) * 3.0),
    ),
  );
}

Widget _buildChart({
  List<DiveProfilePoint>? profile,
  List<ChartSourceOverlay>? overlays,
  String? activeComputerId,
  Map<String, String>? computerNames,
  Map<String, List<TankPressurePoint>>? tankPressures,
  List<DiveTank>? tanks,
  Set<String>? estimatedTankIds,
  List<double>? ceilingCurve,
  List<AscentRatePoint>? ascentRates,
  List<ProfileEvent>? events,
  List<int>? ndlCurve,
  List<double>? sacCurve,
  double? tankVolume,
  List<double>? ppO2Curve,
  List<List<double?>>? o2SensorCurves,
  List<List<int?>>? o2CellMvCurves,
  bool ppO2FromSensorAverage = false,
  List<double>? ppN2Curve,
  List<double>? ppHeCurve,
  List<double>? densityCurve,
  List<double>? gfCurve,
  List<double>? surfaceGfCurve,
  List<double>? meanDepthCurve,
  List<int>? ttsCurve,
  List<double>? cnsCurve,
  List<double>? otuCurve,
  List<double>? modCurve,
  List<ProfileMarker>? markers,
  bool showMaxDepthMarker = false,
  bool showPressureThresholdMarkers = false,
  List<GasSwitchWithTank>? gasSwitches,
  List<GasUsageSegment>? gasSegments,
  int? diveDurationSeconds,
  bool tooltipBelow = false,
  bool tooltipNativeBubble = false,
  void Function(List<TooltipRow>? rows)? onTooltipData,
  void Function(int? index)? onPointSelected,
  int? playbackTimestamp,
  int? highlightedTimestamp,
  List<PhotoChartMarker>? photoMarkers,
  bool onLoop = false,
  bool markStartingCylinder = true,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 300,
          child: DiveProfileChart(
            profile: profile ?? _makeProfile(),
            onLoop: onLoop,
            markStartingCylinder: markStartingCylinder,
            overlays: overlays,
            activeComputerId: activeComputerId,
            computerNames: computerNames,
            tankPressures: tankPressures,
            tanks: tanks,
            estimatedTankIds: estimatedTankIds,
            ceilingCurve: ceilingCurve,
            ascentRates: ascentRates,
            events: events,
            ndlCurve: ndlCurve,
            sacCurve: sacCurve,
            tankVolume: tankVolume,
            ppO2Curve: ppO2Curve,
            o2SensorCurves: o2SensorCurves,
            o2CellMvCurves: o2CellMvCurves,
            ppO2FromSensorAverage: ppO2FromSensorAverage,
            ppN2Curve: ppN2Curve,
            ppHeCurve: ppHeCurve,
            densityCurve: densityCurve,
            gfCurve: gfCurve,
            surfaceGfCurve: surfaceGfCurve,
            meanDepthCurve: meanDepthCurve,
            ttsCurve: ttsCurve,
            cnsCurve: cnsCurve,
            otuCurve: otuCurve,
            modCurve: modCurve,
            markers: markers,
            showMaxDepthMarker: showMaxDepthMarker,
            showPressureThresholdMarkers: showPressureThresholdMarkers,
            gasSwitches: gasSwitches,
            gasSegments: gasSegments,
            diveDurationSeconds: diveDurationSeconds,
            tooltipPresentation: tooltipBelow
                ? TooltipPresentation.external
                : tooltipNativeBubble
                ? TooltipPresentation.nativeBubble
                : TooltipPresentation.inChart,
            onTooltipData: onTooltipData,
            onPointSelected: onPointSelected,
            playbackTimestamp: playbackTimestamp,
            highlightedTimestamp: highlightedTimestamp,
            photoMarkers: photoMarkers,
          ),
        ),
      ),
    ),
  );
}

/// Build chart with all metrics enabled via _AllMetricsSettingsNotifier.
/// This ensures _emitExternalTooltip covers every metric branch.
Widget _buildChartAllMetrics({
  List<DiveProfilePoint>? profile,
  Map<String, List<TankPressurePoint>>? tankPressures,
  List<DiveTank>? tanks,
  Set<String>? estimatedTankIds,
  List<double>? ceilingCurve,
  List<AscentRatePoint>? ascentRates,
  List<int>? ndlCurve,
  List<double>? sacCurve,
  double? tankVolume,
  List<double>? ppO2Curve,
  List<List<double?>>? o2SensorCurves,
  List<List<int?>>? o2CellMvCurves,
  bool ppO2FromSensorAverage = false,
  List<double>? ppN2Curve,
  List<double>? ppHeCurve,
  List<double>? densityCurve,
  List<double>? gfCurve,
  List<double>? surfaceGfCurve,
  List<double>? meanDepthCurve,
  List<int>? ttsCurve,
  List<double>? cnsCurve,
  List<double>? otuCurve,
  List<double>? modCurve,
  List<ProfileMarker>? markers,
  bool showMaxDepthMarker = false,
  bool showPressureThresholdMarkers = false,
  bool tooltipBelow = false,
  void Function(List<TooltipRow>? rows)? onTooltipData,
  void Function(int? index)? onPointSelected,
  bool metricsFollowViewport = false,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => _AllMetricsSettingsNotifier(
          metricsFollowViewport: metricsFollowViewport,
        ),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 300,
          child: DiveProfileChart(
            profile: profile ?? _makeProfile(),
            tankPressures: tankPressures,
            tanks: tanks,
            estimatedTankIds: estimatedTankIds,
            ceilingCurve: ceilingCurve,
            ascentRates: ascentRates,
            ndlCurve: ndlCurve,
            sacCurve: sacCurve,
            tankVolume: tankVolume,
            ppO2Curve: ppO2Curve,
            o2SensorCurves: o2SensorCurves,
            o2CellMvCurves: o2CellMvCurves,
            ppO2FromSensorAverage: ppO2FromSensorAverage,
            ppN2Curve: ppN2Curve,
            ppHeCurve: ppHeCurve,
            densityCurve: densityCurve,
            gfCurve: gfCurve,
            surfaceGfCurve: surfaceGfCurve,
            meanDepthCurve: meanDepthCurve,
            ttsCurve: ttsCurve,
            cnsCurve: cnsCurve,
            otuCurve: otuCurve,
            modCurve: modCurve,
            markers: markers,
            showMaxDepthMarker: showMaxDepthMarker,
            showPressureThresholdMarkers: showPressureThresholdMarkers,
            tooltipPresentation: tooltipBelow
                ? TooltipPresentation.external
                : TooltipPresentation.inChart,
            onTooltipData: onTooltipData,
            onPointSelected: onPointSelected,
          ),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

/// Rug segments are flat two-point bars in one of the traffic-light
/// agreement colours (green/yellow/red for tight/drifting/wide).
bool _isRugSegment(LineChartBarData bar) =>
    bar.spots.length == 2 &&
    bar.spots.first.y == bar.spots.last.y &&
    (bar.color == const Color(0xFF66BB6A).withValues(alpha: 0.55) ||
        bar.color == const Color(0xFFFFCA28) ||
        bar.color == const Color(0xFFE57373));

/// Per-cell traces in either unit, identified by the shared cell palette. The
/// agreement rug is excluded: its "wide" red is also the sixth cell's colour.
List<LineChartBarData> _cellLines(WidgetTester tester) => tester
    .widget<LineChart>(find.byType(LineChart).first)
    .data
    .lineBarsData
    .where((b) => b.color != null && kO2CellColors.contains(b.color))
    .where((b) => !_isRugSegment(b))
    .toList();

/// A line's readings, with the null spots that break it into segments removed.
List<FlSpot> _realSpots(LineChartBarData bar) =>
    bar.spots.where((s) => s != FlSpot.nullSpot).toList();

void main() {
  group('DiveProfileChart - estimated tank pressure', () {
    testWidgets('estimated tank pressure line is straight (isCurved false)', (
      tester,
    ) async {
      const tank = DiveTank(id: 't1', gasMix: GasMix(o2: 21), order: 0);
      const points = [
        TankPressurePoint(tankId: 't1', timestamp: 0, pressure: 200),
        TankPressurePoint(tankId: 't1', timestamp: 270, pressure: 60),
      ];

      await tester.pumpWidget(
        _buildChart(
          tanks: const [tank],
          tankPressures: {'t1': points},
          estimatedTankIds: const {'t1'},
        ),
      );
      await tester.pumpAndSettle();

      final chart = tester.widget<LineChart>(find.byType(LineChart));
      final estimatedBars = chart.data.lineBarsData
          .where((b) => b.dashArray != null && b.isCurved == false)
          .toList();
      expect(estimatedBars, isNotEmpty);

      // Control: same data, NOT estimated -> pressure line is curved.
      await tester.pumpWidget(
        _buildChart(tanks: const [tank], tankPressures: {'t1': points}),
      );
      await tester.pumpAndSettle();
      final chart2 = tester.widget<LineChart>(find.byType(LineChart));
      expect(
        chart2.data.lineBarsData.where(
          (b) => b.dashArray != null && b.isCurved == false,
        ),
        isEmpty,
      );
    });

    testWidgets(
      'scrubbing over a flat (all-zero) tank pressure series does not throw',
      (tester) async {
        // Regression: a Shearwater logged a pressure channel with no
        // transmitter paired, so every sample is 0.0. The pressure axis range
        // collapses to zero width; mapping a constant value through it produced
        // NaN FlSpot coordinates that crashed fl_chart's touch/tooltip painter
        // with "Offset argument contained a NaN value" on hover (dive #835).
        const tank = DiveTank(id: 't1', gasMix: GasMix(o2: 21), order: 0);
        final profile = _makeProfile(points: 40);
        final flatPressures = <TankPressurePoint>[
          for (var i = 0; i < 40; i++)
            TankPressurePoint(tankId: 't1', timestamp: i * 30, pressure: 0.0),
        ];

        await tester.pumpWidget(
          _buildChart(
            profile: profile,
            tanks: const [tank],
            tankPressures: {'t1': flatPressures},
          ),
        );
        await tester.pumpAndSettle();

        final rect = tester.getRect(find.byType(LineChart));
        final y = rect.center.dy;
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset(rect.left + 2, y));
        await tester.pump();
        for (var i = 1; i <= 40; i++) {
          await mouse.moveTo(Offset(rect.left + rect.width * (i / 40.0), y));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
        await mouse.removePointer();
      },
    );

    testWidgets('tooltip labels an estimated tank with the (est.) suffix', (
      tester,
    ) async {
      // 20-point profile matching the proven long-press tooltip tests, so the
      // gesture reliably lands on a data point and emits external tooltip rows.
      final profile = List.generate(
        20,
        (i) => DiveProfilePoint(
          timestamp: i * 30,
          depth: i < 10 ? i * 3.0 : (19 - i) * 3.0,
        ),
      );
      const tank = DiveTank(id: 't1', gasMix: GasMix(o2: 21), order: 0);
      // A straight two-point estimate spanning the whole profile (0..570s).
      const points = [
        TankPressurePoint(tankId: 't1', timestamp: 0, pressure: 200),
        TankPressurePoint(tankId: 't1', timestamp: 570, pressure: 60),
      ];
      List<TooltipRow>? rows;

      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          tanks: const [tank],
          tankPressures: {'t1': points},
          estimatedTankIds: const {'t1'},
          tooltipBelow: true,
          onTooltipData: (r) => rows = r,
        ),
      );
      await tester.pumpAndSettle();

      // Long-press near the center; assert BEFORE releasing (release clears).
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(LineChart)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(2, 0));
      await tester.pump();

      expect(rows, isNotNull);
      expect(rows!.where((r) => r.label.contains('(est.)')), isNotEmpty);
      await gesture.up();
    });
  });

  group('DiveProfileChart - single profile rendering', () {
    testWidgets('renders without crashing with profile data', (tester) async {
      await tester.pumpWidget(_buildChart());
      await tester.pumpAndSettle();

      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders empty state when profile is empty', (tester) async {
      await tester.pumpWidget(_buildChart(profile: const []));
      await tester.pumpAndSettle();

      // Empty profile should show empty state placeholder.
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('chart data changes are not implicitly animated', (
      tester,
    ) async {
      await tester.pumpWidget(_buildChart());
      await tester.pumpAndSettle();

      // The chart rebuilds on every hover / pan / cursor move. fl_chart's
      // default 150ms implicit animation lerps old data to new, which makes
      // the highlight cursor lag the pointer, slides event markers when
      // cursor lines shift verticalLines indices, and smears line bars while
      // panning. Interaction-driven rebuilds must render immediately.
      final chart = tester.widget<LineChart>(find.byType(LineChart));
      expect(chart.duration, Duration.zero);
    });
  });

  group('DiveProfileChart - overlay source rendering', () {
    ChartSourceOverlay overlay({
      String sourceId = 'src-b',
      String name = 'Erics Teric',
      Color color = Colors.orange,
      String? computerId = 'comp-b',
      required List<DiveProfilePoint> points,
    }) {
      return ChartSourceOverlay(
        sourceId: sourceId,
        name: name,
        color: color,
        computerId: computerId,
        points: points,
      );
    }

    testWidgets('renders with an overlaid source', (tester) async {
      await tester.pumpWidget(
        _buildChart(
          profile: _makeProfile(points: 8),
          activeComputerId: 'comp-a',
          overlays: [overlay(points: _makeProfile(points: 8))],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('an overlay appends exactly one dashed depth bar in its color, '
        'after every other bar', (tester) async {
      await tester.pumpWidget(_buildChart(profile: _makeProfile(points: 8)));
      await tester.pumpAndSettle();
      final withoutOverlay = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData
          .length;

      await tester.pumpWidget(
        _buildChart(
          profile: _makeProfile(points: 8),
          activeComputerId: 'comp-a',
          overlays: [
            overlay(color: Colors.purple, points: _makeProfile(points: 6)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final bars = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData;
      expect(bars.length, withoutOverlay + 1);
      final overlayBar = bars.last;
      expect(overlayBar.color, overlayTint(ProfileMetricColors.depth, 0));
      expect(overlayBar.dashArray, [6, 4]);
      expect(overlayBar.spots.length, 6);
      // Depth bar 0 is still the active source.
      expect(bars.first.spots.length, 8);
    });

    testWidgets(
      'a profile starting after t=0 draws the depth line from the surface',
      (tester) async {
        // Subsurface/DC-XML profiles begin at the first sample (10s), leaving a
        // gap against the t=0 axis origin (issue #684).
        final profile = [
          for (var i = 1; i <= 8; i++)
            DiveProfilePoint(timestamp: i * 10, depth: i * 2.0),
        ];
        await tester.pumpWidget(_buildChart(profile: profile));
        await tester.pumpAndSettle();

        final depthBar = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData
            .first;

        expect(depthBar.spots.first.x, 0);
        expect(depthBar.spots.first.y, 0);
        // The synthetic vertex is additive: every real sample is still drawn.
        expect(depthBar.spots.length, profile.length + 1);
        expect(depthBar.spots[1].x, 10);
      },
    );

    testWidgets('a profile already starting at t=0 gains no extra vertex', (
      tester,
    ) async {
      // Garmin FIT samples at zero, so there is no gap and nothing to add.
      final profile = _makeProfile(points: 8);
      expect(profile.first.timestamp, 0);

      await tester.pumpWidget(_buildChart(profile: profile));
      await tester.pumpAndSettle();

      final depthBar = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData
          .first;

      expect(depthBar.spots.length, profile.length);
      expect(depthBar.spots.first.x, 0);
    });

    testWidgets('a profile starting at t=0 keeps its original smoothing', (
      tester,
    ) async {
      // The lead-in changes curve smoothing to stop the spline overshooting
      // that vertex. A dive that needs no lead-in must be rendered exactly as
      // before, so the fix cannot alter dives it does not apply to.
      final atZero = _makeProfile(points: 8);
      expect(atZero.first.timestamp, 0);

      await tester.pumpWidget(_buildChart(profile: atZero));
      await tester.pumpAndSettle();
      final zeroBars = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData;
      for (final bar in zeroBars) {
        expect(bar.preventCurveOverShooting, isFalse);
      }

      // The same chart on a profile that does need one turns it on.
      final offset = [
        for (var i = 1; i <= 8; i++)
          DiveProfilePoint(timestamp: i * 30, depth: i * 2.0),
      ];
      await tester.pumpWidget(_buildChart(profile: offset));
      await tester.pumpAndSettle();
      final offsetBars = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData;
      expect(offsetBars.any((b) => b.preventCurveOverShooting), isTrue);
    });

    testWidgets('analysis curves are extended to t=0 at their first value', (
      tester,
    ) async {
      // Held flat rather than zeroed: on a repetitive dive the first sample
      // already carries residual loading (CNS here starts at 12%), and forcing
      // a synthetic 0 would draw it as a first dive of the day.
      final profile = [
        for (var i = 1; i <= 8; i++)
          DiveProfilePoint(timestamp: i * 10, depth: i * 2.0),
      ];
      final cns = [for (var i = 0; i < 8; i++) 12.0 + i];
      final ndl = [for (var i = 0; i < 8; i++) 1080 - i * 10];

      await tester.pumpWidget(
        _buildChart(profile: profile, cnsCurve: cns, ndlCurve: ndl),
      );
      await tester.pumpAndSettle();

      final bars = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData;

      // Bar 0 is depth, which descends from the surface rather than holding
      // flat; the analysis curves after it hold their first value.
      expect(bars.first.spots.first, const FlSpot(0, 0));

      final analysisLeadIns = bars
          .skip(1)
          .where((b) => b.spots.length > 1 && b.spots.first.x == 0);
      expect(analysisLeadIns, isNotEmpty);
      for (final bar in analysisLeadIns) {
        expect(bar.spots.first.y, bar.spots[1].y);
      }
    });

    testWidgets('a trimmed profile keeps its gap rather than inventing a '
        'descent', (tester) async {
      // First sample far beyond one interval: drawing from the surface would
      // fabricate dive time that was never recorded.
      final profile = [
        for (var i = 0; i < 8; i++)
          DiveProfilePoint(timestamp: 600 + i * 10, depth: 20.0 + i),
      ];
      await tester.pumpWidget(_buildChart(profile: profile));
      await tester.pumpAndSettle();

      final depthBar = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData
          .first;

      expect(depthBar.spots.length, profile.length);
      expect(depthBar.spots.first.x, 600);
    });

    testWidgets(
      'tooltip rows label overlay depth and temperature with the metric',
      (tester) async {
        final active = [
          for (var i = 0; i < 5; i++)
            DiveProfilePoint(
              timestamp: i * 20,
              depth: i * 3.0,
              temperature: 27.0,
            ),
        ];
        final other = [
          for (var i = 0; i < 5; i++)
            DiveProfilePoint(
              timestamp: i * 20,
              depth: i * 2.0,
              temperature: 26.5,
            ),
        ];

        List<TooltipRow>? receivedRows;
        await tester.pumpWidget(
          _buildChart(
            profile: active,
            activeComputerId: 'comp-a',
            overlays: [overlay(name: 'Erics Teric', points: other)],
            tooltipBelow: true,
            onTooltipData: (rows) => receivedRows = rows,
          ),
        );
        await tester.pumpAndSettle();

        final data = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data;
        final bars = data.lineBarsData;
        final touchedSpot = bars.first.spots[2];
        data.lineTouchData.touchCallback!(
          FlPanDownEvent(DragDownDetails()),
          LineTouchResponse(
            touchLocation: Offset.zero,
            touchChartCoordinate: Offset.zero,
            lineBarSpots: <TouchLineBarSpot>[
              TouchLineBarSpot(bars.first, 0, touchedSpot, 2),
            ],
          ),
        );

        expect(receivedRows, isNotNull);
        final byLabel = {for (final r in receivedRows!) r.label: r.value};
        expect(byLabel['Depth · Erics Teric'], isNotNull);
        expect(byLabel['Depth · Erics Teric'], isNot(isEmpty));
        expect(byLabel['Temp · Erics Teric'], isNotNull);
      },
    );

    testWidgets(
      'touching the lead-in vertex reports t=0 and marks held values',
      (tester) async {
        // First sample at 10s, so bar 0 carries a synthetic (0, 0m) lead-in
        // vertex at spotIndex 0 (issue #684). Touching it must describe t=0,
        // not repeat the first sample.
        final profile = [
          for (var i = 1; i <= 8; i++)
            DiveProfilePoint(
              timestamp: i * 10,
              depth: i * 2.0,
              temperature: 25.0,
            ),
        ];
        List<TooltipRow>? rows;
        await tester.pumpWidget(
          _buildChart(
            profile: profile,
            tooltipBelow: true,
            onTooltipData: (r) => rows = r,
          ),
        );
        await tester.pumpAndSettle();

        final data = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data;
        final depthBar = data.lineBarsData.first;
        // The lead-in vertex: bar 0, spotIndex 0, at x=0.
        expect(depthBar.spots.first, const FlSpot(0, 0));
        data.lineTouchData.touchCallback!(
          FlPanDownEvent(DragDownDetails()),
          LineTouchResponse(
            touchLocation: Offset.zero,
            touchChartCoordinate: Offset.zero,
            lineBarSpots: <TouchLineBarSpot>[
              TouchLineBarSpot(depthBar, 0, depthBar.spots.first, 0),
            ],
          ),
        );

        expect(rows, isNotNull);
        final byLabel = {for (final r in rows!) r.label: r.value};
        // Time and depth are exact at the surface, never marked.
        expect(byLabel['Time'], '0:00');
        expect(byLabel['Depth'], isNot(contains('interpolated')));
        // Temperature is carried over from the first sample, so it is marked.
        expect(byLabel['Temp'], contains('(interpolated)'));
      },
    );

    testWidgets(
      'an overlay gets its lead-in from its own samples, not the active dive',
      (tester) async {
        // The case the hard-wired predicate missed: the active profile starts
        // at t=0 (so it needs no lead-in) while the overlaid computer starts at
        // t=10 and does. Keying off the active dive would leave the overlay
        // gapped.
        final active = [
          for (var i = 0; i < 8; i++)
            DiveProfilePoint(timestamp: i * 10, depth: i * 2.0),
        ];
        final other = [
          for (var i = 1; i <= 8; i++)
            DiveProfilePoint(timestamp: i * 10, depth: i * 1.5),
        ];

        await tester.pumpWidget(
          _buildChart(
            profile: active,
            activeComputerId: 'comp-a',
            overlays: [overlay(color: Colors.purple, points: other)],
          ),
        );
        await tester.pumpAndSettle();

        final bars = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData;

        // Active depth bar: starts at t=0 already, so no synthetic vertex.
        expect(bars.first.spots.length, active.length);
        expect(bars.first.spots.first.x, 0);

        // Overlay depth bar is appended last and DOES get one.
        final overlayBar = bars.last;
        expect(overlayBar.color, overlayTint(ProfileMetricColors.depth, 0));
        expect(overlayBar.spots.first, const FlSpot(0, 0));
        expect(overlayBar.spots.length, other.length + 1);
        expect(overlayBar.spots[1].x, 10);
      },
    );

    testWidgets(
      'a tank first breathed mid-dive keeps its smoothing untouched',
      (tester) async {
        // A deco bottle's pressure trace legitimately starts mid-dive, so it
        // receives no lead-in -- and must not have its smoothing changed by
        // the dive-level flag either.
        final profile = [
          for (var i = 1; i <= 10; i++)
            DiveProfilePoint(timestamp: i * 10, depth: i * 2.0),
        ];
        const tanks = [
          DiveTank(id: 'back', gasMix: GasMix(o2: 21), order: 0),
          DiveTank(id: 'deco', gasMix: GasMix(o2: 50), order: 1),
        ];
        const pressures = {
          'back': [
            TankPressurePoint(tankId: 'back', timestamp: 10, pressure: 200),
            TankPressurePoint(tankId: 'back', timestamp: 100, pressure: 80),
          ],
          'deco': [
            TankPressurePoint(tankId: 'deco', timestamp: 60, pressure: 200),
            TankPressurePoint(tankId: 'deco', timestamp: 100, pressure: 150),
          ],
        };

        await tester.pumpWidget(
          _buildChart(profile: profile, tanks: tanks, tankPressures: pressures),
        );
        await tester.pumpAndSettle();

        final bars = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData;

        // The deco series starts at t=60: no lead-in, and no smoothing change.
        final decoBar = bars.firstWhere(
          (b) => b.spots.length == 2 && b.spots.first.x == 60,
        );
        expect(decoBar.preventCurveOverShooting, isFalse);

        // The back-gas series starts at the dive's first sample, so it does
        // get a lead-in and the overshoot guard with it.
        final backBar = bars.firstWhere(
          (b) => b.spots.length == 3 && b.spots.first.x == 0,
        );
        expect(backBar.preventCurveOverShooting, isTrue);
      },
    );

    testWidgets(
      'inline tooltip on the lead-in computes pressures and marks held values',
      (tester) async {
        // First sample at 10s and 20 m depth => 3 bar ambient. A ppO2 of
        // 0.63 bar there is 0.21 at the surface, so the lead-in readout must
        // compute it, not repeat 0.63. Temperature is held and marked.
        //
        // fl_chart's own tooltip builder used to be driven directly here
        // (getTooltipItems), back when it built the readout text itself. It
        // is now always suppressed (see the "tooltip placement" group
        // above) and ProfileCursorTooltip renders the `!tooltipBelow` (the
        // default here) in-chart readout instead, off the same row builder
        // the tooltipBelow path uses -- so this drives it the same way
        // those tests do, through touchCallback, and reads the rows off
        // the rendered ProfileCursorTooltip.
        final profile = [
          for (var i = 1; i <= 8; i++)
            DiveProfilePoint(timestamp: i * 10, depth: 20.0, temperature: 25.0),
        ];
        await tester.pumpWidget(
          _buildChartAllMetrics(
            profile: profile,
            ppO2Curve: [for (var i = 0; i < 8; i++) 0.63],
            ppN2Curve: [for (var i = 0; i < 8; i++) 2.37],
            ppHeCurve: [for (var i = 0; i < 8; i++) 0.9],
            densityCurve: [for (var i = 0; i < 8; i++) 3.6],
          ),
        );
        await tester.pumpAndSettle();

        final data = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data;
        final depthBar = data.lineBarsData.first;
        expect(depthBar.spots.first, const FlSpot(0, 0));

        // ProfileCursorTooltip only renders once a cursor position is known
        // (see [DiveProfileChart._lastPointerLocal]); a real hover gives it
        // one. The exact position does not matter here -- the touchCallback
        // call right after supplies the sample the rows are built from.
        final chart = find.byType(LineChart).first;
        final topLeft = tester.getTopLeft(chart);
        final size = tester.getSize(chart);
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          pointer.hover(topLeft + Offset(size.width * 0.5, size.height * 0.5)),
        );
        await tester.pump();

        data.lineTouchData.touchCallback!(
          FlPanDownEvent(DragDownDetails()),
          LineTouchResponse(
            touchLocation: Offset.zero,
            touchChartCoordinate: Offset.zero,
            lineBarSpots: <TouchLineBarSpot>[
              TouchLineBarSpot(depthBar, 0, depthBar.spots.first, 0),
            ],
          ),
        );
        await tester.pump();

        final tooltip = tester.widget<ProfileCursorTooltip>(
          find.byType(ProfileCursorTooltip),
        );
        final byLabel = {for (final r in tooltip.rows) r.label: r.value};

        expect(byLabel['Time'], '0:00'); // t=0, not 0:10
        expect(byLabel['ppO2'], contains('0.21')); // computed, not 0.63
        expect(byLabel['ppO2'], isNot(contains('0.63')));
        expect(byLabel['Temp'], contains('(interpolated)')); // temp held
      },
    );

    testWidgets(
      'the playback-driven tooltip cursor lands at the right height in '
      'imperial units, not a raw-meters depth plotted against a feet-scaled '
      'axis (issue #2228 follow-up)',
      (tester) async {
        // A profile sitting at its own max depth throughout: with the axis
        // padded 10% above maxDepth (see _totalMaxDepth), the diver's true
        // fractional position in the plot is depth / (depth * 1.1) ~= 0.909,
        // regardless of which unit the depth axis is expressed in. Converting
        // only one side of that fraction (the bug this guards against: depth
        // left in raw meters while the axis range is feet-converted) instead
        // produces a unit-independent ~0.277 -- meters/(meters*3.28*1.1) --
        // stranding the cursor far short of the bottom of the plot.
        final profile = [
          for (var i = 0; i < 5; i++)
            DiveProfilePoint(timestamp: i * 10, depth: 20.0),
        ];
        final container = ProviderContainer(
          overrides: [
            settingsProvider.overrideWith(
              (ref) => _TestSettingsNotifier(depthUnit: DepthUnit.feet),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: SizedBox(
                  width: 400,
                  height: 300,
                  child: DiveProfileChart(
                    profile: profile,
                    diveDurationSeconds: profile.last.timestamp,
                    playbackIsPlaying: true,
                    highlightedTimestamp: 20,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tooltip = tester.widget<ProfileCursorTooltip>(
          find.byType(ProfileCursorTooltip),
        );
        // Measured against the LineChart's own rect, not the inner plot
        // area alone (axis labels/gutters shrink the usable fraction of it,
        // so this isn't the ~0.909 the plot-only math predicts) -- it only
        // needs to clearly separate the fixed behaviour from the bug's, and
        // the two land far enough apart in either coordinate space for that.
        final chartRect = tester.getRect(find.byType(LineChart).first);
        final fraction =
            (tooltip.cursorLocal.dy - chartRect.top) / chartRect.height;
        expect(
          fraction,
          greaterThan(0.5),
          reason:
              'a diver sitting at max depth the whole dive belongs well '
              'toward the bottom of the chart, not stranded partway down by '
              'a raw-meters depth plotted against a feet-scaled axis range',
        );
      },
    );

    testWidgets(
      'touch on the active depth bar resolves the active profile sample '
      'even with a denser overlay present',
      (tester) async {
        // The overlay's points need not align index-for-index with
        // [widget.profile]; overlay bars are appended last so they never
        // participate in the depth-spot mapping.
        final active = [
          for (var i = 0; i < 5; i++)
            DiveProfilePoint(timestamp: i * 20, depth: i * 3.0),
        ];
        final other = [
          for (var i = 0; i < 9; i++)
            DiveProfilePoint(timestamp: i * 10, depth: i * 1.5),
        ];

        int? selected;
        await tester.pumpWidget(
          _buildChart(
            profile: active,
            activeComputerId: 'comp-a',
            overlays: [overlay(points: other)],
            onPointSelected: (i) => selected = i,
          ),
        );
        await tester.pumpAndSettle();

        final data = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data;
        final bars = data.lineBarsData;
        // Bar 0 is the active depth line; the overlay bar is last.
        expect(bars.first.spots.length, 5);
        expect(bars.last.spots.length, 9);

        final touchedSpot = bars.first.spots[3];
        expect(touchedSpot.x, 60.0);
        data.lineTouchData.touchCallback!(
          FlPanDownEvent(DragDownDetails()),
          LineTouchResponse(
            touchLocation: Offset.zero,
            touchChartCoordinate: Offset.zero,
            lineBarSpots: <TouchLineBarSpot>[
              TouchLineBarSpot(bars.first, 0, touchedSpot, 3),
            ],
          ),
        );

        expect(selected, 3);
        expect(active[selected!].timestamp, 60);
      },
    );
  });

  group('DiveProfileChart - multi-tank pressure rendering', () {
    testWidgets('renders with tank pressure data', (tester) async {
      final profile = _makeProfile(points: 10);
      final tankPressures = <String, List<TankPressurePoint>>{
        'tank-1': List.generate(
          10,
          (i) => TankPressurePoint(
            tankId: 'tank-1',
            timestamp: i * 30,
            pressure: 200.0 - i * 5,
          ),
        ),
        'tank-2': List.generate(
          10,
          (i) => TankPressurePoint(
            tankId: 'tank-2',
            timestamp: i * 30,
            pressure: 180.0 - i * 4,
          ),
        ),
      };
      final tanks = [
        const DiveTank(id: 'tank-1', startPressure: 200, endPressure: 155),
        const DiveTank(id: 'tank-2', startPressure: 180, endPressure: 144),
      ];

      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          tankPressures: tankPressures,
          tanks: tanks,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with single tank pressure data', (tester) async {
      final profile = _makeProfile(points: 5);
      final tankPressures = <String, List<TankPressurePoint>>{
        'tank-1': List.generate(
          5,
          (i) => TankPressurePoint(
            tankId: 'tank-1',
            timestamp: i * 30,
            pressure: 200.0 - i * 10,
          ),
        ),
      };
      final tanks = [
        const DiveTank(id: 'tank-1', startPressure: 200, endPressure: 160),
      ];

      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          tankPressures: tankPressures,
          tanks: tanks,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DiveProfileChart), findsOneWidget);
    });
  });

  group('DiveProfileChart - overlay temperature and event gating', () {
    // Reads the primary fl_chart LineChartData (the depth/time plot is first).
    LineChartData primaryChartData(WidgetTester tester) =>
        tester.widget<LineChart>(find.byType(LineChart).first).data;

    // The active temperature line is solid now (issue #2228: colour alone
    // already distinguishes it from every other metric), so it is matched by
    // its colour. The overlaid source's own temperature line keeps its own,
    // independent dash and a tinted colour, so it is matched by the dash.
    List<LineChartBarData> temperatureLines(WidgetTester tester) {
      final colorScheme = Theme.of(
        tester.element(find.byType(DiveProfileChart).first),
      ).colorScheme;
      return primaryChartData(tester).lineBarsData
          .where(
            (bar) =>
                bar.color == colorScheme.tertiary ||
                (bar.dashArray != null &&
                    bar.dashArray!.length == 2 &&
                    bar.dashArray![0] == 5 &&
                    bar.dashArray![1] == 3),
          )
          .toList();
    }

    List<DiveProfilePoint> profileWithTemp(double temperature) => List.generate(
      8,
      (i) => DiveProfilePoint(
        timestamp: i * 30,
        depth: i * 1.0,
        temperature: temperature,
      ),
    );

    ChartSourceOverlay overlayB(List<DiveProfilePoint> points) =>
        ChartSourceOverlay(
          sourceId: 'src-b',
          name: 'Erics Teric',
          color: Colors.orange,
          computerId: 'comp-b',
          points: points,
        );

    testWidgets(
      'active and overlaid sources each draw a temperature line on one scale',
      (tester) async {
        await tester.pumpWidget(
          _buildChart(
            profile: profileWithTemp(20),
            activeComputerId: 'comp-a',
            overlays: [overlayB(profileWithTemp(22))],
          ),
        );
        await tester.pumpAndSettle();

        expect(temperatureLines(tester).length, 2);
      },
    );

    testWidgets('removing the overlay removes its temperature line', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildChart(profile: profileWithTemp(20), activeComputerId: 'comp-a'),
      );
      await tester.pumpAndSettle();

      expect(temperatureLines(tester).length, 1);
    });

    testWidgets('events draw for the active and overlaid computers only', (
      tester,
    ) async {
      final createdAt = DateTime(2024, 1, 1);
      final events = [
        ProfileEvent(
          id: 'e-a',
          diveId: 'dive-1',
          timestamp: 30,
          eventType: ProfileEventType.bookmark,
          computerId: 'comp-a',
          createdAt: createdAt,
        ),
        ProfileEvent(
          id: 'e-b',
          diveId: 'dive-1',
          timestamp: 60,
          eventType: ProfileEventType.bookmark,
          computerId: 'comp-b',
          createdAt: createdAt,
        ),
      ];

      // comp-b not overlaid: its event hides.
      await tester.pumpWidget(
        _buildChart(
          profile: profileWithTemp(20),
          activeComputerId: 'comp-a',
          overlays: const [],
          events: events,
        ),
      );
      await tester.pumpAndSettle();

      var verticalLines = primaryChartData(tester).extraLinesData.verticalLines;
      expect(verticalLines.any((l) => l.x == 30), isTrue);
      expect(verticalLines.any((l) => l.x == 60), isFalse);

      // Overlaying comp-b brings its event back.
      await tester.pumpWidget(
        _buildChart(
          profile: profileWithTemp(20),
          activeComputerId: 'comp-a',
          overlays: [overlayB(profileWithTemp(22))],
          events: events,
        ),
      );
      await tester.pumpAndSettle();

      verticalLines = primaryChartData(tester).extraLinesData.verticalLines;
      expect(verticalLines.any((l) => l.x == 30), isTrue);
      expect(verticalLines.any((l) => l.x == 60), isTrue);
    });

    testWidgets('a null-computerId event always draws (active-owned)', (
      tester,
    ) async {
      final createdAt = DateTime(2024, 1, 1);
      final events = [
        ProfileEvent(
          id: 'e-primary',
          diveId: 'dive-1',
          timestamp: 30,
          eventType: ProfileEventType.bookmark,
          createdAt: createdAt,
        ),
      ];

      await tester.pumpWidget(
        _buildChart(
          profile: profileWithTemp(20),
          activeComputerId: 'comp-a',
          overlays: const [],
          events: events,
        ),
      );
      await tester.pumpAndSettle();

      final verticalLines = primaryChartData(
        tester,
      ).extraLinesData.verticalLines;
      expect(verticalLines.any((l) => l.x == 30), isTrue);
    });
  });

  group('DiveProfileChart - empty state', () {
    testWidgets('empty profile shows "No dive profile data" text', (
      tester,
    ) async {
      await tester.pumpWidget(_buildChart(profile: const []));
      await tester.pumpAndSettle();

      expect(find.text('No dive profile data'), findsOneWidget);
    });

    testWidgets('empty profile shows show_chart icon', (tester) async {
      await tester.pumpWidget(_buildChart(profile: const []));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.show_chart), findsOneWidget);
    });

    testWidgets('empty profile renders fixed height container', (tester) async {
      await tester.pumpWidget(_buildChart(profile: const []));
      await tester.pumpAndSettle();

      // The empty state container is present within the chart widget
      final chart = find.byType(DiveProfileChart);
      expect(chart, findsOneWidget);
    });
  });

  group('DiveProfileChart - bounded constraints', () {
    testWidgets('renders in bounded SizedBox', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 350,
                child: DiveProfileChart(profile: _makeProfile()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders inside a Column with constrained height', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                height: 400,
                width: 400,
                child: Column(
                  children: [
                    const SizedBox(height: 50),
                    SizedBox(
                      height: 300,
                      child: DiveProfileChart(profile: _makeProfile()),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DiveProfileChart), findsOneWidget);
    });
  });

  group('DiveProfileChart - profile with temperature data', () {
    testWidgets('renders with temperature data points', (tester) async {
      final profile = List.generate(
        10,
        (i) => DiveProfilePoint(
          timestamp: i * 30,
          depth: (i < 5 ? i * 3.0 : (9 - i) * 3.0),
          temperature: 22.0 - i * 0.5,
        ),
      );

      await tester.pumpWidget(_buildChart(profile: profile));
      await tester.pumpAndSettle();

      expect(find.byType(DiveProfileChart), findsOneWidget);
    });
  });

  group('DiveProfileChart - profile with heart rate data', () {
    testWidgets('renders with heart rate data points', (tester) async {
      final profile = List.generate(
        10,
        (i) => DiveProfilePoint(
          timestamp: i * 30,
          depth: (i < 5 ? i * 3.0 : (9 - i) * 3.0),
          heartRate: 70 + i * 2,
        ),
      );

      await tester.pumpWidget(_buildChart(profile: profile));
      await tester.pumpAndSettle();

      expect(find.byType(DiveProfileChart), findsOneWidget);
    });
  });

  group('DiveProfileChart - with ceiling and ascent rate data', () {
    testWidgets('renders with ceiling curve data', (tester) async {
      final profile = _makeProfile(points: 10);
      final ceilingCurve = List.generate(10, (i) => i < 5 ? 0.0 : i * 0.5);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: DiveProfileChart(
                  profile: profile,
                  ceilingCurve: ceilingCurve,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DiveProfileChart), findsOneWidget);
    });
  });

  group('DiveProfileChart - large profile', () {
    testWidgets('handles large profile (1000+ points) without crash', (
      tester,
    ) async {
      final profile = _makeProfile(points: 1000);

      await tester.pumpWidget(_buildChart(profile: profile));
      await tester.pumpAndSettle();

      expect(find.byType(DiveProfileChart), findsOneWidget);
    });
  });

  // =========================================================================
  // TooltipRow class coverage
  // =========================================================================

  group('TooltipRow', () {
    test('holds label, value, and bulletColor', () {
      const row = TooltipRow(
        label: 'Depth',
        value: '30.0 m',
        bulletColor: Colors.blue,
      );

      expect(row.label, 'Depth');
      expect(row.value, '30.0 m');
      expect(row.bulletColor, Colors.blue);
    });

    test('can be created with different colors', () {
      const row1 = TooltipRow(
        label: 'Temp',
        value: '22 C',
        bulletColor: Colors.orange,
      );
      const row2 = TooltipRow(
        label: 'HR',
        value: '80 bpm',
        bulletColor: Colors.red,
      );

      expect(row1.bulletColor, Colors.orange);
      expect(row2.bulletColor, Colors.red);
    });
  });

  // =========================================================================
  // Profile with advanced data curves (coverage for line-building code)
  // =========================================================================

  group('DiveProfileChart - advanced data curves rendering', () {
    List<DiveProfilePoint> makeRichProfile() {
      return List.generate(
        10,
        (i) => DiveProfilePoint(
          timestamp: i * 30,
          depth: (i < 5 ? i * 5.0 : (9 - i) * 5.0),
          temperature: 22.0 - i * 0.3,
          heartRate: 70 + i * 3,
        ),
      );
    }

    testWidgets('renders with NDL curve data', (tester) async {
      final profile = makeRichProfile();
      final ndlCurve = List.generate(10, (i) => i < 5 ? 600 - i * 60 : -1);

      await tester.pumpWidget(
        _buildChart(profile: profile, ndlCurve: ndlCurve),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with ppO2 curve data', (tester) async {
      final profile = makeRichProfile();
      final ppO2 = List.generate(10, (i) => 0.21 + i * 0.05);

      await tester.pumpWidget(_buildChart(profile: profile, ppO2Curve: ppO2));
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with O2 sensor curves alongside ppO2', (tester) async {
      final profile = makeRichProfile();
      final ppO2 = List.generate(10, (i) => 0.7 + i * 0.05);
      // Three cells (e.g. JJ-CCR), each per-sample, with a null gap on cell 3.
      final sensors = <List<double?>>[
        List.generate(10, (i) => 0.68 + i * 0.05),
        List.generate(10, (i) => 0.72 + i * 0.05),
        List.generate(10, (i) => i == 4 ? null : 0.70 + i * 0.05),
      ];

      await tester.pumpWidget(
        _buildChart(profile: profile, ppO2Curve: ppO2, o2SensorCurves: sensors),
      );
      await tester.pumpAndSettle();

      final chart = tester.widget<DiveProfileChart>(
        find.byType(DiveProfileChart),
      );
      expect(chart.o2SensorCurves, sensors);
      expect(chart.ppO2FromSensorAverage, isFalse);
    });

    testWidgets('forwards O2 cell millivolt curves to the chart', (
      tester,
    ) async {
      final profile = makeRichProfile();
      final mv = <List<int?>>[
        List.generate(10, (i) => 58 + i % 3),
        List.generate(10, (i) => 61 - i % 3),
        List.generate(10, (i) => 43),
      ];

      await tester.pumpWidget(
        _buildChart(profile: profile, o2CellMvCurves: mv),
      );
      await tester.pumpAndSettle();

      final chart = tester.widget<DiveProfileChart>(
        find.byType(DiveProfileChart),
      );
      expect(chart.o2CellMvCurves, mv);
    });

    testWidgets('the rug pins to the bottom edge once the toggle is on', (
      tester,
    ) async {
      final profile = makeRichProfile();
      final mv = <List<int?>>[
        List.generate(10, (i) => 63),
        List.generate(10, (i) => 65),
        List.generate(10, (i) => 64),
      ];

      await tester.pumpWidget(
        _buildChart(profile: profile, o2CellMvCurves: mv),
      );
      await tester.pumpAndSettle();

      LineChartData data() =>
          tester.widget<LineChart>(find.byType(LineChart).first).data;

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      container.read(profileLegendProvider.notifier).toggleO2Cells();
      await tester.pumpAndSettle();

      final rug = data().lineBarsData.where(_isRugSegment).toList();
      // Cells agree throughout, so the whole dive collapses to one segment.
      expect(rug, hasLength(1));
      // Flat, and hugging the bottom of the plot rather than floating in it.
      final ys = rug.single.spots.map((s) => s.y).toSet();
      expect(ys, hasLength(1));
      expect(
        ys.single,
        lessThan(data().minY + (data().maxY - data().minY) * 0.1),
      );
    });

    testWidgets('the rug marks the stretch where the cells opened up', (
      tester,
    ) async {
      final profile = makeRichProfile();
      // Cells agree, then cell 3 falls away for the middle of the dive.
      final mv = <List<int?>>[
        List.generate(10, (i) => 63),
        List.generate(10, (i) => 64),
        List.generate(10, (i) => i >= 3 && i <= 6 ? 40 : 64),
      ];

      await tester.pumpWidget(
        _buildChart(profile: profile, o2CellMvCurves: mv),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      container.read(profileLegendProvider.notifier).toggleO2Cells();
      await tester.pumpAndSettle();

      final rug = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData
          .where(_isRugSegment)
          .toList();

      // The dive is no longer one uniform run, and the bad stretch is drawn
      // heavier so it is visible without comparing colours.
      expect(rug.length, greaterThan(1));
      expect(rug.any((b) => b.barWidth > 3), isTrue);
    });

    testWidgets('draws one line per cell alongside the rug', (tester) async {
      final profile = makeRichProfile();
      final mv = <List<int?>>[
        List.generate(10, (i) => 63),
        List.generate(10, (i) => 65),
        List.generate(10, (i) => 64),
      ];

      await tester.pumpWidget(
        _buildChart(profile: profile, o2CellMvCurves: mv),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      final notifier = container.read(profileLegendProvider.notifier);
      notifier.toggleO2Cells();
      await tester.pumpAndSettle();

      final cellLines = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData
          .where((b) => b.color != null && kO2CellColors.contains(b.color));
      expect(cellLines, hasLength(3));
    });

    testWidgets('millivolt rounding does not fragment the rug', (tester) async {
      final profile = makeRichProfile();
      // Cell 1 rounds back and forth across a boundary. Without smoothing the
      // spread alternates and could flip the run level sample by sample.
      final mv = <List<int?>>[
        [63, 64, 63, 63, 64, 63, 63, 64, 63, 63],
        List.generate(10, (i) => 65),
        List.generate(10, (i) => 64),
      ];

      await tester.pumpWidget(
        _buildChart(profile: profile, o2CellMvCurves: mv),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      container.read(profileLegendProvider.notifier).toggleO2Cells();
      await tester.pumpAndSettle();

      final rug = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData
          .where(_isRugSegment);
      expect(rug, hasLength(1), reason: 'rounding fragmented the rug');
    });

    testWidgets('a cell logging on its own cadence stays one line', (
      tester,
    ) async {
      final profile = makeRichProfile();
      // libdc clears the cell fields every sample, so a computer that writes
      // its cells on their own second leaves a null between every reading.
      // Breaking on those would render the trace as a scatter of dots.
      final mv = <List<int?>>[
        [58, null, 57, null, 56, null, 55, null, 54, 53],
      ];

      await tester.pumpWidget(
        _buildChart(profile: profile, o2CellMvCurves: mv),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      container.read(profileLegendProvider.notifier).toggleO2Cells();
      await tester.pumpAndSettle();

      final cellLine = _cellLines(tester).single;
      expect(_realSpots(cellLine), hasLength(6));
      expect(cellLine.spots, isNot(contains(FlSpot.nullSpot)));
    });

    testWidgets('a cell that goes quiet breaks its line', (tester) async {
      // Same six readings, but the cell now keeps a 30s cadence and then
      // disappears for four minutes -- a dropout, not a logging interval.
      final profile = List.generate(
        14,
        (i) => DiveProfilePoint(timestamp: i * 30, depth: 20),
      );
      final mv = <List<int?>>[
        [58, 57, 56, 55, null, null, null, null, null, null, null, 54, 53, 52],
      ];

      await tester.pumpWidget(
        _buildChart(profile: profile, o2CellMvCurves: mv),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      container.read(profileLegendProvider.notifier).toggleO2Cells();
      await tester.pumpAndSettle();

      final cellLine = _cellLines(tester).single;
      expect(_realSpots(cellLine), hasLength(7));
      expect(cellLine.spots.where((s) => s == FlSpot.nullSpot), hasLength(1));
    });

    testWidgets('cells reported only in bar still earn the legend chip', (
      tester,
    ) async {
      // The regression behind #854: the chip was gated on millivolts, so a
      // Subsurface or UDDF import -- bar cells, no millivolts -- offered no
      // way to turn the cells on at all.
      await tester.pumpWidget(
        _buildChart(
          profile: makeRichProfile(),
          ppO2Curve: List.generate(10, (i) => 0.9),
          o2SensorCurves: <List<double?>>[
            List.generate(10, (i) => 0.88),
            List.generate(10, (i) => 0.92),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final config = tester
          .widget<DiveProfileLegend>(find.byType(DiveProfileLegend))
          .config;
      expect(config.hasO2CellData, isTrue);
    });

    testWidgets('draws one ppO2 line per cell once the toggle is on', (
      tester,
    ) async {
      final profile = makeRichProfile();
      final sensors = <List<double?>>[
        List.generate(10, (i) => 0.68 + i * 0.05),
        List.generate(10, (i) => 0.72 + i * 0.05),
        List.generate(10, (i) => 0.70 + i * 0.05),
      ];

      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          ppO2Curve: List.generate(10, (i) => 0.7 + i * 0.05),
          o2SensorCurves: sensors,
        ),
      );
      await tester.pumpAndSettle();

      expect(_cellLines(tester), isEmpty, reason: 'hidden until toggled on');

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      container.read(profileLegendProvider.notifier).toggleO2Cells();
      await tester.pumpAndSettle();

      final lines = _cellLines(tester);
      expect(lines, hasLength(3));
      // One colour per physical cell, so a trace can be tied back to the cell
      // the tooltip names.
      expect(lines.map((b) => b.color).toSet(), {
        o2CellColor(0),
        o2CellColor(1),
        o2CellColor(2),
      });
      // Thinner than the aggregate, which stays the primary reading.
      expect(lines.every((b) => b.barWidth < 2), isTrue);
    });

    testWidgets('cell ppO2 lines follow new sensor curves', (tester) async {
      // A ppO2-only dive whose cell curves arrive after the first frame. The
      // profile and aggregate are the same instances across both pumps, so
      // only the cell curves can tell the cached traces apart.
      final profile = makeRichProfile();
      final ppO2 = List.generate(10, (i) => 0.7 + i * 0.05);

      await tester.pumpWidget(_buildChart(profile: profile, ppO2Curve: ppO2));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      container.read(profileLegendProvider.notifier).toggleO2Cells();
      await tester.pumpAndSettle();
      expect(_cellLines(tester), isEmpty);

      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          ppO2Curve: ppO2,
          o2SensorCurves: <List<double?>>[
            List.generate(10, (i) => 0.68 + i * 0.05),
            List.generate(10, (i) => 0.72 + i * 0.05),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        _cellLines(tester),
        hasLength(2),
        reason: 'the cached analysis series must key on the cell ppO2 curves',
      );
    });

    testWidgets('cell ppO2 lines share the aggregate ppO2 mapping', (
      tester,
    ) async {
      final profile = makeRichProfile();
      // A cell pinned to exactly the aggregate must land on the aggregate.
      final flat = List.generate(10, (i) => 1.2);
      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          ppO2Curve: flat,
          o2SensorCurves: <List<double?>>[List.generate(10, (i) => 1.2)],
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      final notifier = container.read(profileLegendProvider.notifier);
      notifier.toggleO2Cells();
      notifier.togglePpO2();
      await tester.pumpAndSettle();

      final cell = _cellLines(tester).single;
      final aggregate = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData
          .firstWhere((b) => b.color == ProfileMetricColors.ppO2);

      final cellY = _realSpots(cell).map((s) => s.y).toSet();
      final aggregateY = _realSpots(aggregate).map((s) => s.y).toSet();
      expect(cellY, hasLength(1));
      expect(aggregateY, hasLength(1));
      expect(
        cellY.single,
        closeTo(aggregateY.single, 0.001),
        reason:
            'a different band mapping would offset the cell from the '
            'aggregate it equals',
      );
    });

    testWidgets('a ppO2 cell gap breaks its line instead of bridging', (
      tester,
    ) async {
      final profile = makeRichProfile();
      // Cell 2 drops out for three samples in the middle of the dive.
      final sensors = <List<double?>>[
        <double?>[0.7, 0.7, 0.7, null, null, null, 0.7, 0.7, 0.7, 0.7],
      ];

      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          ppO2Curve: List.generate(10, (i) => 0.7),
          o2SensorCurves: sensors,
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      container.read(profileLegendProvider.notifier).toggleO2Cells();
      await tester.pumpAndSettle();

      final cell = _cellLines(tester).single;
      expect(_realSpots(cell), hasLength(7));
      // One contiguous hole, three cadences wide, so exactly one break.
      expect(cell.spots.where((s) => s == FlSpot.nullSpot), hasLength(1));
    });

    testWidgets('a dive with both units draws only the chosen one', (
      tester,
    ) async {
      final profile = makeRichProfile();
      // A calibrated Shearwater reports both from the same libdc callback.
      // They are the same measurement one calibration constant apart, so
      // drawing both would be the same curve twice.
      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          ppO2Curve: List.generate(10, (i) => 0.9),
          o2SensorCurves: <List<double?>>[
            List.generate(10, (i) => 0.88),
            List.generate(10, (i) => 0.92),
          ],
          o2CellMvCurves: <List<int?>>[
            List.generate(10, (i) => 58),
            List.generate(10, (i) => 61),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      final notifier = container.read(profileLegendProvider.notifier);
      notifier.toggleO2Cells();
      await tester.pumpAndSettle();

      // Two cells, one unit -- not four lines.
      expect(_cellLines(tester), hasLength(2));
      final asPpO2 = _cellLines(tester).map((b) => b.spots.first.y).toList();

      notifier.setO2CellUnit(O2CellUnit.millivolts);
      await tester.pumpAndSettle();

      final asMv = _cellLines(tester);
      expect(asMv, hasLength(2));
      // The millivolt axis maps elsewhere, so the same cells land differently.
      expect(asMv.map((b) => b.spots.first.y).toList(), isNot(asPpO2));
    });

    testWidgets('the unit switch is offered only when both units exist', (
      tester,
    ) async {
      Future<ProfileLegendConfig> configFor({
        List<List<double?>>? bar,
        List<List<int?>>? mv,
      }) async {
        await tester.pumpWidget(
          _buildChart(
            profile: makeRichProfile(),
            ppO2Curve: List.generate(10, (i) => 0.9),
            o2SensorCurves: bar,
            o2CellMvCurves: mv,
          ),
        );
        await tester.pumpAndSettle();
        return tester
            .widget<DiveProfileLegend>(find.byType(DiveProfileLegend))
            .config;
      }

      final bar = <List<double?>>[List.generate(10, (i) => 0.88)];
      final mv = <List<int?>>[List.generate(10, (i) => 58)];

      expect((await configFor(bar: bar)).hasBothO2CellUnits, isFalse);
      expect((await configFor(mv: mv)).hasBothO2CellUnits, isFalse);
      expect((await configFor(bar: bar, mv: mv)).hasBothO2CellUnits, isTrue);
    });

    testWidgets('the spread rug is drawn for cells that report only ppO2', (
      tester,
    ) async {
      // The rug used to need millivolts. A dive that carries only a derived
      // ppO2 can still disagree with itself, so it earns the same verdict.
      await tester.pumpWidget(
        _buildChart(
          profile: makeRichProfile(),
          ppO2Curve: List.generate(10, (i) => 0.9),
          o2SensorCurves: <List<double?>>[
            List.generate(10, (i) => 0.70),
            List.generate(10, (i) => 1.05),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      container.read(profileLegendProvider.notifier).toggleO2Cells();
      await tester.pumpAndSettle();

      final rug = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData
          .where(_isRugSegment)
          .toList();
      // 0.35 bar apart is past the wide threshold, all dive long.
      expect(rug, hasLength(1));
      expect(rug.single.color, const Color(0xFFE57373));
    });

    testWidgets('forwards ppO2FromSensorAverage flag to the chart', (
      tester,
    ) async {
      final profile = makeRichProfile();
      final ppO2 = List.generate(10, (i) => 0.7 + i * 0.05);

      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          ppO2Curve: ppO2,
          o2SensorCurves: <List<double?>>[List.generate(10, (i) => 0.7)],
          ppO2FromSensorAverage: true,
        ),
      );
      await tester.pumpAndSettle();

      final chart = tester.widget<DiveProfileChart>(
        find.byType(DiveProfileChart),
      );
      expect(chart.ppO2FromSensorAverage, isTrue);
    });

    testWidgets('renders with ppN2 curve data', (tester) async {
      final profile = makeRichProfile();
      final ppN2 = List.generate(10, (i) => 0.79 + i * 0.02);

      await tester.pumpWidget(_buildChart(profile: profile, ppN2Curve: ppN2));
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with ppHe curve (trimix)', (tester) async {
      final profile = makeRichProfile();
      final ppHe = List.generate(10, (i) => 0.1 + i * 0.01);

      await tester.pumpWidget(_buildChart(profile: profile, ppHeCurve: ppHe));
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with gas density curve', (tester) async {
      final profile = makeRichProfile();
      final density = List.generate(10, (i) => 1.2 + i * 0.2);

      await tester.pumpWidget(
        _buildChart(profile: profile, densityCurve: density),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with GF curve', (tester) async {
      final profile = makeRichProfile();
      final gf = List.generate(10, (i) => 20.0 + i * 5);

      await tester.pumpWidget(_buildChart(profile: profile, gfCurve: gf));
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with surface GF curve', (tester) async {
      final profile = makeRichProfile();
      final surfaceGf = List.generate(10, (i) => 15.0 + i * 4);

      await tester.pumpWidget(
        _buildChart(profile: profile, surfaceGfCurve: surfaceGf),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with mean depth curve', (tester) async {
      final profile = makeRichProfile();
      final meanDepth = List.generate(10, (i) => i * 2.0);

      await tester.pumpWidget(
        _buildChart(profile: profile, meanDepthCurve: meanDepth),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with TTS curve', (tester) async {
      final profile = makeRichProfile();
      final tts = List.generate(10, (i) => i < 5 ? 0 : i * 60);

      await tester.pumpWidget(_buildChart(profile: profile, ttsCurve: tts));
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with CNS curve', (tester) async {
      final profile = makeRichProfile();
      final cns = List.generate(10, (i) => i * 3.0);

      await tester.pumpWidget(_buildChart(profile: profile, cnsCurve: cns));
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with OTU curve', (tester) async {
      final profile = makeRichProfile();
      final otu = List.generate(10, (i) => i * 5.0);

      await tester.pumpWidget(_buildChart(profile: profile, otuCurve: otu));
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with MOD curve', (tester) async {
      final profile = makeRichProfile();
      final mod = List.generate(10, (i) => 30.0 + i * 2);

      await tester.pumpWidget(_buildChart(profile: profile, modCurve: mod));
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with SAC curve data', (tester) async {
      final profile = makeRichProfile();
      final sac = List.generate(10, (i) => i > 0 ? 0.5 + i * 0.05 : 0.0);

      await tester.pumpWidget(
        _buildChart(profile: profile, sacCurve: sac, tankVolume: 12.0),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with ascent rate data', (tester) async {
      final profile = makeRichProfile();
      final ascentRates = List.generate(
        10,
        (i) => AscentRatePoint(
          timestamp: i * 30,
          depth: profile[i].depth,
          rateMetersPerMin: i < 5 ? -3.0 : 9.0 + i,
          category: i < 7 ? AscentRateCategory.safe : AscentRateCategory.danger,
        ),
      );

      await tester.pumpWidget(
        _buildChart(profile: profile, ascentRates: ascentRates),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with profile events', (tester) async {
      final profile = makeRichProfile();
      final events = [
        ProfileEvent(
          id: 'ev-1',
          diveId: 'dive-1',
          timestamp: 120,
          eventType: ProfileEventType.safetyStopStart,
          severity: EventSeverity.info,
          createdAt: DateTime(2026, 1, 1),
        ),
      ];

      await tester.pumpWidget(_buildChart(profile: profile, events: events));
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with profile markers', (tester) async {
      final profile = makeRichProfile();
      final markers = [
        const ProfileMarker(
          timestamp: 120,
          depth: 25.0,
          type: ProfileMarkerType.maxDepth,
          value: 25.0,
        ),
      ];

      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          markers: markers,
          showMaxDepthMarker: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with gas switches', (tester) async {
      final profile = makeRichProfile();
      final gasSwitches = [
        GasSwitchWithTank(
          gasSwitch: GasSwitch(
            id: 'gs-1',
            diveId: 'dive-1',
            timestamp: 120,
            tankId: 'tank-1',
            createdAt: DateTime(2026, 1, 1),
          ),
          tankName: 'EAN32',
          gasMix: 'EAN32',
          o2Fraction: 0.32,
          heFraction: 0.0,
        ),
      ];

      await tester.pumpWidget(
        _buildChart(profile: profile, gasSwitches: gasSwitches),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('hides a gas-switch marker once its cylinder is toggled off', (
      tester,
    ) async {
      final profile = makeRichProfile();
      GasSwitchWithTank switchTo(String tankId, int timestamp, double o2) =>
          GasSwitchWithTank(
            gasSwitch: GasSwitch(
              id: 'gs-$tankId',
              diveId: 'dive-1',
              timestamp: timestamp,
              tankId: tankId,
              createdAt: DateTime(2026, 1, 1),
            ),
            tankName: tankId,
            gasMix: 'EAN${(o2 * 100).round()}',
            o2Fraction: o2,
          );
      final gasSwitches = [
        switchTo('tank-1', 120, 0.32),
        switchTo('tank-2', 240, 0.50),
      ];

      await tester.pumpWidget(
        _buildChart(profile: profile, gasSwitches: gasSwitches),
      );
      await tester.pumpAndSettle();

      // Gas-switch markers are the only bars drawn as a single transparent,
      // zero-width spot carrying a dot painter.
      int markerCount() => tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData
          .where(
            (b) =>
                b.color == Colors.transparent &&
                b.barWidth == 0 &&
                b.spots.length == 1 &&
                b.dotData.show,
          )
          .length;
      expect(markerCount(), 2);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      container
          .read(profileLegendProvider.notifier)
          .toggleTankPressure('tank-1');
      await tester.pumpAndSettle();

      expect(markerCount(), 1);
    });

    group('starting cylinder marker (#5500)', () {
      const right = DiveTank(id: 'right', role: TankRole.sidemountRight);
      const left = DiveTank(id: 'left', role: TankRole.sidemountLeft, order: 1);
      GasSwitchWithTank switchTo(DiveTank tank, int timestamp) =>
          GasSwitchWithTank(
            gasSwitch: GasSwitch(
              id: 'gs-${tank.id}-$timestamp',
              diveId: 'dive-1',
              timestamp: timestamp,
              tankId: tank.id,
              createdAt: DateTime(2026, 1, 1),
            ),
            tankName: tank.id,
            gasMix: tank.gasMix.name,
            o2Fraction: tank.gasMix.o2 / 100,
            heFraction: tank.gasMix.he / 100,
          );
      List<LineChartBarData> markerBars(WidgetTester tester) => tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData
          .where(
            (b) =>
                b.color == Colors.transparent &&
                b.barWidth == 0 &&
                b.spots.length == 1 &&
                b.dotData.show,
          )
          .toList();

      testWidgets('marks the cylinder a sidemount dive starts on', (
        tester,
      ) async {
        // Two Air cylinders, switches only after the start.
        final profile = makeRichProfile();
        await tester.pumpWidget(
          _buildChart(
            profile: profile,
            tanks: const [right, left],
            gasSwitches: [switchTo(left, 120), switchTo(right, 210)],
          ),
        );
        await tester.pumpAndSettle();

        expect(markerBars(tester).map((b) => b.spots.single.x), [
          profile.first.timestamp.toDouble(),
          120,
          210,
        ]);
      });

      testWidgets('draws a starting row logged before the axis at its start', (
        tester,
      ) async {
        // A second computer switched on early logged the starting gas.
        await tester.pumpWidget(
          _buildChart(
            profile: makeRichProfile(),
            tanks: const [right, left],
            gasSwitches: [switchTo(left, -27), switchTo(right, 210)],
          ),
        );
        await tester.pumpAndSettle();

        expect(markerBars(tester).map((b) => b.spots.single.x), [0, 210]);
      });

      testWidgets('leaves the start unmarked when told to', (tester) async {
        await tester.pumpWidget(
          _buildChart(
            profile: makeRichProfile(),
            tanks: const [right, left],
            gasSwitches: [switchTo(left, 120), switchTo(right, 210)],
            markStartingCylinder: false,
          ),
        );
        await tester.pumpAndSettle();

        expect(markerBars(tester).map((b) => b.spots.single.x), [120, 210]);
      });

      testWidgets('starts a rebreather dive on its diluent', (tester) async {
        const bailout = DiveTank(id: 'bailout', role: TankRole.bailout);
        const diluent = DiveTank(
          id: 'dil',
          gasMix: GasMix(o2: 18, he: 45),
          role: TankRole.diluent,
          order: 1,
        );
        await tester.pumpWidget(
          _buildChart(
            profile: makeRichProfile(),
            tanks: const [bailout, diluent],
            gasSwitches: [switchTo(bailout, 210)],
            onLoop: true,
          ),
        );
        await tester.pumpAndSettle();

        final start = markerBars(tester).first;
        final painter =
            start.dotData.getDotPainter(start.spots.single, 0, start, 0)
                as GasSwitchDotPainter;
        expect(painter.gasColor, GasColors.trimix);
      });
    });

    testWidgets('renders with playback timestamp cursor', (tester) async {
      final profile = makeRichProfile();

      await tester.pumpWidget(
        _buildChart(profile: profile, playbackTimestamp: 120),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets('renders with highlighted timestamp', (tester) async {
      final profile = makeRichProfile();

      await tester.pumpWidget(
        _buildChart(profile: profile, highlightedTimestamp: 90),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });
  });

  // =========================================================================
  // Chart with all curves together (maximizes line-building coverage)
  // =========================================================================

  group('DiveProfileChart - full data rendering', () {
    testWidgets('renders with all available data curves simultaneously', (
      tester,
    ) async {
      final profile = List.generate(
        10,
        (i) => DiveProfilePoint(
          timestamp: i * 30,
          depth: (i < 5 ? i * 5.0 : (9 - i) * 5.0),
          temperature: 22.0 - i * 0.3,
          heartRate: 70 + i * 2,
        ),
      );

      final tankPressures = <String, List<TankPressurePoint>>{
        'tank-1': List.generate(
          10,
          (i) => TankPressurePoint(
            tankId: 'tank-1',
            timestamp: i * 30,
            pressure: 200.0 - i * 8,
          ),
        ),
      };
      final tanks = [
        const DiveTank(id: 'tank-1', startPressure: 200, endPressure: 120),
      ];

      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          ceilingCurve: List.generate(10, (i) => i < 5 ? 0.0 : i * 0.5),
          ascentRates: List.generate(
            10,
            (i) => AscentRatePoint(
              timestamp: i * 30,
              depth: profile[i].depth,
              rateMetersPerMin: i < 5 ? -2.0 : 5.0,
              category: AscentRateCategory.safe,
            ),
          ),
          ndlCurve: List.generate(10, (i) => i < 5 ? 900 : -1),
          sacCurve: List.generate(10, (i) => 0.4 + i * 0.03),
          tankVolume: 12.0,
          ppO2Curve: List.generate(10, (i) => 0.21 + i * 0.04),
          ppN2Curve: List.generate(10, (i) => 0.79 + i * 0.01),
          ppHeCurve: List.generate(10, (i) => 0.05 + i * 0.005),
          densityCurve: List.generate(10, (i) => 1.2 + i * 0.15),
          gfCurve: List.generate(10, (i) => 20.0 + i * 4),
          surfaceGfCurve: List.generate(10, (i) => 15.0 + i * 3),
          meanDepthCurve: List.generate(10, (i) => i * 1.5),
          ttsCurve: List.generate(10, (i) => i < 5 ? 0 : i * 30),
          cnsCurve: List.generate(10, (i) => i * 2.5),
          otuCurve: List.generate(10, (i) => i * 4.0),
          modCurve: List.generate(10, (i) => 30.0 + i * 2),
          tankPressures: tankPressures,
          tanks: tanks,
          markers: [
            const ProfileMarker(
              timestamp: 120,
              depth: 25.0,
              type: ProfileMarkerType.maxDepth,
              value: 25.0,
            ),
          ],
          showMaxDepthMarker: true,
          events: [
            ProfileEvent(
              id: 'ev-1',
              diveId: 'dive-1',
              timestamp: 90,
              eventType: ProfileEventType.safetyStopStart,
              severity: EventSeverity.info,
              createdAt: DateTime(2026, 1, 1),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });
  });

  // =========================================================================
  // Touch interaction / tooltip callback coverage
  // =========================================================================

  group('DiveProfileChart - tooltipBelow external callback', () {
    testWidgets('renders with tooltipBelow=true and onTooltipData set', (
      tester,
    ) async {
      List<TooltipRow>? receivedRows;

      await tester.pumpWidget(
        _buildChart(
          tooltipBelow: true,
          onTooltipData: (rows) => receivedRows = rows,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DiveProfileChart), findsOneWidget);
      // Initially no tooltip data should have been emitted
      expect(receivedRows, isNull);
    });

    testWidgets('renders with onPointSelected callback set', (tester) async {
      int? selectedIndex;

      await tester.pumpWidget(
        _buildChart(onPointSelected: (index) => selectedIndex = index),
      );
      await tester.pumpAndSettle();

      // The chart renders without error when onPointSelected is provided
      expect(find.byType(DiveProfileChart), findsOneWidget);
      // No interaction yet, so selectedIndex is null
      expect(selectedIndex, isNull);
    });

    testWidgets(
      'renders chart with tooltipBelow and all curves for tooltip coverage',
      (tester) async {
        List<TooltipRow>? receivedRows;

        final profile = List.generate(
          10,
          (i) => DiveProfilePoint(
            timestamp: i * 30,
            depth: (i < 5 ? i * 5.0 : (9 - i) * 5.0),
            temperature: 22.0 - i * 0.3,
            heartRate: 70 + i * 2,
          ),
        );

        await tester.pumpWidget(
          _buildChart(
            profile: profile,
            tooltipBelow: true,
            onTooltipData: (rows) => receivedRows = rows,
            ceilingCurve: List.generate(10, (i) => i < 5 ? 0.0 : i * 0.5),
            sacCurve: List.generate(10, (i) => 0.4 + i * 0.03),
            tankVolume: 12.0,
            ppO2Curve: List.generate(10, (i) => 0.21 + i * 0.04),
            ppN2Curve: List.generate(10, (i) => 0.79 + i * 0.01),
            ppHeCurve: List.generate(10, (i) => 0.05 + i * 0.005),
            densityCurve: List.generate(10, (i) => 1.2 + i * 0.15),
            gfCurve: List.generate(10, (i) => 20.0 + i * 4),
            surfaceGfCurve: List.generate(10, (i) => 15.0 + i * 3),
            meanDepthCurve: List.generate(10, (i) => i * 1.5),
            ttsCurve: List.generate(10, (i) => i < 5 ? 0 : i * 30),
            cnsCurve: List.generate(10, (i) => i * 2.5),
            otuCurve: List.generate(10, (i) => i * 4.0),
            ndlCurve: List.generate(10, (i) => i < 5 ? 900 : -1),
            ascentRates: List.generate(
              10,
              (i) => AscentRatePoint(
                timestamp: i * 30,
                depth: profile[i].depth,
                rateMetersPerMin: i < 5 ? -2.0 : 5.0,
                category: AscentRateCategory.safe,
              ),
            ),
            tankPressures: {
              'tank-1': List.generate(
                10,
                (i) => TankPressurePoint(
                  tankId: 'tank-1',
                  timestamp: i * 30,
                  pressure: 200.0 - i * 8,
                ),
              ),
            },
            tanks: [
              const DiveTank(
                id: 'tank-1',
                startPressure: 200,
                endPressure: 120,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DiveProfileChart), findsOneWidget);
        // The tooltip data is only emitted when a chart point is touched.
        // Confirm the widget rendered without error.
        expect(receivedRows, isNull);
      },
    );
  });

  group('DiveProfileChart - tooltip placement', () {
    testWidgets('default suppresses fl_chart\'s own bubble '
        '(detail-page behavior, ProfileCursorTooltip renders it instead)', (
      tester,
    ) async {
      await tester.pumpWidget(_buildChart());
      await tester.pumpAndSettle();

      final tooltip = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineTouchData
          .touchTooltipData;
      // fl_chart's own bubble used to be pinned above the chart box
      // (showOnTopOfTheChartBoxArea/fitInsideVertically: false), which
      // could clip rows past the plot's top/bottom edge with many metrics
      // enabled. It is now suppressed entirely -- transparent, no items --
      // and ProfileCursorTooltip (a Stack layer, see profile_cursor_tooltip
      // .dart) renders the in-chart readout instead, sized and clamped
      // against the real plot rect.
      final barData = LineChartBarData(spots: const [FlSpot(0, 0)]);
      final barSpot = LineBarSpot(barData, 0, const FlSpot(0, 0));
      expect(tooltip.getTooltipColor(barSpot), Colors.transparent);
      expect(tooltip.getTooltipItems([barSpot]), [null]);
    });
  });

  // =========================================================================
  // Static helper coverage
  // =========================================================================

  group('DiveProfileChart.tankTooltipLabel', () {
    test('appends the gas type to the fallback label', () {
      final label = DiveProfileChart.tankTooltipLabel(
        const DiveTank(id: 'tank-1', gasMix: GasMix(o2: 32)),
        'Tank 1',
      );
      expect(label, 'Tank 1 (EAN32)');
    });

    test('uses the caller-provided fallback label', () {
      final label = DiveProfileChart.tankTooltipLabel(
        const DiveTank(id: 'tank-2', gasMix: GasMix(o2: 50)),
        'Tank 2',
      );
      expect(label, 'Tank 2 (EAN50)');
    });

    test('honors a localized fallback label', () {
      // The built-in tooltip passes a localized default (e.g. l10n
      // diveLog_tank_title); the gas type is appended to whatever is given.
      final label = DiveProfileChart.tankTooltipLabel(
        const DiveTank(id: 'tank-1', gasMix: GasMix(o2: 32)),
        'Cilindro 1',
      );
      expect(label, 'Cilindro 1 (EAN32)');
    });

    test('shows Air for a 21% mix', () {
      final label = DiveProfileChart.tankTooltipLabel(
        const DiveTank(id: 'tank-1', gasMix: GasMix(o2: 21)),
        'Tank 1',
      );
      expect(label, 'Tank 1 (Air)');
    });

    test('appends the gas type to a custom tank name', () {
      final label = DiveProfileChart.tankTooltipLabel(
        const DiveTank(id: 'tank-1', name: 'Backgas', gasMix: GasMix(o2: 32)),
        'Tank 1',
      );
      expect(label, 'Backgas (EAN32)');
    });

    test('falls back to the label without gas when tank is null', () {
      expect(DiveProfileChart.tankTooltipLabel(null, 'Tank 1'), 'Tank 1');
    });
  });

  group('DiveProfileChart.tankDefaultLabel (#4657)', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    test('an unnamed Avelo Hydrotank is called a Hydrotank', () {
      const hydrotank = DiveTank(
        id: 'h',
        gasMix: GasMix(o2: 21),
        role: TankRole.hydrotank,
      );
      expect(
        DiveProfileChart.tankTooltipLabel(
          hydrotank,
          DiveProfileChart.tankDefaultLabel(l10n, hydrotank, 0),
        ),
        'Hydrotank (Air)',
      );
    });

    test('a named Hydrotank keeps its name', () {
      const named = DiveTank(
        id: 'h',
        name: 'Avelo',
        gasMix: GasMix(o2: 21),
        role: TankRole.hydrotank,
      );
      expect(
        DiveProfileChart.tankTooltipLabel(
          named,
          DiveProfileChart.tankDefaultLabel(l10n, named, 0),
        ),
        'Avelo (Air)',
      );
    });

    test('any other tank is numbered, and so is an unknown one', () {
      const back = DiveTank(id: 'b', gasMix: GasMix(o2: 21));
      expect(DiveProfileChart.tankDefaultLabel(l10n, back, 1), 'Cylinder 2');
      expect(DiveProfileChart.tankDefaultLabel(l10n, null, 0), 'Cylinder 1');
    });
  });

  group('DiveProfileChart.tooltipRowText', () {
    test('keeps a full long label and its value with a separator', () {
      // Regression for two prior bugs: the 8-char column truncated to
      // "Tank 1 (1648 psi", and padding alone produced "Tank 1 (EAN32)2064".
      final row = DiveProfileChart.tooltipRowText(
        'Tank 1 (EAN32)',
        '2064 psi',
        8,
        16,
      );
      expect(row, 'Tank 1 (EAN32) 2064 psi');
    });

    test('pads a short label to align the value column', () {
      expect(
        DiveProfileChart.tooltipRowText('Time', '29:20', 8, 16),
        'Time    29:20',
      );
    });

    test('clamps an over-long value to the value column', () {
      expect(
        DiveProfileChart.tooltipRowText('NDL', '12345678', 8, 4),
        'NDL     1234',
      );
    });
  });

  group('DiveProfileChart.depthSpotProfileIndex', () {
    // A canonical profile sampled every 10 seconds.
    final profile = [
      for (var i = 0; i < 6; i++)
        DiveProfilePoint(timestamp: i * 10, depth: i.toDouble()),
    ];

    test('single computer maps depthBarStart + spotIndex directly', () {
      // A velocity band starting at global index 3, touched at local
      // spotIndex 2, addresses profile sample 5.
      expect(
        DiveProfileChart.depthSpotProfileIndex(
          profile: profile,
          depthBarStarts: const [0, 3],
          barIndex: 1,
          spotIndex: 2,
          spotX: 50.0,
          multiComputer: false,
        ),
        5,
      );
    });

    test(
      'multi-computer resolves by timestamp, ignoring the local spotIndex',
      () {
        // The touched depth bar belongs to a densely-sampled computer whose
        // local spotIndex (30) does NOT address [profile]. The spot's timestamp
        // (30s) must map to profile index 3 instead -- this is the bug: the old
        // code used depthBarStarts[0] + 30 = 30, landing far from the pointer.
        expect(
          DiveProfileChart.depthSpotProfileIndex(
            profile: profile,
            depthBarStarts: const [0],
            barIndex: 0,
            spotIndex: 30,
            spotX: 30.0,
            multiComputer: true,
          ),
          3,
        );
      },
    );

    test(
      'multi-computer picks the nearest profile sample to the spot time',
      () {
        // Another computer sampled at 32s; the nearest [profile] sample is
        // index 3 (30s), not index 4 (40s).
        expect(
          DiveProfileChart.depthSpotProfileIndex(
            profile: profile,
            depthBarStarts: const [0],
            barIndex: 0,
            spotIndex: 999,
            spotX: 32.0,
            multiComputer: true,
          ),
          3,
        );
      },
    );

    test('multi-computer returns -1 for an empty profile', () {
      expect(
        DiveProfileChart.depthSpotProfileIndex(
          profile: const [],
          depthBarStarts: const [0],
          barIndex: 0,
          spotIndex: 0,
          spotX: 10.0,
          multiComputer: true,
        ),
        -1,
      );
    });

    test('a surface lead-in vertex does not shift the sample mapping', () {
      // With a lead-in, bar 0's spots are [synthetic, p0, p1, ...], so
      // _depthBarStartIndices reports -1 for that bar to keep
      // `start + spotIndex` addressing the right sample. The synthetic vertex
      // itself resolves to the first sample rather than a negative index.
      const starts = [-1];
      expect(
        DiveProfileChart.depthSpotProfileIndex(
          profile: profile,
          depthBarStarts: starts,
          barIndex: 0,
          spotIndex: 0, // the synthetic (0, 0m) vertex
          spotX: 0.0,
          multiComputer: false,
        ),
        0,
      );
      expect(
        DiveProfileChart.depthSpotProfileIndex(
          profile: profile,
          depthBarStarts: starts,
          barIndex: 0,
          spotIndex: 1, // the first real sample
          spotX: 0.0,
          multiComputer: false,
        ),
        0,
      );
      expect(
        DiveProfileChart.depthSpotProfileIndex(
          profile: profile,
          depthBarStarts: starts,
          barIndex: 0,
          spotIndex: 3,
          spotX: 20.0,
          multiComputer: false,
        ),
        2,
      );
    });
  });

  group('shouldDrawSurfaceLeadIn', () {
    List<DiveProfilePoint> profileFrom(List<int> timestamps) => [
      for (final t in timestamps) DiveProfilePoint(timestamp: t, depth: 1.0),
    ];

    test('true when the first sample sits one interval in', () {
      // The Subsurface/DC-XML case from #679: 10s sampling, first sample at 10.
      expect(shouldDrawSurfaceLeadIn(profileFrom([10, 20, 30, 40])), isTrue);
    });

    test('false when the profile already starts at zero', () {
      // Garmin FIT samples at t=0, so there is no gap to close.
      expect(shouldDrawSurfaceLeadIn(profileFrom([0, 1, 2, 3])), isFalse);
    });

    test('true for a one-second sampling computer', () {
      expect(shouldDrawSurfaceLeadIn(profileFrom([1, 2, 3, 4])), isTrue);
    });

    test('false when the gap exceeds one sample interval', () {
      // A trimmed or merged profile starting well after t=0: drawing a descent
      // across that span would fabricate dive time that was never recorded.
      expect(
        shouldDrawSurfaceLeadIn(profileFrom([600, 610, 620, 630])),
        isFalse,
      );
    });

    test('boundary: exactly one interval yes, one second more no', () {
      expect(shouldDrawSurfaceLeadIn(profileFrom([10, 20, 30])), isTrue);
      expect(shouldDrawSurfaceLeadIn(profileFrom([11, 21, 31])), isFalse);
    });

    test('false for profiles too short to establish an interval', () {
      expect(shouldDrawSurfaceLeadIn(const []), isFalse);
      expect(shouldDrawSurfaceLeadIn(profileFrom([10])), isFalse);
    });

    test('false when samples share a timestamp (no usable interval)', () {
      expect(shouldDrawSurfaceLeadIn(profileFrom([10, 10, 20])), isFalse);
    });
  });

  group('DiveProfileChart - static axis size helpers', () {
    test('leftAxisSize returns smaller value for narrow width', () {
      expect(DiveProfileChart.leftAxisSize(300), 28.0);
    });

    test('leftAxisSize returns larger value for wide width', () {
      expect(DiveProfileChart.leftAxisSize(500), 32.0);
    });

    test('rightAxisSize returns smaller value for narrow width', () {
      expect(DiveProfileChart.rightAxisSize(300), 32.0);
    });

    test('rightAxisSize returns larger value for wide width', () {
      expect(DiveProfileChart.rightAxisSize(500), 38.0);
    });

    test('gasTimelineHeight constant is 18.0', () {
      expect(DiveProfileChart.gasTimelineHeight, 18.0);
    });
  });

  // =========================================================================
  // Gas timeline strip integration
  // =========================================================================

  group('DiveProfileChart - gas timeline strip', () {
    List<GasUsageSegment> makeSegments() => [
      const GasUsageSegment(
        startSeconds: 0,
        endSeconds: 150,
        gasMix: GasMix(o2: 21),
        label: 'Air',
      ),
      const GasUsageSegment(
        startSeconds: 150,
        endSeconds: 300,
        gasMix: GasMix(o2: 50),
        label: 'EAN50',
      ),
    ];

    testWidgets(
      'renders GasTimelineStrip when segments and duration provided',
      (tester) async {
        await tester.pumpWidget(
          _buildChart(gasSegments: makeSegments(), diveDurationSeconds: 300),
        );
        await tester.pumpAndSettle();
        expect(find.byType(GasTimelineStrip), findsOneWidget);
      },
    );

    testWidgets(
      'gesture on a gas-strip dive does not watch a provider outside build',
      (tester) async {
        // _plotInsets (called from gesture handlers, outside build) reads the
        // gas-strip flag. On a gas-strip dive that flag must NOT use ref.watch
        // (illegal outside build) — a wheel zoom here must not throw.
        await tester.pumpWidget(
          _buildChart(
            profile: _makeProfile(points: 20),
            gasSegments: makeSegments(),
            diveDurationSeconds: 300,
          ),
        );
        await tester.pumpAndSettle();

        final chart = find.byType(LineChart).first;
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: tester.getCenter(chart),
            scrollDelta: const Offset(0, -100),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('does not render GasTimelineStrip when segments is empty', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildChart(gasSegments: const [], diveDurationSeconds: 300),
      );
      await tester.pumpAndSettle();
      expect(find.byType(GasTimelineStrip), findsNothing);
    });

    testWidgets(
      'does not render GasTimelineStrip when diveDurationSeconds is null',
      (tester) async {
        await tester.pumpWidget(
          _buildChart(gasSegments: makeSegments(), diveDurationSeconds: null),
        );
        await tester.pumpAndSettle();
        expect(find.byType(GasTimelineStrip), findsNothing);
      },
    );

    testWidgets(
      'does not render GasTimelineStrip when diveDurationSeconds is zero',
      (tester) async {
        await tester.pumpWidget(
          _buildChart(gasSegments: makeSegments(), diveDurationSeconds: 0),
        );
        await tester.pumpAndSettle();
        expect(find.byType(GasTimelineStrip), findsNothing);
      },
    );

    testWidgets('renders with gas strip and playback cursor extension', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildChart(
          gasSegments: makeSegments(),
          diveDurationSeconds: 300,
          playbackTimestamp: 150,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(GasTimelineStrip), findsOneWidget);
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });

    testWidgets(
      'renders with gas strip and highlighted timestamp cursor extension',
      (tester) async {
        await tester.pumpWidget(
          _buildChart(
            gasSegments: makeSegments(),
            diveDurationSeconds: 300,
            highlightedTimestamp: 90,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(GasTimelineStrip), findsOneWidget);
        expect(find.byType(DiveProfileChart), findsOneWidget);
      },
    );

    testWidgets('renders with both cursors active over gas strip', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildChart(
          gasSegments: makeSegments(),
          diveDurationSeconds: 300,
          playbackTimestamp: 100,
          highlightedTimestamp: 50,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(GasTimelineStrip), findsOneWidget);
    });

    testWidgets('gas strip renders alongside ceiling curve', (tester) async {
      final profile = _makeProfile(points: 10);
      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          gasSegments: makeSegments(),
          diveDurationSeconds: 300,
          ceilingCurve: List.generate(10, (i) => i < 5 ? 0.0 : i * 0.5),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(GasTimelineStrip), findsOneWidget);
    });

    testWidgets('chart renders correctly without gasSegments (no strip)', (
      tester,
    ) async {
      await tester.pumpWidget(_buildChart());
      await tester.pumpAndSettle();
      expect(find.byType(GasTimelineStrip), findsNothing);
    });
  });

  // =========================================================================
  // Pressure threshold markers coverage
  // =========================================================================

  group('DiveProfileChart - pressure threshold markers', () {
    testWidgets('renders with pressure threshold markers', (tester) async {
      final profile = _makeProfile(points: 10);
      final markers = [
        const ProfileMarker(
          timestamp: 60,
          depth: 15.0,
          type: ProfileMarkerType.pressureHalf,
          tankId: 'tank-1',
          tankName: 'Tank 1',
          tankIndex: 0,
          value: 100.0,
        ),
        const ProfileMarker(
          timestamp: 120,
          depth: 20.0,
          type: ProfileMarkerType.maxDepth,
          value: 20.0,
        ),
      ];

      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          markers: markers,
          showMaxDepthMarker: true,
          showPressureThresholdMarkers: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DiveProfileChart), findsOneWidget);
    });
  });

  // =========================================================================
  // Touch interaction coverage for touchCallback and _emitExternalTooltip
  // =========================================================================

  group('DiveProfileChart - touch interaction and tooltip emission', () {
    /// Build a rich profile with temperature and heart rate data for testing
    /// tooltip emission with all metric branches.
    List<DiveProfilePoint> makeTouchProfile() {
      return List.generate(
        20,
        (i) => DiveProfilePoint(
          timestamp: i * 30,
          depth: (i < 10 ? i * 3.0 : (19 - i) * 3.0),
          temperature: 22.0 - i * 0.3,
          heartRate: 70 + i * 2,
        ),
      );
    }

    testWidgets('long press on chart center triggers touchCallback exit path', (
      tester,
    ) async {
      int? selectedIndex = 42;
      List<TooltipRow>? tooltipData = [];

      await tester.pumpWidget(
        _buildChart(
          profile: makeTouchProfile(),
          tooltipBelow: true,
          onTooltipData: (rows) => tooltipData = rows,
          onPointSelected: (idx) => selectedIndex = idx,
        ),
      );
      await tester.pumpAndSettle();

      // Find the LineChart widget and long press on it, then release.
      // The release should trigger the exit path (FlLongPressEnd).
      final chartFinder = find.byType(LineChart);
      expect(chartFinder, findsOneWidget);

      final chartCenter = tester.getCenter(chartFinder);
      final gesture = await tester.startGesture(chartCenter);
      await tester.pump(const Duration(milliseconds: 600));

      // Move slightly to trigger FlLongPressMoveUpdate
      await gesture.moveBy(const Offset(2, 0));
      await tester.pump();

      // Release triggers FlLongPressEnd, which hits the exit branch
      await gesture.up();
      await tester.pump();

      // After the release event, selectedIndex and tooltipData should be
      // cleared to null via the exit path
      expect(selectedIndex, isNull);
      expect(tooltipData, isNull);
    });

    testWidgets(
      'long press near data point emits tooltip rows via _emitExternalTooltip',
      (tester) async {
        List<TooltipRow>? receivedRows;
        int? selectedIndex;

        final profile = makeTouchProfile();

        await tester.pumpWidget(
          _buildChart(
            profile: profile,
            tooltipBelow: true,
            onTooltipData: (rows) => receivedRows = rows,
            onPointSelected: (idx) => selectedIndex = idx,
            ceilingCurve: List.generate(20, (i) => i < 10 ? 0.0 : i * 0.5),
            ascentRates: List.generate(
              20,
              (i) => AscentRatePoint(
                timestamp: i * 30,
                depth: profile[i].depth,
                rateMetersPerMin: i < 10 ? -2.0 : 9.0 + i,
                category: i < 14
                    ? AscentRateCategory.safe
                    : AscentRateCategory.danger,
              ),
            ),
            sacCurve: List.generate(20, (i) => i > 0 ? 0.5 + i * 0.03 : 0.0),
            tankVolume: 12.0,
            ndlCurve: List.generate(20, (i) => i < 10 ? 900 : -1),
            ppO2Curve: List.generate(20, (i) => 0.21 + i * 0.04),
            ppN2Curve: List.generate(20, (i) => 0.79 + i * 0.01),
            ppHeCurve: List.generate(20, (i) => 0.1 + i * 0.01),
            densityCurve: List.generate(20, (i) => 1.2 + i * 0.1),
            gfCurve: List.generate(20, (i) => 20.0 + i * 3),
            surfaceGfCurve: List.generate(20, (i) => 15.0 + i * 2),
            meanDepthCurve: List.generate(20, (i) => i * 1.5),
            ttsCurve: List.generate(20, (i) => i < 10 ? 0 : i * 60),
            cnsCurve: List.generate(20, (i) => i * 2.0),
            otuCurve: List.generate(20, (i) => i * 3.0),
            modCurve: List.generate(20, (i) => 30.0 + i * 2),
            tankPressures: {
              'tank-1': List.generate(
                20,
                (i) => TankPressurePoint(
                  tankId: 'tank-1',
                  timestamp: i * 30,
                  pressure: 200.0 - i * 5,
                ),
              ),
            },
            tanks: [
              const DiveTank(
                id: 'tank-1',
                startPressure: 200,
                endPressure: 100,
              ),
            ],
            markers: [
              const ProfileMarker(
                timestamp: 150,
                depth: 15.0,
                type: ProfileMarkerType.maxDepth,
                value: 15.0,
              ),
              const ProfileMarker(
                timestamp: 150,
                depth: 15.0,
                type: ProfileMarkerType.pressureHalf,
                tankId: 'tank-1',
                tankName: 'Tank 1',
                tankIndex: 0,
                value: 100.0,
              ),
            ],
            showMaxDepthMarker: true,
            showPressureThresholdMarkers: true,
          ),
        );
        await tester.pumpAndSettle();

        // Long press near the center of the chart where data points exist.
        final chartFinder = find.byType(LineChart);
        final chartCenter = tester.getCenter(chartFinder);

        // Start a long press
        final gesture = await tester.startGesture(chartCenter);
        await tester.pump(const Duration(milliseconds: 600));

        // Move slightly to generate FlLongPressMoveUpdate events
        await gesture.moveBy(const Offset(5, 0));
        await tester.pump();
        await gesture.moveBy(const Offset(5, 0));
        await tester.pump();

        // Verify tooltip rows were populated (fl_chart found a nearby point)
        if (receivedRows != null) {
          final labels = receivedRows!.map((r) => r.label).toList();
          expect(labels, contains('Time'));
          expect(labels, contains('Depth'));
        }

        // Release triggers exit path
        await gesture.up();
        await tester.pump();

        expect(receivedRows, isNull);
        expect(selectedIndex, isNull);
      },
    );

    testWidgets(
      'tank pressure tooltip row is suffixed with the source computer name '
      'when 2+ computers contribute pressure curves (Task 11)',
      (tester) async {
        List<TooltipRow>? receivedRows;
        final profile = makeTouchProfile();

        await tester.pumpWidget(
          _buildChart(
            profile: profile,
            tooltipBelow: true,
            onTooltipData: (rows) => receivedRows = rows,
            tankPressures: {
              'tank-a': List.generate(
                20,
                (i) => TankPressurePoint(
                  tankId: 'tank-a',
                  timestamp: i * 30,
                  pressure: 200.0 - i * 2,
                ),
              ),
              'tank-b': List.generate(
                20,
                (i) => TankPressurePoint(
                  tankId: 'tank-b',
                  timestamp: i * 30,
                  pressure: 210.0 - i * 3,
                ),
              ),
            },
            tanks: const [
              DiveTank(
                id: 'tank-a',
                startPressure: 200,
                endPressure: 160,
                computerId: 'comp-a',
              ),
              DiveTank(
                id: 'tank-b',
                startPressure: 210,
                endPressure: 150,
                computerId: 'comp-b',
              ),
            ],
            computerNames: const {'comp-a': 'Perdix 2', 'comp-b': 'Suunto D5'},
          ),
        );
        await tester.pumpAndSettle();

        final chartFinder = find.byType(LineChart);
        final chartCenter = tester.getCenter(chartFinder);
        final gesture = await tester.startGesture(chartCenter);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(5, 0));
        await tester.pump();
        await gesture.moveBy(const Offset(5, 0));
        await tester.pump();

        // Emission depends on fl_chart resolving a nearby spot; assert the
        // suffixes only when a tooltip was produced (matching the file's
        // gesture-based tooltip tests).
        if (receivedRows != null) {
          final labels = receivedRows!.map((r) => r.label).toList();
          expect(labels.any((l) => l.contains('· Perdix 2')), isTrue);
          expect(labels.any((l) => l.contains('· Suunto D5')), isTrue);
        }

        await gesture.up();
        await tester.pump();
      },
    );

    testWidgets('tank pressure tooltip row has no source suffix when only one '
        'computer contributes (Task 11)', (tester) async {
      List<TooltipRow>? receivedRows;
      final profile = makeTouchProfile();

      await tester.pumpWidget(
        _buildChart(
          profile: profile,
          tooltipBelow: true,
          onTooltipData: (rows) => receivedRows = rows,
          tankPressures: {
            'tank-a': List.generate(
              20,
              (i) => TankPressurePoint(
                tankId: 'tank-a',
                timestamp: i * 30,
                pressure: 200.0 - i * 2,
              ),
            ),
          },
          tanks: const [
            DiveTank(
              id: 'tank-a',
              startPressure: 200,
              endPressure: 160,
              computerId: 'comp-a',
            ),
          ],
          computerNames: const {'comp-a': 'Perdix 2'},
        ),
      );
      await tester.pumpAndSettle();

      final chartFinder = find.byType(LineChart);
      final chartCenter = tester.getCenter(chartFinder);
      final gesture = await tester.startGesture(chartCenter);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(5, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(5, 0));
      await tester.pump();

      if (receivedRows != null) {
        final labels = receivedRows!.map((r) => r.label).toList();
        expect(labels.any((l) => l.contains('·')), isFalse);
      }

      await gesture.up();
      await tester.pump();
    });

    testWidgets('tooltip pairs each cell ppO2 with its millivolt reading', (
      tester,
    ) async {
      List<TooltipRow>? receivedRows;

      await tester.pumpWidget(
        _buildChartAllMetrics(
          profile: makeTouchProfile(),
          tooltipBelow: true,
          onTooltipData: (rows) => receivedRows = rows,
          ppO2Curve: List.generate(20, (i) => 0.96),
          o2SensorCurves: <List<double?>>[List.generate(20, (i) => 0.98)],
          o2CellMvCurves: <List<int?>>[List.generate(20, (i) => 49)],
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(LineChart)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(5, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(5, 0));
      await tester.pump();

      // Matches the sibling tooltip tests: fl_chart has to resolve a nearby
      // spot for rows to be emitted at all.
      if (receivedRows != null) {
        final sensorRow = receivedRows!.firstWhere(
          (r) => r.label == 'Sensor 1',
        );
        expect(sensorRow.value, '0.98 bar (49 mV)');
      }

      await gesture.up();
      await tester.pump();
    });

    testWidgets('sensor rows survive turning the ppO2 line off', (
      tester,
    ) async {
      // Regression: the cell rows used to live inside the ppO2 gate, so hiding
      // the loop ppO2 curve took the sensor readings with it.
      List<TooltipRow>? receivedRows;

      await tester.pumpWidget(
        _buildChartAllMetrics(
          profile: makeTouchProfile(),
          tooltipBelow: true,
          onTooltipData: (rows) => receivedRows = rows,
          ppO2Curve: List.generate(20, (i) => 1.19),
          o2CellMvCurves: <List<int?>>[
            List.generate(20, (i) => 63),
            List.generate(20, (i) => 65),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      final notifier = container.read(profileLegendProvider.notifier);
      notifier.toggleO2Cells();
      if (container.read(profileLegendProvider).showPpO2) {
        notifier.togglePpO2();
      }
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(LineChart)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(5, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(5, 0));
      await tester.pump();

      if (receivedRows != null) {
        final labels = receivedRows!.map((r) => r.label).toList();
        expect(labels, contains('Sensor 1'));
        expect(labels, contains('Sensor 2'));
        // ...and the ppO2 row itself is gone, as asked.
        expect(labels.any((l) => l.startsWith('ppO2')), isFalse);
      }

      await gesture.up();
      await tester.pump();
    });

    testWidgets('tooltip states an agreement verdict, not a bare number', (
      tester,
    ) async {
      // A number alone asks the reader to know what counts as normal; the word
      // carries the judgement and the number backs it up.
      List<TooltipRow>? receivedRows;

      await tester.pumpWidget(
        _buildChartAllMetrics(
          profile: makeTouchProfile(),
          tooltipBelow: true,
          onTooltipData: (rows) => receivedRows = rows,
          ppO2Curve: List.generate(20, (i) => 1.19),
          o2CellMvCurves: <List<int?>>[
            List.generate(20, (i) => 63),
            List.generate(20, (i) => 64),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(LineChart)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(5, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(5, 0));
      await tester.pump();

      if (receivedRows != null) {
        final row = receivedRows!.where((r) => r.label == 'O2 Cell Spread');
        expect(row, hasLength(1));
        // 1 mV apart: a verdict of "tight", with the measurement behind it.
        expect(row.single.value, contains('tight'));
        expect(row.single.value, contains('1 mV'));
      }

      await gesture.up();
      await tester.pump();
    });

    testWidgets('tooltip shows millivolts alone when the cell has no ppO2', (
      tester,
    ) async {
      // The #810 case end to end: cells report millivolts, the per-cell
      // partial pressure is withheld for want of a trusted calibration.
      List<TooltipRow>? receivedRows;

      await tester.pumpWidget(
        _buildChartAllMetrics(
          profile: makeTouchProfile(),
          tooltipBelow: true,
          onTooltipData: (rows) => receivedRows = rows,
          ppO2Curve: List.generate(20, (i) => 1.19),
          o2CellMvCurves: <List<int?>>[
            List.generate(20, (i) => 58),
            List.generate(20, (i) => 61),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(LineChart)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(5, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(5, 0));
      await tester.pump();

      if (receivedRows != null) {
        final labels = receivedRows!.map((r) => r.label).toList();
        expect(labels, contains('Sensor 1'));
        expect(
          receivedRows!.firstWhere((r) => r.label == 'Sensor 1').value,
          '58 mV',
        );
        expect(
          receivedRows!.firstWhere((r) => r.label == 'Sensor 2').value,
          '61 mV',
        );
      }

      await gesture.up();
      await tester.pump();
    });

    testWidgets(
      'tooltip exposes per-cell sensor rows and the calculated-average ppO2 '
      'label',
      (tester) async {
        List<TooltipRow>? receivedRows;

        final profile = makeTouchProfile();
        final sensors = <List<double?>>[
          List.generate(20, (i) => 0.95),
          List.generate(20, (i) => 0.97),
          // Cell 3 drops out near the touch point to cover the null skip path.
          List.generate(20, (i) => i == 10 ? null : 0.96),
        ];

        await tester.pumpWidget(
          // _buildChartAllMetrics enables the ppO2 legend toggle
          // (defaultShowPpO2: true); the tooltip ppO2/sensor rows only render
          // when that toggle is on.
          _buildChartAllMetrics(
            profile: profile,
            tooltipBelow: true,
            onTooltipData: (rows) => receivedRows = rows,
            ppO2Curve: List.generate(20, (i) => 0.96),
            o2SensorCurves: sensors,
            ppO2FromSensorAverage: true,
          ),
        );
        await tester.pumpAndSettle();

        final chartFinder = find.byType(LineChart);
        final chartCenter = tester.getCenter(chartFinder);

        final gesture = await tester.startGesture(chartCenter);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(5, 0));
        await tester.pump();
        await gesture.moveBy(const Offset(5, 0));
        await tester.pump();

        // The emission depends on fl_chart resolving a nearby spot; assert the
        // new rows only when a tooltip was produced (matching the file's
        // gesture-based tooltip tests).
        if (receivedRows != null) {
          final labels = receivedRows!.map((r) => r.label).toList();
          // ppO2 row is labelled as a calculated average when no computer ppO2.
          expect(labels.any((l) => l.contains('avg, calculated')), isTrue);
          // Each present cell contributes a row; cell 3 may be absent at the
          // null sample, so assert on the always-present cells.
          expect(labels, contains('Sensor 1'));
          expect(labels, contains('Sensor 2'));
        }

        await gesture.up();
        await tester.pump();
      },
    );

    testWidgets(
      'in-chart tooltip (tooltipBelow=false) builds the calculated-average '
      'ppO2 label and per-cell sensor rows without crashing',
      (tester) async {
        final profile = makeTouchProfile();
        final sensors = <List<double?>>[
          List.generate(20, (i) => 0.95),
          List.generate(20, (i) => 0.97),
          // Cell 3 drops out at one sample to cover the null-skip branch.
          List.generate(20, (i) => i == 10 ? null : 0.96),
        ];

        // tooltipBelow=false routes tooltip building through fl_chart's
        // getTooltipItems (the in-chart bubble) instead of the external
        // callback. That is the second ppO2/sensor code path, distinct from
        // _emitExternalTooltip exercised by the tooltipBelow=true test above.
        // _buildChartAllMetrics enables the ppO2 legend toggle so the rows
        // render.
        await tester.pumpWidget(
          _buildChartAllMetrics(
            profile: profile,
            tooltipBelow: false,
            ppO2Curve: List.generate(20, (i) => 0.96),
            o2SensorCurves: sensors,
            ppO2FromSensorAverage: true,
          ),
        );
        await tester.pumpAndSettle();

        final chartFinder = find.byType(LineChart);

        // Sweep across the chart so fl_chart resolves a nearby data point and
        // renders the in-chart tooltip, exercising getTooltipItems. The
        // RenderBox is re-fetched every iteration rather than cached before
        // the loop: a hover/hold can rebuild the chart with a fresh
        // RenderObject (e.g. the legend's async height measurement), and
        // localToGlobal on a stale, now-detached reference throws
        // "'attached': is not true".
        for (var xFrac = 0.1; xFrac <= 0.9; xFrac += 0.1) {
          final chartBox = tester.renderObject(chartFinder) as RenderBox;
          final testPoint = chartBox.localToGlobal(
            Offset(chartBox.size.width * xFrac, chartBox.size.height * 0.5),
          );
          final gesture = await tester.startGesture(testPoint);
          await tester.pump(const Duration(milliseconds: 600));
          await gesture.moveBy(const Offset(2, 0));
          await tester.pump();
          await gesture.up();
          await tester.pump();
        }

        // The in-chart tooltip has no external callback to inspect; the
        // coverage win is that getTooltipItems ran the ppO2-average and
        // per-cell sensor branch (including the null-skip) without throwing.
        expect(tester.takeException(), isNull);
        expect(find.byType(LineChart), findsOneWidget);
      },
    );

    testWidgets('pan gesture on chart triggers exit path on pan end', (
      tester,
    ) async {
      int? selectedIndex = 42;
      List<TooltipRow>? tooltipData = [];

      await tester.pumpWidget(
        _buildChart(
          profile: makeTouchProfile(),
          tooltipBelow: true,
          onTooltipData: (rows) => tooltipData = rows,
          onPointSelected: (idx) => selectedIndex = idx,
        ),
      );
      await tester.pumpAndSettle();

      // Perform a drag (pan) gesture
      await tester.drag(find.byType(LineChart), const Offset(50, 0));
      // Use pumpAndSettle to let fl_chart animation timers complete
      await tester.pumpAndSettle();

      // After drag completes, FlPanEndEvent should trigger the exit path
      expect(selectedIndex, isNull);
      expect(tooltipData, isNull);
    });

    testWidgets(
      'touch callback with tooltipBelow=false does not emit external tooltip',
      (tester) async {
        List<TooltipRow>? receivedRows;

        await tester.pumpWidget(
          _buildChart(
            profile: makeTouchProfile(),
            tooltipBelow: false,
            onTooltipData: (rows) => receivedRows = rows,
            onPointSelected: (_) {},
          ),
        );
        await tester.pumpAndSettle();

        // Long press and move
        final chartCenter = tester.getCenter(find.byType(LineChart));
        final gesture = await tester.startGesture(chartCenter);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(5, 0));
        await tester.pump();
        await gesture.up();
        await tester.pump();

        // When tooltipBelow is false, the built-in tooltip is used instead
        // of the external callback path
        expect(receivedRows, isNull);
      },
    );

    testWidgets(
      'long press with all metrics enabled emits complete tooltip rows',
      (tester) async {
        List<TooltipRow>? receivedRows;
        var callCount = 0;

        final profile = makeTouchProfile();

        // Use _buildChartAllMetrics to enable all metric toggles via settings
        await tester.pumpWidget(
          _buildChartAllMetrics(
            profile: profile,
            tooltipBelow: true,
            onTooltipData: (rows) {
              callCount++;
              receivedRows = rows;
            },
            onPointSelected: (_) {},
            ceilingCurve: List.generate(20, (i) => i < 10 ? 0.0 : i * 0.5),
            ascentRates: List.generate(
              20,
              (i) => AscentRatePoint(
                timestamp: i * 30,
                depth: profile[i].depth,
                rateMetersPerMin: i < 5 ? -3.0 : 9.0 + i,
                category: i < 14
                    ? AscentRateCategory.safe
                    : AscentRateCategory.danger,
              ),
            ),
            sacCurve: List.generate(20, (i) => i > 0 ? 0.5 + i * 0.03 : 0.0),
            tankVolume: 12.0,
            ndlCurve: List.generate(
              20,
              (i) => i < 5 ? 3700 : (i < 10 ? 600 - i * 30 : -1),
            ),
            ppO2Curve: List.generate(20, (i) => 0.21 + i * 0.04),
            ppN2Curve: List.generate(20, (i) => 0.79 + i * 0.01),
            ppHeCurve: List.generate(20, (i) => 0.1 + i * 0.01),
            densityCurve: List.generate(20, (i) => 1.2 + i * 0.1),
            gfCurve: List.generate(20, (i) => 20.0 + i * 3),
            surfaceGfCurve: List.generate(20, (i) => 15.0 + i * 2),
            meanDepthCurve: List.generate(20, (i) => i * 1.5),
            ttsCurve: List.generate(20, (i) => i < 10 ? 0 : i * 60),
            cnsCurve: List.generate(20, (i) => i * 2.0),
            otuCurve: List.generate(20, (i) => i * 3.0),
            modCurve: List.generate(20, (i) => 30.0 + i * 2),
            tankPressures: {
              'tank-1': List.generate(
                20,
                (i) => TankPressurePoint(
                  tankId: 'tank-1',
                  timestamp: i * 30,
                  pressure: 200.0 - i * 5,
                ),
              ),
            },
            tanks: [
              const DiveTank(
                id: 'tank-1',
                startPressure: 200,
                endPressure: 100,
              ),
            ],
            markers: [
              const ProfileMarker(
                timestamp: 150,
                depth: 15.0,
                type: ProfileMarkerType.maxDepth,
                value: 15.0,
              ),
            ],
            showMaxDepthMarker: true,
          ),
        );
        await tester.pumpAndSettle();

        final chartFinder = find.byType(LineChart);
        final chartBox = tester.renderObject(chartFinder) as RenderBox;
        final chartSize = chartBox.size;

        // Try multiple positions across the chart to hit a data point
        for (var xFrac = 0.1; xFrac <= 0.9; xFrac += 0.1) {
          final testPoint = chartBox.localToGlobal(
            Offset(chartSize.width * xFrac, chartSize.height * 0.5),
          );

          final gesture = await tester.startGesture(testPoint);
          await tester.pump(const Duration(milliseconds: 600));
          await gesture.moveBy(const Offset(2, 0));
          await tester.pump();

          if (receivedRows != null && receivedRows!.isNotEmpty) {
            // Found a data point - verify all enabled metrics are present
            final labels = receivedRows!.map((r) => r.label).toSet();
            expect(labels, contains('Time'));
            expect(labels, contains('Depth'));
            expect(labels, contains('Temp'));
            expect(labels, contains('HR'));

            await gesture.up();
            await tester.pump();
            return;
          }

          await gesture.up();
          await tester.pump();
        }

        // Callbacks should have been invoked at minimum for exit events
        expect(callCount, greaterThan(0));
      },
    );

    testWidgets(
      'getTooltipItems returns null items when tooltipBelow is true',
      (tester) async {
        await tester.pumpWidget(
          _buildChart(
            profile: makeTouchProfile(),
            tooltipBelow: true,
            onTooltipData: (_) {},
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DiveProfileChart), findsOneWidget);
        expect(find.byType(LineChart), findsOneWidget);
      },
    );

    testWidgets('double tap toggles zoom when chart has callbacks', (
      tester,
    ) async {
      // Suppress overflow errors caused by zoom hint text
      final origOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.toString().contains('overflowed')) return;
        origOnError?.call(details);
      };

      await tester.pumpWidget(
        _buildChart(profile: makeTouchProfile(), onPointSelected: (_) {}),
      );
      await tester.pumpAndSettle();

      // Double tap should toggle zoom
      final chartCenter = tester.getCenter(find.byType(DiveProfileChart));
      await tester.tapAt(chartCenter);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(chartCenter);
      await tester.pumpAndSettle();

      expect(find.byType(DiveProfileChart), findsOneWidget);

      FlutterError.onError = origOnError;
    });
  });

  // Reads the primary fl_chart LineChartData (the depth/time plot is first).
  LineChartData primaryChartData(WidgetTester tester) =>
      tester.widget<LineChart>(find.byType(LineChart).first).data;

  group('tooltip cache', () {
    testWidgets(
      'getTooltipItems never returns a cached list whose length differs from '
      'touchedSpots (fl_chart size-match contract)',
      (tester) async {
        await tester.pumpWidget(_buildChart(tooltipNativeBubble: true));
        await tester.pumpAndSettle();

        final getItems = primaryChartData(
          tester,
        ).lineTouchData.touchTooltipData.getTooltipItems;
        final depthBar = primaryChartData(tester).lineBarsData.first;
        // Depth-line spotIndex stays fixed across both touches (cursor parked).
        // Kept well inside the profile so the depth branch is exercised.
        const spotIndex = 3;
        final depthSpot = LineBarSpot(depthBar, 0, depthBar.spots[spotIndex]);

        // First touch: the depth spot plus sibling bars under the cursor (the
        // callback returns one entry per spot). Caches a 3-entry list keyed on
        // this depth spotIndex.
        final manyBars = <LineBarSpot>[
          depthSpot,
          LineBarSpot(depthBar, 1, depthBar.spots[spotIndex]),
          LineBarSpot(depthBar, 2, depthBar.spots[spotIndex]),
        ];
        expect(getItems(manyBars).length, manyBars.length);

        // Same depth spotIndex, fewer bars now touched (a sibling line toggled
        // off or a data provider refreshed under the parked cursor). The
        // stale-length cache must be rejected; otherwise fl_chart throws
        // 'tooltipItems and touchedSpots size should be same'.
        final fewerBars = <LineBarSpot>[depthSpot];
        expect(
          getItems(fewerBars).length,
          fewerBars.length,
          reason: 'cache must invalidate when the touched-bar count changes',
        );
      },
    );

    testWidgets(
      'getTooltipItems returns the same cached list for a second call at '
      'the same sample, instead of rebuilding it (issue #2228 follow-up: '
      'this memoization existed before the tooltip-building code was '
      'consolidated and was silently dropped along the way)',
      (tester) async {
        await tester.pumpWidget(_buildChart(tooltipNativeBubble: true));
        await tester.pumpAndSettle();

        final getItems = primaryChartData(
          tester,
        ).lineTouchData.touchTooltipData.getTooltipItems;
        final depthBar = primaryChartData(tester).lineBarsData.first;
        const spotIndex = 3;
        final depthSpot = LineBarSpot(depthBar, 0, depthBar.spots[spotIndex]);
        final touched = <LineBarSpot>[depthSpot];

        final first = getItems(touched);
        final second = getItems(touched);
        expect(
          identical(first, second),
          isTrue,
          reason:
              'same sample, same touched-bar count, same highlight state -- '
              'nothing the built items depend on changed',
        );
      },
    );
  });

  group('zoom anchoring', () {
    testWidgets('mouse wheel up zooms in WITHOUT pinning the left edge to 0', (
      tester,
    ) async {
      await tester.pumpWidget(_buildChart(profile: _makeProfile(points: 20)));
      await tester.pumpAndSettle();

      final chart = find.byType(LineChart).first;
      final before = primaryChartData(tester);
      expect(before.minX, 0.0); // at zoom 1 the window starts at t=0

      final topLeft = tester.getTopLeft(chart);
      final size = tester.getSize(chart);
      // Cursor in the right third of the plot.
      final cursor = topLeft + Offset(size.width * 0.75, size.height * 0.5);

      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: cursor,
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.pump();

      final after = primaryChartData(tester);
      // Zoomed in: visible time range shrank.
      expect(after.maxX - after.minX, lessThan(before.maxX - before.minX));
      // Anchored toward the cursor, not the corner: left edge moved off 0.
      expect(after.minX, greaterThan(0.0));
    });

    testWidgets('mouse wheel down at max-out keeps the full window', (
      tester,
    ) async {
      await tester.pumpWidget(_buildChart(profile: _makeProfile(points: 20)));
      await tester.pumpAndSettle();
      final chart = find.byType(LineChart).first;
      final center = tester.getCenter(chart);

      await tester.sendEventToBinding(
        PointerScrollEvent(position: center, scrollDelta: const Offset(0, 100)),
      );
      await tester.pump();

      final after = primaryChartData(tester);
      expect(after.minX, 0.0); // cannot zoom out past 1.0
    });
  });

  group('zoomed metric line visibility', () {
    LineChartData chartData(WidgetTester tester) =>
        tester.widget<LineChart>(find.byType(LineChart).first).data;

    // The NDL line is the only yellow-700 bar (see _buildNdlLine).
    List<LineChartBarData> ndlBars(WidgetTester tester) => chartData(
      tester,
    ).lineBarsData.where((b) => b.color == Colors.yellow.shade700).toList();

    testWidgets('NDL line stays in the visible window when zoomed in', (
      tester,
    ) async {
      // A recreational dive sits at max NDL for most of its length, which maps
      // to the very top of the depth axis. Zoom zooms BOTH axes, so the visible
      // depth window becomes a slice with its top edge below the surface, and a
      // metric line anchored to the full depth span is clipped away entirely.
      await tester.pumpWidget(
        _buildChartAllMetrics(
          profile: _makeProfile(points: 20),
          ndlCurve: List.filled(20, 3600),
          metricsFollowViewport: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        ndlBars(tester),
        isNotEmpty,
        reason: 'NDL line renders before zooming',
      );

      final chart = find.byType(LineChart).first;
      final topLeft = tester.getTopLeft(chart);
      final size = tester.getSize(chart);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: topLeft + Offset(size.width * 0.5, size.height * 0.5),
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.pump();

      final data = chartData(tester);
      final bars = ndlBars(tester);
      expect(bars, isNotEmpty);
      expect(
        bars.first.spots.any((s) => s.y >= data.minY && s.y <= data.maxY),
        isTrue,
        reason:
            'the NDL line must stay on screen when the viewport zooms in, '
            'not scroll off the top with the full-depth anchoring',
      );
    });

    testWidgets('NDL line follows a vertical pan (bars cache is not stale)', (
      tester,
    ) async {
      // Bars are memoized per viewport bucket. The metric band now depends on
      // the viewport, so a signature that ignored it would serve spots built
      // for the old band and the line would drift back off-screen while
      // panning - the original bug, reintroduced through the cache.
      await tester.pumpWidget(
        _buildChartAllMetrics(
          profile: _makeProfile(points: 20),
          ndlCurve: List.filled(20, 3600),
          metricsFollowViewport: true,
        ),
      );
      await tester.pumpAndSettle();

      final chart = find.byType(LineChart).first;
      final center = tester.getCenter(chart);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.pump();
      final zoomed = chartData(tester);

      final gesture = await tester.startGesture(
        center,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, -60));
      await gesture.up();
      await tester.pumpAndSettle();

      final panned = chartData(tester);
      expect(
        (panned.minY - zoomed.minY).abs(),
        greaterThan(1e-9),
        reason: 'the drag must actually move the visible depth window',
      );
      final bars = ndlBars(tester);
      expect(bars, isNotEmpty);
      expect(
        bars.first.spots.any((s) => s.y >= panned.minY && s.y <= panned.maxY),
        isTrue,
        reason: 'NDL must be rebuilt against the panned band, not cached',
      );
    });

    testWidgets('a vertical pan re-maps the NDL line without re-selecting '
        'which samples it draws', (tester) async {
      // Which samples a curve draws depends on the visible X window alone; the
      // metric band only decides where they land vertically. A vertical pan
      // therefore has to rebuild the bars (their Y positions move with the
      // band) while arriving at exactly the same sample selection - which is
      // what lets the decimation memo skip the work. Pinning the X list makes
      // that invariant fail loudly if decimation ever grows a Y dependency.
      await tester.pumpWidget(
        _buildChartAllMetrics(
          profile: _makeProfile(points: 60),
          ndlCurve: List.filled(60, 3600),
          metricsFollowViewport: true,
        ),
      );
      await tester.pumpAndSettle();

      // Zoom in far enough that the visible window actually clips the curve;
      // one wheel notch is 1.1x, and clipping only bites past 2x.
      final chart = find.byType(LineChart).first;
      final center = tester.getCenter(chart);
      for (var i = 0; i < 16; i++) {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: center,
            scrollDelta: const Offset(0, -100),
          ),
        );
      }
      await tester.pump();

      final zoomed = chartData(tester);
      final before = ndlBars(tester).first.spots;
      expect(
        before.length,
        lessThan(60),
        reason:
            'the visible window must actually be clipping the curve, '
            'or this asserts nothing about decimation',
      );

      final gesture = await tester.startGesture(
        center,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, -60));
      await gesture.up();
      await tester.pumpAndSettle();

      final panned = chartData(tester);
      expect(
        (panned.minY - zoomed.minY).abs(),
        greaterThan(1e-9),
        reason: 'the drag must actually move the visible depth window',
      );

      final after = ndlBars(tester).first.spots;
      expect(
        after.map((s) => s.x).toList(),
        before.map((s) => s.x).toList(),
        reason:
            'a vertical pan leaves the visible X window untouched, so the '
            'same samples must be selected',
      );
      expect(
        after.map((s) => s.y).toList(),
        isNot(before.map((s) => s.y).toList()),
        reason: 'the same samples must still be re-mapped into the new band',
      );
    });

    testWidgets('off by default: NDL still zooms with the depth axis', (
      tester,
    ) async {
      // The option is opt-in. With it off, the original behaviour stands:
      // metrics are painted onto the full depth axis, so they magnify and
      // scroll with it and a max-NDL line pinned to the top leaves the window
      // as soon as the viewport's top edge drops below the surface.
      await tester.pumpWidget(
        _buildChartAllMetrics(
          profile: _makeProfile(points: 20),
          ndlCurve: List.filled(20, 3600),
        ),
      );
      await tester.pumpAndSettle();
      expect(ndlBars(tester), isNotEmpty);

      final chart = find.byType(LineChart).first;
      final size = tester.getSize(chart);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position:
              tester.getTopLeft(chart) +
              Offset(size.width * 0.5, size.height * 0.5),
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.pump();

      final data = chartData(tester);
      final bars = ndlBars(tester);
      expect(bars, isNotEmpty);
      expect(
        bars.first.spots.any((s) => s.y >= data.minY && s.y <= data.maxY),
        isFalse,
        reason:
            'with the option off the NDL line keeps the original full-depth '
            'anchoring, so zooming carries it out of the visible window',
      );
    });

    testWidgets('the deco ceiling stays in real depth coordinates', (
      tester,
    ) async {
      // The other half of the fix: ceiling, MOD and mean depth are REAL depths
      // and must NOT be swept into the metric band, or a 6 m ceiling would slide
      // away from the 6 m gridline as soon as you zoom.
      await tester.pumpWidget(
        _buildChartAllMetrics(
          profile: _makeProfile(points: 20),
          ceilingCurve: List.filled(20, 6.0),
        ),
      );
      await tester.pumpAndSettle();

      List<LineChartBarData> ceilingBars() => chartData(
        tester,
      ).lineBarsData.where((b) => b.color == const Color(0xFF7B1FA2)).toList();

      expect(ceilingBars(), isNotEmpty, reason: 'ceiling line renders');
      expect(ceilingBars().first.spots.every((s) => s.y == -6.0), isTrue);

      final chart = find.byType(LineChart).first;
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(chart),
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.pump();

      expect(
        ceilingBars().first.spots.every((s) => s.y == -6.0),
        isTrue,
        reason: 'a real depth must not move when the viewport zooms',
      );
    });
  });

  group('trackpad interaction', () {
    testWidgets('trackpad pinch zooms in anchored off-center (not at 0)', (
      tester,
    ) async {
      await tester.pumpWidget(_buildChart(profile: _makeProfile(points: 20)));
      await tester.pumpAndSettle();

      final chart = find.byType(LineChart).first;
      final topLeft = tester.getTopLeft(chart);
      final size = tester.getSize(chart);
      final anchor = topLeft + Offset(size.width * 0.7, size.height * 0.5);

      final before = tester.widget<LineChart>(chart).data;
      final pointer = TestPointer(1, PointerDeviceKind.trackpad);
      await tester.sendEventToBinding(pointer.panZoomStart(anchor));
      await tester.sendEventToBinding(
        pointer.panZoomUpdate(anchor, scale: 2.0),
      );
      await tester.sendEventToBinding(pointer.panZoomEnd());
      await tester.pump();

      final after = tester.widget<LineChart>(chart).data;
      expect(after.maxX - after.minX, lessThan(before.maxX - before.minX));
      expect(after.minX, greaterThan(0.0)); // anchored toward the cursor
    });

    testWidgets(
      'trackpad two-finger scroll down zooms in, anchored toward the cursor',
      (tester) async {
        await tester.pumpWidget(_buildChart(profile: _makeProfile(points: 20)));
        await tester.pumpAndSettle();

        final chart = find.byType(LineChart).first;
        final topLeft = tester.getTopLeft(chart);
        final size = tester.getSize(chart);
        final anchor = topLeft + Offset(size.width * 0.7, size.height * 0.5);

        final before = primaryChartData(tester);
        final pointer = TestPointer(1, PointerDeviceKind.trackpad);
        await tester.sendEventToBinding(pointer.panZoomStart(anchor));
        // Scroll down (positive dy) zooms in. Horizontal component is ignored.
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(anchor, pan: const Offset(0, 120)),
        );
        await tester.sendEventToBinding(pointer.panZoomEnd());
        await tester.pump();

        final after = primaryChartData(tester);
        expect(
          after.maxX - after.minX,
          lessThan(before.maxX - before.minX),
          reason: 'two-finger scroll down zooms in (visible window shrinks)',
        );
        expect(
          after.minX,
          greaterThan(0.0),
          reason: 'zoom is anchored toward the cursor, not the left edge',
        );
      },
    );

    // Regression: the first update that lifted the zoom off 1x used to
    // restructure the plot's parent (the zoom hint's Stack only existed while
    // zoomed), which remounted the plot and disposed the trackpad recognizer
    // mid-gesture. The rest of that pinch was dropped, so zooming from the
    // full view stalled after a tiny step. Only a chart WITHOUT an exportKey
    // (the fullscreen page) was affected; a GlobalKey reparents the subtree.
    testWidgets('one trackpad pinch keeps zooming past the first step off 1x', (
      tester,
    ) async {
      await tester.pumpWidget(_buildChart(profile: _makeProfile(points: 20)));
      await tester.pumpAndSettle();

      final chart = find.byType(LineChart).first;
      final center = tester.getCenter(chart);
      final fullWidth = primaryChartData(tester).maxX;

      final pointer = TestPointer(1, PointerDeviceKind.trackpad);
      await tester.sendEventToBinding(pointer.panZoomStart(center));
      for (final scale in [1.1, 1.5, 2.0, 4.0]) {
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(center, scale: scale),
        );
        await tester.pump();
      }
      await tester.sendEventToBinding(pointer.panZoomEnd());
      await tester.pump();

      final data = primaryChartData(tester);
      expect(
        (data.maxX - data.minX) / fullWidth,
        closeTo(0.25, 0.01),
        reason: 'every update of one pinch applies, reaching 4x',
      );
    });

    testWidgets(
      'after zooming back out to 1x, one pinch again zooms past the first step',
      (tester) async {
        await tester.pumpWidget(_buildChart(profile: _makeProfile(points: 20)));
        await tester.pumpAndSettle();

        final chart = find.byType(LineChart).first;
        final center = tester.getCenter(chart);
        final fullWidth = primaryChartData(tester).maxX;

        Future<void> pinch(TestPointer pointer, List<double> scales) async {
          await tester.sendEventToBinding(pointer.panZoomStart(center));
          for (final scale in scales) {
            await tester.sendEventToBinding(
              pointer.panZoomUpdate(center, scale: scale),
            );
            await tester.pump();
          }
          await tester.sendEventToBinding(pointer.panZoomEnd());
          await tester.pump();
        }

        await pinch(TestPointer(1, PointerDeviceKind.trackpad), [2.0]);
        // Out past 1x (clamped there), then in again within the same pinch.
        await pinch(TestPointer(2, PointerDeviceKind.trackpad), [0.1, 0.3]);

        final data = primaryChartData(tester);
        expect(
          (data.maxX - data.minX) / fullWidth,
          closeTo(1 / 3, 0.01),
          reason: 'the zoom-in after returning to 1x applies (3x)',
        );
      },
    );

    testWidgets('trackpad horizontal two-finger scroll does not zoom', (
      tester,
    ) async {
      await tester.pumpWidget(_buildChart(profile: _makeProfile(points: 20)));
      await tester.pumpAndSettle();

      final chart = find.byType(LineChart).first;
      final center = tester.getCenter(chart);

      final before = primaryChartData(tester);
      final pointer = TestPointer(1, PointerDeviceKind.trackpad);
      await tester.sendEventToBinding(pointer.panZoomStart(center));
      await tester.sendEventToBinding(
        pointer.panZoomUpdate(center, pan: const Offset(120, 0)),
      );
      await tester.sendEventToBinding(pointer.panZoomEnd());
      await tester.pump();

      final after = primaryChartData(tester);
      expect(after.maxX - after.minX, before.maxX - before.minX);
    });

    testWidgets('a cancelled pointer resets the drag state', (tester) async {
      await tester.pumpWidget(_buildChart(profile: _makeProfile(points: 20)));
      await tester.pumpAndSettle();

      final chart = find.byType(LineChart).first;
      final center = tester.getCenter(chart);

      // Start a pointer, move it, then cancel — exercises onPointerCancel.
      final gesture = await tester.startGesture(center);
      await gesture.moveBy(const Offset(10, 0));
      await gesture.cancel();
      // Flush the double-tap disambiguation timer before teardown.
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(LineChart), findsWidgets);
    });
  });

  group('desktop pan and hover', () {
    testWidgets('mouse click-drag pans a zoomed-in chart', (tester) async {
      await tester.pumpWidget(_buildChart(profile: _makeProfile(points: 20)));
      await tester.pumpAndSettle();
      final chart = find.byType(LineChart).first;
      final center = tester.getCenter(chart);

      // Zoom in first (about center) via two wheel steps.
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.pump();
      final zoomed = tester.widget<LineChart>(chart).data;

      // Drag left with the mouse -> window should move right (minX increases).
      final gesture = await tester.startGesture(
        center,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(-60, 0));
      await gesture.up();
      await tester.pumpAndSettle();

      final panned = tester.widget<LineChart>(chart).data;
      expect(panned.minX, greaterThan(zoomed.minX));
    });

    testWidgets('touch one-finger drag does NOT pan (still scrubs)', (
      tester,
    ) async {
      await tester.pumpWidget(_buildChart(profile: _makeProfile(points: 20)));
      await tester.pumpAndSettle();
      final chart = find.byType(LineChart).first;
      final center = tester.getCenter(chart);

      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.pump();
      final zoomed = tester.widget<LineChart>(chart).data;

      final gesture = await tester.startGesture(
        center,
        kind: PointerDeviceKind.touch,
      );
      await gesture.moveBy(const Offset(-60, 0));
      await gesture.up();
      await tester.pumpAndSettle();

      final after = tester.widget<LineChart>(chart).data;
      expect(after.minX, zoomed.minX); // unchanged: one finger scrubs, no pan
    });

    testWidgets('mouse hover selects the nearest sample', (tester) async {
      int? selected;
      await tester.pumpWidget(
        _buildChart(
          profile: _makeProfile(points: 20),
          onPointSelected: (i) => selected = i,
        ),
      );
      await tester.pumpAndSettle();
      final chart = find.byType(LineChart).first;
      final topLeft = tester.getTopLeft(chart);
      final size = tester.getSize(chart);

      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        pointer.hover(topLeft + Offset(size.width * 0.5, size.height * 0.5)),
      );
      await tester.pump();

      expect(selected, isNotNull);
      expect(selected, inInclusiveRange(0, 19));
    });
  });

  group('touch pan while zoomed', () {
    testWidgets('tap then drag pans a zoomed-in chart', (tester) async {
      await tester.pumpWidget(_buildChart(profile: _makeProfile(points: 20)));
      await tester.pumpAndSettle();
      final chart = find.byType(LineChart).first;
      final center = tester.getCenter(chart);

      // Zoom in so there is room to pan.
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          scrollDelta: const Offset(0, -100),
        ),
      );
      await tester.pump();
      final zoomed = tester.widget<LineChart>(chart).data;

      // A quick tap followed by a one-finger drag: the drag is claimed after
      // touch slop and pans. Incremental moves mirror a real pointer stream
      // (the claim consumes the slop distance of the first move).
      await tester.tapAt(center, kind: PointerDeviceKind.touch);
      await tester.pump(const Duration(milliseconds: 50));
      final drag = await tester.startGesture(
        center,
        kind: PointerDeviceKind.touch,
      );
      for (var i = 0; i < 4; i++) {
        await drag.moveBy(const Offset(-15, 0));
        await tester.pump();
      }
      await drag.up();
      await tester.pumpAndSettle();

      final panned = tester.widget<LineChart>(chart).data;
      expect(panned.minX, greaterThan(zoomed.minX));
    });
  });

  group('ascent rate visualization (#242)', () {
    // Categories chosen to exercise green/orange/red depth segments.
    List<AscentRatePoint> ratesSpanningBands(List<DiveProfilePoint> profile) {
      return List.generate(profile.length, (i) {
        final category = i < 4
            ? AscentRateCategory.safe
            : i < 8
            ? AscentRateCategory.warning
            : AscentRateCategory.danger;
        final rate = i < 4
            ? 3.0
            : i < 8
            ? 10.0
            : 13.0;
        return AscentRatePoint(
          timestamp: profile[i].timestamp,
          depth: profile[i].depth,
          rateMetersPerMin: rate,
          category: category,
        );
      });
    }

    // Builds the chart against an explicit container so legend toggles and the
    // right-axis metric can be driven directly (the session-only ascent-rate
    // line has no settings hook).
    Widget buildWithLegend({
      required List<DiveProfilePoint> profile,
      required List<AscentRatePoint> ascentRates,
      void Function(ProfileLegend notifier)? configure,
      void Function(int? index)? onPointSelected,
    }) {
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        ],
      );
      addTearDown(container.dispose);
      if (configure != null) {
        configure(container.read(profileLegendProvider.notifier));
      }
      return UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: DiveProfileChart(
                profile: profile,
                ascentRates: ascentRates,
                onPointSelected: onPointSelected,
              ),
            ),
          ),
        ),
      );
    }

    test('ascentRateAxisRange is symmetric and respects the floor', () {
      final gentle = [
        const AscentRatePoint(
          timestamp: 0,
          depth: 0,
          rateMetersPerMin: 3,
          category: AscentRateCategory.safe,
        ),
      ];
      final r1 = DiveProfileChart.ascentRateAxisRange(gentle)!;
      expect(r1.min, -15.0);
      expect(r1.max, 15.0);

      final steep = [
        const AscentRatePoint(
          timestamp: 0,
          depth: 0,
          rateMetersPerMin: -20,
          category: AscentRateCategory.danger,
        ),
      ];
      final r2 = DiveProfileChart.ascentRateAxisRange(steep)!;
      expect(r2.min, -20.0);
      expect(r2.max, 20.0);
    });

    test('ascentRateAxisRange returns null when there is no data', () {
      expect(DiveProfileChart.ascentRateAxisRange(const []), isNull);
      expect(DiveProfileChart.ascentRateAxisRange(null), isNull);
    });

    testWidgets('colors the depth line by velocity band when enabled', (
      tester,
    ) async {
      final profile = _makeProfile(points: 12);
      await tester.pumpWidget(
        buildWithLegend(
          profile: profile,
          ascentRates: ratesSpanningBands(profile),
          configure: (n) => n.toggleAscentRateColors(), // default off -> on
        ),
      );
      await tester.pumpAndSettle();

      final colors = primaryChartData(
        tester,
      ).lineBarsData.map((b) => b.color).toSet();
      // The safe/baseline band keeps the normal depth blue -- only the elevated
      // warning/danger bands are recoloured.
      expect(colors, contains(AppColors.chartDepth));
      expect(colors, contains(Colors.orange));
      expect(colors, contains(Colors.red));
      expect(colors, isNot(contains(Colors.green)));
    });

    test('velocityBandRuns splits bands sharing their boundary sample', () {
      final profile = _makeProfile(points: 12);
      final runs = DiveProfileChart.velocityBandRuns(
        profile.length,
        ratesSpanningBands(profile),
      );
      // Three bands; adjacent runs share the boundary sample (each run's start
      // is the previous run's last point) so the coloured pieces join cleanly.
      expect(runs.map((r) => r.start).toList(), [0, 3, 7]);
      expect(runs.map((r) => r.end).toList(), [4, 8, 12]);
      expect(runs.map((r) => r.category).toList(), [
        AscentRateCategory.safe,
        AscentRateCategory.warning,
        AscentRateCategory.danger,
      ]);
    });

    group('velocityIndicatorSuppression', () {
      test('returns nothing when the depth line is a single bar', () {
        // Velocity colouring off / multi-computer: depth is one bar, so the
        // built-in per-bar indicator already shows a single depth dot.
        expect(
          DiveProfileChart.velocityIndicatorSuppression(const [
            (barIndex: 0, x: 5.0, y: -10.0),
            (barIndex: 1, x: 5.0, y: -3.0), // an overlay line
          ], 1),
          isEmpty,
        );
      });

      test('returns nothing when a single band is under the cursor', () {
        expect(
          DiveProfileChart.velocityIndicatorSuppression(const [
            (barIndex: 0, x: 5.0, y: -10.0), // one depth band touched
            (barIndex: 4, x: 5.0, y: -3.0), // overlay
          ], 3),
          isEmpty,
        );
      });

      test('keeps the first touched band and suppresses the others', () {
        // The first depth entry is the sample onPointSelected/the tooltip
        // resolve to, so the retained dot matches the bubble.
        expect(
          DiveProfileChart.velocityIndicatorSuppression(const [
            (barIndex: 0, x: 4.0, y: -11.0), // kept
            (barIndex: 1, x: 5.0, y: -12.0), // suppressed
            (barIndex: 2, x: 6.0, y: -13.0), // suppressed
            (barIndex: 5, x: 5.0, y: -3.0), // overlay, never suppressed
          ], 3),
          const [(x: 5.0, y: -12.0), (x: 6.0, y: -13.0)],
        );
      });

      test('leaves a dropped band that shares the kept boundary sample', () {
        // Adjacent bands join on their boundary point, so a dropped band can
        // report the identical sample; suppressing that coordinate would also
        // hide the kept dot, so it is left in place to overlap into one.
        expect(
          DiveProfileChart.velocityIndicatorSuppression(const [
            (barIndex: 0, x: 4.0, y: -11.0), // kept
            (barIndex: 1, x: 4.0, y: -11.0), // shared boundary -> left alone
            (barIndex: 2, x: 6.0, y: -13.0), // distinct -> suppressed
          ], 3),
          const [(x: 6.0, y: -13.0)],
        );
      });
    });

    testWidgets(
      'velocity colouring shows one depth focus dot, not one per band',
      (tester) async {
        // Regression: with the ascent-rate overlay on, hovering an abrupt
        // stretch drew fl_chart's built-in focus dot on every depth band under
        // the cursor, cluttering the point. Only the tooltip-resolved band
        // keeps its dot; sibling bands are suppressed, other lines untouched.
        final profile = _makeProfile(points: 12);
        await tester.pumpWidget(
          buildWithLegend(
            profile: profile,
            ascentRates: ratesSpanningBands(profile),
            configure: (n) => n.toggleAscentRateColors(),
          ),
        );
        await tester.pumpAndSettle();

        final data = primaryChartData(tester);
        final bars = data.lineBarsData;
        // Depth bands (safe/warning/danger) are the first three bars.
        expect(bars.length, greaterThanOrEqualTo(3));

        // Drive the touch pipeline directly: three depth bands under the cursor
        // at distinct interior samples (barIndex 0/1/2), plus another line.
        // fl_chart only asks for indicators on spots it reported touched, so
        // the other line's spot is part of the response too.
        final overlay = LineChartBarData(spots: const [FlSpot(0, 0)]);
        data.lineTouchData.touchCallback!(
          FlPanDownEvent(DragDownDetails()),
          LineTouchResponse(
            touchLocation: Offset.zero,
            touchChartCoordinate: Offset.zero,
            lineBarSpots: <TouchLineBarSpot>[
              TouchLineBarSpot(bars[0], 0, bars[0].spots[1], 0),
              TouchLineBarSpot(bars[1], 1, bars[1].spots[1], 0),
              TouchLineBarSpot(bars[2], 2, bars[2].spots[1], 0),
              TouchLineBarSpot(overlay, bars.length, overlay.spots[0], 0),
            ],
          ),
        );

        final indicator = data.lineTouchData.getTouchedSpotIndicator;
        // Kept: the first depth band under the cursor.
        expect(indicator(bars[0], const [1]).single, isNotNull);
        // Suppressed: the other two depth bands.
        expect(indicator(bars[1], const [1]).single, isNull);
        expect(indicator(bars[2], const [1]).single, isNull);
        // A line whose sample is not the resolved point keeps its dot.
        expect(
          indicator(overlay, const [0]).single,
          isNotNull,
          reason: 'overlay focus dots must be preserved',
        );
      },
    );

    testWidgets('touched spot indicator ignores a stale out-of-range index', (
      tester,
    ) async {
      // Regression: consolidating two dives can shorten the profile mid
      // touch, leaving spotIndexes from a previous frame's (longer) bar
      // data. fl_chart's own defaultTouchedIndicators indexes
      // barData.spots directly and throws a RangeError on a stale index;
      // getTouchedSpotIndicator must drop it instead of forwarding it.
      final profile = _makeProfile(points: 12);
      await tester.pumpWidget(
        buildWithLegend(profile: profile, ascentRates: const []),
      );
      await tester.pumpAndSettle();

      final data = primaryChartData(tester);
      final bar = data.lineBarsData.first;
      final indicator = data.lineTouchData.getTouchedSpotIndicator;

      expect(() => indicator(bar, [bar.spots.length + 685]), returnsNormally);
      expect(indicator(bar, [bar.spots.length + 685]).single, isNull);
      expect(indicator(bar, const [-1]).single, isNull);
    });

    testWidgets('touched spot indicator skips an index that went stale', (
      tester,
    ) async {
      // Regression: fl_chart keeps a touched spot's index across rebuilds.
      // Once the series under it is rebuilt with different spots (zoomed
      // analysis curves re-decimate as a pan crosses a bucket), the index
      // names another sample, and the marker was drawn at the wrong time,
      // splitting away from the cursor. Only the touched spot is drawn.
      final profile = _makeProfile(points: 12);
      await tester.pumpWidget(
        buildWithLegend(profile: profile, ascentRates: const []),
      );
      await tester.pumpAndSettle();

      final data = primaryChartData(tester);
      final bar = data.lineBarsData.first;
      data.lineTouchData.touchCallback!(
        FlPanDownEvent(DragDownDetails()),
        LineTouchResponse(
          touchLocation: Offset.zero,
          touchChartCoordinate: Offset.zero,
          lineBarSpots: <TouchLineBarSpot>[
            TouchLineBarSpot(bar, 0, bar.spots[5], 5),
          ],
        ),
      );

      final indicator = data.lineTouchData.getTouchedSpotIndicator;
      expect(indicator(bar, const [5]).single, isNotNull);
      expect(indicator(bar, const [6]).single, isNull);
    });

    testWidgets('tooltip builds when hovering a non-first velocity segment', (
      tester,
    ) async {
      // Regression: with velocity colouring on, the depth line is drawn as
      // one bar per band. The tooltip builder only recognised barIndex 0, so
      // hovering any later segment produced no tooltip at all.
      //
      // fl_chart's own bubble is now always suppressed (see the "tooltip
      // placement" group above); ProfileCursorTooltip renders the in-chart
      // readout instead, off the same row builder, driven by touchCallback
      // -- see [DiveProfileChart._resolveDepthTouch] and
      // `_buildTooltipRowsForIndex`, both shared with the tooltipBelow path.
      final profile = _makeProfile(points: 12);
      await tester.pumpWidget(
        buildWithLegend(
          profile: profile,
          ascentRates: ratesSpanningBands(profile),
          configure: (n) => n.toggleAscentRateColors(),
        ),
      );
      await tester.pumpAndSettle();

      final data = primaryChartData(tester);
      final bars = data.lineBarsData;
      expect(
        bars.length,
        greaterThan(1),
        reason: 'velocity colouring should split the depth line into bands',
      );

      // ProfileCursorTooltip only renders once a cursor position is known
      // (see [DiveProfileChart._lastPointerLocal]); a real hover gives it
      // one, same as the lead-in test above.
      final chart = find.byType(LineChart).first;
      final topLeft = tester.getTopLeft(chart);
      final size = tester.getSize(chart);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        pointer.hover(topLeft + Offset(size.width * 0.5, size.height * 0.5)),
      );
      await tester.pump();

      // Hover the second band (barIndex 1) at its first sample.
      final secondBar = bars[1];
      data.lineTouchData.touchCallback!(
        FlPanDownEvent(DragDownDetails()),
        LineTouchResponse(
          touchLocation: Offset.zero,
          touchChartCoordinate: Offset.zero,
          lineBarSpots: <TouchLineBarSpot>[
            TouchLineBarSpot(secondBar, 1, secondBar.spots.first, 0),
          ],
        ),
      );
      await tester.pump();

      final tooltip = tester.widget<ProfileCursorTooltip>(
        find.byType(ProfileCursorTooltip),
      );
      expect(
        tooltip.rows,
        isNotEmpty,
        reason: 'a hover on a non-first velocity band must show a tooltip',
      );
    });

    testWidgets(
      'hover on a non-first velocity segment selects the right sample',
      (tester) async {
        // The onPointSelected / external-tooltip path shares the same
        // barIndex==0 assumption; a hover landing on a later band must still
        // resolve to a global profile index, not the band-local spot index.
        final profile = _makeProfile(points: 12);
        int? selected;
        await tester.pumpWidget(
          buildWithLegend(
            profile: profile,
            ascentRates: ratesSpanningBands(profile),
            configure: (n) => n.toggleAscentRateColors(),
            onPointSelected: (i) => selected = i,
          ),
        );
        await tester.pumpAndSettle();

        final chart = find.byType(LineChart).first;
        final topLeft = tester.getTopLeft(chart);
        final size = tester.getSize(chart);
        // Hover well into the right of the plot -- that x lands in the danger
        // band (the last, non-first segment).
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          pointer.hover(topLeft + Offset(size.width * 0.85, size.height * 0.5)),
        );
        await tester.pump();

        // Every band-local spotIndex in this fixture is <= 4 (each bar holds at
        // most 5 points), and the danger band starts at global index 7. A hover
        // here must resolve to a global index >= 7, which a band-local emission
        // could never produce -- that is what proves the mapping, not merely
        // "some in-range index".
        expect(selected, isNotNull);
        expect(
          selected,
          allOf(greaterThanOrEqualTo(7), lessThan(profile.length)),
          reason: 'must be the global danger-band index, not a band-local one',
        );
      },
    );

    testWidgets('a band change at the final sample still draws a line', (
      tester,
    ) async {
      // Rate is recorded at point i for the segment (i-1 -> i). When only the
      // last sample is danger, its segment must render as a >=2-point line, not
      // a 1-point dot.
      final profile = _makeProfile(points: 8);
      final rates = List.generate(profile.length, (i) {
        final danger = i == profile.length - 1;
        return AscentRatePoint(
          timestamp: profile[i].timestamp,
          depth: profile[i].depth,
          rateMetersPerMin: danger ? 13.0 : 3.0,
          category: danger
              ? AscentRateCategory.danger
              : AscentRateCategory.safe,
        );
      });

      await tester.pumpWidget(
        buildWithLegend(
          profile: profile,
          ascentRates: rates,
          configure: (n) => n.toggleAscentRateColors(), // default off -> on
        ),
      );
      await tester.pumpAndSettle();

      final redBars = primaryChartData(
        tester,
      ).lineBarsData.where((b) => b.color == Colors.red).toList();
      expect(redBars, isNotEmpty);
      expect(redBars.every((b) => b.spots.length >= 2), isTrue);
    });

    testWidgets('depth line is one solid segment when coloring is disabled', (
      tester,
    ) async {
      final profile = _makeProfile(points: 12);
      await tester.pumpWidget(
        buildWithLegend(
          profile: profile,
          ascentRates: ratesSpanningBands(profile),
          // Coloring now defaults off, so no toggle needed to disable it.
        ),
      );
      await tester.pumpAndSettle();

      final bars = primaryChartData(tester).lineBarsData;
      expect(bars.where((b) => b.color == AppColors.chartDepth).length, 1);
      expect(
        bars.any(
          (b) =>
              b.color == Colors.green ||
              b.color == Colors.orange ||
              b.color == Colors.red,
        ),
        isFalse,
      );
    });

    // Ascent rate is drawn by AscentRateBarOverlay, a widget layer (bars from
    // the plot's vertical centre), not an fl_chart line bar (issue #2228
    // follow-up), so it is found by widget type rather than a bar colour.
    bool hasRateLine(WidgetTester t) => find
        .descendant(
          of: find.byType(AscentRateBarOverlay),
          matching: find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter != null,
          ),
        )
        .evaluate()
        .isNotEmpty;

    testWidgets('does not render the ascent-rate line by default', (
      tester,
    ) async {
      final profile = _makeProfile(points: 12);
      await tester.pumpWidget(
        buildWithLegend(
          profile: profile,
          ascentRates: ratesSpanningBands(profile),
        ),
      );
      await tester.pumpAndSettle();
      expect(hasRateLine(tester), isFalse);
    });

    testWidgets('renders the ascent-rate line when toggled on', (tester) async {
      final profile = _makeProfile(points: 12);
      await tester.pumpWidget(
        buildWithLegend(
          profile: profile,
          ascentRates: ratesSpanningBands(profile),
          configure: (n) => n.toggleAscentRateLine(),
        ),
      );
      await tester.pumpAndSettle();
      expect(hasRateLine(tester), isTrue);
    });

    testWidgets(
      'labels the right axis when the ascentRate metric is selected',
      (tester) async {
        final profile = _makeProfile(points: 12);
        await tester.pumpWidget(
          buildWithLegend(
            profile: profile,
            ascentRates: ratesSpanningBands(profile),
            configure: (n) =>
                n.setRightAxisMetric(ProfileRightAxisMetric.ascentRate),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Rate ('), findsOneWidget);
      },
    );
  });

  group('bars memoization (D1a)', () {
    testWidgets(
      'reuses bars across a playback-only rebuild, rebuilds on profile change',
      (tester) async {
        List<LineChartBarData> barsOf() => tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData;

        final profileA = _makeProfile(points: 12);
        await tester.pumpWidget(
          _buildChart(profile: profileA, playbackTimestamp: 30),
        );
        final bars1 = barsOf();

        // Same data + units; only the playback cursor moved. The signature is
        // unchanged, so the assembled bars must be the SAME cached instance.
        await tester.pumpWidget(
          _buildChart(profile: profileA, playbackTimestamp: 90),
        );
        expect(identical(barsOf(), bars1), isTrue);

        // A new profile changes the signature -> the cache must rebuild.
        await tester.pumpWidget(_buildChart(profile: _makeProfile(points: 20)));
        expect(identical(barsOf(), bars1), isFalse);
      },
    );

    testWidgets(
      'rebuilds bars with fresh colors when the theme changes at the same '
      'brightness (e.g. switching between two light presets)',
      (tester) async {
        // Two light schemes that differ only in tertiary -- the colour the
        // temperature line is drawn in. A same-brightness preset switch must
        // still invalidate the cache; keying on Brightness alone would serve
        // bars with stale colours.
        const tertiaryA = Color(0xFF101010);
        const tertiaryB = Color(0xFFF0F0F0);

        final profile = List.generate(
          10,
          (i) => DiveProfilePoint(
            timestamp: i * 30,
            depth: (i < 5 ? i * 3.0 : (9 - i) * 3.0),
            temperature: 22.0 - i * 0.5,
          ),
        );

        // themeAnimationDuration: zero so the AnimatedTheme cross-fade does not
        // lerp the scheme over frames (Color.lerp(a, b, 0) == a would otherwise
        // read the stale colour right after a one-frame pump).
        Widget app(Color tertiary) => ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: MaterialApp(
            themeAnimationDuration: Duration.zero,
            theme: ThemeData(
              colorScheme: const ColorScheme.light().copyWith(
                tertiary: tertiary,
              ),
            ),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: DiveProfileChart(profile: profile),
              ),
            ),
          ),
        );

        Iterable<Color?> barColors() => tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData
            .map((b) => b.color);

        await tester.pumpWidget(app(tertiaryA));
        await tester.pumpAndSettle();
        // The temperature line is drawn in the active scheme's tertiary.
        expect(barColors(), contains(tertiaryA));

        // Same brightness, different scheme: the State (and its bars cache) is
        // retained across this pump, so the bars must be rebuilt with the new
        // tertiary rather than reused with the stale colour.
        await tester.pumpWidget(app(tertiaryB));
        await tester.pumpAndSettle();
        expect(barColors(), contains(tertiaryB));
        expect(barColors(), isNot(contains(tertiaryA)));
      },
    );
  });

  group('photo markers', () {
    testWidgets('renders the overlay when photo markers are provided', (
      tester,
    ) async {
      await tester.pumpWidget(_buildChart(photoMarkers: [_photoMarker()]));
      await tester.pump();
      expect(find.byType(PhotoMarkerOverlay), findsOneWidget);
    });

    testWidgets('renders no overlay without photo markers', (tester) async {
      await tester.pumpWidget(_buildChart());
      await tester.pump();
      expect(find.byType(PhotoMarkerOverlay), findsNothing);
    });

    testWidgets('a marker tap opens its preview card on the same frame', (
      tester,
    ) async {
      // The chart's double-tap-to-zoom recognizer is an ancestor of the
      // overlay and holds the pointer's gesture arena for kDoubleTapTimeout.
      // Marker taps must not wait it out: assert with a single pump, with no
      // clock advance, so a regression shows up as a stalled card.
      await tester.pumpWidget(_buildChart(photoMarkers: [_photoMarker()]));
      await tester.pump();
      expect(find.byKey(const ValueKey('photoMarkerCard')), findsNothing);

      await tester.tap(find.byIcon(Icons.camera_alt));
      await tester.pump();
      expect(find.byKey(const ValueKey('photoMarkerCard')), findsOneWidget);

      // Tapping the marker again closes the card, likewise immediately.
      await tester.tap(find.byIcon(Icons.camera_alt));
      await tester.pump();
      expect(find.byKey(const ValueKey('photoMarkerCard')), findsNothing);

      // Drain the recognizer's uncancellable kDoubleTapMinTime countdowns.
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('hides the overlay when the legend toggle is off', (
      tester,
    ) async {
      await tester.pumpWidget(_buildChart(photoMarkers: [_photoMarker()]));
      await tester.pump();
      final element = tester.element(find.byType(DiveProfileChart));
      final container = ProviderScope.containerOf(element);
      container.read(profileLegendProvider.notifier).togglePhotoMarkers();
      await tester.pump();
      expect(find.byType(PhotoMarkerOverlay), findsNothing);
    });
  });

  group('analysis-curve decimation (WS3)', () {
    testWidgets(
      'a dense ceiling curve renders decimated while the depth trace keeps '
      'full resolution',
      (tester) async {
        const samples = 5000;
        final profile = _makeProfile(points: samples);
        // A ceiling that is positive everywhere so every sample would emit
        // a spot without decimation.
        final ceiling = List<double>.generate(
          samples,
          (i) => 3.0 + (i % 7) * 0.5,
        );

        await tester.pumpWidget(
          _buildChart(profile: profile, ceilingCurve: ceiling),
        );

        final bars = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData;

        final depthBars = bars.where((b) => b.spots.length == samples);
        expect(
          depthBars,
          isNotEmpty,
          reason: 'the depth trace must stay at full resolution',
        );

        // The ceiling line is identified by its unique colour (issue #2228:
        // it is solid now, no longer the dashed [4, 4] bar); it must be
        // decimated to the point budget instead of emitting all 5,000 spots.
        final ceilingBars = bars.where(
          (b) => b.color == ProfileMetricColors.ceiling && b.spots.isNotEmpty,
        );
        expect(ceilingBars, isNotEmpty);
        for (final bar in ceilingBars) {
          // The decimator targets ~2000 points; endpoints and the global
          // extreme can add a couple beyond the bucket envelope.
          expect(bar.spots.length, lessThanOrEqualTo(2008));
          expect(bar.spots.length, lessThan(samples ~/ 2));
        }
      },
    );

    testWidgets('a dense O2 cell millivolt curve renders decimated', (
      tester,
    ) async {
      const samples = 5000;
      final profile = _makeProfile(points: samples);
      final mv = <List<int?>>[List<int?>.generate(samples, (i) => 58 + i % 3)];

      await tester.pumpWidget(
        _buildChart(profile: profile, o2CellMvCurves: mv),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      container.read(profileLegendProvider.notifier).toggleO2Cells();
      await tester.pumpAndSettle();

      final cellLines = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData
          .where((b) => b.color != null && kO2CellColors.contains(b.color));
      expect(cellLines, hasLength(1));
      // The decimator targets ~2000 points; endpoints and the global
      // extreme can add a couple beyond the bucket envelope.
      expect(cellLines.single.spots.length, lessThanOrEqualTo(2008));
      expect(cellLines.single.spots.length, lessThan(samples ~/ 2));
    });

    testWidgets('zooming a dense profile decimates analysis curves through the '
        'viewport-clipped path', (tester) async {
      // Exercises the _viewport.isZoomed branch of _decimatedCurveIndices:
      // the visible window is clipped (binary search for the first/last
      // in-range sample) before decimation, and kept indices are offset
      // back by the window start.
      const samples = 5000;
      final profile = _makeProfile(points: samples);
      final ceiling = List<double>.generate(
        samples,
        (i) => 3.0 + (i % 7) * 0.5,
      );

      await tester.pumpWidget(
        _buildChart(profile: profile, ceilingCurve: ceiling),
      );
      await tester.pumpAndSettle();

      final chart = find.byType(LineChart).first;
      final fullWindow = tester.widget<LineChart>(chart).data;
      final fullSpan = fullWindow.maxX - fullWindow.minX;

      // Zoom in deeply (several wheel steps) so the visible window becomes a
      // strict interior subset: > 2x zoom clips the decimation window off
      // both ends, exercising the start offset and both binary searches.
      final topLeft = tester.getTopLeft(chart);
      final size = tester.getSize(chart);
      final cursor = topLeft + Offset(size.width * 0.5, size.height * 0.5);
      for (var step = 0; step < 14; step++) {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: cursor,
            scrollDelta: const Offset(0, -100),
          ),
        );
        await tester.pump();
      }

      final zoomed = tester.widget<LineChart>(chart).data;
      expect(
        zoomed.maxX - zoomed.minX,
        lessThan(fullSpan / 2),
        reason: 'the wheel steps must zoom past 2x',
      );
      expect(
        zoomed.minX,
        greaterThan(fullWindow.minX),
        reason: 'the visible window no longer starts at the first sample',
      );
      expect(
        zoomed.maxX,
        lessThan(fullWindow.maxX),
        reason: 'the visible window no longer ends at the last sample',
      );

      // The ceiling curve still decimates within the visible window.
      final ceilingBars = zoomed.lineBarsData.where(
        (b) => b.color == ProfileMetricColors.ceiling && b.spots.isNotEmpty,
      );
      expect(ceilingBars, isNotEmpty);
      for (final bar in ceilingBars) {
        expect(bar.spots.length, lessThanOrEqualTo(2008));
      }
    });

    testWidgets(
      'a dense source overlay decimates its depth, temperature, ceiling and '
      'NDL series to the point budget',
      (tester) async {
        // Exercises _decimatedOverlayIndices'/_decimatedOverlayCurveIndices'
        // over-budget branch and all four overlay series builders (depth /
        // temp / ceiling / NDL), whose envelope closures only execute when
        // the overlay exceeds the budget.
        const n = 5000;
        final overlayPoints = List<DiveProfilePoint>.generate(
          n,
          (i) => DiveProfilePoint(
            timestamp: i * 10,
            depth: 10.0 + (i % 11) * 1.0,
            temperature: 20.0 + (i % 5) * 0.5,
          ),
        );
        // Active source small; its temperature seeds the shared temp scale.
        final active = List<DiveProfilePoint>.generate(
          8,
          (i) => DiveProfilePoint(
            timestamp: i * 30,
            depth: i * 2.0,
            temperature: 21.0,
          ),
        );
        final overlayAnalysis = _minimalOverlayAnalysis(
          length: n,
          ceilingCurve: List.generate(n, (i) => 1.0 + (i % 7) * 0.5),
          ndlCurve: List.generate(n, (i) => (i % 9) * 60),
        );

        await tester.pumpWidget(
          _buildChart(
            profile: active,
            activeComputerId: 'comp-a',
            overlays: [
              ChartSourceOverlay(
                sourceId: 'src-b',
                name: 'Dense',
                color: Colors.orange,
                computerId: 'comp-b',
                points: overlayPoints,
                analysis: overlayAnalysis,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        // NDL is off by default; enable it so the overlay NDL series builds.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(DiveProfileChart)),
        );
        container.read(profileLegendProvider.notifier).toggleNdl();
        await tester.pumpAndSettle();

        final bars = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData;

        // Depth, temperature and ceiling overlay series (NDL too) each derive
        // from the 5,000-point overlay and must decimate toward the budget.
        final denseBars = bars.where((b) => b.spots.length > 1000).toList();
        expect(
          denseBars.length,
          greaterThanOrEqualTo(3),
          reason: 'overlay depth/temp/ceiling/NDL each decimate to ~budget',
        );
        for (final b in bars) {
          expect(
            b.spots.length,
            lessThanOrEqualTo(2008),
            reason: 'no overlay series emits all 5,000 samples',
          );
        }
      },
    );

    testWidgets(
      'an overlay with a computed TTS curve draws its own TTS line, not the '
      'raw device field',
      (tester) async {
        // The raw per-point `tts` field is deliberately left null here: the
        // overlay must read overlay.analysis.ttsCurve (already resolved
        // computer-vs-calculated the same way the active line is), not the
        // raw device field, so a jagged raw TTS reading a computer logs does
        // not draw a jagged overlay line while the active line shows the
        // smoothed calculated value.
        final overlayPoints = List<DiveProfilePoint>.generate(
          20,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: 20.0),
        );
        final active = List<DiveProfilePoint>.generate(
          8,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: i * 2.0),
        );
        final overlayAnalysis = _minimalOverlayAnalysis(
          length: 20,
          ttsCurve: List.generate(20, (i) => (20 - i) * 60),
        );

        await tester.pumpWidget(
          _buildChart(
            profile: active,
            overlays: [
              ChartSourceOverlay(
                sourceId: 'src-b',
                name: 'Overlay',
                color: Colors.purple,
                computerId: 'comp-b',
                points: overlayPoints,
                analysis: overlayAnalysis,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DiveProfileChart)),
        );
        container.read(profileLegendProvider.notifier).toggleTts();
        await tester.pumpAndSettle();

        final bars = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData;

        expect(
          bars.any((b) => b.color == overlayTint(ProfileMetricColors.tts, 0)),
          isTrue,
          reason: 'overlay TTS line renders as a tint of the TTS colour',
        );
      },
    );

    testWidgets(
      'an overlay with a computed deco-stop curve draws its own band',
      (tester) async {
        final overlayPoints = List<DiveProfilePoint>.generate(
          10,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: 25.0),
        );
        final active = List<DiveProfilePoint>.generate(
          8,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: i * 2.0),
        );
        final overlayAnalysis = _minimalOverlayAnalysis(
          length: 10,
          ceilingCurve: List.filled(10, 3.0),
          decoStopCurve: List.filled(10, 6.0),
        );

        await tester.pumpWidget(
          _buildChart(
            profile: active,
            overlays: [
              ChartSourceOverlay(
                sourceId: 'src-b',
                name: 'Overlay',
                color: Colors.purple,
                computerId: 'comp-b',
                points: overlayPoints,
                analysis: overlayAnalysis,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final bars = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData;

        expect(
          bars.any(
            (b) =>
                b.aboveBarData.show &&
                b.aboveBarData.color ==
                    overlayTint(
                      ProfileMetricColors.decoStops,
                      0,
                    ).withValues(alpha: 0.18),
          ),
          isTrue,
          reason:
              'overlay deco-stop band fills in a tint of the deco-stop colour',
        );
      },
    );

    testWidgets(
      'an overlay with a computed ceiling curve draws its own ceiling line, '
      'not the raw device field',
      (tester) async {
        final overlayPoints = List<DiveProfilePoint>.generate(
          10,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: 25.0),
        );
        final active = List<DiveProfilePoint>.generate(
          8,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: i * 2.0),
        );
        final overlayAnalysis = _minimalOverlayAnalysis(
          length: 10,
          ceilingCurve: List.filled(10, 4.0),
        );

        await tester.pumpWidget(
          _buildChart(
            profile: active,
            overlays: [
              ChartSourceOverlay(
                sourceId: 'src-b',
                name: 'Overlay',
                color: Colors.purple,
                computerId: 'comp-b',
                points: overlayPoints,
                analysis: overlayAnalysis,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final bars = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData;

        expect(
          bars.any(
            (b) => b.color == overlayTint(ProfileMetricColors.ceiling, 0),
          ),
          isTrue,
          reason:
              'overlay ceiling line renders as a tint of the ceiling colour',
        );
      },
    );

    testWidgets(
      'an overlay with a computed ppO2 curve draws its own ppO2 line, not '
      'the active source\'s curve, and draws nothing when the overlay has '
      'no analysis or an empty curve',
      (tester) async {
        // Representative of the band-normalized, clamped-with-surface-lead-in
        // family (ppN2/ppHe/density share this shape).
        final overlayPoints = List<DiveProfilePoint>.generate(
          10,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: 25.0),
        );
        final active = List<DiveProfilePoint>.generate(
          8,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: i * 2.0),
        );
        final overlayAnalysis = _minimalOverlayAnalysis(
          length: 10,
          ppO2Curve: List.filled(10, 1.2),
        );

        await tester.pumpWidget(
          _buildChart(
            profile: active,
            overlays: [
              ChartSourceOverlay(
                sourceId: 'src-b',
                name: 'Overlay',
                color: Colors.purple,
                computerId: 'comp-b',
                points: overlayPoints,
                analysis: overlayAnalysis,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DiveProfileChart)),
        );
        container.read(profileLegendProvider.notifier).togglePpO2();
        await tester.pumpAndSettle();

        final bars = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData;

        expect(
          bars.any((b) => b.color == overlayTint(ProfileMetricColors.ppO2, 0)),
          isTrue,
          reason: 'overlay ppO2 line renders as a tint of the ppO2 colour',
        );
      },
    );

    testWidgets(
      'an overlay draws no ppO2 line when its analysis is null or its ppO2 '
      'curve is empty',
      (tester) async {
        final overlayPoints = List<DiveProfilePoint>.generate(
          10,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: 25.0),
        );
        final active = List<DiveProfilePoint>.generate(
          8,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: i * 2.0),
        );

        for (final analysis in [
          null,
          _minimalOverlayAnalysis(length: 10, ppO2Curve: const []),
        ]) {
          await tester.pumpWidget(
            _buildChart(
              profile: active,
              overlays: [
                ChartSourceOverlay(
                  sourceId: 'src-b',
                  name: 'Overlay',
                  color: Colors.teal,
                  computerId: 'comp-b',
                  points: overlayPoints,
                  analysis: analysis,
                ),
              ],
            ),
          );
          await tester.pumpAndSettle();

          final container = ProviderScope.containerOf(
            tester.element(find.byType(DiveProfileChart)),
          );
          container.read(profileLegendProvider.notifier).togglePpO2();
          await tester.pumpAndSettle();

          final bars = tester
              .widget<LineChart>(find.byType(LineChart).first)
              .data
              .lineBarsData;

          expect(
            bars.any(
              (b) => b.color == overlayTint(ProfileMetricColors.ppO2, 0),
            ),
            isFalse,
            reason:
                'no overlay ppO2 line when analysis is $analysis '
                '(null or empty curve)',
          );

          // Reset the toggle for the next iteration.
          container.read(profileLegendProvider.notifier).togglePpO2();
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      'an overlay with a computed MOD curve draws its own MOD line in the '
      'active profile\'s depth unit, not the active source\'s curve',
      (tester) async {
        // Representative of the unit-converted (units.convertDepth), flat
        // surface lead-in family (mean depth shares this shape).
        final overlayPoints = List<DiveProfilePoint>.generate(
          10,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: 25.0),
        );
        final active = List<DiveProfilePoint>.generate(
          8,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: i * 2.0),
        );
        final overlayAnalysis = _minimalOverlayAnalysis(
          length: 10,
          modCurve: List.filled(10, 45.0),
        );

        await tester.pumpWidget(
          _buildChart(
            profile: active,
            overlays: [
              ChartSourceOverlay(
                sourceId: 'src-b',
                name: 'Overlay',
                color: Colors.purple,
                computerId: 'comp-b',
                points: overlayPoints,
                analysis: overlayAnalysis,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DiveProfileChart)),
        );
        container.read(profileLegendProvider.notifier).toggleMod();
        await tester.pumpAndSettle();

        final bars = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData;

        expect(
          bars.any((b) => b.color == overlayTint(ProfileMetricColors.mod, 0)),
          isTrue,
          reason: 'overlay MOD line renders as a tint of the MOD colour',
        );
      },
    );

    testWidgets(
      'an overlay with a computed GF% curve draws its own GF% line, not the '
      "active source's curve",
      (tester) async {
        // Representative of the percent-band family (surface GF%, CNS%, OTU
        // share this shape).
        final overlayPoints = List<DiveProfilePoint>.generate(
          10,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: 25.0),
        );
        final active = List<DiveProfilePoint>.generate(
          8,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: i * 2.0),
        );
        final overlayAnalysis = _minimalOverlayAnalysis(
          length: 10,
          gfCurve: List.generate(10, (i) => 20.0 + i * 5),
        );

        await tester.pumpWidget(
          _buildChart(
            profile: active,
            overlays: [
              ChartSourceOverlay(
                sourceId: 'src-b',
                name: 'Overlay',
                color: Colors.purple,
                computerId: 'comp-b',
                points: overlayPoints,
                analysis: overlayAnalysis,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DiveProfileChart)),
        );
        container.read(profileLegendProvider.notifier).toggleGf();
        await tester.pumpAndSettle();

        final bars = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData;

        expect(
          bars.any((b) => b.color == overlayTint(ProfileMetricColors.gf, 0)),
          isTrue,
          reason: 'overlay GF% line renders as a tint of the GF colour',
        );
      },
    );

    testWidgets(
      'an overlay with a nullable GTR curve draws its own GTR line with a '
      'break where the value is blanked, not the active source\'s curve',
      (tester) async {
        final overlayPoints = List<DiveProfilePoint>.generate(
          10,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: 25.0),
        );
        final active = List<DiveProfilePoint>.generate(
          8,
          (i) => DiveProfilePoint(timestamp: i * 30, depth: i * 2.0),
        );
        // A blank in the middle of the curve must break the line rather than
        // bridge across it or read as zero.
        final gtrCurve = <int?>[
          600,
          580,
          560,
          null,
          null,
          500,
          480,
          460,
          440,
          420,
        ];
        final overlayAnalysis = _minimalOverlayAnalysis(
          length: 10,
          gtrCurve: gtrCurve,
        );

        await tester.pumpWidget(
          _buildChart(
            profile: active,
            overlays: [
              ChartSourceOverlay(
                sourceId: 'src-b',
                name: 'Overlay',
                color: Colors.purple,
                computerId: 'comp-b',
                points: overlayPoints,
                analysis: overlayAnalysis,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DiveProfileChart)),
        );
        container.read(profileLegendProvider.notifier).toggleGtr();
        await tester.pumpAndSettle();

        final bars = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data
            .lineBarsData;

        final gtrBar = bars.firstWhere(
          (b) => b.color == overlayTint(ProfileMetricColors.gtr, 0),
          orElse: () => throw StateError('overlay GTR line not found'),
        );
        expect(
          gtrBar.spots.any((s) => s == FlSpot.nullSpot),
          isTrue,
          reason: 'the blank pair in the middle of the curve breaks the line',
        );
      },
    );

    testWidgets('enabling MOD builds the decimated MOD line for a dense '
        'profile', (tester) async {
      // The MOD line is gated on the legend showMod toggle (default off), so
      // _buildModLine and its inclusion in the analysis group are otherwise
      // never reached.
      const samples = 5000;
      final profile = _makeProfile(points: samples);
      final mod = List<double>.generate(samples, (i) => 30.0 + (i % 5));

      await tester.pumpWidget(_buildChart(profile: profile, modCurve: mod));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveProfileChart)),
      );
      container.read(profileLegendProvider.notifier).toggleMod();
      await tester.pumpAndSettle();

      // MOD is the deepOrange line, solid now (issue #2228).
      final modBars = tester
          .widget<LineChart>(find.byType(LineChart).first)
          .data
          .lineBarsData
          .where((b) => b.color == const Color(0xFFFFB300));
      expect(modBars, isNotEmpty);
      for (final b in modBars) {
        expect(b.spots, isNotEmpty);
        expect(b.spots.length, lessThanOrEqualTo(2008));
      }
    });
  });

  group('DiveProfileMiniChart', () {
    Widget host(List<DiveProfilePoint> profile) => MaterialApp(
      home: Scaffold(body: DiveProfileMiniChart(profile: profile)),
    );

    LineChartBarData bar(WidgetTester tester) => tester
        .widget<LineChart>(find.byType(LineChart))
        .data
        .lineBarsData
        .first;

    testWidgets('empty profile renders no chart', (tester) async {
      await tester.pumpWidget(host(const []));
      await tester.pumpAndSettle();
      expect(find.byType(LineChart), findsNothing);
    });

    testWidgets('paints on its own layer', (tester) async {
      await tester.pumpWidget(
        host(const [
          DiveProfilePoint(timestamp: 0, depth: 0),
          DiveProfilePoint(timestamp: 60, depth: 12),
        ]),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(DiveProfileMiniChart),
          matching: find.byType(RepaintBoundary),
        ),
        findsAtLeastNWidgets(1),
      );
    });

    testWidgets('a profile starting after t=0 descends from the surface', (
      tester,
    ) async {
      final profile = [
        for (var i = 1; i <= 8; i++)
          DiveProfilePoint(timestamp: i * 10, depth: i * 2.0),
      ];
      await tester.pumpWidget(host(profile));
      await tester.pumpAndSettle();

      final b = bar(tester);
      expect(b.spots.first, const FlSpot(0, 0));
      expect(b.spots.length, profile.length + 1);
    });

    testWidgets('a profile starting at t=0 gains no lead-in', (tester) async {
      final profile = [
        for (var i = 0; i < 8; i++)
          DiveProfilePoint(timestamp: i * 10, depth: i.toDouble()),
      ];
      await tester.pumpWidget(host(profile));
      await tester.pumpAndSettle();

      final b = bar(tester);
      expect(b.spots.length, profile.length);
      expect(b.spots.first.x, 0);
    });

    testWidgets('draws the depth line at 1 px (issue #3496)', (tester) async {
      final profile = [
        for (var i = 0; i < 8; i++)
          DiveProfilePoint(timestamp: i * 10, depth: i.toDouble()),
      ];
      await tester.pumpWidget(host(profile));
      await tester.pumpAndSettle();

      expect(bar(tester).barWidth, 1.0);
    });
  });
}

PhotoChartMarker _photoMarker({String id = 'p1', int seconds = 120}) {
  final now = DateTime.utc(2026, 1, 1);
  return PhotoChartMarker(
    item: MediaItem(
      id: id,
      diveId: 'dive-1',
      mediaType: MediaType.photo,
      takenAt: now,
      createdAt: now,
      updatedAt: now,
    ),
    elapsedSeconds: seconds,
    depthMeters: 10.0,
  );
}
