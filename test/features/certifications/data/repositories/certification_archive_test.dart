import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';

import '../../../../helpers/test_database.dart';

/// Archiving a certification (issue #5601).
void main() {
  late CertificationRepository repository;

  setUp(() async {
    await setUpTestDatabase();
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
