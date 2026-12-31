import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/test_database.dart';
import 'certification_detail_page_unlock_harness.dart';

/// The certification page's Passport card: whether the diver passport shows
/// the card.
void main() {
  final l = AppLocalizationsEn();

  setUp(() async {
    await setUpTestDatabase();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  SwitchListTile toggle(WidgetTester tester) => tester.widget<SwitchListTile>(
    find.widgetWithText(
      SwitchListTile,
      l.certifications_detail_toggle_showInPassport,
    ),
  );

  testWidgets('locked, it shows the choice and cannot change it', (
    tester,
  ) async {
    await pumpCertificationPage(tester, locale: const Locale('en'));
    expect(
      find.text(l.certifications_detail_sectionTitle_passport),
      findsOneWidget,
    );
    expect(toggle(tester).value, isTrue);
    expect(toggle(tester).onChanged, isNull);
  });

  testWidgets('a card left out reads as off', (tester) async {
    await pumpCertificationPage(
      tester,
      certification: openWater.copyWith(showInPassport: false),
      locale: const Locale('en'),
    );
    expect(toggle(tester).value, isFalse);
  });

  test('the choice is stored, and a new card is shown', () async {
    final repository = CertificationRepository();
    final now = DateTime.now();
    final card = Certification(
      id: 'c1',
      name: 'Rescue Diver',
      agency: 'padi',
      createdAt: now,
      updatedAt: now,
    );
    await repository.createCertification(card);
    expect(
      (await repository.getCertificationById('c1'))!.showInPassport,
      isTrue,
    );

    await repository.updateCertification(card.copyWith(showInPassport: false));
    for (final stored in [
      (await repository.getCertificationById('c1'))!,
      (await repository.getCertificationMetadata()).single,
      (await repository.getAllCertifications()).single,
    ]) {
      expect(stored.showInPassport, isFalse);
    }
  });
}
