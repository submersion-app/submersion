import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/data/visibility/shared_item_policy.dart';
import 'package:submersion/core/data/visibility/visibility_filter.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_source_stamp.dart';
import 'package:submersion/core/database/dive_stats_scope.dart';
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/core/performance/perf_timer.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/core/utils/gas_compressibility.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/buddies/domain/services/legacy_name_parser.dart';
import 'package:submersion/features/dashboard/domain/home_outings.dart';
import 'package:submersion/features/dive_log/data/repositories/depth_bucket_sql.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_times_sql.dart';
import 'package:submersion/features/dive_log/domain/weather_conditions.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/data/services/gas_analysis_service.dart';
import 'package:submersion/features/dive_log/data/sql/dive_weight_sql.dart';
import 'package:submersion/features/dive_log/data/sql/gas_use_sql.dart';
import 'package:submersion/features/dive_log/data/sql/dive_gas_class_sql.dart';
import 'package:submersion/features/dive_log/data/sql/multi_cylinder_sac_sql.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show DiveProfilePoint;
import 'package:submersion/features/dive_log/domain/services/ccr_cylinder_use.dart';
import 'package:submersion/features/dive_log/data/sql/analysis_inputs_stamp_sql.dart';
import 'package:submersion/features/dive_log/query/dive_filter_query.dart';
import 'package:submersion/features/dive_roles/data/buddy_link_counts_sql.dart';
import 'package:submersion/features/dive_roles/data/diver_role_set_sql.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_dive_statistics.dart';
import 'package:submersion/features/dive_sites/query/site_query_entity.dart'
    show dartWhitespaceSqlChars;
import 'package:submersion/features/equipment/data/kit_status_sql.dart';
import 'package:submersion/features/equipment/data/repositories/dive_gear_usage_sql.dart';
import 'package:submersion/features/gps_log/domain/gps_track_matcher.dart';
import 'package:submersion/features/insights/data/repositories/site_entry_method_sql.dart';
import 'package:submersion/features/insights/data/repositories/visibility_band_sql.dart';
import 'package:submersion/features/insights/data/depth_band_scale.dart';
import 'package:submersion/features/insights/data/dive_filter_sql.dart';
import 'package:submersion/features/insights/data/repositories/vertical_distance_cache.dart';
import 'package:submersion/features/insights/data/series_profile_aggregates.dart';
import 'package:submersion/features/insights/data/tank_configuration_sql.dart';
import 'package:submersion/features/insights/domain/calendar_day_matrix.dart';
import 'package:submersion/features/insights/domain/ccr_gas_use_trend.dart';
import 'package:submersion/features/insights/domain/map/map_arrow_records.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/insights/domain/map/map_life_records.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/domain/map/map_safety_records.dart';
import 'package:submersion/features/insights/domain/map/site_map_money.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/domain/conditions/conditions_row.dart';
import 'package:submersion/features/insights/domain/country_crossings.dart';
import 'package:submersion/features/insights/domain/entities/species_insights.dart';
import 'package:submersion/features/insights/domain/focus/focus_factor_row.dart';
import 'package:submersion/features/insights/domain/logbook_dive_counts.dart';
import 'package:submersion/features/insights/domain/others_roles.dart';
import 'package:submersion/features/insights/domain/role_consumption.dart';
import 'package:submersion/features/insights/domain/role_consumption_trend.dart';
import 'package:submersion/features/insights/domain/suit_type.dart';
import 'package:submersion/features/insights/domain/counted_cylinders.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration.dart';
import 'package:submersion/features/insights/domain/time_of_day_bucket.dart';
import 'package:submersion/features/insights/domain/trend_aggregation.dart';
import 'package:submersion/features/insights/domain/vertical_distance/vertical_distance.dart';
import 'package:submersion/features/insights/domain/vertical_distance/vertical_distance_timeline.dart';
import 'package:submersion/features/insights/domain/water_temp_bands.dart';
import 'package:submersion/features/marine_life/data/species_group_sql.dart';
import 'package:submersion/features/media/data/services/gps_fix.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/trips/data/repositories/trip_row_mapper.dart'
    show storedTripDay;
import 'package:submersion/features/trips/data/side_trip_sql.dart';

export 'package:submersion/features/insights/domain/trend_aggregation.dart'
    show TrendDataPoint;

part 'insights_repository_calendar_days.dart';
part 'insights_repository_ccr_gas_use.dart';
part 'insights_repository_chart_dives.dart';
part 'insights_repository_conditions.dart';
part 'insights_repository_country_crossings.dart';
part 'insights_repository_focus.dart';
part 'insights_repository_focus_series.dart';
part 'insights_repository_home.dart';
part 'insights_repository_map.dart';
part 'insights_repository_map_life.dart';
part 'insights_repository_map_measures.dart';
part 'insights_repository_map_places.dart';
part 'insights_repository_map_records.dart';
part 'insights_repository_map_rings.dart';
part 'insights_repository_map_routes.dart';
part 'insights_repository_map_safety.dart';
part 'insights_repository_others_roles.dart';
part 'insights_repository_outings.dart';
part 'insights_repository_role_consumption.dart';
part 'insights_repository_roles.dart';
part 'insights_repository_tank_configuration.dart';
part 'insights_repository_time_of_day.dart';
part 'insights_repository_twin_set_candidates.dart';
part 'insights_repository_vertical_distance.dart';

/// Per-dive outcome of the recorded (non-computed) deco classification.
///
/// The four groups partition the filtered dive library. [needsCompute] maps
/// dive id to a version token for that dive and the dives in its residual
/// lookback ([diveSourceStampSql] plus [earlierDivesRevisionSql]), which the
/// computed fallback uses as the revision in its cache fingerprint; the lean
/// `Dive` hydration used by the analysis pipeline carries none of those
/// stamps, so this scan is the only place that value is cheaply available.
/// Compare it only for equality. [noProfile] holds
/// dives that can never be classified from stored data.
typedef DecoSignalScan = ({
  Set<String> recordedDeco,
  Set<String> recordedNoDeco,
  Map<String, int> needsCompute,
  Set<String> noProfile,
});

/// Ranking item for lists
class RankingItem {
  final String id;
  final String name;
  final int count;
  final double? value;
  final String? subtitle;
  final DateTime? date;

  /// A stored category for the section to name in the viewer's language,
  /// which a repository cannot do.
  final String? kind;

  RankingItem({
    required this.id,
    required this.name,
    required this.count,
    this.value,
    this.subtitle,
    this.date,
    this.kind,
  });
}

/// Key of the segment that counts dives with no value recorded (issue #1998).
///
/// Water type and entry method emit it for dives where neither the dive nor
/// its site carries a value, so the recorded shares are of every dive rather
/// than of the dives that happen to be filled in. The leading underscore keeps
/// it clear of every stored enum name; `waterTypeDistributionLabel` and
/// `entryMethodDistributionLabel` translate it.
const String kNotRecordedDistributionKey = '_notRecorded';

/// Distribution segment for pie charts
class DistributionSegment {
  final String label;
  final int count;
  final double percentage;

  /// Summed dive duration (seconds) behind this segment.
  ///
  /// Only populated by distributions where a per-segment total makes sense
  /// (e.g. dive type); null for distributions like time-of-day where a
  /// summed duration would double count against other segments' overlapping
  /// dives or simply isn't meaningful.
  final int? totalDurationSeconds;

  /// What the segment was grouped on, when [label] does not identify it:
  /// site types are labelled by name, and two custom types can share one.
  final String? key;

  DistributionSegment({
    required this.label,
    required this.count,
    required this.percentage,
    this.totalDurationSeconds,
    this.key,
  });
}

/// One observed (entry method, exit method) pairing and how often it occurs.
///
/// Both values are stored EntryMethod enum names; the presentation layer
/// translates them.
class EntryExitPairCount {
  const EntryExitPairCount({
    required this.entryMethod,
    required this.exitMethod,
    required this.count,
  });

  final String entryMethod;
  final String? exitMethod;
  final int count;
}

/// One chunk of [InsightsRepository.getTimeAtDepthRanges] for the worker
/// isolate: `compute` takes a single argument, so the blobs and the band
/// scale travel together.
Map<int, double> _timeAtDepthJob(
  ({List<SeriesBlob> blobs, DepthBandScale scale}) job,
) => timeAtDepthSecondsFromBlobs(job.blobs, scale: job.scale);

/// Repository for all advanced statistics queries.
///
/// A failed query is never answered with an empty result (issue #1930).
/// Every card treats an empty result as "you have no data for this", so a
/// default would show a broken query as a diver with no dives, and the
/// card's error state would never appear. The failure reaches the caller
/// instead and the provider completes with an `AsyncError`. Methods with a
/// `catch` use it only to log the failure before rethrowing it; the few
/// small ones without one (such as [countExcludedDives]) let it propagate
/// unlogged. The callers outside Insights (the home dashboard, the site
/// pages, the planner's logged SAC) already treat an error as nothing to
/// show.
class InsightsRepository with InsightsChartDives {
  /// Equation of state used to convert cylinder pressure to gas volume.
  ///
  /// Injected from `gasModelProvider` so flipping the preference rebuilds this
  /// repository and refreshes every gas statistic (issue #828).
  final GasModel gasModel;

  InsightsRepository({this.gasModel = GasModel.real});

  @override
  AppDatabase get _db => DatabaseService.instance.database;
  @override
  final _log = LoggerService.forClass(InsightsRepository);
  final _profileSeries = ProfileSeriesRepository();

  /// Late because the constructor builds a large graph of repositories, which
  /// only a filtered [watchInsightsChanges] needs.
  late final _diveRepository = DiveRepository();
  late final _tankPressureRepository = TankPressureRepository();

  /// Each dive's consumption by cylinder role with the version it was worked
  /// out from (see [InsightsRepositoryRoleConsumption]), so a later read
  /// works out only the dives that changed.
  final _roleConsumptionMemo =
      <String, ({String version, DiveRoleConsumption use})>{};

  /// The latest refresh of [_roleConsumptionMemo], which the next one waits
  /// for, so two reads at once never work out the same dives side by side.
  Future<void> _roleConsumptionRefresh = Future<void>.value();

  /// How many dives' packed series the profile aggregates read at once.
  ///
  /// The aggregates run over the whole filtered library, and a packed series
  /// is a blob: reading them all in one query holds every blob of every dive
  /// in memory, and hands a copy of that to the worker isolate. Reading a
  /// chunk at a time bounds both. A stream never spans dives, so a chunk
  /// boundary cannot split one and the per-chunk totals combine exactly.
  static const int defaultSeriesDiveChunkSize = 500;

  /// Overridable so a test can force a chunk boundary without seeding a
  /// library large enough to reach one.
  @visibleForTesting
  static int seriesDiveChunkSize = defaultSeriesDiveChunkSize;

  static Iterable<List<String>> _diveChunks(List<String> ids) sync* {
    final size = seriesDiveChunkSize;
    for (var start = 0; start < ids.length; start += size) {
      final end = start + size < ids.length ? start + size : ids.length;
      yield ids.sublist(start, end);
    }
  }

  /// The primary series of one chunk of dives, as blobs for the worker.
  Future<List<SeriesBlob>> _primaryBlobs(List<String> diveIds) async {
    final rows = await _profileSeries.getPrimaryRowsForDives(diveIds);
    return [
      for (final r in rows)
        SeriesBlob(
          diveId: r.diveId,
          computerId: r.computerId,
          samples: r.samples,
        ),
    ];
  }

