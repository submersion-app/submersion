import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';

void main() {
  Certification base() => Certification(
    id: 'c1',
    name: 'Nitrox',
    agency: CertificationAgency.padi.name,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 1),
  );

  test('buddyId defaults to null and round-trips through copyWith', () {
    expect(base().buddyId, isNull);
    final owned = base().copyWith(buddyId: 'b1');
    expect(owned.buddyId, 'b1');
    // buddyId participates in equality
    expect(owned == base(), isFalse);
    expect(owned == base().copyWith(buddyId: 'b1'), isTrue);
  });

  test('isArchived defaults to false and survives copyWith and clearPhotos '
      '(#5601)', () {
    expect(base().isArchived, isFalse);
    final archived = base().copyWith(isArchived: true);
    expect(archived.isArchived, isTrue);
    expect(archived.copyWith(name: 'n').isArchived, isTrue);
    expect(archived.clearPhotos(clearFront: true).isArchived, isTrue);
    expect(archived, isNot(base()));
  });

  test('copyWith and clearPhotos keep cardImagesLoaded', () {
    final metadata = Certification(
      id: 'c',
      name: 'n',
      agency: 'padi',
      cardImagesLoaded: false,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    expect(metadata.copyWith(name: 'm').cardImagesLoaded, isFalse);
    expect(metadata.clearPhotos(clearFront: true).cardImagesLoaded, isFalse);
    expect(metadata.copyWith(cardImagesLoaded: true).cardImagesLoaded, isTrue);
  });

  test('a certification read in full differs from its metadata', () {
    final metadata = Certification(
      id: 'c',
      name: 'n',
      agency: 'padi',
      cardImagesLoaded: false,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    expect(metadata.copyWith(cardImagesLoaded: true), isNot(metadata));
  });

  test('clearPhotos preserves buddyId', () {
    final owned = base().copyWith(buddyId: 'b1');
    expect(owned.clearPhotos(clearFront: true).buddyId, 'b1');
  });

  group('dual credentials', () {
    test('a single-agency card has one credential and no extras', () {
      final c = base();
      expect(c.hasMultipleCredentials, isFalse);
      expect(c.credentials, const [
        CertificationCredential(agency: 'padi', level: null),
      ]);
    });

    test('credentials is the row pair followed by the extras, in order', () {
      final c = base().copyWith(
        agency: CertificationAgency.ffessm.name,
        level: CertificationLevel.ffessmN1.name,
        additionalCredentials: const [
          CertificationCredential(agency: 'cmas', level: 'cmas1StarDiver'),
        ],
      );
      expect(c.hasMultipleCredentials, isTrue);
      expect(c.credentials.map((x) => x.agency), [
        CertificationAgency.ffessm.name,
        CertificationAgency.cmas.name,
      ]);
      expect(c.credentials.map((x) => x.level), [
        CertificationLevel.ffessmN1.name,
        CertificationLevel.cmas1StarDiver.name,
      ]);
    });

    test('additionalCredentials round-trips through copyWith and equality', () {
      const extra = [CertificationCredential(agency: 'cmas')];
      final a = base().copyWith(additionalCredentials: extra);
      expect(a.additionalCredentials, extra);
      expect(a == base(), isFalse);
      expect(a == base().copyWith(additionalCredentials: extra), isTrue);
      expect(a.clearPhotos(clearBack: true).additionalCredentials, extra);
    });

    group('credential card numbers (issue #5734)', () {
      Certification vdst() => base().copyWith(
        agency: 'vdst',
        cardNumber: 'VDST-1',
        additionalCredentials: const [
          CertificationCredential(agency: 'cmas', level: 'cmas1StarDiver'),
        ],
        credentialCardNumbers: const {'cmas': 'GER/F00-1'},
      );

      test('default to none', () {
        expect(base().credentialCardNumbers, isEmpty);
        expect(base().additionalCardNumbers, isEmpty);
      });

      test('cardNumberFor reads the primary number for the primary agency', () {
        expect(vdst().cardNumberFor('vdst'), 'VDST-1');
        expect(vdst().cardNumberFor('cmas'), 'GER/F00-1');
      });

      test('cardNumberFor ignores an agency the card does not list', () {
        final stale = vdst().copyWith(
          credentialCardNumbers: const {'cmas': 'GER/F00-1', 'ffessm': 'F-9'},
        );
        expect(stale.cardNumberFor('ffessm'), isNull);
        expect(stale.cardNumberFor('padi'), isNull);
      });

      test('additionalCardNumbers lists listed agencies with a number', () {
        final c = vdst().copyWith(
          additionalCredentials: const [
            CertificationCredential(agency: 'cmas', level: 'cmas1StarDiver'),
            CertificationCredential(agency: 'cmas', level: 'nitrox'),
            CertificationCredential(agency: 'ssi'),
            CertificationCredential(agency: 'vdst'),
          ],
          credentialCardNumbers: const {
            'cmas': 'GER/F00-1',
            'ssi': '  ',
            'vdst': 'X',
            'ffessm': 'F-9',
          },
        );
        expect(c.additionalCardNumbers, [
          (agency: 'cmas', number: 'GER/F00-1'),
        ]);
      });

      test('round-trip through copyWith, clearPhotos and equality', () {
        final c = vdst();
        expect(c.credentialCardNumbers, {'cmas': 'GER/F00-1'});
        expect(c.clearPhotos(clearFront: true).credentialCardNumbers, {
          'cmas': 'GER/F00-1',
        });
        expect(c == c.copyWith(credentialCardNumbers: const {}), isFalse);
        expect(
          c == c.copyWith(credentialCardNumbers: const {'cmas': 'GER/F00-1'}),
          isTrue,
        );
      });
    });

    test('CertificationCredential JSON codec', () {
      const cred = CertificationCredential(
        agency: 'cmas',
        level: 'cmas1StarDiver',
      );
      expect(CertificationCredential.fromJson(cred.toJson()), cred);
      const bare = CertificationCredential(agency: 'ffessm');
      expect(bare.toJson().containsKey('level'), isFalse);
      expect(CertificationCredential.fromJson(bare.toJson()), bare);
    });
  });
}
