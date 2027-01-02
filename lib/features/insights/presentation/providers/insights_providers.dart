import 'dart:async';

import 'package:submersion/core/utils/local_day_changes.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/query/dive_filter_query.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/data/series_profile_aggregates.dart';
import 'package:submersion/features/insights/domain/ccr_gas_use_trend.dart';
import 'package:submersion/features/insights/presentation/providers/insights_gas_lane_provider.dart';
import 'package:submersion/features/insights/data/services/deco_classification_service.dart';
import 'package:submersion/features/insights/domain/calendar_day_matrix.dart';
import 'package:submersion/features/insights/domain/country_crossings.dart';
import 'package:submersion/features/insights/domain/entities/species_insights.dart';
import 'package:submersion/features/insights/domain/logbook_dive_counts.dart';
import 'package:submersion/features/insights/domain/role_consumption_trend.dart';
import 'package:submersion/features/insights/domain/suit_type.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration.dart';
import 'package:submersion/features/insights/domain/water_temp_band_metrics.dart';
import 'package:submersion/features/insights/domain/water_temp_bands.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/query/presentation/providers/query_cache_awaits.dart';

/// Repository provider.
///
/// Watches the gas model so flipping the preference rebuilds the repository
/// and refreshes every gas statistic downstream of it (issue #828).
final insightsRepositoryProvider = Provider<InsightsRepository>((ref) {
  return InsightsRepository(gasModel: ref.watch(gasModelProvider));
});

/// How many dives the diver has explicitly excluded from statistics.
///
/// Backs the Overview footnote, which exists so the statistics dive count and
/// the logbook dive count differing is self-explaining rather than a support
/// ticket six months later. Deliberately unaffected by the Insights filter:
/// it describes a persistent property of the logbook, not the current view.
final excludedDiveCountProvider = FutureProvider<int>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges());
  return repository.countExcludedDives(diverId: currentDiverId);
});

/// The diver's logged dives against the ones statistics count.
///
/// Tells a genuinely empty logbook from a statistic that is zero because of a
/// filter or an exclusion, so first-dive prompts only reach a diver who has
/// no dives. Unaffected by the Insights filter for the same reason as
/// [excludedDiveCountProvider].
final logbookDiveCountsProvider = FutureProvider<LogbookDiveCounts>((
  ref,
) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  ref.invalidateSelfWhen(ref.watch(diveRepositoryProvider).watchDivesChanges());
  return repository.countLogbookDives(diverId: currentDiverId);
});

