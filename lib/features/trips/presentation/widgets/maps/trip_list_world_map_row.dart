import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/pages/trips_world_map_page.dart';
import 'package:submersion/features/trips/presentation/providers/trip_map_point_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trips_world_map.dart';

/// The first row of the Trips list (issue #5886): a world map of the listed
/// trips, so a filter or search narrows the pins with the rows. It scrolls
/// away with the list. Nothing at all while no listed trip has a place.
class TripListWorldMapRow extends ConsumerWidget {
  const TripListWorldMapRow({
    super.key,
    required this.trips,
    required this.today,
    required this.onTripTap,
    this.onOpenTrip,
    this.selectedTripId,
  });

  /// The trips the list shows.
  final List<TripWithStats> trips;

  /// The day the list split its sections by.
  final DateTime today;

  /// What a tap on the trip's row does: open it, or tick it while selecting.
  final ValueChanged<Trip> onTripTap;

  /// What a pin on the full screen map does: open the trip, even while the
  /// list is selecting. Defaults to [onTripTap].
  final ValueChanged<Trip>? onOpenTrip;
  final String? selectedTripId;

  /// The map's height at phone width: the first trips stay on the first
  /// screen under it.
  static const double phoneHeight = 180;

  /// The map's height in a list at least [wideWidth] across.
  static const double wideHeight = 220;

  /// From this width the list is wide enough for the taller map.
  static const double wideWidth = 600;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final points = ref.watch(tripMapPointsProvider).value ?? const {};
    final listed = [for (final t in trips) t.trip];
    if (!listed.any((t) => points[t.id]?.isNotEmpty ?? false)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s8,
        Spacing.s16,
        Spacing.s4,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => SizedBox(
          height: constraints.maxWidth >= wideWidth ? wideHeight : phoneHeight,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.r12),
            child: TripsWorldMap(
              trips: listed,
              points: points,
              today: today,
              selectedTripId: selectedTripId,
              onTripTap: onTripTap,
              onExpand: () => showTripsWorldMapPage(
                context,
                trips: listed,
                points: points,
                today: today,
                selectedTripId: selectedTripId,
                onTripTap: onOpenTrip ?? onTripTap,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
