import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_compare.dart';
import 'package:submersion/features/insights/domain/map/site_map_money.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/providers/dive_spending_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_compare_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The Insights map's step 2 data (issue #5896): what a site can be sized
/// or colored by beyond its aggregate. Each provider follows the Insights
/// filter like step 1's, and also ticks on the tables it reads that the
/// Insights change stream does not follow. None is watched unless a choice
/// needs it, so a diver coloring by depth reads none of them.

/// The species sighted at each site.
final siteMapSpeciesProvider = FutureProvider<Map<String, Set<String>>>(
  (ref) => _readSpecies(ref, MapReadScope.shown),
);

/// As [siteMapSpeciesProvider], over the whole time track.
final siteMapTrackSpeciesProvider = FutureProvider<Map<String, Set<String>>>(
  (ref) => _readSpecies(ref, MapReadScope.ruler),
);

Future<Map<String, Set<String>>> _readSpecies(
  Ref ref,
  MapReadScope scope,
) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(mapScopeFilterProvider(scope));
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getSiteMapSpecies(diverId: diverId, filter: filter);
}

/// Each site's dives in the last 12 months and in the 12 before, read at
/// the clock's time whenever it refreshes.
final siteMapYearChangeProvider =
    FutureProvider<Map<String, ({int recent, int prior})>>((ref) async {
      final repository = ref.watch(insightsRepositoryProvider);
      final diverId = ref.watch(currentDiverIdProvider);
      final filter = ref.watch(insightsMapFilterProvider);
      final now = ref.watch(siteMapClockProvider)();
      ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
      retainFor(ref, const Duration(minutes: 5));
      await awaitInsightsFilterCaches(ref);
      return repository.getSiteMapYearChange(
        now: now,
        diverId: diverId,
        filter: filter,
      );
    });

/// The money on each site, per currency, for the active diver. Empty with
/// no diver.
final siteMapMoneyByCurrencyProvider =
    FutureProvider<Map<String, Map<String, SumCount>>>(
      (ref) => _readMoney(ref, MapReadScope.shown),
    );

/// As [siteMapMoneyByCurrencyProvider], over the whole time track.
final siteMapTrackMoneyByCurrencyProvider =
    FutureProvider<Map<String, Map<String, SumCount>>>(
      (ref) => _readMoney(ref, MapReadScope.ruler),
    );

Future<Map<String, Map<String, SumCount>>> _readMoney(
  Ref ref,
  MapReadScope scope,
) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final spending = ref.watch(diveSpendingRepositoryProvider);
  final filter = ref.watch(mapScopeFilterProvider(scope));
  final defaultCurrency = ref.watch(defaultCurrencyProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  // Debounced as the Insights stream is: a sync writes dives in bursts.
  ref.invalidateSelfWhen(
    spending.watchChanges().debounce(DiveRepository.changeTickDebounce),
  );
  retainFor(ref, const Duration(minutes: 5));
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  if (diverId == null) return const {};
  await awaitInsightsFilterCaches(ref);
  final data = await spending.load(diverId);
  final dives = await repository.getSiteMapMoneyDives(
    diverId: diverId,
    filter: filter,
  );
  return siteMoneyByCurrency(
    sources: data.sources,
    loggedDivesByTrip: data.loggedDivesByTrip,
    parentOfTrip: data.parentOfTrip,
    dives: dives,
    defaultCurrency: defaultCurrency,
  );
}

/// Whether any money could land on the map under the Insights filter, for
/// disabling the money choices. A single existence check: it never reads or
/// splits the money.
final siteMapHasMoneyProvider = FutureProvider<bool>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final spending = ref.watch(diveSpendingRepositoryProvider);
  final filter = ref.watch(mapScopeFilterProvider(MapReadScope.ruler));
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  ref.invalidateSelfWhen(
    spending.watchChanges().debounce(DiveRepository.changeTickDebounce),
  );
  retainFor(ref, const Duration(minutes: 5));
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  if (diverId == null) return false;
  await awaitInsightsFilterCaches(ref);
  return repository.getSiteMapHasMoney(diverId: diverId, filter: filter);
});

/// The currencies with money at sites that have a bubble, largest total
/// first. A site whose dives are all excluded from statistics has no bubble,
/// so money there must not pick the currency the map shows.
final siteMapCurrenciesProvider = FutureProvider<List<String>>((ref) async {
  // The whole track's, as every picker's list: the currency must not
  // change because the time range left its money out.
  final whole = ref.watch(mapRulerScopeProvider) == MapReadScope.ruler;
  final money = await ref.watch(
    (whole
            ? siteMapTrackMoneyByCurrencyProvider
            : siteMapMoneyByCurrencyProvider)
        .future,
  );
  final sites = await ref.watch(
    siteMapAggregatesReadProvider((
      diverId: ref.watch(currentDiverIdProvider),
      scope: ref.watch(mapRulerScopeProvider),
    )).future,
  );
  final shown = {for (final s in sites) s.siteId};
  return currenciesByTotal({
    for (final MapEntry(key: currency, value: sites) in money.entries)
      currency: {
        for (final MapEntry(key: site, value: amount) in sites.entries)
          if (shown.contains(site)) site: amount,
      },
  });
});