  /// Emits whenever any table the statistics queries read is written, so every
  /// statistics provider refreshes after a merge, a bulk delete, an import, or
  /// a sync pull -- none of which go through a notifier.
  ///
  /// Broader than [DiveRepository.watchDivesChanges] because the aggregate SQL
  /// joins well beyond the `dives` table: `dive_tanks` and
  /// `tank_pressure_series` carry all of the SAC math, `sightings`/`species`
  /// the marine-life stats, `dive_sites`/`dive_centers`/`trips` the geographic
  /// stats. Subscribing only to the dives tick would leave every SAC chart
  /// stale after a sync applied a tank-pressure-only changeset, which never
  /// touches the `dives` row.
  ///
  /// Not [DiveRepository.watchDiveDetailChanges], which also fires on media,
  /// tide records, and safety findings that no statistic reads, and misses
  /// tables this one follows, such as `dive_profile_events`.
  ///
  /// Replaces `statisticsVersionProvider`, a counter incremented from exactly
  /// one line in the app (inside `PaginatedDiveListNotifier`), which merge,
  /// consolidate, import, and sync never reached (issue #974).
  ///
  /// [DiveRepository.changeTickDebounce]-debounced so a multi-changeset sync
  /// recomputes the charts once on the settled state rather than once per
  /// intermediate commit.
  ///
  /// Pass the [filter] a provider scopes by to also follow the tables it reads
  /// (#3894): a text search reaches tag, custom field and dive type names, so
  /// renaming a tag changes which dives match without writing one. They join
  /// this one debounced stream, never a second tick beside it, so a write to
  /// both sets refreshes once.
  Stream<void> watchInsightsChanges({DiveFilterState? filter}) => _db
      .tableUpdates(
        TableUpdateQuery.allOf([
          TableUpdateQuery.onTable(_db.dives),
          TableUpdateQuery.onTable(_db.diveProfileSeries),
          // Whole-dive SAC and RMV read the stored gas-use window (#2930),
          // which the derived metrics sweep writes after the dive itself.
          TableUpdateQuery.onTable(_db.diveDerivedMetricsRows),
          // The deco card classifies a dive from its stop events, which a
          // sync pull can write without touching the dive.
          TableUpdateQuery.onTable(_db.diveProfileEvents),
          TableUpdateQuery.onTable(_db.diveTanks),
          // The tank configuration card reads which cylinders were switched
          // to and which recording is primary (#3421); a sync pull or a
          // primary-source change writes only these.
          TableUpdateQuery.onTable(_db.gasSwitches),
          TableUpdateQuery.onTable(_db.diveDataSources),
          TableUpdateQuery.onTable(_db.tankPressureSeries),
          TableUpdateQuery.onTable(_db.diveEquipment),
          TableUpdateQuery.onTable(_db.equipment),
          // The equipment-attribute filter axis (#1805) and the suit
          // type chart read attribute rows; saveAttributes and a sync
          // pull write only this table.
          TableUpdateQuery.onTable(_db.equipmentAttributes),
          TableUpdateQuery.onTable(_db.diveWeights),
          TableUpdateQuery.onTable(_db.diveDiveTypes),
          TableUpdateQuery.onTable(_db.diveBuddies),
          TableUpdateQuery.onTable(_db.buddies),
          // Role sets (#1221); solo detection reads the primary, which a
          // junction-only write can still accompany through sync.
          TableUpdateQuery.onTable(_db.diveDiverRoles),
          // The My role card joins the role rows (#4409); a custom role can
          // sync in after the dives that hold it.
          TableUpdateQuery.onTable(_db.diveRoles),
          TableUpdateQuery.onTable(_db.diveBuddyRoles),
          TableUpdateQuery.onTable(_db.sightings),
          TableUpdateQuery.onTable(_db.species),
          TableUpdateQuery.onTable(_db.diveSites),
          // Site type links and names (issue #1765). A link is written
          // without touching dive_sites, so it needs its own trigger.
          TableUpdateQuery.onTable(_db.siteSiteTypes),
          TableUpdateQuery.onTable(_db.siteTypes),
          TableUpdateQuery.onTable(_db.diveCenters),
          TableUpdateQuery.onTable(_db.trips),
          // Which trips the top-trips ranking reads (#3933); a share or a
          // hide writes only these.
          TableUpdateQuery.onTable(_db.tripShares),
          TableUpdateQuery.onTable(_db.tripHides),
          // As the query compiler reports them, so a new filter field is
          // followed without editing this list.
          if (filter != null)
            for (final table in _diveRepository.tablesNamed(
              diveFilterTablesTouched(filter),
            ))
              TableUpdateQuery.onTable(table),
        ]),
      )
      .debounce(DiveRepository.changeTickDebounce);

  /// Builds the always-on statistics scope plus, when the diver has active
  /// filter axes, the `AND <alias>.id IN (<subquery>)` fragment and its raw
  /// params.
  ///
  /// The scope is emitted unconditionally and the user filter conditionally.
  /// They are deliberately separate: [buildFilteredDiveIdSubquery] is the
  /// diver's transient view filter and no-ops when nothing is selected, while
  /// [DiveStatsScope] is a persistent property of the dive. Folding the scope
  /// into the subquery would make the exclusion evaporate for every diver who
  /// never opens the filter sheet.
  ///
  /// Pass `gas: true` for the gas-mix, gas-used and by-tank-role aggregates,
  /// which additionally drop per-dive gas exclusions and gauge-mode dives.
  /// Pass `consumptionRate: true` for the SAC/RMV averages, trends and
  /// records, which drop those and rebreather dives as well (issue #3673).
  @override
  ({String clause, List<Object?> params}) _diveFilter(
    DiveFilterState filter, {
    String alias = 'dives',
    bool gas = false,
    bool consumptionRate = false,
  }) {
    final scope = DiveStatsScope.and(
      alias: alias,
      gas: gas,
      consumptionRate: consumptionRate,
    );
    final view = _viewFilterOnly(filter, alias: alias);
    return (clause: '$scope${view.clause}', params: view.params);
  }

  /// [_diveFilter] without [DiveStatsScope]: the view filter alone, as an
  /// ` AND ...` clause (empty when it keeps every dive).
  ({String clause, List<Object?> params}) _viewFilterOnly(
    DiveFilterState filter, {
    required String alias,
  }) {
    final f = buildFilteredDiveIdSubquery(filter);
    if (f.subquery.isEmpty) return (clause: '', params: const <Object?>[]);
    return (clause: ' AND $alias.id IN (${f.subquery})', params: f.params);
  }

  /// The ids of the dives [filter] keeps, or null when it keeps them all.
  /// For the cards that aggregate from their own sources (the condition
  /// rankings) and narrow them to the filter afterwards. The view filter
  /// only: DiveStatsScope is left to the caller, since gear exposure counts
  /// every dive the gear made.
  Future<Set<String>?> filteredDiveIds(DiveFilterState filter) async {
    final f = buildFilteredDiveIdSubquery(filter);
    if (f.subquery.isEmpty) return null;
    final rows = await _db
        .customSelect(
          f.subquery,
          variables: f.params.map((p) => Variable(p)).toList(),
        )
        .get();
    return {for (final r in rows) r.read<String>('id')};
  }

  // ============================================================================
  // Gas Statistics
  // ============================================================================

  /// SAC rate of every dive in scope, in L/min at surface pressure, ordered by
  /// date. Requires tank volume data.
  ///
  /// Gas used is summed across a dive's tanks first, so a twinset or a stage
  /// dive yields one SAC value rather than one per cylinder.
  ///
  /// With [limit], only the newest [limit] dives that have a cylinder with a
  /// volume are read, chosen in SQL so every tank of each chosen dive stays
  /// in (a row limit would split a twinset).
  Future<List<TrendDataPoint>> getSacVolumePerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    int? limit,
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd', consumptionRate: true);
      final baseParams = diverId != null
          ? [diverId, ...df.params]
          : [...df.params];

      final inner =
          '''
        SELECT
          d.id AS dive_id,
          d.dive_date_time,
          ${diveAmbientBarSql('d', gasUseAvgDepthSql('d', lane: GasUseLane.volume))} AS ambient_bar,
          ${gasUseSecondsSql('d', lane: GasUseLane.volume)} AS duration_sec,
          t.start_pressure,
          t.end_pressure,
          ${consumptionVolumeSql('t')} AS volume,
          t.o2_percent,
          t.he_percent
        FROM dives d
        JOIN dive_tanks t ON t.dive_id = d.id AND ${breathingTankSql('t')}
        WHERE 1 = 1 $diverFilter ${df.clause}
          AND NOT ${diveBreathesUnmeasuredTankSql('d')}
          AND ${measuredRuntimeSecondsSql('d')} > 0
          AND ${gasUseDepthKnownSql('d')}
          AND t.start_pressure > t.end_pressure
        ''';
      final sql = limit == null
          ? '$inner ORDER BY d.dive_date_time'
          : '''
        SELECT * FROM ($inner) AS r
        WHERE r.dive_id IN (
          SELECT q.dive_id FROM ($inner) AS q
          WHERE q.volume IS NOT NULL
          GROUP BY q.dive_id
          ORDER BY MAX(q.dive_date_time) DESC
          LIMIT ?
        )
        ORDER BY r.dive_date_time''';
      final params = limit == null
          ? baseParams
          : [...baseParams, ...baseParams, limit];

      final results = await _db
          .customSelect(sql, variables: params.map((p) => Variable(p)).toList())
          .get();

      // Sum gas across each dive's tanks before dividing, so a twinset is one
      // SAC value and not two.
      final Map<
        String,
        ({double gas, DateTime dateTime, int durationSec, double ambientBar})
      >
      diveSacs = {};

      for (final row in results) {
        final diveId = row.read<String>('dive_id');
        final startP = row.read<double>('start_pressure');
        final endP = row.read<double>('end_pressure');
        final vol = row.read<double?>('volume');
        if (vol == null) continue;
        final o2 = row.read<double>('o2_percent');
        final he = row.read<double>('he_percent');
        final dateTimeMs = row.read<int>('dive_date_time');

        final gasUsed =
            gasVolume(
              tankSizeLiters: vol,
              pressureBar: startP,
              o2Percent: o2,
              hePercent: he,
              model: gasModel,
            ) -
            gasVolume(
              tankSizeLiters: vol,
              pressureBar: endP,
              o2Percent: o2,
              hePercent: he,
              model: gasModel,
            );
        if (gasUsed <= 0) continue;

        final existing = diveSacs[diveId];
        if (existing == null) {
          diveSacs[diveId] = (
            gas: gasUsed,
            dateTime: DateTime.fromMillisecondsSinceEpoch(
              dateTimeMs,
              isUtc: true,
            ),
            durationSec: row.read<int>('duration_sec'),
            ambientBar: row.read<double>('ambient_bar'),
          );
        } else {
          diveSacs[diveId] = (
            gas: existing.gas + gasUsed,
            dateTime: existing.dateTime,
            durationSec: existing.durationSec,
            ambientBar: existing.ambientBar,
          );
        }
      }

      final points = <TrendDataPoint>[];
      for (final entry in diveSacs.entries) {
        final d = entry.value;
        final sac = d.gas / (d.durationSec / 60.0) / d.ambientBar;
        if (sac <= 0) continue;
        points.add(
          TrendDataPoint(date: d.dateTime, value: sac, diveId: entry.key),
        );
      }
      points.sort((a, b) => a.date.compareTo(b.date));
      return points;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get per-dive SAC volume',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// SAC rate of every dive in scope, in pressure per minute, ordered by date.
  ///
  /// Does not require tank volume: the back-gas pressure drop plus every
  /// other breathed cylinder's converted to it, normalised to surface
  /// pressure, as `Dive.sac` computes it (issue #3109).
  ///
  /// With [limit], only the newest [limit] dives with a SAC are read.
  Future<List<TrendDataPoint>> getSacPressurePerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    int? limit,
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd', consumptionRate: true);
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect(
        '''
        SELECT * FROM (
          SELECT
            d.id AS dive_id,
            d.dive_date_time AS dive_date_time,
            ${diveSacPressureSql('d')} AS sac
          FROM dives d
          WHERE 1 = 1 $diverFilter ${df.clause}
            AND ${measuredRuntimeSecondsSql('d')} > 0
            AND ${gasUseDepthKnownSql('d')}
        )
        WHERE sac IS NOT NULL
        ORDER BY dive_date_time ${limit == null ? '' : 'DESC LIMIT ?'}
        ''',
        variables: [...params, ?limit].map((p) => Variable(p)).toList(),
      ).get();

