import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_cost_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';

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
