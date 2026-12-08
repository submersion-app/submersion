import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/marine_life/domain/newest_species.dart';

import 'species_test_entries.dart';

void main() {
  test('newest first seen comes first', () {
    final entries = [
      seenEntry('old', first: DateTime.utc(2020)),
      seenEntry('new', first: DateTime.utc(2026, 12)),
      seenEntry('mid', first: DateTime.utc(2024, 6)),
    ];
    expect(newestSpecies(entries).map((e) => e.species.id), [
      'new',
      'mid',
      'old',
    ]);
  });

  test('a tie on the day is ordered by species id', () {
    final day = DateTime.utc(2025, 3, 3);
    final entries = [seenEntry('b', first: day), seenEntry('a', first: day)];
    expect(newestSpecies(entries).map((e) => e.species.id), ['a', 'b']);
  });

  test('at most limit species, twelve by default', () {
    final entries = [
      for (var i = 0; i < 20; i++)
        seenEntry('s$i', first: DateTime.utc(2020, 1, i + 1)),
    ];
    expect(newestSpecies(entries), hasLength(12));
    expect(newestSpecies(entries, limit: 3), hasLength(3));
    expect(newestSpecies(entries).first.species.id, 's19');
  });

  test('no species gives none', () {
    expect(newestSpecies(const []), isEmpty);
  });
}
