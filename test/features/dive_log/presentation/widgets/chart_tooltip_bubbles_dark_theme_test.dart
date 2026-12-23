import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/chart_tooltip_colors.dart';
import 'package:submersion/features/dive_log/presentation/widgets/sac_time_overlays.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_tooltip_bubble.dart';

/// The SAC and tissue charts' hover bubbles on the dive details page stay
/// dark in a dark theme rather than taking the theme's near-white
/// inverseSurface (issue #6068).
void main() {
  Widget host(Widget child) => MaterialApp(
    theme: ThemeData(brightness: Brightness.dark),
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
    expect(
      (box.decoration as BoxDecoration).color,
      ChartTooltipColors.background,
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
    final text = tester.widget<Text>(find.text('TC 1'));
    expect(text.style?.color, ChartTooltipColors.text);
    expect(text.style?.fontSize, 11);
  });
}
