import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/signatures/domain/entities/signature.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_display_widget.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_ink_image.dart';

import '../../../../helpers/test_app.dart';

/// Issue #5656: a signature is stored as black ink, so in a dark theme it was
/// drawn black on the dark signature panel and could barely be read.
void main() {
  /// [m] applied to one unpremultiplied RGBA pixel on the 0 to 255 scale, as
  /// the engine applies a [ColorFilter.matrix].
  List<int> apply(List<double> m, List<int> rgba) => [
    for (var row = 0; row < 4; row++)
      (m[row * 5] * rgba[0] +
              m[row * 5 + 1] * rgba[1] +
              m[row * 5 + 2] * rgba[2] +
              m[row * 5 + 3] * rgba[3] +
              m[row * 5 + 4])
          .round()
          .clamp(0, 255),
  ];

  group('signatureInkMatrix', () {
    const ink = Color(0xFFE6E1E5);
    final matrix = signatureInkMatrix(ink);

    test('redraws black ink in the ink colour, fully opaque', () {
      expect(apply(matrix, [0, 0, 0, 255]), [0xE6, 0xE1, 0xE5, 255]);
    });

    test("drops an instructor signature's white background out", () {
      expect(apply(matrix, [255, 255, 255, 255])[3], 0);
    });

    test("keeps a buddy signature's transparent background transparent", () {
      expect(apply(matrix, [0, 0, 0, 0])[3], 0);
    });

    test('keeps the partial coverage of an anti-aliased edge', () {
      // Half-covered black ink on transparent, and the same edge blended
      // onto a white background: both come out half opaque.
      expect(apply(matrix, [0, 0, 0, 128])[3], 128);
      expect(apply(matrix, [127, 127, 127, 255])[3], 128);
    });
  });

  group('signature surfaces in a dark theme', () {
    final dark = ThemeData(brightness: Brightness.dark);

    /// A 1x1 transparent PNG: real bytes, so Image.memory decodes them.
    final pngBytes = Uint8List.fromList(const [
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
      0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
      0x42, 0x60, 0x82,
    ]);

    final signature = Signature(
      id: 'sig-1',
      diveId: 'dive-1',
      imageData: pngBytes,
      signerName: 'Reef Buddy',
      signedAt: DateTime.utc(2026, 12, 12, 10),
      type: SignatureType.buddy,
    );

    Future<void> pump(WidgetTester tester, Widget child) async {
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: Theme(
            data: dark,
            child: Material(child: SingleChildScrollView(child: child)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    void expectInkFiltered(WidgetTester tester) {
      final filtered = tester.widget<ColorFiltered>(
        find.ancestor(
          of: find.byType(RawImage),
          matching: find.byType(ColorFiltered),
        ),
      );
      expect(
        filtered.colorFilter,
        ColorFilter.matrix(signatureInkMatrix(dark.colorScheme.onSurface)),
      );
    }

    testWidgets('the signature card draws the ink in the text colour', (
      tester,
    ) async {
      await pump(tester, SignatureDisplayWidget(signature: signature));
      expectInkFiltered(tester);
    });

    testWidgets('the full view draws the ink in the text colour', (
      tester,
    ) async {
      await pump(tester, SignatureFullViewDialog(signature: signature));
      expectInkFiltered(tester);
    });

    testWidgets('an image that fails to decode keeps its own placeholder', (
      tester,
    ) async {
      await pump(
        tester,
        SignatureDisplayWidget(
          signature: signature.copyWith(
            imageData: Uint8List.fromList(const [1, 2, 3]),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();

      final placeholder = find.byIcon(Icons.broken_image_outlined);
      expect(placeholder, findsOneWidget);
      expect(
        find.ancestor(of: placeholder, matching: find.byType(ColorFiltered)),
        findsNothing,
      );
    });
  });
}
