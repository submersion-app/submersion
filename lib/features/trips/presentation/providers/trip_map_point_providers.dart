import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_map_point_queries.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';
import 'package:submersion/features/trips/presentation/providers/liveaboard_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_site_wish_providers.dart';

final tripMapPointQueriesProvider = Provider<TripMapPointQueries>(
  (ref) => TripMapPointQueries(),
);

/// Every trip's places for its maps (issue #5886), keyed by trip id: the
/// Trips list's world map and card maps, and a planned trip's banner.
///
/// Auto-disposed: with no trip map showing it stops, so writes elsewhere do
/// not keep re-running its query. It follows every table its places come
/// from: trips and dives (a dive moved to another site included), sites (a
/// site given a position), wishes and itinerary days.
final tripMapPointsProvider =
    FutureProvider.autoDispose<Map<String, List<TripMapPoint>>>((ref) async {
      final queries = ref.watch(tripMapPointQueriesProvider);
      final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
      invalidateOnTripListChanges(ref);
      ref.invalidateSelfWhen(
        ref.read(siteRepositoryProvider).watchSitesChanges(),
      );
      ref.invalidateSelfWhen(
        ref.read(tripSiteWishRepositoryProvider).watchChanges(),
      );
      ref.invalidateSelfWhen(
        ref.read(itineraryDayRepositoryProvider).watchItineraryChanges(),
      );
      return queries.getTripMapPoints(diverId: diverId);
    });
