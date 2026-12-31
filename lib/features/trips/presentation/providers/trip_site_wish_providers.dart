import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/trips/data/repositories/trip_site_wish_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';

final tripSiteWishRepositoryProvider = Provider<TripSiteWishRepository>(
  (ref) => TripSiteWishRepository(),
);

/// A trip's site wish list as stored, in the order the sites were added.
/// Re-reads on any write to the list, a sync's among them.
final tripSiteWishesProvider =
    FutureProvider.family<List<TripSiteWish>, String>((ref, tripId) {
      final repository = ref.watch(tripSiteWishRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchChanges());
      return repository.getByTripId(tripId);
    });
