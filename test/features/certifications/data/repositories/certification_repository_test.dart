import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late CertificationRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = CertificationRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Certification createTestCert({
    String id = '',
    String name = 'Open Water Diver',
    String agency = 'padi',
    String? level,
    String? cardNumber,
    DateTime? issueDate,
    DateTime? expiryDate,
    String? instructorName,
    String notes = '',
  }) {
    final now = DateTime.now();
    return Certification(
      id: id,
      name: name,
      agency: agency,
      level: level,
      cardNumber: cardNumber,
      issueDate: issueDate,
      expiryDate: expiryDate,
      instructorName: instructorName,
      notes: notes,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('CertificationRepository', () {
    group('createCertification', () {
      test(
        'should create a new cert with generated ID when ID is empty',
        () async {
          final cert = createTestCert(name: 'Advanced Open Water');

          final createdCert = await repository.createCertification(cert);

          expect(createdCert.id, isNotEmpty);
          expect(createdCert.name, equals('Advanced Open Water'));
        },
      );

      test('should create a cert with provided ID', () async {
        final cert = createTestCert(id: 'custom-cert-id', name: 'Rescue Diver');

        final createdCert = await repository.createCertification(cert);

        expect(createdCert.id, equals('custom-cert-id'));
      });

      test('should create a cert with all fields', () async {
        final issueDate = DateTime(2023, 6, 15);
        final expiryDate = DateTime(2025, 6, 15);
        final cert = createTestCert(
          name: 'Nitrox Diver',
          agency: CertificationAgency.ssi.name,
          level: CertificationLevel.nitrox.name,
          cardNumber: 'SSI-12345',
          issueDate: issueDate,
          expiryDate: expiryDate,
          instructorName: 'John Smith',
          notes: 'EAN32/EAN36 certified',
        );

        final createdCert = await repository.createCertification(cert);
        final fetchedCert = await repository.getCertificationById(
          createdCert.id,
        );

        expect(fetchedCert, isNotNull);
        expect(fetchedCert!.name, equals('Nitrox Diver'));
        expect(fetchedCert.agency, equals(CertificationAgency.ssi.name));
        expect(fetchedCert.level, equals(CertificationLevel.nitrox.name));
        expect(fetchedCert.cardNumber, equals('SSI-12345'));
        expect(fetchedCert.issueDate?.year, equals(2023));
        expect(fetchedCert.issueDate?.month, equals(6));
        expect(fetchedCert.expiryDate?.year, equals(2025));
        expect(fetchedCert.instructorName, equals('John Smith'));
        expect(fetchedCert.notes, equals('EAN32/EAN36 certified'));
      });

      test(
        'additionalCredentials persist and reload as a JSON array',
        () async {
          final cert =
              createTestCert(
                name: 'Niveau 1',
                agency: CertificationAgency.ffessm.name,
                level: CertificationLevel.ffessmN1.name,
              ).copyWith(
                additionalCredentials: const [
                  CertificationCredential(
                    agency: 'cmas',
                    level: 'cmas1StarDiver',
                  ),
                ],
              );

          final created = await repository.createCertification(cert);
          final reloaded = await repository.getCertificationById(created.id);

          expect(reloaded!.hasMultipleCredentials, isTrue);
          expect(
            reloaded.additionalCredentials.single.agency,
            CertificationAgency.cmas.name,
          );
          expect(
            reloaded.additionalCredentials.single.level,
            CertificationLevel.cmas1StarDiver.name,
          );

          await repository.updateCertification(
            reloaded.copyWith(additionalCredentials: const []),
          );
          final cleared = await repository.getCertificationById(created.id);
          expect(cleared!.hasMultipleCredentials, isFalse);
          expect(cleared.additionalCredentials, isEmpty);
        },
      );
    });

    group('credentialCardNumbers (issue #5734)', () {
      Certification vdst() =>
          createTestCert(
            name: 'DTSA*',
            agency: 'vdst',
            cardNumber: 'VDST-1',
          ).copyWith(
            additionalCredentials: const [
              CertificationCredential(agency: 'cmas', level: 'cmas1StarDiver'),
            ],
            credentialCardNumbers: const {'cmas': 'GER/F00-1'},
          );

      test('persist and reload by agency', () async {
        final created = await repository.createCertification(vdst());
        final reloaded = await repository.getCertificationById(created.id);
        expect(reloaded!.credentialCardNumbers, {'cmas': 'GER/F00-1'});
        expect(reloaded.cardNumber, 'VDST-1');

        final listed = await repository.getAllCertifications();
        expect(listed.single.credentialCardNumbers, {'cmas': 'GER/F00-1'});
      });

      test('a save drops numbers of agencies the card no longer lists, '
          'and blank ones', () async {
        final created = await repository.createCertification(
          vdst().copyWith(
            credentialCardNumbers: const {
              'cmas': ' GER/F00-1 ',
              'ffessm': 'F-9',
              'vdst': 'X',
            },
          ),
        );
        final reloaded = await repository.getCertificationById(created.id);
        expect(reloaded!.credentialCardNumbers, {'cmas': 'GER/F00-1'});

        await repository.updateCertification(
          reloaded.copyWith(additionalCredentials: const []),
        );
        final row = await DatabaseService.instance.database
            .customSelect(
              'SELECT credential_card_numbers FROM certifications '
              "WHERE id = '${created.id}'",
            )
            .getSingle();
        expect(row.data['credential_card_numbers'], isNull);
      });

      test('a malformed column reads as no numbers', () async {
        final created = await repository.createCertification(vdst());
        await DatabaseService.instance.database.customStatement(
          "UPDATE certifications SET credential_card_numbers = 'not json' "
          "WHERE id = '${created.id}'",
        );
        final reloaded = await repository.getCertificationById(created.id);
        expect(reloaded!.credentialCardNumbers, isEmpty);
        expect(await repository.searchCertifications('x'), isA<List>());
      });

      test('search finds an extra credential number', () async {
        await repository.createCertification(vdst());
        await repository.createCertification(createTestCert(name: 'Other'));
        final results = await repository.searchCertifications('F00-1');
        expect(results.map((c) => c.name), ['DTSA*']);
      });
    });

    group('getCertificationById', () {
      test('should return cert when found', () async {
        final cert = await repository.createCertification(
          createTestCert(name: 'Find Me Cert'),
        );

        final result = await repository.getCertificationById(cert.id);

        expect(result, isNotNull);
        expect(result!.name, equals('Find Me Cert'));
      });

      test('should return null when cert not found', () async {
        final result = await repository.getCertificationById('non-existent-id');

        expect(result, isNull);
      });
    });

    group('getAllCertifications', () {
      test('should return empty list when no certs exist', () async {
        final result = await repository.getAllCertifications();

        expect(result, isEmpty);
      });

      test(
        'should return all certs ordered by issue date (newest first)',
        () async {
          await repository.createCertification(
            createTestCert(name: 'Old Cert', issueDate: DateTime(2020, 1, 1)),
          );
          await repository.createCertification(
            createTestCert(name: 'New Cert', issueDate: DateTime(2023, 6, 1)),
          );
          await repository.createCertification(
            createTestCert(
              name: 'Middle Cert',
              issueDate: DateTime(2022, 3, 1),
            ),
          );

          final result = await repository.getAllCertifications();

          expect(result.length, equals(3));
          expect(result[0].name, equals('New Cert'));
          expect(result[1].name, equals('Middle Cert'));
          expect(result[2].name, equals('Old Cert'));
        },
      );
    });

    group('updateCertification', () {
      test('should update cert fields', () async {
        final cert = await repository.createCertification(
          createTestCert(name: 'Original Cert'),
        );

        final updatedCert = cert.copyWith(
          name: 'Updated Cert',
          cardNumber: 'NEW-12345',
          notes: 'Updated notes',
        );

        await repository.updateCertification(updatedCert);
        final result = await repository.getCertificationById(cert.id);

        expect(result, isNotNull);
        expect(result!.name, equals('Updated Cert'));
        expect(result.cardNumber, equals('NEW-12345'));
        expect(result.notes, equals('Updated notes'));
      });

      test('should update agency and level', () async {
        final cert = await repository.createCertification(
          createTestCert(
            name: 'Level Cert',
            agency: CertificationAgency.padi.name,
            level: CertificationLevel.openWater.name,
          ),
        );

        final updatedCert = cert.copyWith(
          agency: CertificationAgency.ssi.name,
          level: CertificationLevel.advancedOpenWater.name,
        );

        await repository.updateCertification(updatedCert);
        final result = await repository.getCertificationById(cert.id);

        expect(result!.agency, equals(CertificationAgency.ssi.name));
        expect(result.level, equals(CertificationLevel.advancedOpenWater.name));
      });
    });

    group('instructorId', () {
      test('persists and reads back instructorId', () async {
        // Seed a buddy with id 'buddy-1' to satisfy FK constraint
        final buddyRepository = BuddyRepository();
        final now = DateTime.now();
        final buddy = await buddyRepository.createBuddy(
          Buddy(
            id: 'buddy-1',
            name: 'Instructor Buddy',
            createdAt: now,
            updatedAt: now,
          ),
        );

        final created = await repository.createCertification(
          Certification.empty()
              .copyWith(name: 'Rescue Diver')
              .copyWith(instructorId: buddy.id),
        );
        final loaded = await repository.getCertificationById(created.id);
        expect(loaded!.instructorId, 'buddy-1');

        await repository.updateCertification(loaded.copyWith(name: 'Rescue'));
        final reloaded = await repository.getCertificationById(created.id);
        expect(reloaded!.instructorId, 'buddy-1'); // survives update
      });
    });

    group('deleteCertification', () {
      test('should delete existing cert', () async {
        final cert = await repository.createCertification(
          createTestCert(name: 'To Delete'),
        );

        await repository.deleteCertification(cert.id);
        final result = await repository.getCertificationById(cert.id);

        expect(result, isNull);
      });

      test('should not throw when deleting non-existent cert', () async {
        await expectLater(
          repository.deleteCertification('non-existent-id'),
          completes,
        );
      });
    });

    group('searchCertifications', () {
      setUp(() async {
        await repository.createCertification(
          createTestCert(
            name: 'Open Water Diver',
            agency: CertificationAgency.padi.name,
            cardNumber: 'PADI-001',
          ),
        );
        await repository.createCertification(
          createTestCert(
            name: 'Advanced Nitrox',
            agency: CertificationAgency.ssi.name,
            cardNumber: 'SSI-002',
          ),
        );
        await repository.createCertification(
          createTestCert(
            name: 'Rescue Diver',
            agency: CertificationAgency.naui.name,
            cardNumber: 'NAUI-003',
          ),
        );
      });

      test('should find certs by name', () async {
        final results = await repository.searchCertifications('Nitrox');

        expect(results.length, equals(1));
        expect(results[0].name, equals('Advanced Nitrox'));
      });

      test('should find certs by agency', () async {
        final results = await repository.searchCertifications('PADI');

        expect(results.length, equals(1));
        expect(results[0].name, equals('Open Water Diver'));
      });

      test('should find certs by card number', () async {
        final results = await repository.searchCertifications('NAUI-003');

        expect(results.length, equals(1));
        expect(results[0].name, equals('Rescue Diver'));
      });

      test('should return empty list for no matches', () async {
        final results = await repository.searchCertifications('NonExistent');

        expect(results, isEmpty);
      });

      test('should be case insensitive', () async {
        final results = await repository.searchCertifications('rescue');

        expect(results.length, equals(1));
        expect(results[0].name, equals('Rescue Diver'));
      });
    });

    group('getCertificationsByAgency', () {
      setUp(() async {
        await repository.createCertification(
          createTestCert(
            name: 'PADI Cert 1',
            agency: CertificationAgency.padi.name,
          ),
        );
        await repository.createCertification(
          createTestCert(
            name: 'PADI Cert 2',
            agency: CertificationAgency.padi.name,
          ),
        );
        await repository.createCertification(
          createTestCert(
            name: 'SSI Cert',
            agency: CertificationAgency.ssi.name,
          ),
        );
      });

      test('should return certs for specified agency', () async {
        final results = await repository.getCertificationsByAgency(
          CertificationAgency.padi.name,
        );

        expect(results.length, equals(2));
        expect(
          results.every((c) => c.agency == CertificationAgency.padi.name),
          isTrue,
        );
      });

      test('should return empty list when no certs for agency', () async {
        final results = await repository.getCertificationsByAgency(
          CertificationAgency.gue.name,
        );

        expect(results, isEmpty);
      });
    });

    group('getExpiringCertifications', () {
      test('should return certs expiring within specified days', () async {
        final now = DateTime.now();

        // Cert expiring in 15 days
        await repository.createCertification(
          createTestCert(
            name: 'Expiring Soon',
            expiryDate: now.add(const Duration(days: 15)),
          ),
        );

        // Cert expiring in 60 days
        await repository.createCertification(
          createTestCert(
            name: 'Expiring Later',
            expiryDate: now.add(const Duration(days: 60)),
          ),
        );

        // Cert with no expiry
        await repository.createCertification(
          createTestCert(name: 'No Expiry', expiryDate: null),
        );

        final results = await repository.getExpiringCertifications(30);

        expect(results.length, equals(1));
        expect(results[0].name, equals('Expiring Soon'));
      });

      test('should not include already expired certs', () async {
        final now = DateTime.now();

        // Already expired
        await repository.createCertification(
          createTestCert(
            name: 'Already Expired',
            expiryDate: now.subtract(const Duration(days: 10)),
          ),
        );

        // Expiring in 15 days
        await repository.createCertification(
          createTestCert(
            name: 'Expiring Soon',
            expiryDate: now.add(const Duration(days: 15)),
          ),
        );

        final results = await repository.getExpiringCertifications(30);

        expect(results.length, equals(1));
        expect(results[0].name, equals('Expiring Soon'));
      });
    });

    group('getExpiredCertifications', () {
      test('should return only expired certs', () async {
        final now = DateTime.now();

        // Expired cert
        await repository.createCertification(
          createTestCert(
            name: 'Expired Cert',
            expiryDate: now.subtract(const Duration(days: 30)),
          ),
        );

        // Valid cert
        await repository.createCertification(
          createTestCert(
            name: 'Valid Cert',
            expiryDate: now.add(const Duration(days: 30)),
          ),
        );

        // No expiry cert
        await repository.createCertification(
          createTestCert(name: 'No Expiry Cert', expiryDate: null),
        );

        final results = await repository.getExpiredCertifications();

        expect(results.length, equals(1));
        expect(results[0].name, equals('Expired Cert'));
      });

      test('should return empty list when no expired certs', () async {
        await repository.createCertification(
          createTestCert(
            name: 'Valid Cert',
            expiryDate: DateTime.now().add(const Duration(days: 365)),
          ),
        );

        final results = await repository.getExpiredCertifications();

        expect(results, isEmpty);
      });
    });
  });
}
