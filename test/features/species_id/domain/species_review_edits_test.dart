import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart';
import 'package:submersion/features/species_id/domain/value_objects/species_review_edits.dart';

import '../data/identification_fixtures.dart';

/// What the diver decides on Species to review, held until Save (issue
/// #4727).
void main() {
  MediaItem media(String id) => MediaItem(
    id: id,
    diveId: 'd1',
    mediaType: MediaType.photo,
    takenAt: DateTime.utc(2026),
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );
  final suggestion = groupSuggestions([identification('i1')], const []).single;
  final tagged = ReviewItem(
    media: media('a'),
    tag: MediaSpeciesTag(
      id: 't1',
      mediaId: 'a',
      speciesId: 'sp1',
      createdAt: DateTime.utc(2026),
      unconfirmed: true,
    ),
  );
  final suggested = ReviewItem(media: media('b'), suggestion: suggestion);
  final row = ReviewRow(key: 's:sp1', items: [tagged, suggested]);

  test('Confirm on a mixed row confirms the tags and adds the suggestions', () {
    final edits = SpeciesReviewEdits.none.decideRow(row, keep: true);
    expect(edits.decisionFor(row.key, 'a'), ReviewDecision.confirm);
    expect(edits.decisionFor(row.key, 'b'), ReviewDecision.add);
    expect(edits.isRowSettled(row), isTrue);
  });

  test('Remove on a mixed row removes the tags and dismisses the '
      'suggestions', () {
    final edits = SpeciesReviewEdits.none.decideRow(row, keep: false);
    expect(edits.decisionFor(row.key, 'a'), ReviewDecision.remove);
    expect(edits.decisionFor(row.key, 'b'), ReviewDecision.dismiss);
  });

  test('a row\'s button leaves an item already decided as it is', () {
    final edits = SpeciesReviewEdits.none
        .decideItem(row, tagged, keep: false)
        .decideRow(row, keep: true);
    expect(edits.decisionFor(row.key, 'a'), ReviewDecision.remove);
    expect(edits.decisionFor(row.key, 'b'), ReviewDecision.add);
  });

  test('undoing every decision leaves nothing to save', () {
    final edits = SpeciesReviewEdits.none
        .decideRow(row, keep: true)
        .undoRow(row);
    expect(edits.isEmpty, isTrue);
    expect(
      SpeciesReviewEdits.none
          .decideItem(row, suggested, keep: true)
          .undoItem(row, suggested)
          .isEmpty,
      isTrue,
    );
  });

  test('prunedTo drops decisions on a photo no longer in that row', () {
    final edits = SpeciesReviewEdits.none.decideRow(row, keep: false);
    // A reload moved b to another species' row; a stays where it was.
    final pruned = edits.prunedTo([
      ReviewGroup(
        kind: ReviewGroupKind.dive,
        tagged: [
          ReviewRow(key: 's:sp1', items: [tagged]),
          ReviewRow(key: 's:sp2', items: [suggested]),
        ],
        suggested: const [],
      ),
    ]);

    expect(pruned.decisionFor('s:sp1', 'a'), ReviewDecision.remove);
    expect(pruned.decisionFor('s:sp1', 'b'), isNull);
  });

  group('another species (issue #5854)', () {
    const lizardfish = NamedSpecies.species(
      Species(
        id: 'sp_lizardfish',
        commonName: 'Lizardfish',
        category: SpeciesCategory.fish,
      ),
    );
    const stoplight = NamedSpecies.candidate(
      PackCandidate(
        gbifKey: 5,
        scientificName: 'Sparisoma viride',
        commonName: 'Stoplight Parrotfish',
        category: SpeciesCategory.fish,
      ),
    );

    test('naming an item holds Another with the species named', () {
      final edits = SpeciesReviewEdits.none.nameItem(row, suggested, stoplight);

      expect(edits.decisionFor(row.key, 'b'), ReviewDecision.another);
      expect(edits.namedFor(row.key, 'b'), stoplight);
      expect(ReviewDecision.another.keeps, isFalse);
      expect(edits.decisionFor(row.key, 'a'), isNull);
      expect(edits.isEmpty, isFalse);
    });

    test('naming a row names every item not yet decided', () {
      final edits = SpeciesReviewEdits.none
          .decideItem(row, tagged, keep: true)
          .nameRow(row, lizardfish);

      expect(edits.decisionFor(row.key, 'a'), ReviewDecision.confirm);
      expect(edits.namedFor(row.key, 'a'), isNull);
      expect(edits.decisionFor(row.key, 'b'), ReviewDecision.another);
      expect(edits.namedFor(row.key, 'b'), lizardfish);
      expect(edits.isRowSettled(row), isTrue);
    });

    test('another answer, undo and prune drop the species named', () {
      final named = SpeciesReviewEdits.none.nameRow(row, lizardfish);

      final answered = named.decideItem(row, suggested, keep: true);
      expect(answered.decisionFor(row.key, 'b'), ReviewDecision.add);
      expect(answered.namedFor(row.key, 'b'), isNull);

      expect(named.undoItem(row, suggested).namedFor(row.key, 'b'), isNull);
      expect(named.undoRow(row).isEmpty, isTrue);
      expect(named.undoRow(row), SpeciesReviewEdits.none);

      final pruned = named.prunedTo([
        ReviewGroup(
          kind: ReviewGroupKind.dive,
          tagged: [
            ReviewRow(key: 's:sp1', items: [tagged]),
          ],
          suggested: const [],
        ),
      ]);
      expect(pruned.namedFor(row.key, 'a'), lizardfish);
      expect(pruned.namedFor(row.key, 'b'), isNull);
    });

    test('naming the row\'s own species is a Yes', () {
      const same = NamedSpecies.species(
        Species(id: 'sp1', commonName: 'Same', category: SpeciesCategory.fish),
      );
      final byItem = SpeciesReviewEdits.none.nameItem(row, suggested, same);
      expect(byItem.decisionFor(row.key, 'b'), ReviewDecision.add);
      expect(byItem.namedFor(row.key, 'b'), isNull);
      expect(
        SpeciesReviewEdits.none.nameRow(row, same),
        SpeciesReviewEdits.none.decideRow(row, keep: true),
      );

      // A suggestions-only row is its candidate's species, by GBIF key or
      // by the catalogue id a pick from the search carries.
      final suggestedRow = ReviewRow(
        key: 'g:2393681',
        candidate: suggestion.top.candidate,
        items: [suggested],
      );
      final queen = NamedSpecies.species(
        Species(
          id: suggestion.top.candidate.catalogId!,
          commonName: 'Queen Parrotfish',
          category: SpeciesCategory.fish,
        ),
      );
      expect(
        SpeciesReviewEdits.none
            .nameItem(suggestedRow, suggested, queen)
            .decisionFor(suggestedRow.key, 'b'),
        ReviewDecision.add,
      );
      expect(
        SpeciesReviewEdits.none
            .nameItem(
              suggestedRow,
              suggested,
              NamedSpecies.candidate(suggestion.top.candidate),
            )
            .decisionFor(suggestedRow.key, 'b'),
        ReviewDecision.add,
      );
    });

    test('a possible match of the row\'s species by scientific name is a '
        'Yes, whatever its key: Save finds the species by that name', () {
      final known = ReviewRow(
        key: 's:sp_wrasse',
        species: const Species(
          id: 'sp_wrasse',
          commonName: 'Creole Wrasse',
          scientificName: 'Clepticus parrae',
          category: SpeciesCategory.fish,
        ),
        items: [suggested],
      );
      const synonym = NamedSpecies.candidate(
        PackCandidate(
          gbifKey: 999,
          scientificName: ' clepticus PARRAE',
          commonName: 'Creole Wrasse',
          category: SpeciesCategory.fish,
        ),
      );
      expect(
        SpeciesReviewEdits.none
            .nameItem(known, suggested, synonym)
            .decisionFor(known.key, 'b'),
        ReviewDecision.add,
      );
    });

    test('a species picked from the search is the one named, though it '
        'shares the row\'s scientific name: Save tags it by its id', () {
      // The diver's own species beside the catalogue's, of one scientific
      // name: a Yes would tag the catalogue's instead.
      final suggestedRow = ReviewRow(
        key: 'g:2393681',
        candidate: suggestion.top.candidate,
        items: [suggested],
      );
      const picked = NamedSpecies.species(
        Species(
          id: 'own-queen',
          commonName: 'Queen Parrotfish (terminal phase)',
          scientificName: 'Scarus vetula',
          category: SpeciesCategory.fish,
        ),
      );
      final edits = SpeciesReviewEdits.none.nameItem(
        suggestedRow,
        suggested,
        picked,
      );

      expect(edits.decisionFor(suggestedRow.key, 'b'), ReviewDecision.another);
      expect(edits.namedFor(suggestedRow.key, 'b'), picked);
    });

    test('two holds naming the same species are equal; a different one '
        'is not', () {
      expect(
        SpeciesReviewEdits.none.nameRow(row, lizardfish),
        SpeciesReviewEdits.none.nameRow(row, lizardfish),
      );
      expect(
        SpeciesReviewEdits.none.nameRow(row, lizardfish),
        isNot(SpeciesReviewEdits.none.nameRow(row, stoplight)),
      );
    });
  });

  test('prunedTo keeps every decision still listed', () {
    final edits = SpeciesReviewEdits.none.decideRow(row, keep: true);

    expect(
      edits.prunedTo([
        ReviewGroup(
          kind: ReviewGroupKind.dive,
          tagged: [row],
          suggested: const [],
        ),
      ]),
      edits,
    );
  });
}
