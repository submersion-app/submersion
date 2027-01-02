import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_safety_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The data of the Insights map's Near-misses and Safety findings layers
/// (issue #6306), as the map's other providers: each follows the Insights
/// filter and the diver, stays alive five minutes and waits for the
/// filter's caches. The tables behind them are not among those Insights
/// follows, so each also ticks on the layers' own change stream.

/// The near-misses under the Insights filter, by site, read for the
/// validated diver (the id new reports are saved under, as the near-miss
/// log reads them) and stamped with it. Show [mapIncidentsShownProvider],
/// never this: after a diver switch it still holds the previous diver's.
final mapIncidentsProvider = FutureProvider<MapIncidents>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final filter = ref.watch(insightsMapFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  ref.invalidateSelfWhen(repository.watchMapSafetyChanges());
  retainFor(ref, const Duration(minutes: 5));
  // Re-read only when the diver changes: the id re-resolves on every write
  // to the divers table.
  final diverId = await ref.watch(
    validatedCurrentDiverIdProvider.selectAsync((id) => id),
  );
  await awaitInsightsFilterCaches(ref);
  return groupIncidentSites(
    await repository.getMapIncidents(diverId: diverId, filter: filter),
    diverId: diverId,
  );
});

/// [mapIncidentsProvider] as the map may show it: only a result read for
/// the diver now active. A near-miss report is private to its diver, and
/// after a switch the provider still holds the previous diver's while it
/// re-reads, and goes on holding them if that read fails. The marks, the
/// legend, the card and the map's framing all read this, so none of them
/// can show one diver's reports to another.
final mapIncidentsShownProvider = Provider<AsyncValue<MapIncidents>>((ref) {
  final incidents = ref.watch(mapIncidentsProvider);
  final diver = ref.watch(validatedCurrentDiverIdProvider);
  final held = incidents.value;
  // A lookup that failed after a switch still answers with the previous
  // diver's id, and is no longer loading: only one with no error names
  // the diver now active.
  final theirs =
      held != null &&
      diver.hasValue &&
      !diver.isLoading &&
      !diver.hasError &&
      held.diverId == diver.value;
  if (theirs) return incidents;
  return incidents.hasError
      ? AsyncError(incidents.error!, incidents.stackTrace ?? StackTrace.empty)
      : const AsyncLoading();
});

/// Whether the Safety findings layer also counts info-level findings.
/// Session only, like the map's other choices.
final mapFindingsIncludeInfoProvider = StateProvider<bool>((ref) => false);

/// The open safety findings under the Insights filter, by site, with every
/// severity: the layer's switch picks what is counted, with no new read.
final mapSafetyFindingsProvider = FutureProvider<MapSafetyFindings>((
  ref,
) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsMapFilterProvider);
  final disabledRules = ref.watch(safetyReviewDisabledRulesProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  ref.invalidateSelfWhen(repository.watchMapSafetyChanges());
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getMapSafetyFindings(
    diverId: diverId,
    filter: filter,
    disabledRules: disabledRules,
  );
});