      final rows = limit == null ? results : results.reversed;
      return rows
          .map(
            (row) => TrendDataPoint(
              date: DateTime.fromMillisecondsSinceEpoch(
                row.read<int>('dive_date_time'),
                isUtc: true,
              ),
              value: row.read<double>('sac'),
              diveId: row.read<String>('dive_id'),
            ),
          )
          .toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get per-dive SAC pressure',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get gas mix distribution (Air, Nitrox, Trimix).
  ///
  /// Each dive counts once, under the gas class of its bottom gas
  /// (`diveGasClassSql`, issue #5510): an air dive with a nitrox deco bottle
  /// is Air, as a rule's `gas = air` finds it. A dive no cylinder can name
  /// is left out. `percentage` is each class's share of the dives counted.
  Future<List<DistributionSegment>> getGasMixDistribution({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd', gas: true);
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT gas_type, COUNT(*) AS dive_count
        FROM (
          -- Each dive classed once, then counted (issue #5510).
          SELECT ${_gasTypeSql('d')} AS gas_type
          FROM dives d
          WHERE 1=1 $diverFilter ${df.clause}
        )
        WHERE gas_type IS NOT NULL
        GROUP BY gas_type
        ORDER BY dive_count DESC
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      final total = results.fold<int>(
        0,
        (sum, row) => sum + row.read<int>('dive_count'),
      );
      if (total == 0) return [];

      return results.map((row) {
        final count = row.read<int>('dive_count');
        return DistributionSegment(
          label: row.read<String>('gas_type'),
          count: count,
          percentage: count / total * 100,
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get gas mix distribution',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get best and worst SAC dives in L/min (volume-based)
  /// Requires tank volume data
  Future<({RankingItem? best, RankingItem? worst})> getSacVolumeRecords({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd', consumptionRate: true);
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT
          d.id AS dive_id,
          d.dive_number,
          d.dive_date_time,
          ${diveAmbientBarSql('d', gasUseAvgDepthSql('d', lane: GasUseLane.volume))} AS ambient_bar,
          ${gasUseSecondsSql('d', lane: GasUseLane.volume)} AS duration_sec,
          ds.name AS site_name,
          t.start_pressure,
          t.end_pressure,
          ${consumptionVolumeSql('t')} AS volume,
          t.o2_percent,
          t.he_percent
        FROM dives d
        JOIN dive_tanks t ON t.dive_id = d.id AND ${breathingTankSql('t')}
        LEFT JOIN dive_sites ds ON ds.id = d.site_id
        WHERE NOT ${diveBreathesUnmeasuredTankSql('d')}
          AND ${measuredRuntimeSecondsSql('d')} > 0
          AND ${gasUseDepthKnownSql('d')}
          AND t.start_pressure > t.end_pressure
         
          $diverFilter ${df.clause}
        ORDER BY d.dive_date_time
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      // Accumulate gas per dive, then compute SAC
      final Map<
        String,
        ({
          double gas,
          int durationSec,
          double ambientBar,
          int dateTimeMs,
          int? diveNum,
          String? siteName,
        })
      >
      dives = {};

      for (final row in results) {
        final diveId = row.read<String>('dive_id');
        final o2 = row.read<double>('o2_percent');
        final he = row.read<double>('he_percent');
        final vol = row.read<double?>('volume');
        if (vol == null) continue;
        final used =
            gasVolume(
              tankSizeLiters: vol,
              pressureBar: row.read<double>('start_pressure'),
              o2Percent: o2,
              hePercent: he,
              model: gasModel,
            ) -
            gasVolume(
              tankSizeLiters: vol,
              pressureBar: row.read<double>('end_pressure'),
              o2Percent: o2,
              hePercent: he,
              model: gasModel,
            );
        if (used <= 0) continue;

        final existing = dives[diveId];
        if (existing == null) {
          dives[diveId] = (
            gas: used,
            durationSec: row.read<int>('duration_sec'),
            ambientBar: row.read<double>('ambient_bar'),
            dateTimeMs: row.read<int>('dive_date_time'),
            diveNum: row.read<int?>('dive_number'),
            siteName: row.read<String?>('site_name'),
          );
        } else {
          dives[diveId] = (
            gas: existing.gas + used,
            durationSec: existing.durationSec,
            ambientBar: existing.ambientBar,
            dateTimeMs: existing.dateTimeMs,
            diveNum: existing.diveNum,
            siteName: existing.siteName,
          );
        }
      }

      // Compute SAC and find best/worst
      RankingItem? best;
      RankingItem? worst;

      for (final entry in dives.entries) {
        final d = entry.value;
        final sac = d.gas / (d.durationSec / 60.0) / d.ambientBar;
        if (sac <= 0) continue;

        final item = RankingItem(
          id: entry.key,
          name: d.siteName ?? 'Dive #${d.diveNum ?? "?"}',
          count: 0,
          value: sac,
          date: DateTime.fromMillisecondsSinceEpoch(d.dateTimeMs, isUtc: true),
        );

        if (best == null || sac < best.value!) best = item;
        if (worst == null || sac > worst.value!) worst = item;
      }

      return (best: best, worst: worst);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get SAC volume records',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get best and worst SAC dives in pressure/min (pressure-based)
  /// Does not require tank volume
  Future<({RankingItem? best, RankingItem? worst})> getSacPressureRecords({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd', consumptionRate: true);
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT * FROM (
          SELECT
            d.id,
            d.dive_number,
            ds.name AS site_name,
            d.dive_date_time,
            ${diveSacPressureSql('d')} AS sac
          FROM dives d
          LEFT JOIN dive_sites ds ON ds.id = d.site_id
          WHERE ${measuredRuntimeSecondsSql('d')} > 0
            AND ${gasUseDepthKnownSql('d')}
            $diverFilter ${df.clause}
        )
        WHERE sac IS NOT NULL
        ORDER BY sac ASC
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      if (results.isEmpty) return (best: null, worst: null);

      RankingItem mapRow(dynamic row) {
        final dateMs = row.read<int>('dive_date_time');
        final date = DateTime.fromMillisecondsSinceEpoch(dateMs, isUtc: true);
        final diveNum = row.read<int?>('dive_number');
        final siteName = row.read<String?>('site_name');
        return RankingItem(
          id: row.read<String>('id'),
          name: siteName ?? 'Dive #${diveNum ?? "?"}',
          count: 0,
          value: row.read<double>('sac'),
          date: date,
        );
      }

      return (best: mapRow(results.first), worst: mapRow(results.last));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get SAC pressure records',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get dive type distribution (recreational, night, deep, wreck, etc.).
  ///
  /// Emits the dive-type id as a stable key, not display text: the
  /// presentation layer resolves it through the built-in translation table
  /// (see `diveTypeDistributionLabel`). Capitalizing the slug here is what
  /// left this chart English under every locale.
  ///
  /// A dive carrying several types counts once under each of them, so the
  /// per-type totals deliberately sum to more than the diver's career total.
  /// Each dive's contribution is its `Dive.measuredRuntime`, resolved in SQL
  /// by [measuredRuntimeSecondsSql] so a dive whose duration only exists in
  /// its profile is not reported as zero.
  Future<List<DistributionSegment>> getDiveTypeDistribution({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT
          ddt.dive_type_id AS dive_type,
          COUNT(*) AS count,
          SUM(${measuredRuntimeSecondsSql('d')}) AS total_time
        FROM dive_dive_types ddt
        JOIN dives d ON d.id = ddt.dive_id
        WHERE 1=1 $diverFilter ${df.clause}
        GROUP BY ddt.dive_type_id
        ORDER BY count DESC
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      final total = results.fold<int>(
        0,
        (sum, row) => sum + row.read<int>('count'),
      );
      if (total == 0) return [];

      return results.map((row) {
        final count = row.read<int>('count');
        final label = row.read<String>('dive_type');
        return DistributionSegment(
          label: label,
          count: count,
          percentage: count / total * 100,
          // NULL when no dive of this type measured a runtime, which reads
          // as no time logged.
          totalDurationSeconds: row.readNullable<int>('total_time') ?? 0,
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive type distribution',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Dive Progression Statistics
  // ============================================================================

  /// Maximum depth of every dive in scope, ordered by date.
  ///
  /// One point per dive. Scope comes entirely from [filter]; there is
  /// deliberately no built-in window, because a hardcoded five-year cutoff
  /// used to make "lifetime" unreachable (issue #299).
  Future<List<TrendDataPoint>> getDepthPerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'dives');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT id, dive_date_time, max_depth
        FROM dives
        WHERE max_depth IS NOT NULL $diverFilter ${df.clause}
        ORDER BY dive_date_time
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        return TrendDataPoint(
          date: DateTime.fromMillisecondsSinceEpoch(
            row.read<int>('dive_date_time'),
            isUtc: true,
          ),
          value: row.read<double>('max_depth'),
          diveId: row.read<String>('id'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get per-dive max depth',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Bottom time in minutes for every dive in scope, ordered by date.
  Future<List<TrendDataPoint>> getBottomTimePerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'dives');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT id, dive_date_time, bottom_time / 60.0 AS minutes
        FROM dives
        WHERE bottom_time IS NOT NULL $diverFilter ${df.clause}
        ORDER BY dive_date_time
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        return TrendDataPoint(
          date: DateTime.fromMillisecondsSinceEpoch(
            row.read<int>('dive_date_time'),
            isUtc: true,
          ),
          value: row.read<double>('minutes'),
          diveId: row.read<String>('id'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get per-dive bottom time',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get dives per year
  Future<List<({int year, int count})>> getDivesPerYear({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'dives');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT
          strftime('%Y', dive_date_time / 1000, 'unixepoch') AS year,
          COUNT(*) AS count
        FROM dives
        WHERE 1=1 $diverFilter ${df.clause}
        GROUP BY year
        ORDER BY year
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        return (
          year: int.parse(row.read<String>('year')),
          count: row.read<int>('count'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives per year',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Aggregates for a single calendar year (dashboard year-in-review).
  /// The duration sum mirrors getStatistics' total_time expression
  /// ([measuredRuntimeSecondsSql], seconds) so the card's hours agree with
  /// the hero header's lifetime hours.
  Future<YearStats> getYearStats(int year, {String? diverId}) async {
    try {
      // Half-open millisecond range [Jan 1, next Jan 1) rather than
      // strftime('%Y', ...): the range predicate lets SQLite use the
      // (diver_id, dive_date_time) index instead of scanning every row.
      // UTC boundaries match the wall-clock-as-UTC epoch-ms convention that
      // dive_date_time is stored in, so dives near the year edge aren't
      // shifted across the boundary by the local timezone offset.
      final startMs = DateTime.utc(year).millisecondsSinceEpoch;
      final endMs = DateTime.utc(year + 1).millisecondsSinceEpoch;
      final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
      final results = await _db
          .customSelect(
            '''
        SELECT
          COUNT(*) AS dive_count,
          COALESCE(SUM(${measuredRuntimeSecondsSql('dives')}), 0) AS total_seconds,
          MAX(max_depth) AS max_depth,
          AVG(max_depth) AS avg_max_depth
        FROM dives
        WHERE dive_date_time >= ? AND dive_date_time < ?
        $diverFilter${DiveStatsScope.and(alias: 'dives')}
        ''',
            variables: [
              Variable<int>(startMs),
              Variable<int>(endMs),
              if (diverId != null) Variable<String>(diverId),
            ],
          )
          .getSingle();

      return YearStats(
        diveCount: results.read<int>('dive_count'),
        totalSeconds: results.read<int>('total_seconds'),
        maxDepth: results.readNullable<double>('max_depth'),
        avgMaxDepth: results.readNullable<double>('avg_max_depth'),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get year stats for $year',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Dives grouped by the type of exposure suit linked to them (issues
  /// #1824, #4490): a bucket per wetsuit thickness and style pair, either
  /// of which may be missing, and one for every drysuit. A dive with no suit
  /// in its gear counts under the protection recorded on it, if any, with a
  /// bucket for no suit (issue #5144). A dive with several suits counts
  /// once, under the warmest.
  Future<SuitTypeStats> getDivesBySuitType({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT
          su.is_none AS is_none,
          su.is_drysuit AS is_drysuit,
          su.mm AS mm,
          su.style AS style,
          COUNT(DISTINCT d.id) AS count
        FROM dives d
        $_suitJoinsSql
        WHERE 1=1 $diverFilter ${df.clause}
        GROUP BY su.is_none, su.is_drysuit, su.mm, su.style
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      final stats = [
        for (final row in results)
          (
            type: row.read<int>('is_none') == 1
                ? const SuitType.none()
                : row.read<int>('is_drysuit') == 1
                ? const SuitType.drysuit()
                : SuitType.wetsuit(
                    mm: row.read<double?>('mm'),
                    style: row.read<String?>('style'),
                  ),
            count: row.read<int>('count'),
          ),
      ]..sort((a, b) => a.type.compareTo(b.type));
      return List.unmodifiable(stats);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives by suit type',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Running dive count, stepping once per dive, ordered by date.
  ///
  /// Was bucketed by month in SQL, which collapsed a whole trip into a single
  /// step and left nothing to zoom into (issue #299).
  Future<List<TrendDataPoint>> getCumulativeDiveCount({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'dives');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT id, dive_date_time
        FROM dives
        WHERE 1 = 1 $diverFilter ${df.clause}
        ORDER BY dive_date_time
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      var runningTotal = 0;
      return results.map((row) {
        runningTotal++;
        return TrendDataPoint(
          date: DateTime.fromMillisecondsSinceEpoch(
            row.read<int>('dive_date_time'),
            isUtc: true,
          ),
          value: runningTotal.toDouble(),
          diveId: row.read<String>('id'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get cumulative dive count',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Conditions & Environment Statistics
  // ============================================================================

  /// Get visibility distribution, binned by the diver's calibration.
  ///
  /// The calibration thresholds are passed into SQL as variables, so SQLite
  /// still does the aggregation and only the handful of grouped rows cross
  /// into Dart. Changing the calibration re-bins the same dives, which is the
  /// whole point of storing a measurement rather than a judgment.
  ///
  /// Labels are stable keys, not display text: a measured dive yields the
  /// [VisibilityBand] name, and a pre-v144 dive yields `legacy_<bucket>`. The
  /// two never merge, because a bucket does not say where in its range the
  /// dive fell, so it cannot be assigned a calibrated adjective. The page
  /// turns these keys into localized text.
  Future<List<DistributionSegment>> getVisibilityDistribution({
    required VisibilityScales scales,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final perDive = _visibilityBucketQuery(
        scales: scales,
        diverId: diverId,
        filter: filter,
      );
      final results = await _db.customSelect('''
        SELECT bucket, COUNT(*) AS count FROM (${perDive.sql})
        GROUP BY bucket
        ''', variables: perDive.params.map((p) => Variable(p)).toList()).get();

      final counts = <String, int>{
        for (final row in results)
          row.read<String>('bucket'): row.read<int>('count'),
      };

      final total = counts.values.fold<int>(0, (sum, c) => sum + c);
      if (total == 0) return [];

      // Calibrated bands first, best to worst, then ranges that cross a band
      // edge (issue #3226), then whatever legacy buckets remain. The legacy
      // segments shrink naturally as old dives are edited.
      final ordered = <String>[
        ...[
          VisibilityBand.excellent,
          VisibilityBand.good,
          VisibilityBand.moderate,
          VisibilityBand.poor,
        ].map((b) => b.name).where(counts.containsKey),
        if (counts.containsKey(visibilityRangeSpanningKey))
          visibilityRangeSpanningKey,
        ...counts.keys.where((k) => k.startsWith('legacy_')).toList()..sort(),
      ];

      return ordered.map((key) {
        final count = counts[key]!;
        return DistributionSegment(
          label: key,
          count: count,
          percentage: count / total * 100,
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get visibility distribution',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get water type distribution (salt/fresh).
  ///
  /// Buckets each dive by its *effective* water type: the value on the dive
  /// when it has one, otherwise the one on its site (issue #1427). Dives
  /// logged before the site's water type was filled in, and imports that never
  /// carried the field, would otherwise sit outside the chart even though the
  /// app knows what water they were in. Mirrors `Dive.effectiveWaterType`.
  ///
  /// Emits the stored WaterType enum name as a stable key; the presentation
  /// layer translates it (see `waterTypeDistributionLabel`). Dives with no
  /// water type anywhere form a trailing [kNotRecordedDistributionKey]
  /// segment (issue #1998).
  Future<List<DistributionSegment>> getWaterTypeDistribution({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      // Qualified: dive_sites carries a diver_id of its own, so the bare
      // column name is ambiguous once the site is joined in.
      final diverFilter = diverId != null ? 'AND dives.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'dives');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      // The fallback is resolved in a subquery so the outer GROUP BY names one
      // unambiguous column rather than repeating the COALESCE, matching the
      // shape the visibility distribution above already uses.
      final results = await _db.customSelect('''
        SELECT
          water_type,
          COUNT(*) AS count
        FROM (
          SELECT COALESCE(
            NULLIF(dives.water_type, ''),
            NULLIF(dive_sites.water_type, '')
          ) AS water_type
          FROM dives
          LEFT JOIN dive_sites ON dive_sites.id = dives.site_id
          WHERE 1 = 1 $diverFilter ${df.clause}
        )
        GROUP BY water_type
        ORDER BY water_type IS NULL, count DESC
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      final total = results.fold<int>(
        0,
        (sum, row) => sum + row.read<int>('count'),
      );
      if (total == 0) return [];

      return results.map((row) {
        final count = row.read<int>('count');
        return DistributionSegment(
          label: row.read<String?>('water_type') ?? kNotRecordedDistributionKey,
          count: count,
          percentage: count / total * 100,
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get water type distribution',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Dives per site type (issue #1765), most-dived first; labels are site
  /// type ids. A dive at a site with several types counts once under each,
  /// as [getDiveTypeDistribution] counts a dive's own types, so the counts
  /// can sum past the dive total. Dives without a site, or at a site without
  /// types, are not counted.
  Future<List<DistributionSegment>> getSiteTypeDistribution({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      // A built-in is labelled by its slug, which the page translates. A
      // custom type carries its stored name, because a shared site can hold
      // another profile's custom type that the current diver's vocabulary
      // does not include. A link whose type is gone falls back to its id.
      final results = await _db.customSelect('''
        SELECT
          sst.site_type_id AS site_type_id,
          CASE WHEN st.is_built_in = 0 THEN st.name
            ELSE sst.site_type_id END AS site_type,
          COUNT(*) AS count
        FROM dives d
        JOIN site_site_types sst ON sst.site_id = d.site_id
        LEFT JOIN site_types st ON st.id = sst.site_type_id
        WHERE 1=1 $diverFilter ${df.clause}
        GROUP BY sst.site_type_id
        ORDER BY count DESC, sst.site_type_id
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      final total = results.fold<int>(
        0,
        (sum, row) => sum + row.read<int>('count'),
      );
      if (total == 0) return [];

      return results.map((row) {
        final count = row.read<int>('count');
        return DistributionSegment(
          label: row.read<String>('site_type'),
          count: count,
          percentage: count / total * 100,
          key: row.read<String>('site_type_id'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get site type distribution',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get entry method distribution.
  ///
  /// Buckets each dive by its *effective* entry method: the value on the dive
  /// when it has one, otherwise the one on its site (issue #1427). The site's
  /// entry method is snapped onto a dive when the site is assigned (#1104),
  /// so dives logged or imported before that, and dives whose site gained an
  /// entry method later, would otherwise sit outside the chart. Mirrors
  /// `Dive.effectiveEntryMethod`, and the water type distribution above.
  ///
  /// Emits the stored EntryMethod enum name as a stable key; the
  /// presentation layer translates it (see `entryMethodDistributionLabel`).
  /// Dives with no entry method anywhere form a trailing
  /// [kNotRecordedDistributionKey] segment (issue #1998).
  Future<List<DistributionSegment>> getEntryMethodDistribution({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      // Qualified: dive_sites carries a diver_id of its own, so the bare
      // column name is ambiguous once the site is joined in.
      final diverFilter = diverId != null ? 'AND dives.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'dives');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      // The fallback is resolved in a subquery so the outer GROUP BY names one
      // unambiguous column rather than repeating the COALESCE.
      final results = await _db.customSelect('''
        SELECT
          entry_method,
          COUNT(*) AS count
        FROM (
          SELECT COALESCE(
            NULLIF(dives.entry_method, ''),
            ${singleSiteEntryMethodSql('dive_sites.entry_method')}
          ) AS entry_method
          FROM dives
          LEFT JOIN dive_sites ON dive_sites.id = dives.site_id
          WHERE 1 = 1 $diverFilter ${df.clause}
        )
        GROUP BY entry_method
        ORDER BY entry_method IS NULL, count DESC
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      final total = results.fold<int>(
        0,
        (sum, row) => sum + row.read<int>('count'),
      );
      if (total == 0) return [];

      return results.map((row) {
        final count = row.read<int>('count');
        return DistributionSegment(
          label:
              row.read<String?>('entry_method') ?? kNotRecordedDistributionKey,
          count: count,
          percentage: count / total * 100,
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get entry method distribution',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Observed entry/exit method pairings among a diver's dives at one site,
  /// most frequent first (issue #1104).
  ///
  /// Grouping on the pair is deliberate, not incidental. The dive form
  /// defaults exit method to mirror entry, so taking the most common
  /// exit_method independently would over-report "in and out the same way"
  /// for values the diver never actually set. Rows with no entry method carry
  /// no information and are excluded; a null exit method is meaningful and is
  /// carried through as null.
  ///
  /// Deliberately reads the stored `entry_method`, NOT the site fallback the
  /// entry method distribution applies (issue #1427). This query is what the
  /// site suggests its own entry method from, so folding that site value back
  /// in would let a single dive that recorded nothing echo the site's answer
  /// back as evidence for it.
  Future<List<EntryExitPairCount>> getEntryExitMethodPairsForSite({
    required String siteId,
    String? diverId,
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
      final params = diverId != null ? [siteId, diverId] : [siteId];

      final results = await _db.customSelect('''
        SELECT
          entry_method,
          exit_method,
          COUNT(*) AS count
        FROM dives
        WHERE site_id = ?
          AND entry_method IS NOT NULL AND entry_method != '' $diverFilter
          ${DiveStatsScope.and(alias: 'dives')}
        GROUP BY entry_method, exit_method
        ORDER BY count DESC
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        final exit = row.read<String?>('exit_method');
        return EntryExitPairCount(
          entryMethod: row.read<String>('entry_method'),
          exitMethod: (exit == null || exit.isEmpty) ? null : exit,
          count: row.read<int>('count'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get entry/exit method pairs for site: $siteId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Auto-computed dive statistics for a single site (submersion-app/submersion#1018,
  /// #1038): dive count, depth range, duration range/average, and first/last
  /// dive dates, aggregated over the dives actually logged at [siteId].
  ///
  /// Duration is [measuredRuntimeSecondsSql], so a dive with only a bottom
  /// time counts toward the dive count but not the duration figures.
  ///
  /// These are descriptive numbers, so [DiveStatsScope] applies: a dive the
  /// diver ticked "exclude from statistics" and a planner entry for a dive
  /// never made contribute to none of them, the count included.
  ///
  /// Returns [SiteDiveStatistics.empty] (diveCount 0, all other fields null)
  /// when the site has no matching dives.
  Future<SiteDiveStatistics> getSiteDiveStatistics({
    required String siteId,
    String? diverId,
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
      final params = diverId != null ? [siteId, diverId] : [siteId];

      // Every aggregate above reduces a whole column and throws away which
      // row produced it, so each anchor id needs its own ordered lookup.
      // An anchor repeats the outer site, diver and stats-scope predicate
      // verbatim: drawn from any wider set it could name a dive that
      // contributed nothing to the number the diver tapped. The optional
      // [notNull] guard mirrors the aggregates, which skip NULLs - without
      // it the deepest-dive link could land on a dive that recorded no
      // depth at all. Ties break on id so a link does not wander between
      // reads.
      final anchorDiverFilter = diverId != null ? 'AND a.diver_id = ?' : '';
      String anchor(String orderBy, {String? notNull}) =>
          '(SELECT a.id FROM dives AS a '
          'WHERE a.site_id = ? $anchorDiverFilter'
          '${DiveStatsScope.and(alias: 'a')} '
          '${notNull == null ? '' : 'AND $notNull '}'
          'ORDER BY $orderBy, a.id ASC LIMIT 1)';

      const depthNotNull = 'a.max_depth IS NOT NULL';
      final duration = measuredRuntimeSecondsSql('a');
      final deepest = anchor('a.max_depth DESC', notNull: depthNotNull);
      final shallowest = anchor('a.max_depth ASC', notNull: depthNotNull);
      final longest = anchor(
        '$duration DESC',
        notNull: '$duration IS NOT NULL',
      );
      // dive_date_time is NOT NULL, so the date anchors need no guard.
      final earliest = anchor('a.dive_date_time ASC');
      final latest = anchor('a.dive_date_time DESC');

      // The anchors sit in the SELECT list, which SQLite binds before the
      // WHERE clause, so their parameters come first: five anchors plus the
      // outer clause is six copies of [params].
      final variables = [
        for (var i = 0; i < 6; i++) ...params,
      ].map((p) => Variable(p)).toList();

      final result = await _db.customSelect('''
        SELECT
          COUNT(*) AS dive_count,
          MAX(max_depth) AS max_depth_reached,
          MIN(max_depth) AS min_depth_reached,
          MAX(${measuredRuntimeSecondsSql('dives')}) AS longest_dive_seconds,
          AVG(${measuredRuntimeSecondsSql('dives')}) AS average_duration_seconds,
          MIN(dive_date_time) AS first_dive_at,
          MAX(dive_date_time) AS last_dive_at,
          $deepest AS deepest_dive_id,
          $shallowest AS shallowest_dive_id,
          $longest AS longest_dive_id,
          $earliest AS first_dive_id,
          $latest AS last_dive_id
        FROM dives
        WHERE site_id = ? $diverFilter
          ${DiveStatsScope.and(alias: 'dives')}
        ''', variables: variables).getSingle();

      final diveCount = result.read<int>('dive_count');
      if (diveCount == 0) return SiteDiveStatistics.empty;

      final firstDiveMs = result.read<int?>('first_dive_at');
      final lastDiveMs = result.read<int?>('last_dive_at');

      return SiteDiveStatistics(
        diveCount: diveCount,
        maxDepthReached: result.read<double?>('max_depth_reached'),
        minDepthReached: result.read<double?>('min_depth_reached'),
        longestDiveSeconds: result.read<int?>('longest_dive_seconds'),
        averageDurationSeconds: result.read<double?>(
          'average_duration_seconds',
        ),
        // `dive_date_time` is persisted as a wall clock flagged UTC, the same
        // convention `DiveRepositoryImpl` hydrates with. Reading it back as a
        // local `DateTime` would shift the displayed first/last dive date by
        // the device's UTC offset.
        firstDiveAt: firstDiveMs != null
            ? DateTime.fromMillisecondsSinceEpoch(firstDiveMs, isUtc: true)
            : null,
        lastDiveAt: lastDiveMs != null
            ? DateTime.fromMillisecondsSinceEpoch(lastDiveMs, isUtc: true)
            : null,
        deepestDiveId: result.read<String?>('deepest_dive_id'),
        shallowestDiveId: result.read<String?>('shallowest_dive_id'),
        longestDiveId: result.read<String?>('longest_dive_id'),
        firstDiveId: result.read<String?>('first_dive_id'),
        lastDiveId: result.read<String?>('last_dive_id'),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive statistics for site: $siteId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get temperature by month (min/avg/max)
  Future<List<({int month, double? minTemp, double? avgTemp, double? maxTemp})>>
  getTemperatureByMonth({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'dives');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT
          CAST(strftime('%m', dive_date_time / 1000, 'unixepoch') AS INTEGER) AS month,
          MIN(water_temp) AS min_temp,
          AVG(water_temp) AS avg_temp,
          MAX(water_temp) AS max_temp
        FROM dives
        WHERE water_temp IS NOT NULL $diverFilter ${df.clause}
        GROUP BY month
        ORDER BY month
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        return (
          month: row.read<int>('month'),
          minTemp: row.read<double?>('min_temp'),
          avgTemp: row.read<double?>('avg_temp'),
          maxTemp: row.read<double?>('max_temp'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get temperature by month',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Dives counted per water-temperature band, coldest band first (issue
  /// #1827).
  ///
  /// The bands are [waterTempBandEdges] for [unit], so an imperial diver gets
  /// Fahrenheit bands rather than Celsius ones relabelled. Each dive's stored
  /// Celsius reading is converted to [unit] and rounded to the one decimal
  /// `UnitFormatter.formatTemperature` shows before it is compared, so a dive
  /// displayed as "65°F" lands in the band that starts at 65 even when it
  /// was stored as 18.33 °C (64.994 °F), as a Kelvin UDDF import leaves it.
  ///
  /// Every band is returned, empty ones included, so the chart keeps its
  /// shape. Returns an empty list when no dive in scope has a water
  /// temperature.
  Future<List<WaterTempBandCount>> getDivesByWaterTempBand({
    required TemperatureUnit unit,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final edges = waterTempBandEdges(unit);
      final perDive = _waterTempBandPerDiveQuery(
        unit: unit,
        diverId: diverId,
        filter: filter,
      );

      final results = await _db.customSelect('''
        SELECT band, COUNT(*) AS count FROM (${perDive.sql})
        GROUP BY band
        ''', variables: perDive.params.map((p) => Variable(p)).toList()).get();

      if (results.isEmpty) return [];
      final counts = <int, int>{
        for (final row in results)
          row.read<int>('band'): row.read<int>('count'),
      };

      return [
        for (var band = 0; band <= edges.length; band++)
          (
            lower: band == 0 ? null : edges[band - 1],
            upper: band == edges.length ? null : edges[band],
            count: counts[band] ?? 0,
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives by water temperature band',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The water-temperature band of every dive in scope that has a water
  /// temperature, as an index into the bands [getDivesByWaterTempBand]
  /// returns (issue #1873).
  ///
  /// Shares its binning with that count, so a per-band average places each
  /// dive in the band the chart counted it in. Uses the normal statistics
  /// scope: callers narrow to the gas scope through the per-dive SAC data.
  Future<Map<String, int>> getWaterTempBandPerDive({
    required TemperatureUnit unit,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final perDive = _waterTempBandPerDiveQuery(
        unit: unit,
        diverId: diverId,
        filter: filter,
      );
      final results = await _db
          .customSelect(
            perDive.sql,
            variables: perDive.params.map((p) => Variable(p)).toList(),
          )
          .get();
      return {
        for (final row in results)
          row.read<String>('dive_id'): row.read<int>('band'),
      };
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get water temperature band per dive',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// One `(dive_id, band)` row per dive in scope with a water temperature,
  /// and the variables it binds, in order.
  ///
  /// Each dive's stored Celsius reading is converted to [unit] and rounded to
  /// the one decimal `UnitFormatter.formatTemperature` shows before it is
  /// compared, so a dive displayed as "65°F" lands in the band that starts at
  /// 65 even when it was stored as 18.33 °C (64.994 °F).
  ({String sql, List<Object?> params}) _waterTempBandPerDiveQuery({
    required TemperatureUnit unit,
    String? diverId,
    required DiveFilterState filter,
  }) {
    final edges = waterTempBandEdges(unit);
    final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
    final df = _diveFilter(filter, alias: 'dives');
    // A fixed expression chosen by the enum, never user text.
    final displayTemp = switch (unit) {
      TemperatureUnit.celsius => 'water_temp',
      TemperatureUnit.fahrenheit => 'water_temp * 9.0 / 5.0 + 32.0',
    };
    // Highest edge first so the first matching WHEN is the dive's band.
    // Edge variables come first: they appear before the diver and filter
    // placeholders in the statement below, and Drift binds positionally.
    final whens = [
      for (var i = edges.length - 1; i >= 0; i--)
        'WHEN temp >= ? THEN ${i + 1}',
    ].join('\n          ');
    return (
      sql:
          '''
        SELECT dive_id, CASE
          $whens
          ELSE 0
        END AS band
        FROM (
          SELECT id AS dive_id, ROUND($displayTemp, 1) AS temp
          FROM dives
          WHERE water_temp IS NOT NULL $diverFilter ${df.clause}
        )
        ''',
      params: [...edges.reversed, ?diverId, ...df.params],
    );
  }

  // ============================================================================
  // Social & Buddies Statistics
  // ============================================================================

  /// Get top buddies by dive count.
  ///
  /// Counts distinct dives, because one buddy can hold several `dive_buddies`
  /// links to a dive and those links are still one dive (issue #3895).
  ///
  /// A buddy excluded from the rankings is left out here rather than dropped
  /// by the caller, so the [limit] is filled by buddies who rank (issue
  /// #3624). A dive where the person was an Other Diver is not a buddy dive
  /// (issue #5361).
  ///
  /// A null [limit] returns every row.
  Future<List<RankingItem>> getTopBuddies({
    String? diverId,
    int? limit = 10,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params, ?limit];

      final results = await _db.customSelect('''
        SELECT
          b.id,
          b.name,
          b.name_suffix,
          COUNT(DISTINCT db.dive_id) AS dive_count,
          MAX(d.dive_date_time) AS last_dive_date
        FROM buddies b
        JOIN dive_buddies db ON db.buddy_id = b.id
        JOIN dives d ON d.id = db.dive_id
        WHERE b.excluded_from_rankings = 0
          AND ${buddyLinkCountsSql('db')} $diverFilter ${df.clause}
        GROUP BY b.id
        ORDER BY dive_count DESC
        ${limit == null ? '' : 'LIMIT ?'}
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        final last = row.readNullable<int>('last_dive_date');
        return RankingItem(
          id: row.read<String>('id'),
          // With the suffix, so same-named buddies rank apart (#5795).
          name: buddyLabel(
            row.read<String>('name'),
            row.readNullable<String>('name_suffix'),
          ),
          count: row.read<int>('dive_count'),
          date: last == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(last, isUtc: true),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error('Failed to get top buddies', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// Get solo vs buddy dive counts.
  ///
  /// Each dive counts exactly once: a dive is a buddy dive when it has at
  /// least one linked buddy or a free-text buddy naming someone. The linked
  /// buddies are tested with EXISTS rather than a join, because a join yields
  /// one row per linked buddy and would count a group dive several times.
  ///
  /// Whether a free-text buddy names someone is decided in Dart by
  /// [LegacyNameParser], the rule the dive detail page uses, so a legacy
  /// placeholder such as "None" or "solo", or a blank, is no buddy. Neither
  /// is a name that only repeats a linked Solo companion or Other Diver. SQL
  /// groups the dives with no linked buddy by their text and linked names,
  /// so only the distinct pairs cross into Dart, not one row per dive.
  ///
  /// A dive without a buddy is solo only when someone on it is recorded as
  /// Solo: the diver's own role, or a companion whose role is Solo, which
  /// says nobody dived together and so makes no buddy (issue #5978).
  /// Otherwise nothing says whether they dived alone or just never filled
  /// the buddy in, so it counts as not recorded (issue #1998). A recorded
  /// buddy wins over a Solo role.
  Future<({int solo, int buddy, int notRecorded})> getSoloVsBuddyCount({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params];

      // A dive with a linked buddy groups with a NULL text and names, since
      // they cannot change the answer.
      final results = await _db.customSelect('''
        SELECT
          has_linked,
          CASE WHEN has_linked THEN NULL ELSE buddy_text END AS buddy_text,
          CASE WHEN has_linked THEN NULL ELSE linked_names END AS linked_names,
          is_solo,
          COUNT(*) AS count
        FROM (
          SELECT
            $_soloBuddyColumnsSql
          FROM dives d
          WHERE 1=1 $diverFilter ${df.clause}
        )
        GROUP BY 1, 2, 3, 4
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      var solo = 0;
      var buddy = 0;
      var notRecorded = 0;
      for (final row in results) {
        final count = row.read<int>('count');
        switch (_focusBuddyKey(
          hasLinked: row.read<bool>('has_linked'),
          text: row.read<String?>('buddy_text'),
          linkedNames: row.read<String?>('linked_names'),
          isSolo: row.read<bool>('is_solo'),
        )) {
          case 'buddy':
            buddy += count;
          case 'solo':
            solo += count;
          default:
            notRecorded += count;
        }
      }
      return (solo: solo, buddy: buddy, notRecorded: notRecorded);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get solo vs buddy count',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get top dive centers by dive count
  ///
  /// A null [limit] returns every row.
  Future<List<RankingItem>> getTopDiveCenters({
    String? diverId,
    int? limit = 10,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params, ?limit];

      final results = await _db.customSelect('''
        WITH dc_clean AS (
          SELECT
            id,
            name,
            NULLIF(TRIM(city), '')           AS city,
            NULLIF(TRIM(state_province), '') AS state_province,
            NULLIF(TRIM(country), '')        AS country
          FROM dive_centers
        )
        SELECT
          dc.id,
          dc.name,
          CASE
            WHEN dc.city IS NOT NULL AND dc.state_province IS NOT NULL AND dc.country IS NOT NULL
              THEN dc.city || ', ' || dc.state_province || ', ' || dc.country
            WHEN dc.city IS NOT NULL AND dc.country IS NOT NULL
              THEN dc.city || ', ' || dc.country
            WHEN dc.city IS NOT NULL AND dc.state_province IS NOT NULL
              THEN dc.city || ', ' || dc.state_province
            WHEN dc.state_province IS NOT NULL AND dc.country IS NOT NULL
              THEN dc.state_province || ', ' || dc.country
            WHEN dc.city IS NOT NULL THEN dc.city
            WHEN dc.state_province IS NOT NULL THEN dc.state_province
            WHEN dc.country IS NOT NULL THEN dc.country
            ELSE NULL
          END AS location,
          COUNT(d.id) AS dive_count
        FROM dc_clean dc
        JOIN dives d ON d.dive_center_id = dc.id
        WHERE 1=1 $diverFilter ${df.clause}
        GROUP BY dc.id
        ORDER BY dive_count DESC
        ${limit == null ? '' : 'LIMIT ?'}
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        return RankingItem(
          id: row.read<String>('id'),
          name: row.read<String>('name'),
          count: row.read<int>('dive_count'),
          subtitle: row.read<String?>('location'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get top dive centers',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Geographic Statistics
  // ============================================================================

  /// Get countries visited with dive counts.
  ///
  /// Grouped the way `site.country` compares: trimmed of every character
  /// Dart's `trim` strips, and case-insensitively. So stray whitespace or
  /// casing never splits a country, and a row opens the dives it counts
  /// (#2623). Each row shows the first spelling in binary order.
  ///
  /// Like every Insights card, the count leaves out planned dives and dives
  /// excluded from statistics (DiveStatsScope), and so does the dive list a
  /// row opens.
  ///
  /// A null [limit] returns every row.
  Future<List<RankingItem>> getCountriesVisited({
    String? diverId,
    int? limit = 10,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params, ?limit];

      final results = await _db.customSelect('''
        SELECT
          MIN(TRIM(ds.country, $dartWhitespaceSqlChars)) AS country,
          COUNT(d.id) AS dive_count
        FROM dive_sites ds
        JOIN dives d ON d.site_id = ds.id
        WHERE TRIM(ds.country, $dartWhitespaceSqlChars) != '' $diverFilter ${df.clause}
        GROUP BY unicode_lower(TRIM(ds.country, $dartWhitespaceSqlChars))
        ORDER BY dive_count DESC
        ${limit == null ? '' : 'LIMIT ?'}
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        final country = row.read<String>('country');
        return RankingItem(
          id: country,
          name: country,
          count: row.read<int>('dive_count'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get countries visited',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get regions explored with dive counts, one row per region and
  /// country. Grouped like [getCountriesVisited]; a blank country reads as
  /// none, the same way `site.country :none` does.
  ///
  /// A null [limit] returns every row.
  Future<List<RankingItem>> getRegionsExplored({
    String? diverId,
    int? limit = 10,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params, ?limit];

      final results = await _db.customSelect('''
        SELECT
          MIN(TRIM(ds.region, $dartWhitespaceSqlChars)) AS region,
          MIN(NULLIF(TRIM(ds.country, $dartWhitespaceSqlChars), '')) AS country,
          COUNT(d.id) AS dive_count
        FROM dive_sites ds
        JOIN dives d ON d.site_id = ds.id
        WHERE TRIM(ds.region, $dartWhitespaceSqlChars) != '' $diverFilter ${df.clause}
        GROUP BY unicode_lower(TRIM(ds.region, $dartWhitespaceSqlChars)),
          unicode_lower(NULLIF(TRIM(ds.country, $dartWhitespaceSqlChars), ''))
        ORDER BY dive_count DESC
        ${limit == null ? '' : 'LIMIT ?'}
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        final region = row.read<String>('region');
        return RankingItem(
          id: region,
          name: region,
          count: row.read<int>('dive_count'),
          subtitle: row.read<String?>('country'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get regions explored',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get dives per body of water (#5580), one row per body of water
  /// whatever country its sites are in: a sea or lake often borders
  /// several. Grouped like [getCountriesVisited], so a row opens the dives
  /// `site.bodyOfWater` matches for it.
  ///
  /// A null [limit] returns every row.
  Future<List<RankingItem>> getBodiesOfWater({
    String? diverId,
    int? limit = 10,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params, ?limit];

      final results = await _db.customSelect('''
        SELECT
          MIN(TRIM(ds.body_of_water, $dartWhitespaceSqlChars)) AS body_of_water,
          COUNT(d.id) AS dive_count
        FROM dive_sites ds
        JOIN dives d ON d.site_id = ds.id
        WHERE TRIM(ds.body_of_water, $dartWhitespaceSqlChars) != '' $diverFilter ${df.clause}
        GROUP BY unicode_lower(TRIM(ds.body_of_water, $dartWhitespaceSqlChars))
        ORDER BY dive_count DESC, unicode_lower(body_of_water)
        ${limit == null ? '' : 'LIMIT ?'}
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        final water = row.read<String>('body_of_water');
        return RankingItem(
          id: water,
          name: water,
          count: row.read<int>('dive_count'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get bodies of water',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get dives per trip. A larger trip counts its side trips' dives, and
  /// the side trips are left out of the ranking so no dive counts twice
  /// (issue #3658). With [diverId], only trips the profile can see rank, and
  /// a side trip of a parent it cannot see ranks as itself (issue #3933).
  ///
  /// A null [limit] returns every row.
  Future<List<RankingItem>> getDivesPerTrip({
    String? diverId,
    int? limit = 10,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final topLevel = topLevelTripFilter(
        diverId: diverId,
        conjunction: 'WHERE',
      );
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params, ?limit];

      final results = await _db
          .customSelect(
            '''
        SELECT
          t.id,
          t.name,
          t.location,
          COUNT(d.id) AS dive_count
        FROM trips t
        ${tripDivesJoinSql(tripAlias: 't', diveAlias: 'd', joinKind: '')}
        ${topLevel.whereClause} $diverFilter ${df.clause}
        GROUP BY t.id
        ORDER BY dive_count DESC
        ${limit == null ? '' : 'LIMIT ?'}
        ''',
            variables: [
              ...topLevel.variables,
              ...params.map((p) => Variable(p)),
            ],
          )
          .get();

      return results.map((row) {
        return RankingItem(
          id: row.read<String>('id'),
          name: row.read<String>('name'),
          count: row.read<int>('dive_count'),
          subtitle: row.read<String?>('location'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives per trip',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Marine Life Statistics
  // ============================================================================

  /// Get unique species count
  Future<int> getUniqueSpeciesCount({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT COUNT(DISTINCT s.species_id) AS count
        FROM sightings s
        JOIN dives d ON d.id = s.dive_id
        WHERE ${notGroupSql('s.species_id')} $diverFilter ${df.clause}
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.first.read<int>('count');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get unique species count',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get most common sightings, ranked by the number of dives a species was
  /// seen on. Not by a sum of counts: a sighting may be Seen or a REEF group
  /// rather than an exact number (issue #4337).
  ///
  /// A null [limit] returns every row.
  Future<List<RankingItem>> getMostCommonSightings({
    String? diverId,
    int? limit = 10,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params, ?limit];

      final results = await _db.customSelect('''
        SELECT
          sp.id,
          sp.common_name,
          sp.category,
          COUNT(DISTINCT s.dive_id) AS total_count
        FROM sightings s
        JOIN species sp ON sp.id = s.species_id
        JOIN dives d ON d.id = s.dive_id
        WHERE sp.is_group = 0 $diverFilter ${df.clause}
        GROUP BY sp.id
        ORDER BY total_count DESC
        ${limit == null ? '' : 'LIMIT ?'}
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        return RankingItem(
          id: row.read<String>('id'),
          name: row.read<String>('common_name'),
          count: row.read<int>('total_count'),
          kind: row.read<String?>('category'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get most common sightings',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get best sites for marine life (most species variety)
  ///
  /// A null [limit] returns every row.
  Future<List<RankingItem>> getBestSitesForMarineLife({
    String? diverId,
    int? limit = 10,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params, ?limit];

      final results = await _db.customSelect('''
        SELECT
          ds.id,
          ds.name,
          COUNT(DISTINCT s.species_id) AS species_count
        FROM dive_sites ds
        JOIN dives d ON d.site_id = ds.id
        JOIN sightings s ON s.dive_id = d.id
        WHERE ${notGroupSql('s.species_id')} $diverFilter ${df.clause}
        GROUP BY ds.id
        ORDER BY species_count DESC
        ${limit == null ? '' : 'LIMIT ?'}
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        return RankingItem(
          id: row.read<String>('id'),
          name: row.read<String>('name'),
          count: row.read<int>('species_count'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get best sites for marine life',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get detailed statistics for a single species. Sighting totals count
  /// sightings and dives, never animals (issue #4337).
  Future<SpeciesInsights> getSpeciesInsights({
    required String speciesId,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final baseParams = diverId != null
          ? [speciesId, diverId, ...df.params]
          : [speciesId, ...df.params];

      // Aggregate stats: total sightings, dive count, depth range, date range
      final statsResult = await _db.customSelect('''
        SELECT
          COUNT(DISTINCT s.dive_id) AS total_sightings,
          COUNT(DISTINCT s.dive_id) AS dive_count,
          MIN(d.max_depth) AS min_depth,
          MAX(d.max_depth) AS max_depth,
          COUNT(DISTINCT d.site_id) AS site_count,
          MIN(d.dive_date_time) AS first_seen,
          MAX(d.dive_date_time) AS last_seen
        FROM sightings s
        JOIN dives d ON d.id = s.dive_id
        WHERE s.species_id = ? $diverFilter ${df.clause}
      ''', variables: baseParams.map((p) => Variable(p)).toList()).getSingle();

      final totalSightings = statsResult.read<int>('total_sightings');

      if (totalSightings == 0) {
        return SpeciesInsights.empty;
      }

      // Top sites where this species was seen
      final sitesResult = await _db.customSelect('''
        SELECT
          ds.id,
          ds.name,
          COUNT(DISTINCT s.dive_id) AS sighting_count
        FROM sightings s
        JOIN dives d ON d.id = s.dive_id
        JOIN dive_sites ds ON ds.id = d.site_id
        WHERE s.species_id = ? $diverFilter ${df.clause}
          AND d.site_id IS NOT NULL
        GROUP BY ds.id
        ORDER BY sighting_count DESC
        LIMIT 5
      ''', variables: baseParams.map((p) => Variable(p)).toList()).get();

      final topSites = sitesResult.map((row) {
        return RankingItem(
          id: row.read<String>('id'),
          name: row.read<String>('name'),
          count: row.read<int>('sighting_count'),
        );
      }).toList();

      final firstSeenMs = statsResult.read<int?>('first_seen');
      final lastSeenMs = statsResult.read<int?>('last_seen');

      return SpeciesInsights(
        totalSightings: totalSightings,
        diveCount: statsResult.read<int>('dive_count'),
        minDepthMeters: statsResult.read<double?>('min_depth'),
        maxDepthMeters: statsResult.read<double?>('max_depth'),
        siteCount: statsResult.read<int>('site_count'),
        topSites: topSites,
        // first_seen / last_seen are MIN / MAX of dive_date_time, a wall
        // clock flagged UTC (issue #2808).
        firstSeen: firstSeenMs != null
            ? wallClockUtcFromMillis(firstSeenMs)
            : null,
        lastSeen: lastSeenMs != null
            ? wallClockUtcFromMillis(lastSeenMs)
            : null,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get species statistics',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Time Pattern Statistics
  // ============================================================================

  /// Get dives by day of week
  Future<List<({int dayOfWeek, int count})>> getDivesByDayOfWeek({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'dives');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT
          CAST(strftime('%w', dive_date_time / 1000, 'unixepoch') AS INTEGER) AS day_of_week,
          COUNT(*) AS count
        FROM dives
        WHERE 1=1 $diverFilter ${df.clause}
        GROUP BY day_of_week
        ORDER BY day_of_week
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        return (
          dayOfWeek: row.read<int>('day_of_week'),
          count: row.read<int>('count'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives by day of week',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get dives by month (seasonal patterns)
  Future<List<({int month, int count})>> getDivesBySeason({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'dives');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT
          CAST(strftime('%m', dive_date_time / 1000, 'unixepoch') AS INTEGER) AS month,
          COUNT(*) AS count
        FROM dives
        WHERE 1=1 $diverFilter ${df.clause}
        GROUP BY month
        ORDER BY month
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        return (month: row.read<int>('month'), count: row.read<int>('count'));
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives by season',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get surface interval statistics
  Future<({double? avgMinutes, double? minMinutes, double? maxMinutes})>
  getSurfaceIntervalStats({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT
          AVG(effective_si / 60.0) AS avg_si,
          MIN(effective_si / 60.0) AS min_si,
          MAX(effective_si / 60.0) AS max_si
        FROM (
          SELECT
            ${diveSurfaceIntervalSecondsSql(
        'd',
        // The scope applies to the preceding dive as well: a surface
        // interval measured from an excluded dive is as wrong as one
        // measured to it. The user filter never reaches this alias.
        previousScope: DiveStatsScope.and(alias: kSurfaceIntervalPreviousAlias),
      )} AS effective_si
          FROM dives d
          WHERE 1=1 $diverFilter ${df.clause}
        )
        WHERE effective_si IS NOT NULL AND effective_si > 0
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      if (results.isEmpty) {
        return (avgMinutes: null, minMinutes: null, maxMinutes: null);
      }
      return (
        avgMinutes: results.first.read<double?>('avg_si'),
        minMinutes: results.first.read<double?>('min_si'),
        maxMinutes: results.first.read<double?>('max_si'),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get surface interval stats',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Equipment Statistics
  // ============================================================================

  /// Get most used gear
  ///
  /// A null [limit] returns every item. `value` holds the item's hours. The
  /// ranking is about the diver's kit, so a rental not kept with their gear
  /// (#3326) is left out, and one that is kept counts like the rest.
  ///
  /// An assembly put on a dive brings a row for itself and one per part, so
  /// on a dive where any row hangs beneath it the assembly's own row is left
  /// out and the parts stand for it (#5295). A part whose assembly has no
  /// gear-list row on the dive is an orphan and hides nothing, matching the
  /// dive's gear tree. An assembly dived with no part rows (logged before it
  /// had a template) still counts on that dive. A row whose via chain leads back to itself, a corrupt loop a sync merge
  /// can leave, is never left out, so a loop hides none of its members.
  Future<List<RankingItem>> getMostUsedGear({
    String? diverId,
    int? limit = 10,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params, ?limit];

      final results = await _db.customSelect('''
        WITH RECURSIVE up(dive_id, start_id, via_id) AS (
          SELECT dive_id, equipment_id, via_equipment_id
            FROM dive_equipment WHERE via_equipment_id IS NOT NULL
          UNION
          SELECT up.dive_id, up.start_id, de.via_equipment_id
            FROM up
            JOIN dive_equipment de
              ON de.dive_id = up.dive_id AND de.equipment_id = up.via_id
            WHERE de.via_equipment_id IS NOT NULL
        )
        SELECT
          e.id,
          e.name,
          e.type,
          e.brand,
          COUNT(*) AS use_count,
          SUM($diveLengthSql) AS use_seconds
        FROM equipment e
        JOIN ($distinctDiveGearPairsSql) u ON u.equipment_id = e.id
        JOIN dives d ON d.id = u.dive_id
        WHERE NOT ${rentalNotKeptSql('e')} AND (NOT EXISTS (
            SELECT 1 FROM dive_equipment part
            WHERE part.dive_id = u.dive_id
              AND part.via_equipment_id = u.equipment_id
              -- Only under the assembly's own gear-list row: a part whose
              -- assembly row is gone is an orphan, top-level gear.
              AND EXISTS (
                SELECT 1 FROM dive_equipment own
                WHERE own.dive_id = u.dive_id
                  AND own.equipment_id = u.equipment_id
              )
          )
          OR EXISTS (
            SELECT 1 FROM up
            WHERE up.dive_id = u.dive_id
              AND up.start_id = u.equipment_id
              AND up.via_id = u.equipment_id
          )) $diverFilter ${df.clause}
        GROUP BY e.id
        -- Ties break by name, then id, so the order and the limited list
        -- hold steady between reloads.
        ORDER BY use_count DESC, e.name COLLATE NOCASE, e.id
        ${limit == null ? '' : 'LIMIT ?'}
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        final brand = row.read<String?>('brand');
        final type = row.read<String>('type');
        return RankingItem(
          id: row.read<String>('id'),
          name: row.read<String>('name'),
          count: row.read<int>('use_count'),
          value: row.read<int>('use_seconds') / 3600,
          subtitle: brand == null || brand.isEmpty ? null : brand,
          kind: type,
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get most used gear',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Total lead carried on every dive in scope, in kilograms, ordered by date.
  ///
  /// Sums the dive's weight rows, or reads the legacy scalar when it has none,
  /// plus any lead carried as weights gear ([recordedWeightKgSql]). The
  /// monthly version this replaced averaged across rows, so a 4 kg belt plus
  /// 2 kg of trim weights was reported as 3 kg rather than the 6 kg actually
  /// carried.
  Future<List<TrendDataPoint>> getWeightPerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT d.id AS dive_id,
               d.dive_date_time AS dive_date_time,
               ${recordedWeightKgSql('d')} AS total_kg
        FROM dives d
        WHERE 1 = 1 $diverFilter ${df.clause}
          AND total_kg IS NOT NULL
        ORDER BY d.dive_date_time, d.id
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        return TrendDataPoint(
          date: DateTime.fromMillisecondsSinceEpoch(
            row.read<int>('dive_date_time'),
            isUtc: true,
          ),
          value: row.read<double>('total_kg'),
          diveId: row.read<String>('dive_id'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get per-dive weight',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Water temperature of every dive in scope, in Celsius, ordered by date.
  ///
  /// Distinct from [getTemperatureByMonth], which collapses all years into
  /// twelve calendar buckets to show a season. This one is a time series.
  Future<List<TrendDataPoint>> getWaterTempPerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'dives');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];

      final results = await _db.customSelect('''
        SELECT id, dive_date_time, water_temp
        FROM dives
        WHERE water_temp IS NOT NULL $diverFilter ${df.clause}
        ORDER BY dive_date_time
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return results.map((row) {
        return TrendDataPoint(
          date: DateTime.fromMillisecondsSinceEpoch(
            row.read<int>('dive_date_time'),
            isUtc: true,
          ),
          value: row.read<double>('water_temp'),
          diveId: row.read<String>('id'),
        );
      }).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get per-dive water temperature',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Profile Analysis Statistics
  // ============================================================================

  /// Get average ascent/descent rates in m/min, or null when the filtered
  /// dives hold no vertical movement to average.
  ///
  /// Rates are derived from the stored depth samples rather than read from a
  /// stored rate column. The retired `dive_profiles.ascent_rate` was never
  /// populated by any download or import path (libdivecomputer reports no
  /// ascent-rate sample type), so it was null for every row and averaging it
  /// always yielded an empty section.
  ///
  /// The aggregation runs in Dart, on a worker isolate, over decoded primary
  /// series (see [ascentDescentRates] and [ascentDescentRatesFromBlobs]),
  /// with the same windows and thresholds a SQL query over `dive_profiles`
  /// used before the packed-series migration. The derivation follows the same
  /// conventions as [AscentRateCalculator], which computes rates per-dive for
  /// the profile chart, but smooths by a different (cheaper, set-based)
  /// filter (see [rateWindowSeconds]):
  ///
  /// - Samples are averaged into fixed [rateWindowSeconds] buckets, which
  ///   makes the result independent of the computer's sample interval and keeps
  ///   depth-resolution noise from dominating (0.1 m between two 1 s samples is
  ///   already 6 m/min of pure quantisation noise).
  /// - The rate between two buckets uses their mean sample times, not the
  ///   bucket width, so uneven occupancy at the edges cannot distort the
  ///   interval.
  /// - Positive is ascending, matching [AscentRatePoint.rateMetersPerMin].
  /// - Buckets slower than [sustainedTransitThreshold] are excluded, so
  ///   working a multi-level profile does not read as ascending or descending.
  ///
  /// Only primary profile rows are considered, so a dive logged by two
  /// computers — or one whose original profile was demoted by an edit — is
  /// counted once rather than interleaving two sample streams.
  Future<({double? avgAscent, double? avgDescent})> getAscentDescentRates({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    final List<QueryRow> scoped;
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];
      scoped = await _db
          .customSelect(
            // Only dives that actually have a primary series: without this
            // the chunk loop pages over every filtered dive, most of which
            // return no blob at all on a library where profiles are the
            // exception rather than the rule.
            'SELECT d.id AS id FROM dives d WHERE 1=1 $diverFilter '
            '${df.clause} AND EXISTS (SELECT 1 FROM dive_profile_series s '
            'WHERE s.dive_id = d.id AND s.is_primary = 1)',
            variables: params.map((p) => Variable(p)).toList(),
            readsFrom: {_db.dives, _db.diveProfileSeries},
          )
          .get();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get ascent/descent rates',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
    // Outside the try: the per-dive method logs its own failures, so one
    // error is logged once.
    return getAscentDescentRatesForDives([
      for (final r in scoped) r.read<String>('id'),
    ]);
  }

  /// [getAscentDescentRates] over exactly [diveIds], for a caller that has
  /// already chosen its dives by instant rather than by calendar day (the
  /// Insights observations, #2381). Dives without a primary series add
  /// nothing; no ids gives nulls.
  Future<({double? avgAscent, double? avgDescent})>
  getAscentDescentRatesForDives(List<String> diveIds) async {
    try {
      if (diveIds.isEmpty) return (avgAscent: null, avgDescent: null);
      var totals = emptyRateTotals;
      for (final chunk in _diveChunks(diveIds)) {
        final blobs = await _primaryBlobs(chunk);
        if (blobs.isEmpty) continue;
        totals = combineRateTotals(
          totals,
          await compute(ascentDescentTotalsFromBlobs, blobs),
        );
      }
      return ratesFromTotals(totals);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get ascent/descent rates for dives',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get time spent in depth ranges.
  ///
  /// Returns numeric band edges in [depthUnit], the diver's own depth unit,
  /// so the display layer labels them as they come: 10 m bands for meters and
  /// 30 ft bands for feet, rather than meter bands relabelled as 0-33, 33-66
  /// (issue #4600). The bands run from the surface to the deepest one holding
  /// any time, capped as [bucketsFromSeconds] describes, where the last band
  /// turns open-ended ([upperDepth] is null).
  ///
  /// The aggregation runs in Dart, on a worker isolate, over decoded primary
  /// series (see [timeAtDepthRanges] and [timeAtDepthRangesFromBlobs]), with
  /// the same windows and thresholds a SQL query over `dive_profiles` used
  /// before the packed-series migration.
  ///
  /// Minutes come from the sample timestamps, not from a row count: the
  /// interval between one sample and the next is credited to the bucket the
  /// earlier sample sits in. Counting rows and calling each one a second, as
  /// this aggregation used to, is only right for a computer sampling at 1 Hz:
  /// for the many that record every 2, 4, 5, 10 or 20 seconds it divides every
  /// bucket by that interval. Differencing timestamps needs no
  /// assumption about the recording rate at all, and it makes duplicate
  /// samples from a repeated import harmless: the repeat adds a zero-length
  /// interval rather than a second helping of time.
  ///
  /// Each dive's intervals are capped at [maxSampleGapFactor] times that
  /// profile's own mean interval so a recording pause is not banked as bottom
  /// time. A profile's total therefore spans its first sample to its last: the
  /// last sample opens no interval, and whatever time the diver spent after it
  /// was never recorded and cannot be recovered here.
  ///
  /// Samples are ordered by `(timestamp, stored order)` rather than timestamp
  /// alone. Ties cannot lose time whichever way they fall, because every
  /// sample but the last of a tied group yields a zero-length interval and
  /// the last carries the whole step to the next timestamp. If tied samples
  /// sit in different buckets, though, the tie order decides which bucket
  /// that step lands in.
  ///
  /// Only primary profile rows are counted, matching [getAscentDescentRates]:
  /// a dive logged by two computers, or one whose original profile was demoted
  /// by an edit, otherwise contributes both sample streams and roughly doubles
  /// every bucket. Note that a dive left with no primary rows at all is
  /// skipped entirely -- see issue #1149, which tracks the promotion bug that
  /// can produce that state.
  Future<List<DepthBucket>> getTimeAtDepthRanges({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    DepthUnit depthUnit = DepthUnit.meters,
  }) async {
    try {
      final scale = DepthBandScale.forUnit(depthUnit);
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = diverId != null ? [diverId, ...df.params] : [...df.params];
      final scoped = await _db
          .customSelect(
            // Only dives that actually have a primary series: without this
            // the chunk loop pages over every filtered dive, most of which
            // return no blob at all on a library where profiles are the
            // exception rather than the rule.
            'SELECT d.id AS id FROM dives d WHERE 1=1 $diverFilter '
            '${df.clause} AND EXISTS (SELECT 1 FROM dive_profile_series s '
            'WHERE s.dive_id = d.id AND s.is_primary = 1)',
            variables: params.map((p) => Variable(p)).toList(),
            readsFrom: {_db.dives, _db.diveProfileSeries},
          )
          .get();
      final diveIds = [for (final r in scoped) r.read<String>('id')];
      if (diveIds.isEmpty) return [];
      var seconds = <int, double>{};
      for (final chunk in _diveChunks(diveIds)) {
        final blobs = await _primaryBlobs(chunk);
        if (blobs.isEmpty) continue;
        seconds = combineDepthSeconds(
          seconds,
          await compute(_timeAtDepthJob, (blobs: blobs, scale: scale)),
        );
      }
      return bucketsFromSeconds(seconds, scale: scale);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get time at depth ranges',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Classifies each filtered dive's decompression obligation from recorded
  /// profile data alone.
  ///
  /// Resolution order, highest confidence first:
  ///
  /// 1. `deco_type = 2` (DC_DECO_DECOSTOP per libdc_wrapper.h) or a
  ///    `decoStopStart` profile event means deco. Types 1 and 3 are safety
  ///    and deep stops, which are not decompression obligations; the old
  ///    `ceiling > 0` test counted both, because both profile mappers write
  ///    `ceiling = decoDepth` for any non-zero deco type.
  /// 2. A profile that carries `deco_type` values, none of which is 2, means
  ///    no deco. The computer was recording obligations and reported none.
  /// 3. `ceiling > 0` on a profile with no `deco_type` at all means deco.
  ///    Subsurface XML, DAN DL7 and FIT write a stop depth without a type,
  ///    so this clause keeps them working without re-admitting safety stops.
  /// 4. Anything else with a profile needs the computed fallback: many
  ///    sources (MacDive, Shearwater Cloud, generic UDDF, CSV, OCR) record no
  ///    deco columns at all, and for those the app's own analysis is the only
  ///    evidence there is. It is also what the dive detail page displays.
  /// 5. A dive with no profile is unclassifiable and must not be counted as
  ///    no-deco.
  ///
  /// [statsScoped] keeps to the dives statistics count ([DiveStatsScope]),
  /// as the deco card does. The `deco` search classifies every dive the
  /// diver logged, so its cache writer turns it off (#4461): dives excluded
  /// from statistics and drafts count then, a plan nobody has dived does
  /// not ([diveUndivedSql]).
  ///
  /// [onlyDiveIds] narrows the scan to those dives, for a rule run over an
  /// import's few dives that need not scan the whole logbook.
  Future<DecoSignalScan> scanRecordedDecoSignals({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    bool statsScoped = true,
    Set<String>? onlyDiveIds,
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final view = statsScoped ? null : _viewFilterOnly(filter, alias: 'd');
      final df = view == null
          ? _diveFilter(filter, alias: 'd')
          : (
              clause: ' AND NOT ${diveUndivedSql('d')}${view.clause}',
              params: view.params,
            );
      // One bind for any number of ids, so no variable limit applies.
      final idFilter = onlyDiveIds == null
          ? ''
          : 'AND d.id IN (SELECT value FROM json_each(?))';
      final params = [
        ?diverId,
        ...df.params,
        if (onlyDiveIds != null) jsonEncode(onlyDiveIds.toList()),
      ];

      final results = await _db.customSelect('''
        WITH scoped AS (
          SELECT d.id AS dive_id
          FROM dives d
          WHERE 1=1 $diverFilter ${df.clause} $idFilter
        ),
        signals AS (
          SELECT
            s.dive_id AS dive_id,
            MAX(CASE WHEN ps.id IS NOT NULL THEN 1 ELSE 0 END) AS has_profile,
            MAX(CASE WHEN ps.has_deco_type = 1 THEN 1 ELSE 0 END)
              AS has_deco_type,
            MAX(CASE WHEN ps.has_deco_stop = 1 THEN 1 ELSE 0 END) AS deco_stop,
            MAX(CASE WHEN ps.has_positive_ceiling = 1 THEN 1 ELSE 0 END)
              AS positive_ceiling
          FROM scoped s
          LEFT JOIN dive_profile_series ps ON ps.dive_id = s.dive_id
          GROUP BY s.dive_id
        ),
        stop_events AS (
          SELECT DISTINCT e.dive_id AS dive_id
          FROM dive_profile_events e
          JOIN scoped s ON s.dive_id = e.dive_id
          WHERE e.event_type = 'decoStopStart'
        ),
        classified AS (
          SELECT
            sig.dive_id AS dive_id,
            CASE
              WHEN d.recording_validity = 'nonExposure' THEN 'non_exposure'
              WHEN sig.deco_stop = 1 OR ev.dive_id IS NOT NULL THEN 'deco'
              WHEN sig.has_deco_type = 1 THEN 'no_deco'
              WHEN sig.positive_ceiling = 1 THEN 'deco'
              WHEN sig.has_profile = 1 THEN 'compute'
              ELSE 'no_profile'
            END AS classification
          FROM signals sig
          LEFT JOIN stop_events ev ON ev.dive_id = sig.dive_id
          JOIN dives d ON d.id = sig.dive_id
        )
        SELECT
          c.dive_id AS dive_id,
          c.classification AS classification,
          CASE WHEN c.classification = 'compute' THEN
            ${diveSourceStampSql('d')} + ${diveAnalysisInputsStampSql('d')} +
            ${diveProfileEventsStampSql('d')} +
            ${earlierDivesRevisionSql('d')}
          END AS revision
        FROM classified c
        JOIN dives d ON d.id = c.dive_id
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      final recordedDeco = <String>{};
      final recordedNoDeco = <String>{};
      final needsCompute = <String, int>{};
      final noProfile = <String>{};
      for (final row in results) {
        final id = row.read<String>('dive_id');
        switch (row.read<String>('classification')) {
          case 'deco':
            recordedDeco.add(id);
          case 'no_deco':
            recordedNoDeco.add(id);
          case 'compute':
            // Non-null read on purpose. `dives.updated_at` is a non-nullable
            // column and the query inner-joins dives, so a null revision means
            // the schema or the query drifted. Defaulting to 0 would silently
            // collapse every dive onto one fingerprint component and stop
            // edits invalidating the computed classification cache, so fail
            // loudly instead.
            needsCompute[id] = row.read<int>('revision');
          case 'non_exposure':
            // Keep the id in the scanned set so an old cached verdict is
            // removed, without ever classifying a synthetic recording as
            // either deco or no-deco.
            noProfile.add(id);
          default:
            noProfile.add(id);
        }
      }
      return (
        recordedDeco: recordedDeco,
        recordedNoDeco: recordedNoDeco,
        needsCompute: needsCompute,
        noProfile: noProfile,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to scan recorded deco signals',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Deco obligation counts from recorded data alone.
  ///
  /// Dives needing the computed fallback are reported as unknown here. The
  /// statistics provider composes this with the computed classification
  /// cache; this method is the recorded-only view, used by tests and by any
  /// caller that must not trigger analysis work.
  Future<({int decoCount, int noDecoCount, int unknownCount})>
  getDecoObligationStats({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    final scan = await scanRecordedDecoSignals(
      diverId: diverId,
      filter: filter,
    );
    return (
      decoCount: scan.recordedDeco.length,
      noDecoCount: scan.recordedNoDeco.length,
      unknownCount: scan.needsCompute.length + scan.noProfile.length,
    );
  }

  /// Aggregates of one diver's history at a site, matched by exact
  /// case-insensitive name (itinerary days have no site FK, so planned-day
  /// context pills resolve the site by its port name).
  Future<({int diveCount, double? avgWaterTemp, double? avgMaxDepth})>
  getSiteHistoryByName(String siteName, {required String diverId}) async {
    final row = await _db
        .customSelect(
          '''
      SELECT COUNT(d.id) AS dive_count,
             AVG(d.water_temp) AS avg_water_temp,
             AVG(d.max_depth) AS avg_max_depth
      FROM dives d
      JOIN dive_sites ds ON d.site_id = ds.id
      WHERE unicode_lower(ds.name) = unicode_lower(?) AND d.diver_id = ?
            ${DiveStatsScope.and(alias: 'd')}
    ''',
          variables: [
            Variable.withString(siteName),
            Variable.withString(diverId),
          ],
        )
        .getSingle();

    return (
      diveCount: row.read<int>('dive_count'),
      avgWaterTemp: row.read<double?>('avg_water_temp'),
      avgMaxDepth: row.read<double?>('avg_max_depth'),
    );
  }

  /// Counts the dives the diver has explicitly excluded from statistics, for
  /// the Overview footnote.
  ///
  /// Deliberately counts logged dives with `excluded_from_stats`, not
  /// everything outside the [DiveStatsScope]: this footnote exists to explain
  /// the diver's own choice back to them. A planned dive has not happened, so
  /// counting one, flagged or not, would make the number confusing rather than
  /// clarifying.
  // stats-scope-exempt: counts the excluded, by definition
  Future<int> countExcludedDives({String? diverId}) async {
    final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM dives '
          'WHERE excluded_from_stats = 1 AND is_planned = 0 $diverFilter',
          variables: diverId != null
              ? [Variable<String>(diverId)]
              : const <Variable<Object>>[],
          readsFrom: {_db.dives},
        )
        .getSingle();
    return row.read<int>('c');
  }

  /// Counts the diver's logged dives and how many of them statistics include,
  /// ignoring any view filter.
  ///
  /// Both come from one row so they agree on what a logged dive is: a planned
  /// dive has not happened, so it is in neither, excluded or not.
  Future<LogbookDiveCounts> countLogbookDives({String? diverId}) async {
    final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS logged, '
          'COUNT(*) FILTER (WHERE ${DiveStatsScope.predicate()}) AS counted '
          'FROM dives d WHERE NOT ${diveUnfilledSql('d')} $diverFilter',
          variables: diverId != null
              ? [Variable<String>(diverId)]
              : const <Variable<Object>>[],
          readsFrom: {_db.dives},
        )
        .getSingle();
    return LogbookDiveCounts(
      logged: row.read<int>('logged'),
      counted: row.read<int>('counted'),
    );
  }

  // ============================================================================
  // Helpers
  // ============================================================================
}

/// Aggregates for one calendar year (dashboard year-in-review card).
class YearStats {
  final int diveCount;
  final int totalSeconds;
  final double? maxDepth;

  /// Mean of the year's maximum depths, for the Home average depth tile.
  final double? avgMaxDepth;

  const YearStats({
    required this.diveCount,
    required this.totalSeconds,
    this.maxDepth,
    this.avgMaxDepth,
  });
}