/// Overview totals scoped by the Insights filter. Kept separate from
/// diveStatisticsProvider so the home dashboard (which reads
/// diveStatisticsProvider) stays unfiltered, and from the dive-log summary
/// (diveListScopedStatisticsProvider), which follows the dive list's own
/// filter rather than this tab's.
final filteredDiveStatisticsProvider = FutureProvider<DiveStatistics>((
  ref,
) async {
  final repository = ref.watch(diveRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  // ONE debounced tick over every table the query reads (`dives` and the
  // `dive_sites` name join) plus every table the filter joins (#2365), so a
  // site rename, an attribute-only or a junction-only write refreshes the
  // totals once, never twice.
  final touched = diveFilterTablesTouched(filter);
  await awaitQueryCachesIfRead(ref, touched);
  ref.invalidateSelfWhen(
    repository.watchTables({
      ...DiveRepository.statisticsTickTables,
      ...touched,
    }),
  );
  // "Dives This Year" reads the clock once per build (#2600), so a date
  // change has to rebuild it too.
  ref.invalidateSelfWhen(localDayChanges());
  return repository.getStatistics(diverId: currentDiverId, filter: filter);
});

/// Personal records (superlatives) scoped by the Insights filter.
///
/// Split from diveRecordsProvider for the same reason
/// [filteredDiveStatisticsProvider] is split from diveStatisticsProvider: the
/// dive-log summary follows the dive list's filter, never this tab's, so
/// the Insights tab's scope must not reach it. Issue #1028: before this
/// split, the Insights tab's records were the only panel on the page that
/// ignored the filter.
///
/// Takes the same dives tick as its unfiltered sibling (issue #217): a merge,
/// a bulk delete, or a sync pull rewrites the superlatives without going
/// through any notifier.
final filteredDiveRecordsProvider = FutureProvider<DiveRecords>((ref) async {
  final repository = ref.watch(diveRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  // ONE debounced tick over every table the query reads (`dives` and the
  // `dive_sites` name join) plus every table the filter joins (#2365), so a
  // site rename, an attribute-only or a junction-only write refreshes the
  // records once, never twice.
  final touched = diveFilterTablesTouched(filter);
  await awaitQueryCachesIfRead(ref, touched);
  ref.invalidateSelfWhen(
    repository.watchTables({...DiveRepository.recordsTickTables, ...touched}),
  );
  return repository.getRecords(diverId: currentDiverId, filter: filter);
});

/// Adds keepAlive with a 5-minute expiry and subscribes to the statistics
/// change tick, so all stats providers stay cached across navigations but
/// refresh whenever any table they read is written.
///
/// This used to watch `statisticsVersionProvider`, a counter incremented from
/// exactly one line in the app, inside `PaginatedDiveListNotifier`. Merge,
/// consolidate, import, and sync pulls never bumped it, so the cache this doc
/// comment claimed was reactive stayed stale for up to five minutes: merge two
/// dives, open Insights, and every chart still counted the merged-away dive
/// (issue #974).
///
/// The tick follows the tables the Insights filter reads, as well as the fixed
/// statistics tables: a tag rename changes which dives a text search matches
/// without writing a dive (issue #3894). Pass `filtered: false` from a provider
/// that deliberately ignores the filter, so a filter change leaves it alone.
///
/// A filter naming `deco` or `gear.serviceDue` reads a cache of engine
/// verdicts, so the card waits for it before its first query rather than
/// computing from an empty or stale cache and correcting itself on the tick
/// (#4461).
Future<void> _keepAliveWithExpiry(Ref ref, {bool filtered = true}) async {
  final filter = filtered ? ref.watch(insightsFilterProvider) : null;
  ref.invalidateSelfWhen(
    ref.watch(insightsRepositoryProvider).watchInsightsChanges(filter: filter),
  );
  // Keep alive for 5 minutes after last listener detaches
  final link = ref.keepAlive();
  final timer = Timer(const Duration(minutes: 5), link.close);
  ref.onDispose(timer.cancel);
  if (filter != null) await awaitInsightsFilterCaches(ref);
}

/// The tables the Insights filter reads, compiled once per filter rather
/// than once by every card, page and keeper that asks.
final insightsFilterTablesProvider = Provider<Set<String>>(
  (ref) => diveFilterTablesTouched(ref.watch(insightsFilterProvider)),
);

/// Waits for the caches of engine verdicts the Insights filter reads (a
/// `deco` or `gear.serviceDue` condition, #2365, #4461), so a provider
/// filtered by it never queries an empty or stale cache. Every provider
/// that runs a query under the Insights filter calls this before it.
Future<void> awaitInsightsFilterCaches(Ref ref) =>
    awaitQueryCachesIfRead(ref, ref.watch(insightsFilterTablesProvider));

// ============================================================================
// Gas Statistics Providers
// ============================================================================

/// Consumption trend for the lane the gas page shows (SAC or RMV).
final sacTrendProvider = FutureProvider<List<TrendDataPoint>>((ref) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final lane = ref.watch(insightsGasLaneProvider);
  final filter = ref.watch(insightsFilterProvider);

  if (lane == GasConsumptionLane.rmv) {
    return repository.getSacVolumePerDive(
      diverId: currentDiverId,
      filter: filter,
    );
  } else {
    return repository.getSacPressurePerDive(
      diverId: currentDiverId,
      filter: filter,
    );
  }
});

final gasMixDistributionProvider = FutureProvider<List<DistributionSegment>>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getGasMixDistribution(
    diverId: currentDiverId,
    filter: filter,
  );
});