/// The currency the money choices read: the diver's pick while it has
/// money, else the default currency while it has money, else the largest.
/// Null when there is no money at all.
final siteMapCurrencyProvider = FutureProvider<String?>((ref) async {
  final present = await ref.watch(siteMapCurrenciesProvider.future);
  return _pick(
    ref.watch(siteMapCurrencyChoiceProvider),
    present,
    preferred: ref.watch(defaultCurrencyProvider),
  );
});

/// The gear used on the map, most dives first.
final siteMapGearItemsProvider =
    FutureProvider<List<({String id, String name, int dives})>>((ref) async {
      final repository = ref.watch(insightsRepositoryProvider);
      final diverId = ref.watch(currentDiverIdProvider);
      final filter = ref.watch(mapScopeFilterProvider(MapReadScope.ruler));
      ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
      retainFor(ref, const Duration(minutes: 5));
      await awaitInsightsFilterCaches(ref);
      return repository.getSiteMapGearItems(diverId: diverId, filter: filter);
    });

/// The gear item Gear used reads: the pick while it is still on the map,
/// else the most used.
final siteMapGearItemProvider = FutureProvider<String?>((ref) async {
  final items = await ref.watch(siteMapGearItemsProvider.future);
  return _pick(ref.watch(siteMapGearItemChoiceProvider), [
    for (final i in items) i.id,
  ]);
});

/// Each site's dives that used the gear item; null with no item to read,
/// so Gear used shows every site without a value rather than as 0%.
final siteMapGearDivesProvider = FutureProvider<Map<String, int>?>(
  (ref) => _readGearDives(ref, MapReadScope.shown),
);

/// As [siteMapGearDivesProvider], over the whole time track.
final siteMapTrackGearDivesProvider = FutureProvider<Map<String, int>?>(
  (ref) => _readGearDives(ref, MapReadScope.ruler),
);

Future<Map<String, int>?> _readGearDives(Ref ref, MapReadScope scope) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(mapScopeFilterProvider(scope));
  final item = await ref.watch(siteMapGearItemProvider.future);
  if (item == null) return null;
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getSiteMapGearDives(
    equipmentId: item,
    diverId: diverId,
    filter: filter,
  );
}

/// The custom field keys on the map, most dives first.
final siteMapCustomFieldKeysProvider =
    FutureProvider<List<({String key, int dives})>>((ref) async {
      final repository = ref.watch(insightsRepositoryProvider);
      final diverId = ref.watch(currentDiverIdProvider);
      final filter = ref.watch(mapScopeFilterProvider(MapReadScope.ruler));
      ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
      ref.invalidateSelfWhen(repository.watchSiteMapMeasureChanges());
      retainFor(ref, const Duration(minutes: 5));
      await awaitInsightsFilterCaches(ref);
      return repository.getSiteMapCustomFieldKeys(
        diverId: diverId,
        filter: filter,
      );
    });

/// The custom field Custom field reads: the pick while it is still on the
/// map, else the most used.
final siteMapCustomFieldKeyProvider = FutureProvider<String?>((ref) async {
  final keys = await ref.watch(siteMapCustomFieldKeysProvider.future);
  return _pick(ref.watch(siteMapCustomFieldKeyChoiceProvider), [
    for (final k in keys) k.key,
  ]);
});

/// [choice] while it is in [present], else [preferred] while it is, else
/// the first present; null with none present.
String? _pick(String? choice, List<String> present, {String? preferred}) {
  if (present.isEmpty) return null;
  if (choice != null && present.contains(choice)) return choice;
  if (preferred != null && present.contains(preferred)) return preferred;
  return present.first;
}

/// The extras the current Size by and Color by need.
({bool species, bool money, bool gear, bool yearChange}) _needs(
  SiteMapSizeBy size,
  SiteMapColorBy color,
) {
  final measure = color is SiteMapColorMeasure ? color.measure : null;
  return (
    species: size == SiteMapSizeBy.species || measure == SiteMapMeasure.species,
    money:
        size == SiteMapSizeBy.money || measure == SiteMapMeasure.spentPerDive,
    gear: measure == SiteMapMeasure.gearShare,
    yearChange: measure == SiteMapMeasure.yearChange,
  );
}

/// The sites with the extras the current choices need merged in; a site an
/// extra does not mention gets none (no species, no money, no gear dives,
/// no dives in either period). Keeps the last value while anything reloads,
/// so the map does not blank.
final siteMapSitesProvider = Provider<AsyncValue<List<SiteMapAggregate>>>(
  (ref) => _sitesWithExtras(ref, MapReadScope.shown),
);

