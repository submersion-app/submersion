import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/constants/buhlmann_coefficients.dart';
import 'package:submersion/core/theme/chart_tooltip_colors.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart'
    show TooltipRow;
import 'package:submersion/features/dive_log/presentation/widgets/profile_cursor_tooltip.dart';
import 'package:submersion/features/dive_log/presentation/widgets/sac_time_overlays.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_pressure_bar_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_tooltip_bubble.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The SAC and tissue charts' hover bubbles on the dive details page stay
/// dark in a dark theme rather than taking the theme's near-white
/// inverseSurface (issue #6068).
void main() {
  Widget host(Widget child) => MaterialApp(
    theme: ThemeData(brightness: Brightness.dark),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('the SAC chart bubble is dark with light text', (tester) async {
    await tester.pumpWidget(host(const SacChartTooltip(text: '14 L/min')));

    final box = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byType(SacChartTooltip),
        matching: find.byType(DecoratedBox),
      ),
    );
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.color, ChartTooltipColors.background);
    expect(
      (decoration.border! as Border).top.color,
      ChartTooltipColors.outline,
    );
    expect(
      tester.widget<Text>(find.text('14 L/min')).style?.color,
      ChartTooltipColors.text,
    );
  });

  testWidgets('the tissue chart bubble is dark with light text', (
    tester,
  ) async {
    await tester.pumpWidget(host(const TissueTooltipBubble(message: 'TC 1')));

    final material = tester.widget<Material>(
      find.descendant(
        of: find.byType(TissueTooltipBubble),
        matching: find.byType(Material),
      ),
    );
    expect(material.color, ChartTooltipColors.background);
    expect(
      (material.shape! as RoundedRectangleBorder).side.color,
      ChartTooltipColors.outline,
    );
    final text = tester.widget<Text>(find.text('TC 1'));
    expect(text.style?.color, ChartTooltipColors.text);
    expect(text.style?.fontSize, 11);
  });

  testWidgets('the full-screen profile card has the same edge', (tester) async {
    await tester.pumpWidget(
      host(
        const TooltipCard(
          rows: [
            TooltipRow(label: 'Depth', value: '12 m', bulletColor: Colors.blue),
          ],
          maxWidth: 400,
          shortSideForCap: 400,
          hardMaxHeight: 400,
        ),
      ),
    );

    final box = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(TooltipCard),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.color, ChartTooltipColors.background);
    expect(
      (decoration.border! as Border).top.color,
      ChartTooltipColors.outline,
    );
  });

  testWidgets('the tissue bar chart popup matches the heat map bubble, not '
      'the near-white Material default', (tester) async {
    final algorithm = BuhlmannAlgorithm()
      ..calculateSegment(
        depthMeters: 30,
        durationSeconds: 20 * 60,
        fN2: airN2Fraction,
        fHe: 0.0,
      );
    await tester.pumpWidget(
      host(
        TissuePressureBarChart(
          status: algorithm.getDecoStatus(currentDepth: 30),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tooltips = tester.widgetList<Tooltip>(find.byType(Tooltip)).toList();
    expect(tooltips, hasLength(16));
    for (final tooltip in tooltips) {
      final decoration = tooltip.decoration! as BoxDecoration;
      expect(decoration.color, ChartTooltipColors.background);
      expect(
        (decoration.border! as Border).top.color,
        ChartTooltipColors.outline,
      );
      expect(tooltip.textStyle?.color, ChartTooltipColors.text);
    }
  });
}
