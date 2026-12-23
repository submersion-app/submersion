import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/domain/services/buddy_favorite_placement.dart';
import 'package:submersion/features/buddies/domain/services/buddy_list_grouping.dart';

/// Where the Buddies list places favourites (issue #6081).
void main() {
  final t = DateTime.utc(2026);

  Buddy buddy(String id, {bool favorite = false}) =>
      Buddy(id: id, name: id, isFavorite: favorite, createdAt: t, updatedAt: t);

  BuddyWithDiveCount entry(String id) =>
      BuddyWithDiveCount(buddy: buddy(id), diveCount: 0);

  group('BuddyFavoritePlacement', () {
    test('a buddy keeps the place it was first seen in', () {
      final placement = const BuddyFavoritePlacement().seeing([
        buddy('ana'),
        buddy('bo', favorite: true),
      ]);

      expect(placement.isPlacedFirst(buddy('ana', favorite: true)), isFalse);
      expect(placement.isPlacedFirst(buddy('bo')), isTrue);
    });

    test('a buddy seen later is placed by its own favourite', () {
      final placement = const BuddyFavoritePlacement()
          .seeing([buddy('ana')])
          .seeing([buddy('ana', favorite: true), buddy('cy', favorite: true)]);

      expect(placement.isPlacedFirst(buddy('ana', favorite: true)), isFalse);
      expect(placement.isPlacedFirst(buddy('cy', favorite: true)), isTrue);
    });

    test('a buddy never seen is placed by its own favourite', () {
      const placement = BuddyFavoritePlacement();

      expect(placement.isPlacedFirst(buddy('ana', favorite: true)), isTrue);
      expect(placement.isPlacedFirst(buddy('ana')), isFalse);
    });

    test('seeing no one new returns the same placement', () {
      final placement = const BuddyFavoritePlacement().seeing([buddy('ana')]);

      expect(
        identical(placement.seeing([buddy('ana', favorite: true)]), placement),
        isTrue,
      );
    });
  });

  group('buildFlatBuddyRows', () {
    List<String> describe(List<BuddyListRow> rows) => [
      for (final row in rows)
        switch (row) {
          final BuddyListHeader h => '# ${h.label} (${h.count})',
          final BuddyListEntry e => e.entry.buddy.id,
        },
    ];

    List<String> build(List<String> favorites, List<String> others) => describe(
      buildFlatBuddyRows(
        favorites: favorites.map(entry).toList(),
        others: others.map(entry).toList(),
        favoritesLabel: 'Favorites',
        allLabel: 'All buddies',
      ),
    );

    test('favourites and the rest each get a heading', () {
      expect(build(['bo'], ['ana', 'cy']), [
        '# Favorites (1)',
        'bo',
        '# All buddies (2)',
        'ana',
        'cy',
      ]);
    });

    test('with no favourites the list has no headings', () {
      expect(build([], ['ana', 'cy']), ['ana', 'cy']);
    });

    test('with only favourites the second heading is left out', () {
      expect(build(['ana', 'bo'], []), ['# Favorites (2)', 'ana', 'bo']);
    });

    test('a row is keyed by its buddy id', () {
      final rows = buildFlatBuddyRows(
        favorites: [entry('bo')],
        others: [entry('ana')],
        favoritesLabel: '',
        allLabel: '',
      );

      expect(rows.whereType<BuddyListEntry>().map((r) => r.rowKey), [
        'bo',
        'ana',
      ]);
      expect(groupedRowIndexOf(rows, 'ana'), 3);
    });
  });
}
