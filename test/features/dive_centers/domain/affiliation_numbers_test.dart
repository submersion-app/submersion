import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/affiliation_numbers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';

/// The number an agency gives a dive center (issue #5661).
void main() {
  group('parseAffiliationNumbers', () {
    test('reads a JSON object', () {
      expect(parseAffiliationNumbers('{"SSI":"810100","SNSI":"2141"}'), {
        'SSI': '810100',
        'SNSI': '2141',
      });
    });

    test('reads a number stored as a number', () {
      expect(parseAffiliationNumbers('{"SSI":810100}'), {'SSI': '810100'});
    });

    test('reads anything else as no numbers', () {
      for (final stored in [
        null,
        '',
        'x{',
        '[1]',
        '"a"',
        '{"SSI":null}',
        '{"SSI":{}}',
      ]) {
        expect(parseAffiliationNumbers(stored), isEmpty, reason: '$stored');
      }
    });
  });

  test('cleaning trims, drops a leading hash, blanks and strays', () {
    expect(
      cleanAffiliationNumbers(
        {
          'SSI': ' # 810100 ',
          'SNSI': '#',
          'PADI': ' ',
          'GUE': '7',
          'RAID': 'A#1',
        },
        ['SSI', 'SNSI', 'PADI', 'RAID'],
      ),
      {'SSI': '810100', 'RAID': 'A#1'},
    );
  });

  test('no numbers are stored as null', () {
    expect(encodeAffiliationNumbers(const {}), isNull);
  });

  test('stored numbers read back', () {
    const numbers = {'SSI': '810100', 'Club "Blau"': 'Ä-1'};
    expect(parseAffiliationNumbers(encodeAffiliationNumbers(numbers)), numbers);
  });

  group('DiveCenter', () {
    final center = DiveCenter(
      id: 'c1',
      name: 'Reef Divers',
      affiliations: const ['SSI', 'PADI'],
      affiliationNumbers: const {'SSI': '#810100'},
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    test('labels an affiliation with its number, one hash only', () {
      expect(center.affiliationLabel('SSI'), 'SSI #810100');
      expect(center.affiliationLabel('PADI'), 'PADI');
    });

    test('copyWith keeps or replaces the numbers', () {
      expect(center.copyWith(name: 'X').affiliationNumbers, {'SSI': '#810100'});
      expect(
        center.copyWith(affiliationNumbers: const {}).affiliationNumbers,
        isEmpty,
      );
    });

    test('a different number is a different center', () {
      expect(
        center.copyWith(affiliationNumbers: const {'SSI': '1'}),
        isNot(center),
      );
    });

    test('the list display leaves the numbers out', () {
      expect(center.affiliationsDisplay, 'SSI, PADI');
    });
  });
}
