import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';

/// The data of the Insights map's places layers (issue #6306), as the
/// map's other providers. The tables behind them are not among those
/// Insights follows, so each also ticks on the layers' own change stream.
/// A layer that ignores the Insights filter does not watch it, so changing
/// the filter costs that layer nothing.

/// What a dive centre's mark is sized by. Session only.
final mapCentreSizeByProvider = StateProvider<MapCentreSizeBy>(
  (ref) => MapCentreSizeBy.dives,
);

/// The diver's dive centres with their dives and gas fills under the
/// Insights filter.
final mapDiveCentresProvider = FutureProvider<MapDiveCentres>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  ref.invalidateSelfWhen(repository.watchMapPlaceChanges());
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getMapDiveCentres(diverId: diverId, filter: filter);
});
