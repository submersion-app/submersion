import 'package:submersion/features/trips/data/repositories/trip_cost_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_ids.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';

/// The active diver's cost lines on a trip (issue #5286), held in its
/// sitting: added, edited, marked paid and removed on the Costs tab while
/// the page is unlocked, and written at Save. [viewer] answers the active
/// diver, whose lines alone are read and written.
///
/// What the list holds lives in the sitting under its key, so every list
/// made by this function is the same list.
SittingList<Trip, TripCost> tripCostsList({
  required TripCostRepository repository,
  required Future<String?> Function() viewer,
}) => SittingList<Trip, TripCost>(
  key: 'trip.costs',
  cardId: TripCardId.costs.name,
  read: (trip) async {
    final diverId = await viewer();
    if (diverId == null) return const [];
    return repository.getForTrip(trip.id, diverId: diverId);
  },
  write: (trip, loaded, current) async {
    final loadedById = {for (final c in loaded) c.id: c};
    final currentIds = {for (final c in current) c.id};
    var changed = false;
    for (final (index, cost) in current.indexed) {
      final placed = cost.copyWith(sortOrder: index);
      final before = loadedById[cost.id];
      if (before == null) {
        await repository.create(placed);
        changed = true;
      } else if (placed != before) {
        await repository.update(placed, loaded: before);
        changed = true;
      }
    }
    for (final cost in loaded) {
      if (currentIds.contains(cost.id)) continue;
      await repository.delete(cost.id);
      changed = true;
    }
    return changed;
  },
);

/// [current] with [cost] put in place of the line with its id, or added at
/// the end when it is new. Its dives leave every other line: a dive is on
/// one at most (issue #5959).
List<TripCost> costsWith(List<TripCost> current, TripCost cost) {
  final known = current.any((c) => c.id == cost.id);
  final taken = cost.diveIds.toSet();
  return [
    for (final c in current)
      if (c.id == cost.id)
        cost
      else if (c.diveIds.any(taken.contains))
        c.copyWith(
          diveIds: [
            for (final id in c.diveIds)
              if (!taken.contains(id)) id,
          ],
        )
      else
        c,
    if (!known) cost,
  ];
}

/// [current] without the line [id].
List<TripCost> costsWithout(List<TripCost> current, String id) => [
  for (final c in current)
    if (c.id != id) c,
];

/// [current] with the planned line [id] marked paid on [paidOn].
List<TripCost> costsMarkedPaid(
  List<TripCost> current,
  String id,
  DateTime paidOn,
) => [
  for (final c in current)
    if (c.id == id && !c.isPaid)
      c.copyWith(status: TripCostStatus.paid, paidOn: paidOn)
    else
      c,
];
