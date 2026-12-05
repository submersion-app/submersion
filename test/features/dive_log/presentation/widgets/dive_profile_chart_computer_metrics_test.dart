import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/deco/ascent_rate_calculator.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_metric_bands.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// On DC the profile draws what each computer recorded: a computer without a
/// metric draws no line beside one that has it, and gaps stay empty (#5299).
const _n = 20;

List<DiveProfilePoint> _profile() => List.generate(
  _n,
  (i) => DiveProfilePoint(
    timestamp: i * 30,
    depth: i < _n / 2 ? i * 2.0 : (_n - i) * 2.0,
  ),
);

ProfileAnalysis _overlayAnalysis(Set<ComputerMetric> recorded) =>
    ProfileAnalysis(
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
      ceilingCurve: List.filled(_n, 0.0),
      ndlCurve: List.filled(_n, 900),
      decoStatuses: const [],
      o2Exposure: const O2Exposure(otu: 0),
      ppO2Curve: List.filled(_n, 1.2),
      ttsCurve: List.filled(_n, 120),
      gtrCurve: List.filled(_n, 1200),
      cnsCurve: List.filled(_n, 8.0),
      maxDepth: 20,
      averageDepth: 10,
      maxDepthTimestamp: 300,
      durationSeconds: _n * 30,
      recordedComputerMetrics: recorded,
    );

Widget _harness({
  required void Function(List<TooltipRow>? rows) onTooltipData,
  Set<ComputerMetric>? activeRecorded,
  ProfileAnalysis? overlay,
  List<int?>? ndlCurve,
  List<int?>? ttsCurve,
  List<double?>? cnsCurve,
  List<DiveProfilePoint>? profile,
  List<int?>? gtrCurve,
}) => ProviderScope(
  child: MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SizedBox(
        width: 1200,
        height: 300,
        child: DiveProfileChart(
          profile: profile ?? _profile(),
          ndlCurve: ndlCurve ?? List.filled(_n, 600),
          ttsCurve: ttsCurve ?? List.filled(_n, 60),
          gtrCurve: gtrCurve ?? List.filled(_n, 900),
          cnsCurve: cnsCurve ?? List.filled(_n, 5.0),
          recordedComputerMetrics: activeRecorded,
          overlays: [
            if (overlay != null)
              ChartSourceOverlay(
                sourceId: 'src-b',
                name: 'Overlay',
                color: Colors.purple,
                computerId: 'comp-b',
                points: _profile(),
                analysis: overlay,
              ),
          ],
          tooltipPresentation: TooltipPresentation.external,
          onTooltipData: onTooltipData,
        ),
      ),
    ),
  ),
);

Future<void> _showAll(WidgetTester tester) async {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(DiveProfileChart)),
  );
  container.read(profileLegendProvider.notifier)
    ..toggleTts()
    ..toggleGtr()
    ..toggleCns();
  await tester.pumpAndSettle();
}

void _touch(WidgetTester tester, int index) {
  final data = tester.widget<LineChart>(find.byType(LineChart).first).data;
  final depthBar = data.lineBarsData.first;
  data.lineTouchData.touchCallback!(
    FlPanDownEvent(DragDownDetails()),
    LineTouchResponse(
      touchLocation: Offset.zero,
      touchChartCoordinate: Offset.zero,
      lineBarSpots: <TouchLineBarSpot>[
        TouchLineBarSpot(depthBar, 0, depthBar.spots[index], 0),
      ],
    ),
  );
}

String _label(AppLocalizations l10n, ComputerMetric metric) => switch (metric) {
  ComputerMetric.ndl => l10n.diveLog_tooltip_ndl,
  ComputerMetric.tts => l10n.diveLog_tooltip_tts,
  ComputerMetric.cns => l10n.diveLog_tooltip_cns,
  ComputerMetric.gtr => l10n.diveLog_tooltip_gtr,
};

