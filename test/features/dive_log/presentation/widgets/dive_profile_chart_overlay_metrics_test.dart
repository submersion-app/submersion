/// Combined-dive overlay coverage for every per-metric tooltip row and chart
/// line the profile chart draws from [ChartSourceOverlay.analysis] (deco
/// stops, ceiling, NDL, TTS, ppO2/ppN2/ppHe, MOD, density, GF%, surface GF%,
/// mean depth, GTR, CNS%, OTU). Each metric follows the same shape in the
/// widget: `if (_showX) { for (overlay in widget.overlays) { read
/// overlay.analysis?.xCurve via _overlayIndexAt, emit a row } }`, mirrored in
/// both the external tooltip ([DiveProfileChart.onTooltipData]) and the
/// in-chart tooltip bubble (fl_chart's getTooltipItems). This file exercises
/// every metric through both paths with a single overlay+active pair, rather
/// than repeating the harness per metric across many small files.
library;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/ascent_rate_calculator.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/deco_stop_band.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

const _n = 20;

List<DiveProfilePoint> _profile() => List.generate(
  _n,
  (i) => DiveProfilePoint(
    timestamp: i * 30,
    depth: i < _n / 2 ? i * 2.0 : (_n - i) * 2.0,
  ),
);

/// Every curve populated, all index-aligned with a 20-point overlay profile.
/// Values are deliberately distinct from any active-source curve so a test
/// asserting on the overlay's own value cannot pass by accident against the
/// active row instead.
ProfileAnalysis _fullOverlayAnalysis() {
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
    // Dips to 0 every 5th sample so the overlay ceiling LINE (not just the
    // tooltip row) exercises its break/resume logic (pendingBreak, then a
    // null-spot when the curve resumes positive).
    ceilingCurve: List.generate(_n, (i) => i % 5 == 0 ? 0.0 : 3.0 + (i % 4)),
    decoStopCurve: List.generate(_n, (i) => 6.0 + (i % 3)),
    // Covers all three NDL tooltip branches: over-max (i<3), a normal
    // countdown (3<=i<10), and in-deco (i>=10).
    ndlCurve: List.generate(
      _n,
      (i) => i < 3 ? 4000 : (i < 10 ? 900 - i * 30 : -1),
    ),
    decoStatuses: const [],
    o2Exposure: const O2Exposure(otu: 0),
    ppO2Curve: List.generate(_n, (i) => 1.1 + i * 0.01),
    ppN2Curve: List.generate(_n, (i) => 2.2 + i * 0.01),
    ppHeCurve: List.generate(_n, (i) => 0.4 + i * 0.01),
    modCurve: List.generate(_n, (i) => 40.0 + i * 0.5),
    densityCurve: List.generate(_n, (i) => 3.3 + i * 0.05),
    gfCurve: List.generate(_n, (i) => 25.0 + i),
    surfaceGfCurve: List.generate(_n, (i) => 35.0 + i),
    meanDepthCurve: List.generate(_n, (i) => 12.0 + i * 0.2),
    ttsCurve: List.generate(_n, (i) => i < 10 ? 0 : (20 - i) * 60),
    gtrCurve: List.generate(_n, (i) => i == 5 ? null : 1200 - i * 30),
    cnsCurve: List.generate(_n, (i) => 4.0 + i * 0.5),
    otuCurve: List.generate(_n, (i) => 1.0 + i * 0.3),
    maxDepth: 20,
    averageDepth: 10,
    maxDepthTimestamp: 300,
    durationSeconds: _n * 30,
  );
}

Widget _harness({
  bool tooltipBelow = true,
  void Function(List<TooltipRow>? rows)? onTooltipData,
  double width = 400,
  ProfileAnalysis? overlayAnalysis,
  List<double>? decoStopCurve,
  bool? hasComputerStopInfo,
}) {
  return ProviderScope(
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SizedBox(
          width: width,
          height: 300,
          child: DiveProfileChart(
            profile: _profile(),
            decoStopCurve: decoStopCurve,
            hasComputerStopInfo: hasComputerStopInfo,
            overlays: [
              ChartSourceOverlay(
                sourceId: 'src-b',
                name: 'Overlay',
                color: Colors.purple,
                computerId: 'comp-b',
                points: _profile(),
                analysis: overlayAnalysis ?? _fullOverlayAnalysis(),
              ),
            ],
            tooltipPresentation: tooltipBelow
                ? TooltipPresentation.external
                : TooltipPresentation.inChart,
            onTooltipData: onTooltipData,
          ),
        ),
      ),
    ),
  );
}

