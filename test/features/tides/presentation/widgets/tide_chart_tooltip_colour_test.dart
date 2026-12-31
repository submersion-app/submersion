import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/chart_tooltip_colors.dart';
import 'package:submersion/core/tide/entities/tide_extremes.dart';
import 'package:submersion/core/tide/entities/tide_prediction.dart';
import 'package:submersion/features/tides/presentation/widgets/tide_chart.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The tide chart's hover bubble stays dark in a dark theme rather than
/// taking the theme's near-white inverseSurface (issue #6068).
void main() {
  testWidgets('the touch tooltip is dark with light text', (tester) async {
    final now = DateTime.utc(2026, 1, 15, 22);
    final start = DateTime.utc(2026, 1, 15, 12);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 800,
              child: TideChart(
                predictions: [
                  for (var i = 0; i <= 48; i++)
                    TidePrediction(
                      time: start.add(Duration(minutes: 30 * i)),
                      heightMeters: 1.4 + math.sin(i * math.pi / 12),
                    ),
                ],
                extremes: [
                  TideExtreme(
                    type: TideExtremeType.high,
                    time: DateTime.utc(2026, 1, 16, 1),
                    heightMeters: 2.4,
                  ),
                  TideExtreme(
                    type: TideExtremeType.low,
                    time: DateTime.utc(2026, 1, 16, 7),
                    heightMeters: 0.4,
                  ),
                ],
                now: now,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final data = tester.widget<LineChart>(find.byType(LineChart)).data;
    final curve = data.lineBarsData.first;
    final spot = LineBarSpot(curve, 0, curve.spots.first);
    final tooltip = data.lineTouchData.touchTooltipData;

    expect(tooltip.getTooltipColor(spot), ChartTooltipColors.background);
    expect(tooltip.tooltipBorder.color, ChartTooltipColors.outline);
    final item = tooltip.getTooltipItems([spot]).single!;
    // The height reads at full strength, the time and date a step quieter.
    expect(item.children![0].style?.color, ChartTooltipColors.text);
    expect(
      item.textStyle.color,
      ChartTooltipColors.text.withValues(alpha: 0.7),
    );
  });
}
