import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/domain/species_chip_counts.dart';

import 'species_test_entries.dart';

void main() {
  // Three fish (one with no picture), a shark with one and a ray without.
  final entries = [
    seenEntry('grouper'),
    seenEntry('snapper'),
    seenEntry('coney'),
    seenEntry('nurse', category: SpeciesCategory.shark),
    seenEntry('manta', category: SpeciesCategory.ray),
  ];
  bool hasPicture(SeenSpecies e) =>
      e.species.id != 'coney' && e.species.id != 'manta';

  SpeciesChipCounts count({
    SpeciesCategory? category,
    bool noPhotoOnly = false,
    List<SeenSpecies>? of,
  }) => countSpeciesChips(
    of ?? entries,
    category: category,
    noPhotoOnly: noPhotoOnly,
    hasPicture: hasPicture,
  );

  test('nothing on: every chip counts the whole result', () {
    final counts = count();
    expect(counts.all, 5);
    expect(counts.byCategory, {
      SpeciesCategory.fish: 3,
      SpeciesCategory.shark: 1,
      SpeciesCategory.ray: 1,
    });
    expect(counts.withoutPhoto, 2);
  });

  test('without photo narrows All and the categories, not itself', () {
    final counts = count(noPhotoOnly: true);
    expect(counts.all, 2);
    expect(counts.byCategory, {
      SpeciesCategory.fish: 1,
      SpeciesCategory.ray: 1,
    });
    expect(counts.withoutPhoto, 2);
  });

  test('a category narrows without photo, not All or the categories', () {
    final counts = count(category: SpeciesCategory.fish);
    expect(counts.all, 5);
    expect(counts.byCategory[SpeciesCategory.fish], 3);
    expect(counts.byCategory[SpeciesCategory.shark], 1);
    expect(counts.withoutPhoto, 1);
  });

  test('both on: each number is what tapping its chip would show', () {
    final counts = count(category: SpeciesCategory.shark, noPhotoOnly: true);
    expect(counts.all, 2);
    expect(counts.byCategory.containsKey(SpeciesCategory.shark), isFalse);
    expect(counts.withoutPhoto, 0);
  });

  test('no species: zeros', () {
    final counts = count(of: const []);
    expect(counts.all, 0);
    expect(counts.byCategory, isEmpty);
    expect(counts.withoutPhoto, 0);
  });

  group('groups (issue #5692)', () {
    final mixed = [
      seenEntry('grouper'),
      seenEntry('butterflyfish', isGroup: true),
      seenEntry('turtle', category: SpeciesCategory.turtle, isGroup: true),
      seenEntry('nurse', category: SpeciesCategory.shark),
    ];

    test('are in no number', () {
      final counts = count(of: mixed);
      expect(counts.all, 2);
      expect(counts.byCategory, {
        SpeciesCategory.fish: 1,
        SpeciesCategory.shark: 1,
      });
      expect(counts.withoutPhoto, 0);
      // The group is the one entry without a picture: still not a species.
      expect(count(of: [seenEntry('coney', isGroup: true)]).withoutPhoto, 0);
    });

    test('a category holding only groups is named, not counted', () {
      expect(count(of: mixed).groupOnlyCategories, {SpeciesCategory.turtle});
      expect(count().groupOnlyCategories, isEmpty);
    });

    test('a group the photo filter hides keeps no category', () {
      expect(count(of: mixed, noPhotoOnly: true).groupOnlyCategories, isEmpty);
    });
  });
}
