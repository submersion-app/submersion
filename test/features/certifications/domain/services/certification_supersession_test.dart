import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/domain/services/certification_supersession.dart';

Certification cert(
  String id, {
  String? diverId = 'd1',
  String? buddyId,
  String name = 'Card',
  String agency = 'cmas',
  String? level = 'cmas1StarDiver',
  DateTime? issued,
  DateTime? expiry,
  bool archived = false,
}) => Certification(
  id: id,
  diverId: diverId,
  buddyId: buddyId,
  name: name,
  agency: agency,
  level: level,
  issueDate: issued,
  expiryDate: expiry,
  isArchived: archived,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Map<String, String> ids(Map<String, Certification> map) => {
  for (final e in map.entries) e.key: e.value.id,
};

void main() {
  group('supersedingCertifications', () {
    test('a yearly renewal supersedes last year\'s card', () {
      final result = supersedingCertifications([
        cert('y24', issued: DateTime(2024, 1), expiry: DateTime(2025, 1)),
        cert('y25', issued: DateTime(2025, 1), expiry: DateTime(2026, 1)),
        cert('y26', issued: DateTime(2026, 1), expiry: DateTime(2027, 1)),
      ]);
      expect(ids(result), {'y24': 'y26', 'y25': 'y26'});
    });

    test('a lone card is never superseded, however expired', () {
      expect(
        supersedingCertifications([cert('a', expiry: DateTime(2020))]),
        isEmpty,
      );
    });

    test('a different level of the same agency supersedes nothing', () {
      expect(
        supersedingCertifications([
          cert('one', level: 'cmas1StarDiver', issued: DateTime(2020)),
          cert('two', level: 'cmas2StarDiver', issued: DateTime(2022)),
        ]),
        isEmpty,
      );
    });

    test('the same level of another agency supersedes nothing', () {
      expect(
        supersedingCertifications([
          cert('padi', agency: 'padi', level: 'nitrox', issued: DateTime(2020)),
          cert('ssi', agency: 'ssi', level: 'nitrox', issued: DateTime(2022)),
        ]),
        isEmpty,
      );
    });

    test('a shared catalog level with another name supersedes nothing', () {
      // firstAid, oxygenProvider and the specialties hold distinct courses:
      // two first aid cards are two credentials, not a renewal.
      expect(
        supersedingCertifications([
          cert(
            'adults',
            agency: 'efr',
            level: 'firstAid',
            name: 'Primary and Secondary Care',
            issued: DateTime(2023),
            expiry: DateTime(2025),
          ),
          cert(
            'children',
            agency: 'efr',
            level: 'firstAid',
            name: 'Care for Children',
            issued: DateTime(2024),
          ),
        ]),
        isEmpty,
      );
    });

    test('compares expiry dates when an issue date is missing', () {
      final result = supersedingCertifications([
        cert('old', expiry: DateTime(2025)),
        cert('new', issued: DateTime(2025, 6), expiry: DateTime(2026)),
      ]);
      expect(ids(result), {'old': 'new'});
    });

    test('mixed issue and expiry comparisons never retire every card', () {
      // 'renewal' beats 'five' by issue date and 'five' beats 'undated' by
      // expiry, but 'undated' would beat 'renewal' by expiry: a cycle that
      // used to leave the credential with no active card.
      final result = supersedingCertifications([
        cert('renewal', issued: DateTime(2024, 6), expiry: DateTime(2025, 6)),
        cert('five', issued: DateTime(2023, 1), expiry: DateTime(2028, 1)),
        cert('undated', expiry: DateTime(2026, 1)),
      ]);
      expect(ids(result), {'five': 'renewal', 'undated': 'five'});
    });

    test('a renewal entered without an issue date still supersedes', () {
      final result = supersedingCertifications([
        cert('dated', issued: DateTime(2024), expiry: DateTime(2025)),
        cert('undated', expiry: DateTime(2026)),
      ]);
      expect(ids(result), {'dated': 'undated'});
    });

    test('a cycle is broken by date order, outside it the rule holds', () {
      // 'renewal', 'five' and 'undated' form a cycle; 'oldest' is earlier
      // than all of them by issue date and stays superseded.
      final result = supersedingCertifications([
        cert('oldest', issued: DateTime(2022, 1), expiry: DateTime(2023, 1)),
        cert('renewal', issued: DateTime(2024, 6), expiry: DateTime(2025, 6)),
        cert('five', issued: DateTime(2023, 1), expiry: DateTime(2028, 1)),
        cert('undated', expiry: DateTime(2026, 1)),
      ]);
      expect(ids(result), {
        'oldest': 'renewal',
        'five': 'renewal',
        'undated': 'five',
      });
    });

    test('cards that cannot be compared supersede nothing', () {
      expect(
        supersedingCertifications([
          cert('issuedOnly', issued: DateTime(2020)),
          cert('expiryOnly', expiry: DateTime(2030)),
          cert('undated'),
        ]),
        isEmpty,
      );
    });

    test('equal dates supersede nothing', () {
      expect(
        supersedingCertifications([
          cert('a', issued: DateTime(2024)),
          cert('b', issued: DateTime(2024)),
        ]),
        isEmpty,
      );
    });

    test('a buddy\'s card never supersedes the diver\'s', () {
      expect(
        supersedingCertifications([
          cert('mine', issued: DateTime(2020)),
          cert('theirs', diverId: null, buddyId: 'b1', issued: DateTime(2024)),
        ]),
        isEmpty,
      );
    });

    test('another diver\'s card never supersedes', () {
      expect(
        supersedingCertifications([
          cert('mine', issued: DateTime(2020)),
          cert('theirs', diverId: 'd2', issued: DateTime(2024)),
        ]),
        isEmpty,
      );
    });

    test('a buddy\'s own renewals supersede each other', () {
      final result = supersedingCertifications([
        cert('b-old', diverId: null, buddyId: 'b1', issued: DateTime(2020)),
        cert('b-new', diverId: null, buddyId: 'b1', issued: DateTime(2024)),
      ]);
      expect(ids(result), {'b-old': 'b-new'});
    });

    test('without a catalog level the name, case folded, is the key', () {
      final result = supersedingCertifications([
        cert(
          'old',
          agency: 'club',
          level: null,
          name: 'Club Licence ',
          issued: DateTime(2024),
        ),
        cert(
          'new',
          agency: 'club',
          level: 'other',
          name: 'club licence',
          issued: DateTime(2025),
        ),
        cert(
          'otherName',
          agency: 'club',
          level: null,
          name: 'Boat Handling',
          issued: DateTime(2026),
        ),
      ]);
      expect(ids(result), {'old': 'new'});
    });

    test('archived cards neither supersede nor are superseded', () {
      final result = supersedingCertifications([
        cert('old', issued: DateTime(2022)),
        cert('mid', issued: DateTime(2023), archived: true),
        cert('newArchived', issued: DateTime(2025), archived: true),
      ]);
      expect(result, isEmpty);
    });

    test('the newest superseding card is named', () {
      final result = supersedingCertifications([
        cert('a', issued: DateTime(2020), expiry: DateTime(2021)),
        cert('c', issued: DateTime(2022), expiry: DateTime(2023)),
        cert('b', issued: DateTime(2021), expiry: DateTime(2022)),
      ]);
      expect(ids(result), {'a': 'c', 'b': 'c'});
    });
  });

  group('certificationActivity', () {
    test('archived wins over superseded', () {
      final old = cert('old', issued: DateTime(2020), archived: true);
      final renewal = cert('new', issued: DateTime(2024));
      expect(
        certificationActivity(old, {'old': renewal}),
        CertificationActivity.archived,
      );
    });

    test('superseded when a newer card replaces it', () {
      final old = cert('old', issued: DateTime(2020));
      final renewal = cert('new', issued: DateTime(2024));
      expect(
        certificationActivity(old, {'old': renewal}),
        CertificationActivity.superseded,
      );
    });

    test('active otherwise', () {
      expect(
        certificationActivity(cert('a'), const {}),
        CertificationActivity.active,
      );
    });
  });

  group('activeCertifications', () {
    test('keeps only cards that are neither archived nor superseded', () {
      final result = activeCertifications([
        cert('old', issued: DateTime(2020)),
        cert('new', issued: DateTime(2024)),
        cert('outgrown', level: 'cmas2StarDiver', archived: true),
        cert('other', level: 'nitrox'),
      ]);
      expect([for (final c in result) c.id], ['new', 'other']);
    });
  });
}