/// Dives by tank configuration and extras for the Gas page (issue #3421).
final tankConfigurationStatsProvider = FutureProvider<TankConfigurationStats>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getTankConfigurationStats(
    diverId: currentDiverId,
    filter: filter,
  );
});

/// The cylinders the retired twin set guess counted, for the Gas page's
/// re-role note (issue #3374). Ignores the Insights filter: it is a
/// migration aid over the diver's whole logbook.
final twinSetCandidatesProvider = FutureProvider<TwinSetCandidates>((
  ref,
) async {
  await _keepAliveWithExpiry(ref, filtered: false);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  return repository.getTwinSetCandidates(diverId: currentDiverId);
});

/// Best and highest consumption for the lane the gas page shows.
final sacRecordsProvider =
    FutureProvider<({RankingItem? best, RankingItem? worst})>((ref) async {
      await _keepAliveWithExpiry(ref);
      final repository = ref.watch(insightsRepositoryProvider);
      final currentDiverId = ref.watch(currentDiverIdProvider);
      final lane = ref.watch(insightsGasLaneProvider);
      final filter = ref.watch(insightsFilterProvider);

      if (lane == GasConsumptionLane.rmv) {
        return repository.getSacVolumeRecords(
          diverId: currentDiverId,
          filter: filter,
        );
      } else {
        return repository.getSacPressureRecords(
          diverId: currentDiverId,
          filter: filter,
        );
      }
    });

/// O2 and diluent use per CCR dive. Not a SAC or RMV lane, so the gas page's
/// lane selector does not touch it.
final ccrGasUseTrendProvider = FutureProvider<CcrGasUseTrend>((ref) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getCcrGasUsePerDive(
    diverId: currentDiverId,
    filter: filter,
  );
});

/// Consumption by cylinder role per dive (issue #771). Both lanes come back
/// at once, so it does not watch the lane and the toggle needs no reload.
final roleConsumptionTrendProvider = FutureProvider<RoleConsumptionTrend>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getRoleConsumptionPerDive(
    diverId: currentDiverId,
    filter: filter,
  );
});

// ============================================================================
// Dive Type Distribution Provider
// ============================================================================

final diveTypeDistributionProvider = FutureProvider<List<DistributionSegment>>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getDiveTypeDistribution(
    diverId: currentDiverId,
    filter: filter,
  );
});

// ============================================================================
// Dive Progression Providers
// ============================================================================

final depthProgressionTrendProvider = FutureProvider<List<TrendDataPoint>>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getDepthPerDive(diverId: currentDiverId, filter: filter);
});

/// Runtime per dive (issue #3059), for the Progression chart and Dive focus.
final runtimeTrendProvider = FutureProvider<List<TrendDataPoint>>((ref) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getRuntimePerDive(diverId: currentDiverId, filter: filter);
});

final bottomTimeTrendProvider = FutureProvider<List<TrendDataPoint>>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getBottomTimePerDive(
    diverId: currentDiverId,
    filter: filter,
  );
});

final divesPerYearProvider = FutureProvider<List<({int year, int count})>>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getDivesPerYear(diverId: currentDiverId, filter: filter);
});

final divesBySuitTypeProvider = FutureProvider<SuitTypeStats>((ref) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getDivesBySuitType(diverId: currentDiverId, filter: filter);
});

final cumulativeDiveCountProvider = FutureProvider<List<TrendDataPoint>>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getCumulativeDiveCount(
    diverId: currentDiverId,
    filter: filter,
  );
});

// ============================================================================
// Conditions & Environment Providers
// ============================================================================

