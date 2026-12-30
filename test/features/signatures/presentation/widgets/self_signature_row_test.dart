import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';
import 'package:submersion/features/signatures/presentation/providers/signature_providers.dart';
import 'package:submersion/features/signatures/presentation/widgets/buddy_signatures_section.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_display_widget.dart';

import '../../../../helpers/test_app.dart';
import 'signature_png_fixture.dart';

/// The diver's own row in the Signatures card (issue #6303).
void main() {
  const diveId = 'dive-1';
  final at = DateTime.utc(2026);

  Diver diver(String id, String name) =>
      Diver(id: id, name: name, createdAt: at, updatedAt: at);

  BuddyWithRole buddy(String id, String name) => BuddyWithRole(
    buddy: Buddy(id: id, name: name, createdAt: at, updatedAt: at),
    roles: [DiveRole.builtInBuddy()],
  );

  Signature signature(
    SignatureType type, {
    String id = 'sig',
    String name = 'Marco',
    String? signerId,
    DateTime? signedAt,
  }) => Signature(
    id: id,
    diveId: diveId,
    imageData: transparentSignaturePng,
    signerId: signerId,
    signerName: name,
    signedAt: signedAt ?? DateTime(2026, 1, 2),
    type: type,
  );

  Future<void> pump(
    WidgetTester tester, {
    String diverName = 'Marco',
    String? ownerId,
    List<BuddyWithRole> buddies = const [],
    List<Signature> buddySignatures = const [],
    List<Signature> selfSignatures = const [],
    bool selfFails = false,
    bool showUnsignedDiver = false,
    void Function(String name, List<List<Offset>> strokes, Size size)?
    onSelfCaptured,
    VoidCallback? onSelfDeleted,
    double width = 800,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: locale,
        overrides: [
          currentDiverProvider.overrideWith(
            (ref) async => diver('me', diverName),
          ),
          diverByIdProvider.overrideWith(
            (ref, id) async => diver(id, 'Owner $id'),
          ),
          buddiesForDiveProvider.overrideWith((ref, id) async => buddies),
          buddySignaturesForDiveProvider.overrideWith(
            (ref, id) async => buddySignatures,
          ),
          selfSignaturesForDiveProvider.overrideWith(
            (ref, id) =>
                selfFails ? throw StateError('read failed') : selfSignatures,
          ),
        ],
        child: SingleChildScrollView(
          child: BuddySignaturesSection(
            diveId: diveId,
            diveOwnerId: ownerId,
            showUnsignedDiver: showUnsignedDiver,
            onSelfCaptured: onSelfCaptured,
            onSelfDeleted: onSelfDeleted,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the diver comes first, named, with You beneath, and counts in '
      'the badge', (tester) async {
    await pump(
      tester,
      buddies: [buddy('b1', 'Ana')],
      buddySignatures: [
        signature(SignatureType.buddy, name: 'Ana', signerId: 'b1'),
      ],
    );

    expect(find.text('You'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Marco')).dy,
      lessThan(tester.getTopLeft(find.textContaining('Ana')).dy),
    );
  });

  testWidgets('the badge is read out without the word buddies', (tester) async {
    await pump(
      tester,
      buddies: [buddy('b1', 'Ana')],
      selfSignatures: [signature(SignatureType.self)],
    );

    expect(find.bySemanticsLabel(RegExp('1 of 2 have signed')), findsOneWidget);
  });

  testWidgets('a solo dive the diver has not signed draws nothing', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byType(Card), findsNothing);
  });

  testWidgets('a solo dive asked to show the unsigned diver does', (
    tester,
  ) async {
    await pump(tester, showUnsignedDiver: true);
    expect(find.text('Marco'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
  });

  testWidgets('a solo dive the diver signed shows the signature', (
    tester,
  ) async {
    await pump(tester, selfSignatures: [signature(SignatureType.self)]);

    expect(find.text('1/1'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('Signed '), findsOneWidget);
    // Nowhere to hold a change: neither Sign nor delete.
    expect(find.text('Sign'), findsNothing);
    expect(find.byTooltip('Delete signature'), findsNothing);

    await tester.tap(find.text('Marco'));
    await tester.pumpAndSettle();
    expect(find.byType(SignatureFullViewDialog), findsOneWidget);
    expect(find.text('Diver Signature'), findsOneWidget);
  });

  testWidgets('without a sitting to hold it, Sign keeps its room but is not '
      'offered', (tester) async {
    await pump(tester, buddies: [buddy('b1', 'Ana')]);

    final sign = find.ancestor(
      of: find.text('Sign'),
      matching: find.byType(Visibility),
    );
    expect(tester.widget<Visibility>(sign).visible, isFalse);
  });

  testWidgets('Sign opens the pad at once, and Done hands over the strokes', (
    tester,
  ) async {
    final captured = <String>[];
    await pump(
      tester,
      showUnsignedDiver: true,
      onSelfCaptured: (name, strokes, size) {
        if (strokes.isNotEmpty && !size.isEmpty) captured.add(name);
      },
    );

    await tester.tap(find.text('Sign'));
    await tester.pumpAndSettle();
    expect(find.text('Hand your device to'), findsNothing);
    expect(find.text('Ready to Sign'), findsNothing);

    final canvas = find.bySemanticsLabel('Draw signature');
    final gesture = await tester.startGesture(
      tester.getCenter(canvas) - const Offset(60, 20),
    );
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(20, 5));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(captured, ['Marco']);
    expect(canvas, findsNothing);
  });

  testWidgets('the signature is deleted only once confirmed', (tester) async {
    var deleted = 0;
    await pump(
      tester,
      selfSignatures: [signature(SignatureType.self)],
      onSelfCaptured: (_, _, _) {},
      onSelfDeleted: () => deleted++,
    );

    await tester.tap(find.byTooltip('Delete signature'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(deleted, 0);

    await tester.tap(find.byTooltip('Delete signature'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(deleted, 1);
  });

  testWidgets('the newest of several self-signatures shows', (tester) async {
    await pump(
      tester,
      selfSignatures: [
        signature(SignatureType.self, id: 'a', signedAt: DateTime(2026, 1, 9)),
        signature(SignatureType.self, id: 'b', signedAt: DateTime(2026, 1, 2)),
      ],
    );

    expect(find.textContaining('Jan 9, 2026'), findsOneWidget);
    expect(find.textContaining('Jan 2, 2026'), findsNothing);
    expect(find.text('1/1'), findsOneWidget);
  });

  testWidgets('the diver is the dive\'s owner, not the active profile', (
    tester,
  ) async {
    await pump(tester, ownerId: 'lena', showUnsignedDiver: true);

    expect(find.text('Owner lena'), findsOneWidget);
    expect(find.text('Marco'), findsNothing);
    // Not "You": another profile's dive opens from the Buddies card.
    expect(find.text('You'), findsNothing);
    expect(find.text('Diver'), findsOneWidget);
  });

  testWidgets('a dive the active profile owns by id says You', (tester) async {
    await pump(tester, ownerId: 'me', showUnsignedDiver: true);

    expect(find.text('Marco'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
  });

  testWidgets('a failed read of the diver\'s signature draws nothing', (
    tester,
  ) async {
    await pump(tester, buddies: [buddy('b1', 'Ana')], selfFails: true);
    // Riverpod retries a failed read; the card waits for no retry.
    expect(find.byType(Card), findsNothing);
  });

  // The row gives its button the room it asks for before the name, and Dutch
  // has the longest words for signing: at 320 wide they left the diver's name
  // a column of letters.
  testWidgets('the Dutch Sign button leaves the name as much room as a '
      'buddy\'s Request does', (tester) async {
    await pump(
      tester,
      locale: const Locale('nl'),
      buddies: [buddy('b1', 'Ana')],
      onSelfCaptured: (_, _, _) {},
    );

    final buttons = find.byWidgetPredicate((w) => w is FilledButton);
    expect(buttons, findsNWidgets(2));
    final sign = tester.getSize(buttons.first).width;
    final request = tester.getSize(buttons.last).width;
    expect(sign, lessThanOrEqualTo(request));
  });

  const longName = 'Maximiliana Konstantinopolska-Vandenberghe de la Fuente';
  for (final signed in [false, true]) {
    testWidgets('a long name fits at 360 wide beside 12 buddies, '
        '${signed ? 'signed' : 'unsigned'}', (tester) async {
      await pump(
        tester,
        width: 360,
        diverName: longName,
        buddies: [for (var i = 0; i < 12; i++) buddy('b$i', '$longName $i')],
        selfSignatures: [
          if (signed) signature(SignatureType.self, name: longName),
        ],
        onSelfCaptured: (_, _, _) {},
        onSelfDeleted: () {},
      );

      expect(tester.takeException(), isNull);
      expect(
        find.text('${signed ? 1 : 0}/13'),
        signed ? findsOneWidget : findsNothing,
      );
      final action = signed
          ? find.byTooltip('Delete signature')
          : find.text('Sign');
      expect(tester.getRect(action).right, lessThanOrEqualTo(360));
    });
  }
}
