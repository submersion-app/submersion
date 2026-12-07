import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/pack_names.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';

const _crab = PackCandidate(
  gbifKey: 2224422,
  scientificName: 'Dardanus lagopodes',
  commonName: 'Dark Knee Hermit Crab',
  category: SpeciesCategory.invertebrate,
);

void main() {
  group('parsePackNames', () {
    test('reads each candidate by key and language', () {
      final names = parsePackNames(
        '{"2224422": {"de": "Schwarzaugen-Dardanus", "fr": "Pagure"}}',
      );
      expect(names.nameFor(2224422, 'de'), 'Schwarzaugen-Dardanus');
      expect(names.nameFor(2224422, 'fr'), 'Pagure');
    });

    test('has no name for an absent key or language', () {
      final names = parsePackNames('{"2224422": {"de": "Schwarzaugen"}}');
      expect(names.nameFor(1, 'de'), isNull);
      expect(names.nameFor(2224422, 'ja'), isNull);
      expect(PackNames.empty.nameFor(2224422, 'de'), isNull);
    });

    test('skips names that are not text or are empty', () {
      final names = parsePackNames('{"7": {"de": 3, "fr": "", "it": "Ok"}}');
      expect(names.nameFor(7, 'de'), isNull);
      expect(names.nameFor(7, 'fr'), isNull);
      expect(names.nameFor(7, 'it'), 'Ok');
    });

    for (final source in ['[]', '{', '{"x": {}}', '{"7": "de"}']) {
      test('refuses $source', () {
        expect(
          () => parsePackNames(source),
          throwsA(
            isA<PackManifestException>().having(
              (e) => e.reason,
              'reason',
              PackManifestFailure.malformed,
            ),
          ),
        );
      });
    }
  });

  group('localizedCandidateName', () {
    final names = parsePackNames(
      '{"2224422": {"de": "Schwarzaugen-Dardanus"}}',
    );

    test('takes the name for the language', () {
      expect(
        localizedCandidateName(_crab, names, 'de'),
        'Schwarzaugen-Dardanus',
      );
    });

    test('falls back to the English common name', () {
      expect(localizedCandidateName(_crab, names, 'en'), _crab.commonName);
      expect(localizedCandidateName(_crab, names, 'fr'), _crab.commonName);
      expect(
        localizedCandidateName(_crab, PackNames.empty, 'de'),
        _crab.commonName,
      );
    });
  });
}
