import 'package:submersion/features/buddies/domain/entities/buddy.dart';

/// Which buddies the Buddies list places among the favourites, as it first
/// saw them (issue #6081).
///
/// The list pins favourites to the top. Moving a row the moment its
/// favourite changes would take it from under the diver, so the list holds
/// one of these while it shows: a buddy keeps the place it was first seen
/// in, and a fresh one, made when the list is opened again or put in another
/// order, places everyone by the favourite they have by then.
class BuddyFavoritePlacement {
  const BuddyFavoritePlacement([this._placed = const {}]);

  final Map<String, bool> _placed;

  /// This placement with each of [buddies] not yet seen placed by the
  /// favourite it has now; this same object when all have been seen.
  BuddyFavoritePlacement seeing(Iterable<Buddy> buddies) {
    final unseen = {
      for (final b in buddies)
        if (!_placed.containsKey(b.id)) b.id: b.isFavorite,
    };
    if (unseen.isEmpty) return this;
    return BuddyFavoritePlacement({..._placed, ...unseen});
  }

  /// Whether [buddy] goes among the favourites at the top.
  bool isPlacedFirst(Buddy buddy) => _placed[buddy.id] ?? buddy.isFavorite;
}
