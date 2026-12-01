import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_layout.dart';

/// Where an export's overlay layers sit on the output frame (issue #5143).
void main() {
  group('OverlayLayout', () {
    test('scales the reference short side to the frame and the size', () {
      expect(
        OverlayLayout(const Size(1920, 1080), OverlaySize.medium).scale,
        closeTo(1080 / OverlayLayout.referenceShortSide, 1e-9),
      );
      expect(
        OverlayLayout(const Size(1080, 1920), OverlaySize.large).scale,
        closeTo(1080 / OverlayLayout.referenceShortSide * 1.4, 1e-9),
      );
      expect(
        OverlayLayout(const Size(1280, 720), OverlaySize.small).scale,
        closeTo(720 / OverlayLayout.referenceShortSide * 0.75, 1e-9),
      );
    });

    test('places (0, 0) at the inset top-left corner', () {
      final layout = OverlayLayout(const Size(1920, 1080), OverlaySize.medium);
      final rect = layout.place(Offset.zero, const Size(300, 100));
      final inset = OverlayLayout.inset * layout.scale;
      expect(rect.left, closeTo(inset, 1e-9));
      expect(rect.top, closeTo(inset, 1e-9));
      expect(rect.width, closeTo(300 * layout.scale, 1e-9));
      expect(rect.height, closeTo(100 * layout.scale, 1e-9));
    });

    test('places (1, 1) at the inset bottom-right corner', () {
      final layout = OverlayLayout(const Size(1080, 1920), OverlaySize.large);
      final rect = layout.place(const Offset(1, 1), const Size(300, 100));
      final inset = OverlayLayout.inset * layout.scale;
      expect(rect.right, closeTo(1080 - inset, 1e-9));
      expect(rect.bottom, closeTo(1920 - inset, 1e-9));
    });

    test('a layer larger than the frame stays at the inset corner', () {
      final layout = OverlayLayout(const Size(200, 100), OverlaySize.large);
      final rect = layout.place(const Offset(1, 1), const Size(3000, 1000));
      final inset = OverlayLayout.inset * layout.scale;
      expect(rect.left, closeTo(inset, 1e-9));
      expect(rect.top, closeTo(inset, 1e-9));
    });

    test('fractionOf undoes place', () {
      final layout = OverlayLayout(const Size(1920, 1080), OverlaySize.small);
      const fraction = Offset(0.25, 0.8);
      final rect = layout.place(fraction, const Size(300, 100));
      final back = layout.fractionOf(rect.topLeft, const Size(300, 100));
      expect(back.dx, closeTo(fraction.dx, 1e-9));
      expect(back.dy, closeTo(fraction.dy, 1e-9));
    });
  });
}