void main() {
  for (final metric in ComputerMetric.values) {
    for (final (name, activeHas, overlayHas, activeShown, overlayShown) in [
      ('overlay without it', true, false, true, false),
      ('active source without it', false, true, false, true),
      ('neither with it', false, false, true, true),
      ('both with it', true, true, true, true),
    ]) {
      testWidgets('${metric.name} on DC: $name', (tester) async {
        List<TooltipRow>? rows;
        await tester.pumpWidget(
          _harness(
            onTooltipData: (r) => rows = r,
            activeRecorded: {if (activeHas) metric},
            overlay: _overlayAnalysis({if (overlayHas) metric}),
          ),
        );
        await tester.pumpAndSettle();
        await _showAll(tester);
        _touch(tester, 5);

        final l10n = AppLocalizations.of(
          tester.element(find.byType(DiveProfileChart)),
        );
        final labels = {for (final r in rows!) r.label};
        final label = _label(l10n, metric);

        expect(labels.contains(label), activeShown);
        expect(labels.contains('$label · Overlay'), overlayShown);
      });
    }
  }

  testWidgets('gaps in the active NDL, TTS and CNS read as unknown', (
    tester,
  ) async {
    List<TooltipRow>? rows;
    List<T?> gapped<T>(T value) => [
      for (var i = 0; i < _n; i++) i < _n / 2 ? null : value,
    ];
    await tester.pumpWidget(
      _harness(
        onTooltipData: (r) => rows = r,
        ndlCurve: gapped(600),
        ttsCurve: gapped(120),
        cnsCurve: gapped(12.0),
      ),
    );
    await tester.pumpAndSettle();
    await _showAll(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(DiveProfileChart)),
    );
    Map<String, String> values() => {for (final r in rows!) r.label: r.value};

    _touch(tester, 3);
    expect(values()[l10n.diveLog_tooltip_ndl], '-');
    expect(values()[l10n.diveLog_tooltip_tts], '-');
    expect(values()[l10n.diveLog_tooltip_cns], '-');

    _touch(tester, 15);
    expect(values()[l10n.diveLog_tooltip_ndl], '10:00');
    expect(values()[l10n.diveLog_tooltip_cns], '12.0%');
  });

  testWidgets('the lines leave the gaps out', (tester) async {
    await tester.pumpWidget(
      _harness(
        onTooltipData: (_) {},
        ndlCurve: [for (var i = 0; i < _n; i++) i >= 5 && i < 10 ? null : 600],
        cnsCurve: [for (var i = 0; i < _n; i++) i < 8 ? null : 12.0],
      ),
    );
    await tester.pumpAndSettle();
    await _showAll(tester);

    final bars = tester
        .widget<LineChart>(find.byType(LineChart).first)
        .data
        .lineBarsData;
    final xs = [
      for (final bar in bars)
        [
          for (final s in bar.spots)
            if (s != FlSpot.nullSpot) s.x,
        ],
    ];
    final ndlXs = [
      for (var i = 0; i < _n; i++)
        if (i < 5 || i >= 10) i * 30.0,
    ];
    final cnsXs = [for (var i = 8; i < _n; i++) i * 30.0];
    final ndl = bars[xs.indexWhere((x) => listEquals(x, ndlXs))];
    // Broken at the gap, not bridged across it.
    expect(ndl.spots, contains(FlSpot.nullSpot));
    expect(xs.any((x) => listEquals(x, cnsXs)), isTrue);
  });

  List<T?> midGap<T>(T value) => [
    for (var i = 0; i < _n; i++) i >= 5 && i < 10 ? null : value,
  ];

  bool brokenAt(LineChartBarData bar) {
    final xs = [for (final s in bar.spots) s == FlSpot.nullSpot ? null : s.x];
    final gap = xs.indexOf(null);
    // A break between the samples before and after the gap.
    return gap > 0 &&
        gap < xs.length - 1 &&
        xs[gap - 1]! < 5 * 30.0 &&
        xs[gap + 1]! >= 10 * 30.0;
  }

  testWidgets('the TTS and CNS lines break at a gap mid-dive', (tester) async {
    await tester.pumpWidget(
      _harness(
        onTooltipData: (_) {},
        ndlCurve: List.filled(_n, 600),
        ttsCurve: midGap(120),
        cnsCurve: midGap(12.0),
      ),
    );
    await tester.pumpAndSettle();
    await _showAll(tester);

    final bars = tester
        .widget<LineChart>(find.byType(LineChart).first)
        .data
        .lineBarsData;
    // TTS and CNS; NDL has no gap and stays unbroken.
    expect(bars.where(brokenAt).length, 2);
  });

  testWidgets('an overlay\'s NDL, TTS and CNS lines break at a gap', (
    tester,
  ) async {
    await tester.pumpWidget(
      _harness(
        onTooltipData: (_) {},
        overlay:
            _overlayAnalysis({
              ComputerMetric.ndl,
              ComputerMetric.tts,
              ComputerMetric.cns,
            }).copyWith(
              recordedNdlCurve: midGap(900),
              recordedTtsCurve: midGap(120),
              recordedCnsCurve: midGap(8.0),
            ),
      ),
    );
    await tester.pumpAndSettle();
    await _showAll(tester);

    final overlayBars = tester
        .widget<LineChart>(find.byType(LineChart).first)
        .data
        .lineBarsData
        .where(brokenAt);
    // NDL, TTS and CNS of the overlay, each broken across the gap.
    expect(overlayBars.length, 3);
  });

  testWidgets('a hidden active TTS line leaves the scale to the overlay', (
    tester,
  ) async {
    await tester.pumpWidget(
      _harness(
        onTooltipData: (_) {},
        activeRecorded: const {},
        overlay: _overlayAnalysis({ComputerMetric.tts}).copyWith(
          ttsCurve: [for (var i = 0; i < _n; i++) i < _n / 2 ? 3600 : 7200],
          recordedTtsCurve: [
            for (var i = 0; i < _n; i++) i < _n / 2 ? 3600 : 7200,
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _showAll(tester);

    final tts = tester
        .widget<LineChart>(find.byType(LineChart).first)
        .data
        .lineBarsData
        .singleWhere(
          (bar) =>
              listEquals(bar.dashArray, ProfileMetricBands.tts.dashArray) &&
              bar.spots.length >= _n,
        );
    final ys = {
      for (final s in tts.spots)
        if (s != FlSpot.nullSpot) s.y,
    };
    // On the 60 min floor both values would clamp to the top of the band.
    expect(ys.length, greaterThan(1));
  });

  testWidgets('an overlay with a longer TTS rescales the active TTS line', (
    tester,
  ) async {
    // The active source's solid lines, in drawing order.
    List<List<double>> activeLines() => [
      for (final bar
          in tester
              .widget<LineChart>(find.byType(LineChart).first)
              .data
              .lineBarsData)
        if (bar.dashArray == null)
          [
            for (final s in bar.spots)
              if (s != FlSpot.nullSpot) s.y,
          ],
    ];
    // Only the overlay's TTS changes, as when its analysis finishes loading
    // or is recomputed: the same sources, the same lines shown, the same
    // active curves.
    final profile = _profile();
    final ndl = List<int?>.filled(_n, 600);
    final tts = List<int?>.filled(_n, 1800);
    final gtr = List<int?>.filled(_n, 900);
    final cns = List<double?>.filled(_n, 5.0);
    Widget chart(int overlayTts) => _harness(
      onTooltipData: (_) {},
      activeRecorded: const {ComputerMetric.tts},
      profile: profile,
      ndlCurve: ndl,
      ttsCurve: tts,
      gtrCurve: gtr,
      cnsCurve: cns,
      overlay: _overlayAnalysis({
        ComputerMetric.tts,
      }).copyWith(recordedTtsCurve: List.filled(_n, overlayTts)),
    );

    await tester.pumpWidget(chart(600));
    await tester.pumpAndSettle();
    await _showAll(tester);
    final before = activeLines();

    await tester.pumpWidget(chart(7200));
    await tester.pumpAndSettle();

    // A 2 h TTS beside it lifts the shared scale, so the active 30 min line
    // moves up the band with the overlay's.
    expect(activeLines().take(before.length).toList(), isNot(before));
  });
}
