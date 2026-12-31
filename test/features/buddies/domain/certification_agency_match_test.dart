import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/buddies/domain/certification_agency_match.dart';

void main() {
  group('certificationTitleNamesAgency', () {
    test('a custom name matches the agency loosely', () {
      for (final title in [
        'PADI Rescue Diver',
        'Padi Rescue Diver',
        'PADI - Rescue Diver',
        'PADIRescue',
      ]) {
        expect(
          certificationTitleNamesAgency(title, 'PADI', derived: false),
          isTrue,
          reason: title,
        );
      }
      expect(
        certificationTitleNamesAgency('Bill Ansell', 'PADI', derived: false),
        isFalse,
      );
    });

    test('a derived name matches the agency only as a whole word', () {
      expect(
        certificationTitleNamesAgency('Decompression', 'SSI', derived: true),
        isFalse,
      );
      expect(
        certificationTitleNamesAgency('Reddingsduiker', 'DDI', derived: true),
        isFalse,
      );
      expect(
        certificationTitleNamesAgency('GUE Fundamentals', 'GUE', derived: true),
        isTrue,
      );
      expect(
        certificationTitleNamesAgency('PADI', 'PADI', derived: true),
        isTrue,
      );
      expect(
        certificationTitleNamesAgency('Cave NSS-CDS', 'NSS-CDS', derived: true),
        isTrue,
      );
    });

    test('an agency name with no letters or digits never matches', () {
      expect(
        certificationTitleNamesAgency('Open Water', '---', derived: false),
        isFalse,
      );
      expect(
        certificationTitleNamesAgency('Open Water', '---', derived: true),
        isFalse,
      );
      // A non-Latin agency name leaves nothing for the loose comparison.
      expect(
        certificationTitleNamesAgency('Open Water', '不明', derived: false),
        isFalse,
      );
    });
  });
}