/// As [siteMapSitesProvider], over the whole time track: what the Sites
/// layer measures against while the map shows part of it.
final siteMapTrackSitesProvider = Provider<AsyncValue<List<SiteMapAggregate>>>(
  (ref) => _sitesWithExtras(ref, MapReadScope.ruler),
);

AsyncValue<List<SiteMapAggregate>> _sitesWithExtras(
  Ref ref,
  MapReadScope scope,
) {
  T pick<T>(T shown, T track) => scope == MapReadScope.shown ? shown : track;
  final base = ref.watch(
    pick(siteMapAggregatesProvider, siteMapTrackAggregatesProvider),
  );
  final color = ref.watch(siteMapColorByProvider);
  if (color is SiteMapColorCompare) {
    return _comparedSites(base, ref.watch(siteMapCompareProvider(scope)));
  }
  final needs = _needs(ref.watch(siteMapSizeByProvider), color);
  final species = needs.species
      ? ref.watch(pick(siteMapSpeciesProvider, siteMapTrackSpeciesProvider))
      : null;
  final money = needs.money
      ? ref.watch(
          pick(
            siteMapMoneyByCurrencyProvider,
            siteMapTrackMoneyByCurrencyProvider,
          ),
        )
      : null;
  final currency = needs.money ? ref.watch(siteMapCurrencyProvider) : null;
  final gear = needs.gear
      ? ref.watch(pick(siteMapGearDivesProvider, siteMapTrackGearDivesProvider))
      : null;
  final years = needs.yearChange ? ref.watch(siteMapYearChangeProvider) : null;

  final parts = <AsyncValue<Object?>>[
    base,
    ?species,
    ?money,
    ?currency,
    ?gear,
    ?years,
  ];
  for (final part in parts) {
    if (part case AsyncError(
      :final error,
      :final stackTrace,
    ) when !part.hasValue) {
      return AsyncError(error, stackTrace);
    }
  }
  if (parts.any((p) => !p.hasValue)) return const AsyncLoading();

  final sites = base.requireValue;
  final speciesBySite = species?.requireValue;
  final moneyBySite = money == null
      ? null
      : money.requireValue[currency!.requireValue] ??
            const <String, SumCount>{};
  // Gear needed but no item to read: leave gear dives unset (no value).
  final gearBySite = gear?.requireValue;
  final gearRead = gearBySite != null;
  final yearsBySite = years?.requireValue;
  if (speciesBySite == null &&
      moneyBySite == null &&
      !gearRead &&
      yearsBySite == null) {
    return AsyncData(sites);
  }
  return AsyncData([
    for (final s in sites)
      SiteMapAggregate(
        siteId: s.siteId,
        name: s.name,
        latitude: s.latitude,
        longitude: s.longitude,
        values: s.values.copyWith(
          speciesIds: speciesBySite == null
              ? null
              : speciesBySite[s.siteId] ?? const <String>{},
          money: moneyBySite == null
              ? null
              : moneyBySite[s.siteId] ?? SumCount.zero,
          gearDives: gearBySite == null ? null : gearBySite[s.siteId] ?? 0,
          recentDives: yearsBySite == null
              ? null
              : yearsBySite[s.siteId]?.recent ?? 0,
          priorDives: yearsBySite == null
              ? null
              : yearsBySite[s.siteId]?.prior ?? 0,
        ),
      ),
  ]);
}

/// The sites of both groups compared: the first group's with their values,
/// then those only the second has dived, which have no dives of the first.
/// With no group to compare with, the first group's alone, uncompared.
AsyncValue<List<SiteMapAggregate>> _comparedSites(
  AsyncValue<List<SiteMapAggregate>> base,
  AsyncValue<List<SiteCompareRow>?> compare,
) {
  for (final part in <AsyncValue<Object?>>[base, compare]) {
    if (part case AsyncError(
      :final error,
      :final stackTrace,
    ) when !part.hasValue) {
      return AsyncError(error, stackTrace);
    }
  }
  if (!base.hasValue || !compare.hasValue) return const AsyncLoading();
  final sites = base.requireValue;
  final rows = compare.requireValue;
  if (rows == null) return AsyncData(sites);
  final counts = {for (final r in rows) r.siteId: r.counts};
  final first = {for (final s in sites) s.siteId};
  return AsyncData([
    for (final s in sites)
      SiteMapAggregate(
        siteId: s.siteId,
        name: s.name,
        latitude: s.latitude,
        longitude: s.longitude,
        values: s.values.copyWith(compare: counts[s.siteId]),
      ),
    for (final r in rows)
      if (!first.contains(r.siteId))
        SiteMapAggregate(
          siteId: r.siteId,
          name: r.name,
          latitude: r.latitude,
          longitude: r.longitude,
          values: SiteMapValues(
            diveCount: 0,
            runtimeSeconds: 0,
            compare: r.counts,
          ),
        ),
  ]);
}
