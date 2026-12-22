import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_cost_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cylinder_event.dart';
import 'package:submersion/features/trips/domain/services/trip_cost_summary.dart';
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

/// Everything a trip's Costs list reads besides the diver's own lines
/// (issue #5286): the cylinder fills of the trip and its side trips, the
/// dives with a cost of their own, how many dives were logged, and the side
/// trips' names for their lines.
typedef TripCostInputs = ({
  List<TripCylinderEvent> fills,
  List<TripDiveCost> diveCosts,
  int loggedDives,
  Map<String, String> sideTripNames,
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
  final fills = <TripCylinderEvent>[];
  for (final id in [tripId, for (final t in sideTrips) t.id]) {
    final bySlot = await cylinders.getEventsForTrip(id);
    for (final events in bySlot.values) {
      fills.addAll(events);
    }
  }
  // Planned dives and open drafts are not dives logged, as the spending
  // report also leaves them out.
  final logged = [
    for (final d in dives)
      if (!d.isPlanned && !d.isDraft) d,
  ];
  return (
    fills: fills,
    diveCosts: [
      for (final d in logged)
        if (d.cost case final cost?)
          (
            diveId: d.id,
            diveNumber: d.diveNumber,
            amount: cost,
            currency: d.costCurrency,
          ),
    ],
    loggedDives: logged.length,
    sideTripNames: {for (final t in sideTrips) t.id: t.name},
  );
});