final visibilityDistributionProvider =
    FutureProvider<List<DistributionSegment>>((ref) async {
      await _keepAliveWithExpiry(ref);
      final repository = ref.watch(insightsRepositoryProvider);
      final currentDiverId = ref.watch(currentDiverIdProvider);
      final filter = ref.watch(insightsFilterProvider);
      // Watched, not read: changing the calibration must re-bin the chart.
      final scales = ref.watch(
        settingsProvider.select((s) => s.visibilityScales),
      );
      return repository.getVisibilityDistribution(
        scales: scales,
        diverId: currentDiverId,
        filter: filter,
      );
    });

final waterTypeDistributionProvider = FutureProvider<List<DistributionSegment>>(
  (ref) async {
    await _keepAliveWithExpiry(ref);
    final repository = ref.watch(insightsRepositoryProvider);
    final currentDiverId = ref.watch(currentDiverIdProvider);
    final filter = ref.watch(insightsFilterProvider);
    return repository.getWaterTypeDistribution(
      diverId: currentDiverId,
      filter: filter,
    );
  },
);

/// Dives per site type (issue #1765); segment labels are site type ids.
final siteTypeDistributionProvider = FutureProvider<List<DistributionSegment>>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getSiteTypeDistribution(
    diverId: currentDiverId,
    filter: filter,
  );
});

final entryMethodDistributionProvider =
    FutureProvider<List<DistributionSegment>>((ref) async {
      await _keepAliveWithExpiry(ref);
      final repository = ref.watch(insightsRepositoryProvider);
      final currentDiverId = ref.watch(currentDiverIdProvider);
      final filter = ref.watch(insightsFilterProvider);
      return repository.getEntryMethodDistribution(
        diverId: currentDiverId,
        filter: filter,
      );
    });

final temperatureByMonthProvider =
    FutureProvider<
      List<({int month, double? minTemp, double? avgTemp, double? maxTemp})>
    >((ref) async {
      await _keepAliveWithExpiry(ref);
      final repository = ref.watch(insightsRepositoryProvider);
      final currentDiverId = ref.watch(currentDiverIdProvider);
      final filter = ref.watch(insightsFilterProvider);
      return repository.getTemperatureByMonth(
        diverId: currentDiverId,
        filter: filter,
      );
    });

/// Water temperature as a per-dive time series.
///
/// Sibling of [temperatureByMonthProvider], which stays a twelve-bucket
/// seasonal climatology. A travelling diver needs the series; a diver with one
/// home region gets real value from the season (issue #299).
final waterTempTrendProvider = FutureProvider<List<TrendDataPoint>>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getWaterTempPerDive(
    diverId: currentDiverId,
    filter: filter,
  );
});

/// Dives per water-temperature band, in the diver's temperature unit
/// (issue #1827).
final waterTempBandDistributionProvider =
    FutureProvider<List<WaterTempBandCount>>((ref) async {
      await _keepAliveWithExpiry(ref);
      final repository = ref.watch(insightsRepositoryProvider);
      final currentDiverId = ref.watch(currentDiverIdProvider);
      final filter = ref.watch(insightsFilterProvider);
      // Watched, not read: the bands are defined per unit, so switching
      // between Celsius and Fahrenheit must re-bin the chart.
      final unit = ref.watch(settingsProvider.select((s) => s.temperatureUnit));
      return repository.getDivesByWaterTempBand(
        unit: unit,
        diverId: currentDiverId,
        filter: filter,
      );
    });

