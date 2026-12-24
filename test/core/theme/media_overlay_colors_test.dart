import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/theme/media_overlay_colors.dart';
import 'package:submersion/features/species_id/presentation/widgets/track_label_view.dart';

/// The dots drawn over a photo or video take their colours from one fixed
/// set, whatever the theme (issue #5887).
void main() {
  BoxDecoration decorationOf(WidgetTester tester) =>
      tester.widget<Container>(find.byType(Container).first).decoration!
          as BoxDecoration;

  testWidgets('a fish dot is drawn in the overlay colours', (tester) async {
    await tester.pumpWidget(const Center(child: TrackDot()));

    final d = decorationOf(tester);
    expect(d.color, MediaOverlayColors.dotFill);
    expect((d.border! as Border).top.color, MediaOverlayColors.dotEdge);
  });

  testWidgets('a person dot carries its glyph in the overlay ink', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: TrackDot(icon: Icons.person)),
      ),
    );

    final glyph = tester.widget<Icon>(find.byType(Icon));
    expect(glyph.color, MediaOverlayColors.dotGlyph);
    expect(glyph.size, TrackDot.glyphSize);
  });

  test('a label reads on its fill, and its fill hides the picture', () {
    final fill = MediaOverlayColors.labelFill.computeLuminance();
    final text = MediaOverlayColors.labelText.computeLuminance();

    expect(MediaOverlayColors.labelFill.a, 1);
    expect((text + 0.05) / (fill + 0.05), greaterThanOrEqualTo(4.5));
  });
}
