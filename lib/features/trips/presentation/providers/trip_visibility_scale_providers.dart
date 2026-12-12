import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/trips/data/trip_visibility_scales.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';

/// The visibility scale the dives of the trip [tripId] read on (issue
/// #5543): its own, else its valid parent's, else null for the diver's own
/// scales. Re-reads whenever a trip changes, since a parent's change moves
/// its side trips too.
final tripVisibilityScaleProvider =
    FutureProvider.family<VisibilityScale?, String>((ref, tripId) async {
      final repository = ref.watch(tripRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchTripsChanges());
      return (await readTripVisibilityScalesFor([tripId]))[tripId];
    });
