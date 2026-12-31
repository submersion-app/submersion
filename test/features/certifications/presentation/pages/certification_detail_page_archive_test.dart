import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_bar.dart';

import '../../../../helpers/test_database.dart';
import 'certification_detail_page_unlock_harness.dart';

/// Archive and Restore on the certification page (issue #5601): a
/// whole-record operation under the lock, like Delete.
void main() {
  final l = AppLocalizationsEn();
  late CertificationRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = CertificationRepository();
    // The page shows the harness's card; the stored row only needs its id,
    // and no diver, which the test database does not hold.
    await repository.createCertification(
      Certification(
        id: openWater.id,
        name: '',
        agency: openWater.agency,
        level: openWater.level,
        createdAt: openWater.createdAt,
        updatedAt: openWater.updatedAt,
      ),
    );
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> openUnlockedMenu(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(RecordEditBar),
        matching: find.byType(PopupMenuButton<String>),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('locked, Archive is disabled', (tester) async {
    await pumpCertificationPage(tester, locale: const Locale('en'));
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();

    final archive = tester.widget<PopupMenuItem<String>>(
      find.widgetWithText(
        PopupMenuItem<String>,
        l.certifications_detail_action_archive,
      ),
    );
    expect(archive.enabled, isFalse);
  });

  testWidgets('unlocked, Archive stores the flag and says so', (tester) async {
    await pumpCertificationPage(tester, locale: const Locale('en'));
    await openUnlockedMenu(tester);

    await tester.runAsync(() async {
      await tester.tap(find.text(l.certifications_detail_action_archive));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    final stored = await tester.runAsync(
      () => repository.getCertificationById(openWater.id),
    );
    expect(stored!.isArchived, isTrue);
    expect(
      find.text(l.certifications_detail_snackBar_archived),
      findsOneWidget,
    );
  });

  testWidgets('unlocked on an archived card, Restore clears the flag', (
    tester,
  ) async {
    await tester.runAsync(
      () => repository.setArchived(openWater.id, archived: true),
    );
    await pumpCertificationPage(
      tester,
      certification: openWater.copyWith(isArchived: true),
      locale: const Locale('en'),
    );
    await openUnlockedMenu(tester);

    await tester.runAsync(() async {
      await tester.tap(find.text(l.certifications_detail_action_restore));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    final stored = await tester.runAsync(
      () => repository.getCertificationById(openWater.id),
    );
    expect(stored!.isArchived, isFalse);
    expect(
      find.text(l.certifications_detail_snackBar_restored),
      findsOneWidget,
    );
  });
}
