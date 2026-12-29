import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_cost_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost_dive.dart';
import 'package:submersion/features/trips/domain/entities/trip_cylinder_event.dart';
import 'package:submersion/features/trips/presentation/providers/side_trip_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cylinder_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';

/// The trip cost line store (issue #5286).
final tripCostRepositoryProvider = Provider<TripCostRepository>(
  (ref) => TripCostRepository(),
);

/// The active diver's cost lines on a trip and its side trips, refreshed on
/// any line change. None without an active diver.
final tripCostsProvider = FutureProvider.family<List<TripCost>, String>((
  ref,
  tripId,
) async {
  final repository = ref.watch(tripCostRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchChanges());
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  if (diverId == null) return const [];
  return repository.getForTrip(tripId, diverId: diverId);
});

/// The cost line a dive is on, when it counts there (issue #5959): what the
/// dive's page shows as its cost.
final diveTripCostProvider = FutureProvider.family<TripCost?, String>((
  ref,
  diveId,
) async {
  final repository = ref.watch(tripCostRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchChanges());
  return repository.getForDive(diveId);
});

/// Everything a trip's Costs list reads besides the diver's own lines
/// (issue #5286): the cylinder fills of the trip and its side trips, the
/// active diver's logged dives on them, the side trips' names for their
/// lines, and for a side trip the lines on its larger trip, which may cover
/// its dives (issue #5959). That trip has no name when the diver cannot see
/// it.
typedef TripCostInputs = ({
  List<TripCylinderEvent> fills,
  List<TripCostDive> dives,
  Map<String, String> sideTripNames,
  List<TripCost> parentLines,
  String? parentTripName,
});

final tripCostInputsProvider = FutureProvider.family<TripCostInputs, String>((
  ref,
  tripId,
) async {
  final cylinders = ref.watch(tripCylinderRepositoryProvider);
  ref.invalidateSelfWhen(cylinders.watchGasRecordChanges());
  final dives = await ref.watch(divesForTripProvider(tripId).future);
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  final sideTrips = await ref
      .watch(sideTripRepositoryProvider)
      .getSideTrips(tripId, diverId: diverId);
  final parent = await ref.watch(parentTripProvider(tripId).future);
  final parentId = await ref.watch(parentTripIdProvider(tripId).future);
  final parentLines = parentId == null
      ? const <TripCost>[]
      : await ref.watch(tripCostsProvider(parentId).future);
  final fills = <TripCylinderEvent>[];
  for (final id in [tripId, for (final t in sideTrips) t.id]) {
    final bySlot = await cylinders.getEventsForTrip(id);
    for (final events in bySlot.values) {
      fills.addAll(events);
    }
  }
  return (
    fills: fills,
    dives: [
      // Planned dives and open drafts are not dives logged, as the spending
      // report also leaves them out.
      for (final d in dives)
        if (!d.isPlanned && !d.isDraft)
          TripCostDive(
            id: d.id,
            number: d.diveNumber,
            dateTime: d.dateTime,
            tripId: d.tripId ?? tripId,
            siteName: d.site?.name,
            centerId: d.diveCenter?.id,
            centerName: d.diveCenter?.name,
            cost: d.cost,
            currency: d.costCurrency,
          ),
    ],
    sideTripNames: {for (final t in sideTrips) t.id: t.name},
    parentLines: [
      // Those on the larger trip itself, not on its side trips.
      for (final line in parentLines)
        if (line.tripId == parentId) line,
    ],
    parentTripName: parent?.name,
  );
});