/// Toggle every legend metric the overlay renderers gate on, so their
/// per-metric blocks run for both the tooltip rows and the chart lines.
/// Ceiling, deco stops and NDL are deliberately NOT toggled here: all three
/// default to visible (via AppSettings.showCeilingOnProfile /
/// showDecoStopsOnProfile / showNdlOnProfile, all true), so toggling them
/// would turn them OFF.
void _enableAllOverlayMetrics(ProfileLegend notifier) {
  notifier
    ..togglePpO2()
    ..togglePpN2()
    ..togglePpHe()
    ..toggleMod()
    ..toggleDensity()
    ..toggleGf()
    ..toggleSurfaceGf()
    ..toggleMeanDepth()
    ..toggleTts()
    ..toggleGtr()
    ..toggleCns()
    ..toggleOtu();
}

void main() {
  group('DiveProfileChart overlay metrics - external tooltip', () {
    testWidgets('an overlay with its computer\'s stops marks its own ceiling '
        'as calculated, in the legend and the tooltip (#2552)', (tester) async {
      List<TooltipRow>? rows;
      await tester.pumpWidget(
        _harness(
          width: 1800,
          onTooltipData: (r) => rows = r,
          overlayAnalysis: _fullOverlayAnalysis().copyWith(
            computerStopsWithCalculatedCeiling: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ceiling (calc) · Overlay'), findsOneWidget);

      final data = tester.widget<LineChart>(find.byType(LineChart).first).data;
      final depthBar = data.lineBarsData.first;
      data.lineTouchData.touchCallback!(
        FlPanDownEvent(DragDownDetails()),
        LineTouchResponse(
          touchLocation: Offset.zero,
          touchChartCoordinate: Offset.zero,
          lineBarSpots: <TouchLineBarSpot>[
            TouchLineBarSpot(depthBar, 0, depthBar.spots[5], 5),
          ],
        ),
      );

      final labels = rows!.map((r) => r.label);
      expect(labels, contains('Ceiling (calc) · Overlay'));
      expect(labels, isNot(contains('Ceiling · Overlay')));
    });

    testWidgets(
      'every toggled metric emits an overlay row labelled "<metric> · '
      '<overlay name>"',
      (tester) async {
        List<TooltipRow>? rows;
        await tester.pumpWidget(
          _harness(tooltipBelow: true, onTooltipData: (r) => rows = r),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DiveProfileChart)),
        );
        _enableAllOverlayMetrics(
          container.read(profileLegendProvider.notifier),
        );
        await tester.pumpAndSettle();

        final data = tester
            .widget<LineChart>(find.byType(LineChart).first)
            .data;
        final depthBar = data.lineBarsData.first;
        final touchedSpot = depthBar.spots[5];

        data.lineTouchData.touchCallback!(
          FlPanDownEvent(DragDownDetails()),
          LineTouchResponse(
            touchLocation: Offset.zero,
            touchChartCoordinate: Offset.zero,
            lineBarSpots: <TouchLineBarSpot>[
              TouchLineBarSpot(depthBar, 0, touchedSpot, 5),
            ],
          ),
        );

        expect(rows, isNotNull);
        final byLabel = {for (final r in rows!) r.label: r.value};

        final l10n = AppLocalizations.of(
          tester.element(find.byType(DiveProfileChart)),
        );
        for (final label in <String>[
          '${l10n.diveLog_tooltip_ceiling} · Overlay',
          '${l10n.diveLog_tooltip_decoStop} · Overlay',
          '${l10n.diveLog_tooltip_ndl} · Overlay',
          '${l10n.diveLog_tooltip_ppO2} · Overlay',
          '${l10n.diveLog_tooltip_ppN2} · Overlay',
          '${l10n.diveLog_tooltip_ppHe} · Overlay',
          '${l10n.diveLog_tooltip_mod} · Overlay',
          '${l10n.diveLog_tooltip_density} · Overlay',
          '${l10n.diveLog_tooltip_gfPercent} · Overlay',
          '${l10n.diveLog_tooltip_srfGf} · Overlay',
          '${l10n.diveLog_tooltip_mean} · Overlay',
          '${l10n.diveLog_tooltip_tts} · Overlay',
          '${l10n.diveLog_tooltip_gtr} · Overlay',
          '${l10n.diveLog_tooltip_cns} · Overlay',
          '${l10n.diveLog_tooltip_otu} · Overlay',
        ]) {
          expect(byLabel.containsKey(label), isTrue, reason: 'missing $label');
          expect(byLabel[label], isNotNull);
        }

        // The single touch above lands on a mid-profile sample (NDL
        // counting down normally, TTS still 0). Touch the first and last
        // samples too, to cover the NDL "over max"/"in deco" branches and
        // the TTS "> 0" branch, all specific to this external-tooltip path
        // (the in-chart tooltip below is a structurally identical but
        // separate code path with its own coverage).
        void touch(int spotIndex) {
          data.lineTouchData.touchCallback!(
            FlPanDownEvent(DragDownDetails()),
            LineTouchResponse(
              touchLocation: Offset.zero,
              touchChartCoordinate: Offset.zero,
              lineBarSpots: <TouchLineBarSpot>[
                TouchLineBarSpot(depthBar, 0, depthBar.spots[spotIndex], 0),
              ],
            ),
          );
        }

        touch(1); // ndlCurve[0] = 4000: NDL "over max" branch.
        expect(rows, isNotNull);
        expect(
          rows!.any((r) => r.label == '${l10n.diveLog_tooltip_ndl} · Overlay'),
          isTrue,
        );

        touch(15); // ndlCurve[14] < 0 (deco) and ttsCurve[14] > 0.
        expect(rows, isNotNull);
        final lateRows = {for (final r in rows!) r.label: r.value};
        expect(
          lateRows['${l10n.diveLog_tooltip_ndl} · Overlay'],
          l10n.diveLog_playbackStats_deco,
        );
        expect(lateRows['${l10n.diveLog_tooltip_tts} · Overlay'], isNotNull);
      },
    );
  });

  group('DiveProfileChart overlay metrics - in-chart tooltip', () {
    testWidgets(
      'sweeping the chart with every metric toggled on builds the in-chart '
      'tooltip for every overlay branch without throwing',
      (tester) async {
        await tester.pumpWidget(_harness(tooltipBelow: false));
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DiveProfileChart)),
        );
        _enableAllOverlayMetrics(
          container.read(profileLegendProvider.notifier),
        );
        await tester.pumpAndSettle();

        final chartFinder = find.byType(LineChart);

        // The RenderBox is re-fetched every iteration rather than cached
        // before the loop: a hover/hold can rebuild the chart with a fresh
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
          expect(tester.takeException(), isNull);
        }

        expect(find.byType(LineChart), findsOneWidget);
      },
    );
  });

  group('DiveProfileChart overlay metrics - inline legend', () {
    testWidgets('lists the overlay\'s traces per computer beside the active '
        'source\'s', (tester) async {
      // The legend only renders entries it has measured room for, and the
      // per-computer labels are long - doubly so under the test font, where
      // every glyph is a full em square. Widen the harness so this test
      // exercises which entries are produced, not how many survive
      // truncation at the default 400px.
      tester.view.physicalSize = const Size(2400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_harness(width: 1800));
      await tester.pumpAndSettle();

      // Depth is only listed on multi-source dives; the harness passes no
      // computer names, so the active source's entry stays unsuffixed.
      expect(find.text('Depth'), findsOneWidget);
      expect(find.text('Depth · Overlay'), findsOneWidget);
      // Ceiling defaults to visible and the overlay analysis has a ceiling.
      expect(find.text('Ceiling · Overlay'), findsOneWidget);
      // TTS is off by default, so neither source lists it yet.
      expect(find.text('TTS · Overlay'), findsNothing);

      final container = tester.element(find.byType(LineChart));
      final notifier = ProviderScope.containerOf(
        container,
      ).read(profileLegendProvider.notifier);
      notifier.toggleTts();
      await tester.pumpAndSettle();

      expect(find.text('TTS · Overlay'), findsOneWidget);
    });
  });

  testWidgets('overlay partial-pressure lines are straight between samples, '
      'so a gas switch cannot overshoot (#577)', (tester) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DiveProfileChart)),
    );
    container.read(profileLegendProvider.notifier)
      ..togglePpO2()
      ..togglePpN2()
      ..togglePpHe()
      ..toggleDensity();
    await tester.pumpAndSettle();

    final bars = tester
        .widget<LineChart>(find.byType(LineChart).first)
        .data
        .lineBarsData;
    bool dashed(LineChartBarData bar, List<int> dash) =>
        bar.dashArray != null &&
        bar.dashArray!.length == dash.length &&
        bar.dashArray![0] == dash[0] &&
        bar.dashArray![1] == dash[1];

    for (final dash in const [
      [5, 3], // ppO2
      [4, 2], // ppN2
      [3, 3], // ppHe
    ]) {
      final overlayBars = bars.where((b) => dashed(b, dash)).toList();
      expect(overlayBars, hasLength(1), reason: 'dash $dash');
      expect(overlayBars.single.isCurved, isFalse, reason: 'dash $dash');
    }
    // Other overlay band metrics keep their smoothing.
    final density = bars.where((b) => dashed(b, const [5, 2])).toList();
    expect(density, hasLength(1));
    expect(density.single.isCurved, isTrue);
  });

  // Beside a source with computer deco data the switch stays on DC, so the
  // calculated stops of a source without any must not be drawn (#5288).
  for (final (name, activeHas, overlayHas, overlayShown, activeShown) in [
    ('overlay without deco data', true, false, false, true),
    ('active source without deco data', false, true, true, false),
    ('both without deco data', false, false, true, true),
    ('both with deco data', true, true, true, true),
  ]) {
    testWidgets('deco stops on DC: $name', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      List<TooltipRow>? rows;
      await tester.pumpWidget(
        _harness(
          onTooltipData: (r) => rows = r,
          decoStopCurve: List.filled(_n, 3.0),
          hasComputerStopInfo: activeHas,
          overlayAnalysis: _fullOverlayAnalysis().copyWith(
            hasComputerStopInfo: overlayHas,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final data = tester.widget<LineChart>(find.byType(LineChart).first).data;
      final depthBar = data.lineBarsData.first;
      data.lineTouchData.touchCallback!(
        FlPanDownEvent(DragDownDetails()),
        LineTouchResponse(
          touchLocation: Offset.zero,
          touchChartCoordinate: Offset.zero,
          lineBarSpots: <TouchLineBarSpot>[
            TouchLineBarSpot(depthBar, 0, depthBar.spots[5], 0),
          ],
        ),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(DiveProfileChart)),
      );
      final labels = {for (final r in rows!) r.label};

      expect(labels.contains(l10n.diveLog_tooltip_decoStop), activeShown);
      expect(
        labels.contains('${l10n.diveLog_tooltip_decoStop} · Overlay'),
        overlayShown,
      );
    });
  }

  testWidgets(
    'the deco stop dot goes when the touched stop is hidden (#5288)',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Widget harness({required bool overlayHas}) => _harness(
        onTooltipData: (_) {},
        decoStopCurve: List.filled(_n, 3.0),
        hasComputerStopInfo: false,
        overlayAnalysis: _fullOverlayAnalysis().copyWith(
          hasComputerStopInfo: overlayHas,
        ),
      );
      final dot = find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.constraints == BoxConstraints.tight(const Size.square(10)) &&
            w.decoration ==
                const BoxDecoration(
                  color: decoStopBandColor,
                  shape: BoxShape.circle,
                ),
      );
      await tester.pumpWidget(harness(overlayHas: false));
      await tester.pumpAndSettle();

      final data = tester.widget<LineChart>(find.byType(LineChart).first).data;
      final depthBar = data.lineBarsData.first;
      data.lineTouchData.touchCallback!(
        FlPanDownEvent(DragDownDetails()),
        LineTouchResponse(
          touchLocation: Offset.zero,
          touchChartCoordinate: Offset.zero,
          lineBarSpots: <TouchLineBarSpot>[
            TouchLineBarSpot(depthBar, 0, depthBar.spots[5], 0),
          ],
        ),
      );
      await tester.pump();
      expect(dot, findsOneWidget);

      await tester.pumpWidget(harness(overlayHas: true));
      await tester.pump();
      expect(dot, findsNothing);
    },
  );
}