/// Average consumption and bottom time per water-temperature band, in the
/// diver's temperature unit (issue #1873).
///
/// Consumption follows the gas page's lane and reads the same per-dive
/// values its trend does, so it keeps the gas scope (no gauge dives, no
/// dives excluded from gas statistics). Bottom time and the band placement
/// use the normal scope.
final waterTempBandMetricsProvider = FutureProvider<List<WaterTempBandMetrics>>(
  (ref) async {
    await _keepAliveWithExpiry(ref);
    final repository = ref.watch(insightsRepositoryProvider);
    final currentDiverId = ref.watch(currentDiverIdProvider);
    final filter = ref.watch(insightsFilterProvider);
    final lane = ref.watch(insightsGasLaneProvider);
    final unit = ref.watch(settingsProvider.select((s) => s.temperatureUnit));

    final (bandByDive, sacPerDive, bottomTimePerDive) = await (
      repository.getWaterTempBandPerDive(
        unit: unit,
        diverId: currentDiverId,
        filter: filter,
      ),
      lane == GasConsumptionLane.rmv
          ? repository.getSacVolumePerDive(
              diverId: currentDiverId,
              filter: filter,
            )
          : repository.getSacPressurePerDive(
              diverId: currentDiverId,
              filter: filter,
            ),
      repository.getBottomTimePerDive(diverId: currentDiverId, filter: filter),
    ).wait;

    return aggregateWaterTempBandMetrics(
      edges: waterTempBandEdges(unit),
      bandByDive: bandByDive,
      sacPerDive: sacPerDive,
      bottomTimePerDive: bottomTimePerDive,
    );
  },
);

// ============================================================================
// Social & Buddies Providers
// ============================================================================

final topBuddiesProvider = FutureProvider<List<RankingItem>>((ref) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  // Every row: the card shows ten until the diver asks for the rest.
  return repository.getTopBuddies(
    diverId: currentDiverId,
    limit: null,
    filter: filter,
  );
});

final soloVsBuddyCountProvider =
    FutureProvider<({int solo, int buddy, int notRecorded})>((ref) async {
      await _keepAliveWithExpiry(ref);
      final repository = ref.watch(insightsRepositoryProvider);
      final currentDiverId = ref.watch(currentDiverIdProvider);
      final filter = ref.watch(insightsFilterProvider);
      return repository.getSoloVsBuddyCount(
        diverId: currentDiverId,
        filter: filter,
      );
    });

final topDiveCentersProvider = FutureProvider<List<RankingItem>>((ref) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  // Every row: the card shows ten until the diver asks for the rest.
  return repository.getTopDiveCenters(
    diverId: currentDiverId,
    limit: null,
    filter: filter,
  );
});

// ============================================================================
// Geographic Providers
// ============================================================================

final countriesVisitedProvider = FutureProvider<List<RankingItem>>((ref) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  // Every row: the card shows ten until the diver asks for the rest.
  return repository.getCountriesVisited(
    diverId: currentDiverId,
    limit: null,
    filter: filter,
  );
});

/// Each year's countries in dive order, for the country borders card (#4850).
final countryCrossingsProvider = FutureProvider<List<CountryCrossingYear>>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getCountryCrossings(
    diverId: currentDiverId,
    filter: filter,
  );
});

final regionsExploredProvider = FutureProvider<List<RankingItem>>((ref) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  // Every row: the card shows ten until the diver asks for the rest.
  return repository.getRegionsExplored(
    diverId: currentDiverId,
    limit: null,
    filter: filter,
  );
});

final bodiesOfWaterProvider = FutureProvider<List<RankingItem>>((ref) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  // Every row: the card shows ten until the diver asks for the rest.
  return repository.getBodiesOfWater(
    diverId: currentDiverId,
    limit: null,
    filter: filter,
  );
});

final divesPerTripProvider = FutureProvider<List<RankingItem>>((ref) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  // Every row: the card shows ten until the diver asks for the rest.
  return repository.getDivesPerTrip(
    diverId: currentDiverId,
    limit: null,
    filter: filter,
  );
});

// ============================================================================
// Marine Life Providers
// ============================================================================

final uniqueSpeciesCountProvider = FutureProvider<int>((ref) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getUniqueSpeciesCount(
    diverId: currentDiverId,
    filter: filter,
  );
});

final mostCommonSightingsProvider = FutureProvider<List<RankingItem>>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  // Every row: the card shows ten until the diver asks for the rest.
  return repository.getMostCommonSightings(
    diverId: currentDiverId,
    limit: null,
    filter: filter,
  );
});

