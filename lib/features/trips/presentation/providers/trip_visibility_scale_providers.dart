import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/trips/domain/services/side_trips.dart';
import 'package:submersion/features/trips/domain/services/trip_visibility_scale.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';

/// The visibility scale a trip lends its dives (issue #5543), with what the
/// dive form says about where it comes from.
typedef TripScaleResolution = ({
  VisibilityScale scale,
  VisibilityScalePreset preset,
  VisibilityScaleSource source,
  String tripName,
});

/// The scale the dives of the trip [tripId] read on: its own, else its
/// valid parent's (the side-trip rule of `effectiveParentId`), else null for
/// the diver's own scales. Follows both trips through [tripByIdProvider], so
/// a change to either re-reads it.
final tripScaleResolutionProvider =
    FutureProvider.family<TripScaleResolution?, String>((ref, tripId) async {
      final trip = await ref.watch(tripByIdProvider(tripId).future);
      if (trip == null) return null;
      if (trip.visibilityScale case final scale?) {
        return (
          scale: scale,
          preset: trip.visibilityScalePreset!,
          source: VisibilityScaleSource.trip,
          tripName: trip.name,
        );
      }
      final parentId = trip.parentTripId;
      if (parentId == null || parentId == trip.id) return null;
      final parent = await ref.watch(tripByIdProvider(parentId).future);
      if (parent == null) return null;
      if (effectiveParentId(trip, {parent.id: parent}) == null) return null;
      final scale = parent.visibilityScale;
      if (scale == null) return null;
      return (
        scale: scale,
        preset: parent.visibilityScalePreset!,
        source: VisibilityScaleSource.parentTrip,
        tripName: parent.name,
      );
    });
