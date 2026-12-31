import 'package:flutter/material.dart';

import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trips_world_map.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Pushes the Trips list's world map full screen (issue #5886), the way a
/// trip day's map opens.
void showTripsWorldMapPage(
  BuildContext context, {
  required List<Trip> trips,
  required Map<String, List<TripMapPoint>> points,
  required DateTime today,
  required ValueChanged<Trip> onTripTap,
  String? selectedTripId,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TripsWorldMapPage(
        trips: trips,
        points: points,
        today: today,
        onTripTap: onTripTap,
        selectedTripId: selectedTripId,
      ),
    ),
  );
}

/// The world map on its own page: it pans and zooms, and a pin tap closes
/// the page and opens the trip as its row in the list would.
class TripsWorldMapPage extends StatelessWidget {
  const TripsWorldMapPage({
    super.key,
    required this.trips,
    required this.points,
    required this.today,
    required this.onTripTap,
    this.selectedTripId,
  });

  final List<Trip> trips;
  final Map<String, List<TripMapPoint>> points;
  final DateTime today;
  final ValueChanged<Trip> onTripTap;
  final String? selectedTripId;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.trips_worldMap_title)),
    body: TripsWorldMap(
      trips: trips,
      points: points,
      today: today,
      selectedTripId: selectedTripId,
      interactive: true,
      onTripTap: (trip) {
        Navigator.of(context).pop();
        onTripTap(trip);
      },
    ),
  );
}
