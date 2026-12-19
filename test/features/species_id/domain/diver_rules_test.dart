import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/domain/entities/diver_check.dart';
import 'package:submersion/features/species_id/domain/services/diver_rules.dart';

DiverCheck _check(String peopleDetectorId) => DiverCheck(
  mediaId: 'm1',
  peopleDetectorId: peopleDetectorId,
  checkedAt: DateTime.utc(2026, 12, 19),
  marks: const [],
);

void main() {
  group('needsDiverCheck (issue #5887)', () {
    test('a photo never checked needs one', () {
      expect(needsDiverCheck(check: null, peopleDetectorId: 'p1'), isTrue);
    });

    test('a check made with another diver model needs one again', () {
      expect(
        needsDiverCheck(check: _check('p0'), peopleDetectorId: 'p1'),
        isTrue,
      );
    });

    test('a check made with this diver model needs none', () {
      expect(
        needsDiverCheck(check: _check('p1'), peopleDetectorId: 'p1'),
        isFalse,
      );
    });

    test('no diver model installed needs none', () {
      expect(needsDiverCheck(check: null, peopleDetectorId: null), isFalse);
    });
  });
}
