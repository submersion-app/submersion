import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_another.dart';

import '../../media/presentation/support/media_widget_harness.dart';
import '../data/identification_fixtures.dart';

/// The possible matches Another species offers (issue #5854).
void main() {
  /// An app tag of the row's species on photo [index], whose animal lists
  /// two other species of its own.
  ReviewItem tagged(int index) => ReviewItem(
    media: testMediaItem(id: 'm$index', diveId: 'd1'),
    tag: MediaSpeciesTag(
      id: 't$index',
      mediaId: 'm$index',
      speciesId: 'sp1',
      createdAt: DateTime.utc(2026),
      unconfirmed: true,
    ),
    score: index / 100,
    cropIdentificationId: 'i$index',
  );

  NamedCandidate named(int gbifKey) => NamedCandidate(
    candidate: PackCandidate(
      gbifKey: gbifKey,
      scientificName: 'Species $gbifKey',
      commonName: 'Fish $gbifKey',
      category: SpeciesCategory.fish,
    ),
    score: 0.1,
  );

  final row = ReviewRow(
    key: 's:sp1',
    species: const Species(
      id: 'sp1',
      commonName: 'Rock Beauty',
      scientificName: 'Holacanthus tricolor',
      category: SpeciesCategory.fish,
    ),
    items: [for (var i = 0; i < 300; i++) tagged(i)],
  );

  test('a row of hundreds of photos reads only its best few, and lists a '
      'few matches', () async {
    final read = <String>[];
    final matches = await reviewMatches(
      row,
      row.items,
      forMedia: (mediaId) async {
        read.add(mediaId);
        final index = int.parse(mediaId.substring(1));
        return [
          identification(
            'i$index',
            mediaId: mediaId,
          ).copyWith(candidates: [named(index * 10), named(index * 10 + 1)]),
        ];
      },
    );

    expect(read, ['m299', 'm298', 'm297']);
    expect(matches, hasLength(kReviewMatchesShown));
    expect(matches.first.gbifKey, 2990);
  });

  test('the row\'s own species is never offered as its correction', () async {
    const own = NamedCandidate(
      candidate: PackCandidate(
        gbifKey: 42,
        scientificName: 'Holacanthus tricolor',
        commonName: 'Rock Beauty',
        category: SpeciesCategory.fish,
      ),
      score: 0.9,
    );
    final matches = await reviewMatches(
      row,
      [row.items.first],
      forMedia: (mediaId) async => [
        identification(
          'i0',
          mediaId: mediaId,
        ).copyWith(candidates: [own, named(7)]),
      ],
    );

    expect(matches.map((m) => m.gbifKey), [7]);
  });
}
