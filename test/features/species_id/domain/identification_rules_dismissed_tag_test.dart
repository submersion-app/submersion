import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart';

import 'identification_rules_fixtures.dart';

/// A tag whose animal is already decided is not a correction of some other
/// animal's guess (issue #5165).
void main() {
  const parrotTag = TaggedSpecies(speciesId: 'sp_queen_parrotfish');
  final neighbour = ruleId(
    'b',
    candidates: [(chromis, 0.7), (parrotfish, 0.2)],
  );

  test('a tag with an accepted animal does not also take a neighbour that '
      'lists it lower', () {
    final changed = reconcileDecisions(
      [
        ruleId(
          'a',
          decision: IdentificationDecision.accepted,
          decidedSpeciesId: 'sp_queen_parrotfish',
        ),
        neighbour,
      ],
      [parrotTag],
      now: ruleNow,
    );
    expect(changed, isEmpty);
  });

  test('a tag whose only animal the diver dismissed does not move to a '
      'neighbour that lists it lower', () {
    final changed = reconcileDecisions(
      [
        ruleId(
          'a',
          decision: IdentificationDecision.rejected,
          decidedSpeciesId: 'sp_queen_parrotfish',
        ),
        neighbour,
      ],
      [parrotTag],
      now: ruleNow,
    );
    expect(changed, isEmpty);
  });

  group('a dismissal a fresh analysis brought back', () {
    MediaIdentification reopenedParrot() => ruleId(
      'a',
      candidates: [(parrotfish, 0.8)],
    ).copyWith(decidedAt: ruleNow);

    test('is not accepted by itself while its species stays tagged', () {
      expect(reopenedParrot().reopened, isTrue);
      final changed = reconcileDecisions(
        [reopenedParrot()],
        [parrotTag],
        now: ruleNow,
      );
      expect(changed, isEmpty);
    });

    test('keeps its tag from moving to a neighbour that lists it lower', () {
      final changed = reconcileDecisions(
        [reopenedParrot(), neighbour],
        [parrotTag],
        now: ruleNow,
      );
      expect(changed, isEmpty);
    });

    test('is accepted once the diver names it from the frame', () {
      final changed = reconcileDecisions(
        [
          reopenedParrot().copyWith(
            claimedSpeciesId: () => 'sp_queen_parrotfish',
          ),
        ],
        [parrotTag],
        now: ruleNow,
      );
      expect(changed.single.decision, IdentificationDecision.accepted);
    });
  });
}
