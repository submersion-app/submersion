import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/signatures/data/services/signature_storage_service.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';
import 'package:submersion/features/dive_log/presentation/widgets/responsive_section_pair.dart';

import '../../../../helpers/test_database.dart';
import '../../../signatures/presentation/widgets/signature_png_fixture.dart';
import 'dive_detail_page_new_dive_harness.dart';
import 'dive_detail_page_unlock_harness.dart';

/// A diver signs their own dive on the dive page (issue #6303), with no
/// buddy and no course on it.
void main() {
  const shown = {DiveDetailSectionId.buddies, DiveDetailSectionId.signatures};
  final signaturesId = DiveDetailSectionId.signatures.name;
  final chip = find.byKey(ValueKey('addStrip_$signaturesId'));

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
  });
  tearDown(tearDownTestDatabase);

  Future<void> settleLong(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  /// From the open card: taps Sign, draws, and taps the pad's Done.
  Future<void> sign(WidgetTester tester) async {
    final button = find.text('Sign');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await settleLong(tester);
    final canvas = find.bySemanticsLabel('Draw signature');
    final gesture = await tester.startGesture(
      tester.getCenter(canvas) - const Offset(60, 20),
    );
    for (var i = 0; i < 3; i++) {
      await gesture.moveBy(const Offset(40, 10));
    }
    await gesture.up();
    await tester.pump();
    await tester.tap(find.text('Done').last);
    await settleLong(tester);
    expect(canvas, findsNothing);
  }

  Future<List<Signature>> stored(WidgetTester tester, String id) async =>
      (await tester.runAsync(
        () => SignatureStorageService().getSelfSignaturesForDive(id),
      ))!;

  // Stacked below Buddies at 600, beside it at 1000.
  for (final size in const [Size(600, 2400), Size(1000, 2400)]) {
    testWidgets('signs a solo dive from the Add strip, and Save keeps it '
        '(${size.width.toInt()} wide)', (tester) async {
      await tester.runAsync(() => DiveRepository().createDive(dive));
      await pumpPage(tester, stored: dive, visible: shown, size: size);
      await settleLong(tester);
      expect(find.text('Signatures'), findsNothing);

      await unlock(tester);
      await settleLong(tester);
      await tapStripChip(tester, signaturesId);
      await settleLong(tester);
      await sign(tester);
      expect(find.text('1/1'), findsOneWidget);
      expect(await stored(tester, dive.id), isEmpty);

      await tester.tap(find.text('Save').last);
      await settleLong(tester);

      expect((await stored(tester, dive.id)).single.imageData, isNotEmpty);
      expect(find.text('1/1'), findsOneWidget);
      expect(find.byTooltip('Delete signature'), findsNothing);
    });
  }

  group('deleting the only signature of a solo dive', () {
    Future<void> openAndDelete(WidgetTester tester) async {
      await tester.runAsync(() async {
        await DiveRepository().createDive(dive);
        await SignatureStorageService().saveSelfSignature(
          diveId: dive.id,
          imageBytes: transparentSignaturePng,
          signerName: 'Marco',
        );
      });
      await pumpPage(
        tester,
        stored: dive,
        visible: shown,
        size: const Size(1000, 2400),
      );
      await settleLong(tester);
      expect(find.byType(ResponsiveSectionPair), findsOneWidget);
      await unlock(tester);
      await settleLong(tester);
      await tester.tap(find.byTooltip('Edit Signatures'));
      await settleLong(tester);
      await tester.tap(find.byTooltip('Delete signature'));
      await settleLong(tester);
      await tester.tap(find.text('Delete').last);
      await settleLong(tester);
    }

    testWidgets('offers it again on the strip and leaves no blank half', (
      tester,
    ) async {
      await openAndDelete(tester);
      // Nothing moves while the card is open.
      expect(find.byType(ResponsiveSectionPair), findsOneWidget);
      expect(find.text('Sign'), findsOneWidget);

      await tester.tap(find.text('Done'));
      await settleLong(tester);

      expect(find.byType(ResponsiveSectionPair), findsNothing);
      expect(chip, findsOneWidget);
      expect(await stored(tester, dive.id), hasLength(1));

      await tester.tap(find.text('Save').last);
      await settleLong(tester);
      expect(await stored(tester, dive.id), isEmpty);
    });

    testWidgets('and discarding keeps the stored one', (tester) async {
      await openAndDelete(tester);
      await tester.tap(find.text('Cancel').last);
      await settleLong(tester);
      await tester.tap(find.text('Discard'));
      await settleLong(tester);

      expect(await stored(tester, dive.id), hasLength(1));
      expect(find.text('1/1'), findsOneWidget);
    });
  });

  testWidgets('a new dive can be signed before it is first saved', (
    tester,
  ) async {
    await pumpNewDivePage(tester, realSave: true, visible: shown);
    final id = newDiveController(tester).session!.stored.id;
    await tapStripChip(tester, signaturesId);
    await settleLong(tester);
    await sign(tester);

    await tester.tap(find.text('Save'));
    await settleLong(tester);
    await settleLong(tester);

    expect(await stored(tester, id), hasLength(1));
  });
}
