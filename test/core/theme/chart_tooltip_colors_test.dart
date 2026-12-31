import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/chart_tooltip_colors.dart';
import 'package:submersion/core/theme/contrast_ratio.dart';

/// Chart hover readouts stay dark in both themes (issue #6068): the theme's
/// inverseSurface turned them near-white in dark mode.
void main() {
  test('the background is dark', () {
    expect(ChartTooltipColors.background.computeLuminance(), lessThan(0.05));
  });

  test(
    'the outline is lighter than the fill, so a dark card shows an edge',
    () {
      expect(
        ChartTooltipColors.outline.computeLuminance(),
        greaterThan(ChartTooltipColors.background.computeLuminance()),
      );
    },
  );

  test('the text reaches 4.5:1 against the background', () {
    expect(
      contrastRatio(ChartTooltipColors.text, ChartTooltipColors.background),
      greaterThanOrEqualTo(4.5),
    );
  });
}
