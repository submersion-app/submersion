import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/ascent_rate_calculator.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Past the NDL with no stop in the band, the NDL row says so instead of a
/// bare DECO that reads like a stop is owed.
const _n = 20;

List<DiveProfilePoint> _profile() => List.generate(
  _n,
  (i) => DiveProfilePoint(
    timestamp: i * 30,
    depth: i < _n / 2 ? i * 2.0 : (_n - i) * 2.0,
  ),
);

// In deco from sample 8; a stop only from sample 12.
final _ndl = [for (var i = 0; i < _n; i++) i < 8 ? 600 : -1];
final _stops = [for (var i = 0; i < _n; i++) i < 12 ? 0.0 : 3.0];

ProfileAnalysis _overlayAnalysis() => ProfileAnalysis(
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
  decoStopCurve: _stops,
  ndlCurve: _ndl,
  decoStatuses: const [],
  o2Exposure: const O2Exposure(otu: 0),
  ppO2Curve: List.filled(_n, 1.2),
  maxDepth: 20,
  averageDepth: 10,
  maxDepthTimestamp: 300,
  durationSeconds: _n * 30,
);

Future<Map<String, String> Function(int)> _pump(
  WidgetTester tester, {
  bool decoIsPlanned = true,
  ProfileAnalysis? overlay,
}) async {
  List<TooltipRow>? rows;
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 1200,
            height: 300,
            child: DiveProfileChart(
              profile: _profile(),
              ndlCurve: _ndl,
              decoStopCurve: _stops,
              decoIsPlanned: decoIsPlanned,
              overlays: [
                ChartSourceOverlay(
                  sourceId: 'src-b',
                  name: 'Overlay',
                  color: Colors.purple,
                  computerId: 'comp-b',
                  points: _profile(),
                  analysis: overlay ?? _overlayAnalysis(),
                ),
              ],
              tooltipPresentation: TooltipPresentation.external,
              onTooltipData: (r) => rows = r,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (index) {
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
    return {for (final r in rows!) r.label: r.value};
  };
}

void main() {
  testWidgets('NDL reads deco without a stop where the band holds none', (
    tester,
  ) async {
    final touch = await _pump(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(DiveProfileChart)),
    );
    final ndl = l10n.diveLog_tooltip_ndl;
    final overlayNdl = '$ndl · Overlay';

    final noStop = touch(10);
    expect(noStop[ndl], l10n.diveLog_tooltip_ndlDecoNoStop);
    expect(noStop[overlayNdl], l10n.diveLog_tooltip_ndlDecoNoStop);

    final withStop = touch(14);
    expect(withStop[ndl], l10n.diveLog_playbackStats_deco);
    expect(withStop[overlayNdl], l10n.diveLog_playbackStats_deco);
  });

  // A computer's band is empty also where it was in deco and named no stop,
  // and a computer's NDL in deco says nothing of the plan's stops.
  for (final (name, overlay) in [
    ('stops', _overlayAnalysis().copyWith(decoStopsFromComputer: true)),
    ('NDL', _overlayAnalysis().copyWith(recordedNdlCurve: _ndl)),
  ]) {
    testWidgets('NDL reads deco without the plan where the computer\'s $name '
        'are drawn', (tester) async {
      final touch = await _pump(tester, decoIsPlanned: false, overlay: overlay);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(DiveProfileChart)),
      );
      final ndl = l10n.diveLog_tooltip_ndl;

      final noStop = touch(10);
      expect(noStop[ndl], l10n.diveLog_playbackStats_deco);
      expect(noStop['$ndl · Overlay'], l10n.diveLog_playbackStats_deco);
    });
  }
}
