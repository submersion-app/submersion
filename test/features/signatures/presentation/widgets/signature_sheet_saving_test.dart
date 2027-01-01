import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/signatures/presentation/widgets/buddy_signature_request_sheet.dart';
import 'package:submersion/features/signatures/presentation/widgets/self_signature_sheet.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_capture_widget.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_app.dart';

typedef _Save = FutureOr<void> Function(List<List<Offset>> strokes);

/// A signature sheet stays open until the signature it was given is held
/// (issue #6303): closed at once, a Save tapped while the drawing was still
/// being turned into an image dropped it, and one that failed was lost.
void main() {
  final at = DateTime.utc(2026);
  final ana = BuddyWithRole(
    buddy: Buddy(id: 'b1', name: 'Ana', createdAt: at, updatedAt: at),
    roles: [DiveRole.builtInBuddy()],
  );

  final sheets =
      <
        ({
          String name,
          String save,
          void Function(BuildContext context, _Save onSave) open,
        })
      >[
        (
          name: 'the diver\'s sheet',
          save: 'Done',
          open: (context, onSave) => showSelfSignatureSheet(
            context: context,
            signerName: 'Marco',
            onSave: (strokes, _) => onSave(strokes),
          ),
        ),
        (
          name: 'a buddy\'s sheet',
          save: 'Done',
          open: (context, onSave) => showBuddySignatureRequestSheet(
            context: context,
            buddyWithRole: ana,
            onSave: (strokes, _) => onSave(strokes),
          ),
        ),
        (
          name: 'the instructor\'s sheet',
          save: 'Save Signature',
          open: (context, onSave) => showSignatureCaptureSheet(
            context: context,
            initialSignerName: 'Ines',
            onSave: (strokes, _, _) => onSave(strokes),
          ),
        ),
      ];

  Finder canvas() => find.bySemanticsLabel('Draw signature');

  Future<void> openSheet(
    WidgetTester tester,
    void Function(BuildContext context) open, {
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      testApp(
        locale: locale,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => open(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    if (find.text('Ready to Sign').evaluate().isNotEmpty) {
      await tester.tap(find.text('Ready to Sign'));
      await tester.pumpAndSettle();
    }
  }

  Future<void> draw(WidgetTester tester) async {
    final gesture = await tester.startGesture(
      tester.getCenter(canvas()) - const Offset(60, 20),
    );
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(20, 5));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  bool enabled(WidgetTester tester, String label) => tester
      .widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
      )
      .enabled;

  for (final sheet in sheets) {
    group(sheet.name, () {
      testWidgets('waits for the signature to be held before it closes', (
        tester,
      ) async {
        final held = Completer<void>();
        final saved = <List<List<Offset>>>[];
        await openSheet(
          tester,
          (context) => sheet.open(context, (strokes) {
            saved.add([...strokes]);
            return held.future;
          }),
        );
        await draw(tester);

        await tester.tap(find.text(sheet.save));
        await tester.pump(const Duration(milliseconds: 500));
        expect(canvas(), findsOneWidget);
        for (final label in ['Clear', 'Cancel', sheet.save]) {
          expect(enabled(tester, label), isFalse, reason: label);
        }

        // Neither the space around the sheet nor another stroke does
        // anything meanwhile.
        await tester.tapAt(const Offset(10, 10));
        await tester.pump(const Duration(milliseconds: 500));
        expect(canvas(), findsOneWidget);
        await draw(tester);

        held.complete();
        await tester.pumpAndSettle();
        expect(canvas(), findsNothing);
        expect(saved.single, hasLength(1));
      });

      testWidgets('keeps the drawing when it cannot be held, and says so', (
        tester,
      ) async {
        const message = 'Something went wrong. Please try again.';
        final saved = <int>[];
        var fails = true;
        await openSheet(
          tester,
          (context) => sheet.open(context, (strokes) async {
            saved.add(strokes.length);
            if (fails) throw StateError('no memory');
          }),
        );
        await draw(tester);
        expect(find.text(message), findsNothing);

        await tester.tap(find.text(sheet.save));
        await tester.pumpAndSettle();
        expect(canvas(), findsOneWidget);
        expect(find.text(message), findsOneWidget);
        for (final label in ['Clear', 'Cancel', sheet.save]) {
          expect(enabled(tester, label), isTrue, reason: label);
        }

        fails = false;
        await tester.tap(find.text(sheet.save));
        await tester.pumpAndSettle();
        expect(canvas(), findsNothing);
        expect(saved, [1, 1]);
      });
    });
  }

  // 568x320 and 320x568 are the smallest phones the app runs on, held both
  // ways; German has the widest buttons.
  group('the diver\'s sheet fits', () {
    for (final (size, locale) in [
      for (final size in const [Size(568, 320), Size(640, 360), Size(320, 568)])
        for (final locale in AppLocalizations.supportedLocales) (size, locale),
    ]) {
      testWidgets('${size.width.toInt()}x${size.height.toInt()} in $locale', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        await openSheet(
          tester,
          (context) => showSelfSignatureSheet(
            context: context,
            signerName: 'Marco',
            onSave: (_, _) {},
          ),
          locale: locale,
        );

        expect(tester.takeException(), isNull);
        final screen = Offset.zero & size;
        for (final button in tester.widgetList(
          find.byWidgetPredicate((w) => w is ButtonStyleButton),
        )) {
          final rect = tester.getRect(find.byWidget(button));
          expect(screen.expandToInclude(rect), screen, reason: '$rect');
        }
        // Done stays at the end of the row, or of the second one.
        final done = tester.getRect(find.byType(FilledButton));
        final rtl = const {'ar', 'he'}.contains(locale.languageCode);
        expect(rtl ? done.left : size.width - done.right, Spacing.s16);
        final pad = tester.getSize(
          find.byWidgetPredicate(
            (w) => w is CustomPaint && w.size == Size.infinite,
          ),
        );
        // Still room to sign in.
        expect(pad.height, greaterThanOrEqualTo(80));
      });
    }

    testWidgets('and keeps its full height where there is room', (
      tester,
    ) async {
      await openSheet(
        tester,
        (context) => showSelfSignatureSheet(
          context: context,
          signerName: 'Marco',
          onSave: (_, _) {},
        ),
      );
      // The 200 high canvas less its border.
      expect(tester.getSize(canvas()).height, 198);
    });
  });
}