final bestSitesForMarineLifeProvider = FutureProvider<List<RankingItem>>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  // Every row: the card shows ten until the diver asks for the rest.
  return repository.getBestSitesForMarineLife(
    diverId: currentDiverId,
    limit: null,
    filter: filter,
  );
});

/// Per-species statistics (sightings, depth range, sites, first/last seen).
///
/// Deliberately UNFILTERED: its only consumer is the species detail page
/// (route `/species/:id`), which is not an Insights-tab surface and has no
/// filter UI. Watching [insightsFilterProvider] here would silently scope
/// each species' detail stats to whatever filter is currently active on the
/// (unrelated) Insights tab.
final speciesInsightsProvider = FutureProvider.family<SpeciesInsights, String>((
  ref,
  speciesId,
) async {
  await _keepAliveWithExpiry(ref, filtered: false);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  return repository.getSpeciesInsights(
    speciesId: speciesId,
    diverId: currentDiverId,
  );
});

// ============================================================================
// Time Pattern Providers
// ============================================================================

final divesByDayOfWeekProvider =
    FutureProvider<List<({int dayOfWeek, int count})>>((ref) async {
      await _keepAliveWithExpiry(ref);
      final repository = ref.watch(insightsRepositoryProvider);
      final currentDiverId = ref.watch(currentDiverIdProvider);
      final filter = ref.watch(insightsFilterProvider);
      return repository.getDivesByDayOfWeek(
        diverId: currentDiverId,
        filter: filter,
      );
    });

final divesByTimeOfDayProvider = FutureProvider<TimeOfDayDistribution>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getDivesByTimeOfDay(
    diverId: currentDiverId,
    filter: filter,
  );
});

final divesBySeasonProvider = FutureProvider<List<({int month, int count})>>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getDivesBySeason(diverId: currentDiverId, filter: filter);
});

/// Dives on each calendar date across all years (issue #3127).
final divesByCalendarDayProvider = FutureProvider<CalendarDayMatrix>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getCalendarDayMatrix(
    diverId: currentDiverId,
    filter: filter,
  );
});

final surfaceIntervalStatsProvider =
    FutureProvider<
      ({double? avgMinutes, double? minMinutes, double? maxMinutes})
    >((ref) async {
      await _keepAliveWithExpiry(ref);
      final repository = ref.watch(insightsRepositoryProvider);
      final currentDiverId = ref.watch(currentDiverIdProvider);
      final filter = ref.watch(insightsFilterProvider);
      return repository.getSurfaceIntervalStats(
        diverId: currentDiverId,
        filter: filter,
      );
    });

// ============================================================================
// Equipment Providers
// ============================================================================

final mostUsedGearProvider = FutureProvider<List<RankingItem>>((ref) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  // Every item: the section shows ten until the diver asks for the rest.
  return repository.getMostUsedGear(
    diverId: currentDiverId,
    limit: null,
    filter: filter,
  );
});

final weightTrendProvider = FutureProvider<List<TrendDataPoint>>((ref) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  return repository.getWeightPerDive(diverId: currentDiverId, filter: filter);
});

// ============================================================================
// Profile Analysis Providers
// ============================================================================

final ascentDescentRatesProvider =
    FutureProvider<({double? avgAscent, double? avgDescent})>((ref) async {
      await _keepAliveWithExpiry(ref);
      final repository = ref.watch(insightsRepositoryProvider);
      final currentDiverId = ref.watch(currentDiverIdProvider);
      final filter = ref.watch(insightsFilterProvider);
      return repository.getAscentDescentRates(
        diverId: currentDiverId,
        filter: filter,
      );
    });

/// Time at depth, banded in the diver's own depth unit (issue #4600): a unit
/// change re-bands the samples rather than relabelling meter bands.
final timeAtDepthRangesProvider = FutureProvider<List<DepthBucket>>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  final depthUnit = ref.watch(settingsProvider.select((s) => s.depthUnit));
  return repository.getTimeAtDepthRanges(
    diverId: currentDiverId,
    filter: filter,
    depthUnit: depthUnit,
  );
});

