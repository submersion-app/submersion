import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';

import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';

import '../../../../helpers/test_database.dart';

/// Archiving a certification (issue #5601).
void main() {
  late CertificationRepository repository;
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = CertificationRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Certification card({
    String id = 'c1',
    DateTime? expiryDate,
    bool archived = false,
  }) {
    final now = DateTime.now();
    return Certification(
      id: id,
      name: 'Rescue Diver',
      agency: 'padi',
      expiryDate: expiryDate,
      isArchived: archived,
      createdAt: now,
      updatedAt: now,
    );
  }

  test('a new card is active unless created archived', () async {
    await repository.createCertification(card());
    await repository.createCertification(card(id: 'c2', archived: true));

    expect((await repository.getCertificationById('c1'))!.isArchived, isFalse);
    expect((await repository.getCertificationById('c2'))!.isArchived, isTrue);
  });

  test('setArchived archives and restores, on every read path', () async {
    await repository.createCertification(card());

    await repository.setArchived('c1', archived: true);
    expect((await repository.getCertificationById('c1'))!.isArchived, isTrue);
    expect(
      (await repository.getCertificationMetadata()).single.isArchived,
      isTrue,
    );
    expect((await repository.getAllCertifications()).single.isArchived, isTrue);

    await repository.setArchived('c1', archived: false);
    expect((await repository.getCertificationById('c1'))!.isArchived, isFalse);
  });

  test('an update from an entity that says active keeps the card archived '
      '(only setArchived changes it)', () async {
    await repository.createCertification(card());
    await repository.setArchived('c1', archived: true);

    await repository.updateCertification(
      card().copyWith(notes: 'edited elsewhere'),
    );

    final stored = (await repository.getCertificationById('c1'))!;
    expect(stored.notes, 'edited elsewhere');
    expect(stored.isArchived, isTrue);
  });

  test('Archive and Restore are each their own History entry', () async {
    await repository.createCertification(card());
    await db.customStatement('DELETE FROM change_log_operations');

    await repository.setArchived('c1', archived: true);
    await repository.setArchived('c1', archived: false);

    await ChangeLogRepository().settleAll();
    final labels = await db
        .customSelect('SELECT label FROM change_log_operations')
        .map((row) => row.read<String?>('label'))
        .get();
    // One entry each; the card's creation may settle alongside, unlabelled.
    expect(
      labels.where((l) => l != null),
      unorderedEquals([
        ChangeLogLabels.archiveCertification,
        ChangeLogLabels.restoreCertification,
      ]),
    );
  });

  test('setArchived on a missing card does nothing', () async {
    await repository.setArchived('missing', archived: true);
    expect(await repository.getCertificationById('missing'), isNull);
  });

  test('the expiry queries leave archived cards out', () async {
    await repository.createCertification(
      card(id: 'expired', expiryDate: DateTime(2020)),
    );
    await repository.createCertification(
      card(id: 'archivedExpired', expiryDate: DateTime(2020), archived: true),
    );
    final soon = DateTime.now().add(const Duration(days: 10));
    await repository.createCertification(card(id: 'soon', expiryDate: soon));
    await repository.createCertification(
      card(id: 'archivedSoon', expiryDate: soon, archived: true),
    );

    expect((await repository.getExpiredCertifications()).map((c) => c.id), [
      'expired',
    ]);
    expect((await repository.getExpiringCertifications(90)).map((c) => c.id), [
      'soon',
    ]);
  });
}
