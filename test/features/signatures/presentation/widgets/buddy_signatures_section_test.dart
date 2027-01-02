import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';
import 'package:submersion/features/signatures/presentation/providers/signature_providers.dart';
import 'package:submersion/features/signatures/presentation/widgets/buddy_signatures_section.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_ink_image.dart';

import '../../../../helpers/test_app.dart';
import 'signature_png_fixture.dart';

/// Once a buddy's signature exists, the card shows it instead of the
/// "Request" button (issue #1358). A signature drawn here is handed to
/// `onCaptured`, which holds it in the open card's sitting until Save (issue
/// #4527); without it no buddy is asked to sign.
void main() {
  const diveId = 'dive-1';
  const buddyId = 'buddy-1';

  final buddy = Buddy(
    id: buddyId,
    name: 'Reef Buddy',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );

  final pngBytes = transparentSignaturePng;

  Future<void> pumpSection(
    WidgetTester tester, {
    required List<Signature> signatures,
    void Function(BuddyWithRole bwr, List<List<Offset>> strokes, Size size)?
    onCaptured,
  }) async {
    await tester.pumpWidget(
      testApp(
        // Pinned: the assertions match English strings.
        locale: const Locale('en'),
        overrides: [
          buddiesForDiveProvider.overrideWith(
            (ref, id) async => [
              BuddyWithRole(buddy: buddy, roles: [DiveRole.builtInBuddy()]),
            ],
          ),
          buddySignaturesForDiveProvider.overrideWith(
            (ref, id) async => signatures,
          ),
          currentDiverProvider.overrideWith((ref) async => null),
          selfSignaturesForDiveProvider.overrideWith(
            (ref, id) async => const <Signature>[],
          ),
        ],
        child: BuddySignaturesSection(diveId: diveId, onCaptured: onCaptured),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the card names the buddy with its suffix (issue #5795)', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          buddiesForDiveProvider.overrideWith(
            (ref, id) async => [
              BuddyWithRole(
                buddy: buddy.copyWith(nameSuffix: 'Egypt'),
                roles: [DiveRole.builtInBuddy()],
              ),
            ],
          ),
          buddySignaturesForDiveProvider.overrideWith(
            (ref, id) async => const <Signature>[],
          ),
          currentDiverProvider.overrideWith((ref) async => null),
          selfSignaturesForDiveProvider.overrideWith(
            (ref, id) async => const <Signature>[],
          ),
        ],
        child: const BuddySignaturesSection(diveId: diveId),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText() == 'Reef Buddy (Egypt)',
      ),
      findsOneWidget,
    );
    expect(
      // The card's label leads its merged node, ahead of the texts in it.
      find.bySemanticsLabel(
        RegExp(r'^Reef Buddy \(Egypt\) signature, not signed'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('offers Request while the buddy has not signed', (tester) async {
    await pumpSection(tester, signatures: const [], onCaptured: (_, _, _) {});

    expect(find.text('Request'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('with nowhere to hold a signature, Request is not offered', (
    tester,
  ) async {
    await pumpSection(tester, signatures: const []);

    // Hidden, it keeps its room so the card does not change height.
    final request = find.ancestor(
      of: find.text('Request'),
      matching: find.byType(Visibility),
    );
    expect(tester.widget<Visibility>(request).visible, isFalse);
  });

  testWidgets('a drawn signature is handed over, not saved', (tester) async {
    final captured = <String>[];
    await pumpSection(
      tester,
      signatures: const [],
      onCaptured: (bwr, strokes, _) {
        if (strokes.isNotEmpty) captured.add(bwr.buddy.id);
      },
    );

    await tester.tap(find.text('Request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ready to Sign'));
    await tester.pumpAndSettle();

    final origin = tester.getCenter(find.bySemanticsLabel('Draw signature'));
    final gesture = await tester.startGesture(origin - const Offset(60, 20));
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(15, 5));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(captured, [buddyId]);
  });

  testWidgets('shows the signature instead of Request once signed', (
    tester,
  ) async {
    await pumpSection(
      tester,
      signatures: [
        Signature(
          id: 'sig-1',
          diveId: diveId,
          imageData: pngBytes,
          signerId: buddyId,
          signerName: buddy.name,
          signedAt: DateTime.utc(2026, 1, 2),
          type: SignatureType.buddy,
        ),
      ],
    );

    expect(find.text('Request'), findsNothing);
    expect(find.byType(Image), findsOneWidget);
    // Drawn in the theme's ink, not the stored black (issue #5656).
    final filtered = tester.widget<ColorFiltered>(
      find.ancestor(
        of: find.byType(RawImage),
        matching: find.byType(ColorFiltered),
      ),
    );
    final ink = Theme.of(tester.element(find.byType(RawImage))).colorScheme;
    expect(
      filtered.colorFilter,
      ColorFilter.matrix(signatureInkMatrix(ink.onSurface)),
    );
    // The header counter proves the signature was matched to this buddy by
    // signerId rather than merely rendered somewhere on the card.
    expect(find.text('1/2'), findsOneWidget);
  });
}