/// Deco obligation counts for the Insights card.
typedef DecoObligationStats = ({
  int decoCount,
  int noDecoCount,
  int unknownCount,
});

/// How far [decoDiveIdsProvider] has got through the dives it has to
/// analyze: [stats] counts what is known so far, and [analyzed] of [total]
/// dives needing analysis are done.
typedef DecoClassificationProgress = ({
  DecoObligationStats stats,
  int analyzed,
  int total,
});

/// The state of the pass [decoDiveIdsProvider] is running, or null
/// when none is. A first pass analyzes every dive with no recorded deco data
/// and runs for minutes on a phone (#3807), which the card shows rather than
/// spinning with nothing to say.
final decoClassificationProgressProvider =
    StateProvider<DecoClassificationProgress?>((ref) => null);

/// The dives behind each deco obligation count.
typedef DecoDiveIds = ({
  List<String> deco,
  List<String> noDeco,
  List<String> unknown,
});

/// The dives behind each deco obligation count: recorded signals first, the
/// app's own analysis as the fallback (#623).
///
/// A dive whose source recorded no deco columns is classified by the same
/// analysis that draws the DECO badge on its detail page, so the card and the
/// dive can no longer disagree. Dives with no profile at all stay unknown and
/// are excluded from the rate rather than counted as no-deco.
final decoDiveIdsProvider = FutureProvider<DecoDiveIds>((ref) async {
  void publish(DecoClassificationProgress? progress) {
    if (ref.mounted) {
      ref.read(decoClassificationProgressProvider.notifier).state = progress;
    }
  }

  // A pass this build replaced cannot clear its own progress, and on a diver
  // or filter change the card would show those counts as this pass's. In a
  // microtask because a provider may not write another while it builds, and
  // before the cache wait below, which under a deco filter can run for as
  // long as the verdict pass does.
  scheduleMicrotask(() => publish(null));

  await _keepAliveWithExpiry(ref);
  final repository = ref.watch(insightsRepositoryProvider);
  final currentDiverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);

  final scan = await repository.scanRecordedDecoSignals(
    diverId: currentDiverId,
    filter: filter,
  );

  // Dives [classified] leaves out and not still [pending] gave no answer.
  DecoObligationStats tally(Map<String, bool> classified, int pending) {
    final hadDeco = classified.values.where((deco) => deco).length;
    return (
      decoCount: scan.recordedDeco.length + hadDeco,
      noDecoCount: scan.recordedNoDeco.length + classified.length - hadDeco,
      unknownCount:
          scan.noProfile.length +
          scan.needsCompute.length -
          classified.length -
          pending,
    );
  }

  try {
    final total = scan.needsCompute.length;
    final computed = await const DecoClassificationService().classify(
      ref,
      scan.needsCompute,
      onProgress: (classified, pending) {
        if (pending == 0) return;
        publish((
          stats: tally(classified, pending),
          analyzed: total - pending,
          total: total,
        ));
      },
    );
    return (
      deco: [
        ...scan.recordedDeco,
        for (final e in computed.entries)
          if (e.value) e.key,
      ],
      noDeco: [
        ...scan.recordedNoDeco,
        for (final e in computed.entries)
          if (!e.value) e.key,
      ],
      unknown: [
        ...scan.noProfile,
        for (final id in scan.needsCompute.keys)
          if (!computed.containsKey(id)) id,
      ],
    );
  } finally {
    publish(null);
  }
});

/// Deco obligation counts, as [decoDiveIdsProvider] sorts the dives.
final decoObligationStatsProvider = FutureProvider<DecoObligationStats>((
  ref,
) async {
  await _keepAliveWithExpiry(ref);
  final ids = await ref.watch(decoDiveIdsProvider.future);
  return (
    decoCount: ids.deco.length,
    noDecoCount: ids.noDeco.length,
    unknownCount: ids.unknown.length,
  );
});
