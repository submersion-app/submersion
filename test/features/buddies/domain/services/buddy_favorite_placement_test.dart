import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/services/buddy_favorite_placement.dart';

/// Where the Buddies list places favourites (issue #6081).
void main() {
  final t = DateTime.utc(2026);

  Buddy buddy(String id, {bool favorite = false}) =>
      Buddy(id: id, name: id, isFavorite: favorite, createdAt: t, updatedAt: t);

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
}
