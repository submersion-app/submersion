import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/services/lake_source_licence.dart';

void main() {
  group('LakeSourceLicence.parse', () {
    test('a licence without link or note keeps its whole text', () {
      final l = LakeSourceLicence.parse(
        'Open Government Data (OGD), free use with attribution',
      );
      expect(l.name, 'Open Government Data (OGD), free use with attribution');
      expect(l.url, isNull);
      expect(l.changes, isNull);
    });

    test('splits the note on what was changed from the licence', () {
      final l = LakeSourceLicence.parse(
        'CC BY (as listed on data.gv.at, no version given); modified: '
        'reprojected, resampled, tiled',
      );
      expect(l.name, 'CC BY (as listed on data.gv.at, no version given)');
      expect(l.url, isNull);
      expect(l.changes, 'modified: reprojected, resampled, tiled');
    });

    test('takes the licence link out of the name', () {
      final l = LakeSourceLicence.parse(
        'Datenlizenz Deutschland – Namensnennung – Version 2.0 '
        '(dl-de/by-2-0), https://www.govdata.de/dl-de/by-2-0; Daten geändert '
        '(modified): depth bands interpolated to a grid, reprojected, tiled',
      );
      expect(
        l.name,
        'Datenlizenz Deutschland – Namensnennung – Version 2.0 (dl-de/by-2-0)',
      );
      expect(l.url, Uri.parse('https://www.govdata.de/dl-de/by-2-0'));
      expect(
        l.changes,
        'Daten geändert (modified): depth bands interpolated to a grid, '
        'reprojected, tiled',
      );
    });

    test('keeps every sentence of a longer note', () {
      final l = LakeSourceLicence.parse(
        'Creative Commons Attribution 4.0 (CC BY 4.0), '
        'https://creativecommons.org/licenses/by/4.0/; Ranta10 is based on '
        'the topographic database of the National Land Survey of Finland '
        '(MML); modified: soundings triangulated to a grid, reprojected, tiled',
      );
      expect(l.name, 'Creative Commons Attribution 4.0 (CC BY 4.0)');
      expect(l.url, Uri.parse('https://creativecommons.org/licenses/by/4.0/'));
      expect(
        l.changes,
        'Ranta10 is based on the topographic database of the National Land '
        'Survey of Finland (MML); modified: soundings triangulated to a grid, '
        'reprojected, tiled',
      );
    });

    test('a link in brackets leaves the brackets out of link and name', () {
      final l = LakeSourceLicence.parse(
        'CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/); modified',
      );
      expect(l.url, Uri.parse('https://creativecommons.org/licenses/by/4.0/'));
      expect(l.name, 'CC BY 4.0');
      expect(l.changes, 'modified');
    });

    test('a link that ends a sentence leaves the full stop behind', () {
      final l = LakeSourceLicence.parse(
        'CC BY 4.0, https://creativecommons.org/licenses/by/4.0.',
      );
      expect(l.url, Uri.parse('https://creativecommons.org/licenses/by/4.0'));
      expect(l.name, 'CC BY 4.0');
    });

    test('every address of a licence with several is a link of its own', () {
      // As the pack words the Woerthersee survey.
      final l = LakeSourceLicence.parse(
        'CC BY, version not stated by the publisher (data.gv.at lists only '
        'CC BY), so both candidate texts are given: CC BY 4.0, '
        'https://creativecommons.org/licenses/by/4.0/, or CC BY 3.0 AT, '
        'https://creativecommons.org/licenses/by/3.0/at/; modified: '
        'reprojected, resampled, tiled',
      );
      expect(
        l.name,
        'CC BY, version not stated by the publisher (data.gv.at lists only '
        'CC BY), so both candidate texts are given: CC BY 4.0, or CC BY 3.0 AT',
      );
      expect(l.urls, [
        Uri.parse('https://creativecommons.org/licenses/by/4.0/'),
        Uri.parse('https://creativecommons.org/licenses/by/3.0/at/'),
      ]);
      expect(l.url, isNull, reason: 'no single text to open');
      expect(l.changes, 'modified: reprojected, resampled, tiled');
    });

    test('an address given twice is one link', () {
      final l = LakeSourceLicence.parse(
        'CC BY 4.0, https://example.org/by, in full: https://example.org/by',
      );
      expect(l.url, Uri.parse('https://example.org/by'));
    });

    test('an address in the note stays there next to the licence link', () {
      final l = LakeSourceLicence.parse(
        'CC BY 4.0, https://example.org/by; cite as: Albers (2026), '
        'https://doi.org/10.1594/PANGAEA.997464; modified',
      );
      expect(l.url, Uri.parse('https://example.org/by'));
      expect(l.name, 'CC BY 4.0');
      expect(
        l.changes,
        'cite as: Albers (2026), https://doi.org/10.1594/PANGAEA.997464; '
        'modified',
      );
    });

    test('an address only the note holds is the licence link', () {
      final l = LakeSourceLicence.parse(
        'CC BY 4.0; see https://example.org/by',
      );
      expect(l.name, 'CC BY 4.0');
      expect(l.url, Uri.parse('https://example.org/by'));
      expect(l.changes, 'see');
    });

    test('a link alone still leaves a name to show', () {
      final l = LakeSourceLicence.parse('https://example.org/licence');
      expect(l.url, Uri.parse('https://example.org/licence'));
      expect(l.name, 'https://example.org/licence');
      expect(l.changes, isNull);
    });

    test('an address that is not https is no link and stays in the name', () {
      final l = LakeSourceLicence.parse(
        'CC BY 4.0, http://example.org/licence; modified',
      );
      expect(l.url, isNull);
      expect(l.name, 'CC BY 4.0, http://example.org/licence');
      expect(l.changes, 'modified');
    });

    test('an empty licence gives an empty name and nothing else', () {
      final l = LakeSourceLicence.parse('');
      expect(l.name, isEmpty);
      expect(l.url, isNull);
      expect(l.changes, isNull);
    });
  });
}
