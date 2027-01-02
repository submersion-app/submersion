import 'package:clock/clock.dart';
import 'package:collection/collection.dart' show ListEquality;
import 'package:drift/drift.dart';
import 'package:meta/meta.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/services/database_repair/repair_debt.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/dive_log/data/repositories/cylinder_numbers_query.dart';
import 'package:submersion/features/dive_log/data/repositories/depth_bucket_sql.dart';
import 'package:submersion/features/dive_log/data/repositories/fill_card_links.dart';
import 'package:submersion/features/dive_log/data/repositories/trip_cylinder_links.dart';
import 'package:submersion/features/dive_log/data/sql/dive_gas_class_sql.dart';
import 'package:submersion/core/constants/dive_search.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/profile/tank_pressure_glitches.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/performance/perf_timer.dart';
import 'package:submersion/core/database/changed_columns.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_source_stamp.dart';
import 'package:submersion/core/database/dive_stats_scope.dart';
import 'package:submersion/core/database/existing_row_ids.dart';
import 'package:submersion/core/util/gps_fix.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/courses/data/dive_course_links.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/core/utils/stream_value_changes.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_list_snapshot.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_picker_rows.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_times_sql.dart';
import 'package:submersion/features/dive_log/data/sql/analysis_inputs_stamp_sql.dart';
import 'package:submersion/features/dive_log/data/sql/gas_use_sql.dart';
import 'package:submersion/features/dive_log/data/repositories/latest_ended_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_site_snap.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/data/services/hose_row_values.dart';
import 'package:submersion/features/dive_log/data/services/user_event_preservation.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_reduction.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_row_decoder.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_sparkline_summaries.dart';
import 'package:submersion/features/dive_log/data/repositories/source_profile_grouping.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_source_links.dart';
import 'package:submersion/features/dive_log/data/services/data_source_segments.dart';
import 'package:submersion/features/dive_log/data/services/data_source_strand.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_snapshot.dart';
import 'package:submersion/features/dive_log/data/services/primary_switch_keeper.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/data/services/source_summary_carry.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample_point.dart';
import 'package:submersion/features/dive_log/domain/codecs/tank_pressure_series_codec.dart'
    show TankPressureSample;
import 'package:submersion/features/dive_log/domain/bulk_edit/tank_slot_roles.dart';
import 'package:submersion/features/dive_log/domain/entities/bulk_edit_request.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/computer_tissue_snapshot.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_text_suggestion_field.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/tank_extra_regulators.dart';
import 'package:submersion/features/dive_log/domain/entities/tank_shared_computers.dart';
import 'package:submersion/features/dive_log/domain/weather_conditions.dart';
import 'package:submersion/features/dive_log/domain/entities/weight_label.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_source_export.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_picker_row.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_scrubber_entry.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_start.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_times.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/dive_weight.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_import/data/services/imported_file_reclaimer.dart';
import 'package:submersion/features/dive_import/domain/models/dive_match_record.dart';
import 'package:submersion/features/dive_sites/data/mappers/dive_site_row_mapper.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_series.dart'
    show ProfileSeries;
import 'package:submersion/features/dive_log/domain/entities/profile_series_revision.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';
import 'package:submersion/features/dive_log/domain/services/profile_water_temperature.dart';
import 'package:submersion/features/dive_log/domain/services/dive_surface_breathing.dart';
import 'package:submersion/features/dive_log/domain/services/gas_use_window.dart';
import 'package:submersion/features/dive_log/domain/services/profile_depth_summary.dart';
import 'package:submersion/features/dive_log/domain/services/profile_series_merge.dart';
import 'package:submersion/features/dive_log/domain/services/profile_series_owner.dart';
import 'package:submersion/features/dive_log/domain/services/source_bottom_time.dart';
import 'package:submersion/features/dive_log/domain/services/source_runtime.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/dive_log/query/dive_filter_query.dart';
import 'package:submersion/features/dive_log/query/dive_query_entity.dart';
import 'package:submersion/features/insights/data/dive_filter_sql.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart'
    as domain;
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart'
    as domain;
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/nav_track/data/repositories/nav_track_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/equipment/domain/entities/gear_history_rewrite.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/equipment/domain/entities/set_history_rewrite.dart';
import 'package:submersion/features/equipment/domain/services/components_index.dart';
import 'package:submersion/features/equipment/domain/services/gear_expander.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/services/dive_media_clock.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_dive_links.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_custom_field.dart'
    as domain;
import 'package:submersion/features/dive_log/data/repositories/dive_custom_field_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/safety_findings_repository.dart';
import 'package:submersion/features/query/app_query_registry.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart' as domain;
import 'package:submersion/features/tags/data/repositories/tag_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_date_stretch.dart';
import 'package:submersion/features/trips/data/repositories/trip_row_mapper.dart'
    show storedTripDay, tripVisibilityPresetFrom;
import 'package:submersion/features/trips/domain/entities/trip.dart' as domain;
import 'package:submersion/features/buddies/domain/entities/buddy.dart'
    as domain;
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/dive_roles/data/repositories/dive_role_link_repository.dart';
import 'package:submersion/features/dive_roles/domain/services/dive_role_set.dart';
import 'package:submersion/features/equipment/data/kit_status_sql.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_observation_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/gear_template_dive_queries.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_visibility_queries.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_gas_class.dart';

part 'dive_repository_gear_preview.dart';
part 'dive_repository_conditions.dart';
part 'dive_repository_gear_sets.dart';
part 'dive_repository_surface_intervals.dart';

/// The site and entry time a weather fetch was made for: a write of its
/// result checks the dive is still there (#5427).
typedef WeatherFetchedFor = ({String? siteId, DateTime entryTime});

/// The weather columns a replace overwrites, as the dive held them when the
/// fetch started, in their stored form. A replace writes nothing once any of
/// them changed, so a weather edit saved while the fetch was in flight is
/// kept (#5427).
typedef ReplacedWeather = ({
  double? windSpeed,
  String? windDirection,
  String? cloudCover,
  String? precipitation,
  double? humidity,
  int? weatherCode,
  String? weatherConditions,
});

/// The weather of [dive] a replace would overwrite, for
/// [DiveRepository.replaceDiveConditions].
ReplacedWeather replacedWeatherOf(domain.Dive dive) => (
  windSpeed: dive.windSpeed,
  windDirection: dive.windDirection?.name,
  cloudCover: dive.cloudCover?.name,
  precipitation: dive.precipitation?.name,
  humidity: dive.humidity,
  weatherCode: dive.weatherCode,
  weatherConditions: encodeWeatherConditions(dive.weatherConditions),
);

/// A logged dive a conditions fetch has a location for. From
/// [DiveRepository.getDivesNeedingConditions] it also has at least one empty
/// weather column; from [DiveRepository.getConditionsCandidates] with
/// `missingOnly: false` its weather may already be complete.
///
/// [latitude] and [longitude] are the site's coordinates when it has them,
/// otherwise the dive's own entry GPS fix, otherwise its exit fix (#4329).
///
/// [dateTime] is the dive's wall clock (entry time when recorded, otherwise the
/// dive date), used to pick the hour to sample from the archive response.
///
/// [siteId] is the dive's site when the candidate was read, so a write of the
/// fetched weather can tell a dive that moved since.
typedef ConditionsCandidate = ({
  String id,
  String? siteId,
  DateTime dateTime,
  double latitude,
  double longitude,
});

/// `dives.weather_fetched_at` holds Unix seconds, where most columns here hold
/// milliseconds (issue #4119), so every read and write goes through this pair.
/// Public so an agent's dive writes stamp the column the same way.
int? weatherStamp(DateTime? fetchedAt) =>
    fetchedAt == null ? null : fetchedAt.millisecondsSinceEpoch ~/ 1000;

DateTime? _weatherStampTime(int? stamp) =>
    stamp == null ? null : DateTime.fromMillisecondsSinceEpoch(stamp * 1000);

class DiveRepository {
  /// The media dependencies drive the dive-deletion cascade
  /// (orphan-prevention spec 4.2); injectable for tests, self-constructed
  /// otherwise so every existing zero-arg construction site cascades too.
  ///
  /// A factory rather than a generative constructor so the default
  /// [MediaRepository] is built ONCE and shared with the coordinator: an
  /// initializer list cannot bind a local, so the obvious
  /// `mediaRepository ?? MediaRepository()` written twice would hand the
  /// cascade a different instance than the one this repository partitions
  /// with.
  factory DiveRepository({
    MediaRepository? mediaRepository,
    MediaDeletionCoordinator? mediaDeletionCoordinator,
    ImportedFileReclaimer? importedFileReclaimer,
  }) {
    final media = mediaRepository ?? MediaRepository();
    return DiveRepository._(
      media,
      mediaDeletionCoordinator ??
          MediaDeletionCoordinator(
            mediaRepository: media,
            queue: () => MediaTransferQueueRepository(),
            // No worker kick from the data layer (provider cycles):
            // queued intents drain on the next connectivity event, app
            // start, or any other kick; the Verify Library sweep is the
            // backstop.
          ),
      importedFileReclaimer ?? ImportedFileReclaimer(),
    );
  }

  DiveRepository._(
    this._mediaRepository,
    this._mediaDeletionCoordinator,
    this._importedFileReclaimer,
  );

  final MediaRepository _mediaRepository;
  final MediaDeletionCoordinator _mediaDeletionCoordinator;
  final ImportedFileReclaimer _importedFileReclaimer;
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();

  /// A dive's training courses (issue #2515).
  DiveCourseLinks get _courseLinks => DiveCourseLinks(_db, _syncRepository);
  final ProfileSeriesRepository _profileSeries = ProfileSeriesRepository();
  final TankPressureSeriesRepository _tankSeries =
      TankPressureSeriesRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(DiveRepository);
  final TagRepository _tagRepository = TagRepository();
  final BuddyRepository _buddyRepository = BuddyRepository();
  final DiveRoleLinkRepository _roleLinks = DiveRoleLinkRepository();
  final EquipmentObservationRepository _observationRepository =
      EquipmentObservationRepository();
  late final DiveCustomFieldRepository _customFieldRepository =
      DiveCustomFieldRepository(_db);
  final NavTrackRepository _navTrackRepository = NavTrackRepository();

  // ============================================================================
  // CRUD Operations
  // ============================================================================

  /// Trailing-debounce window applied to the table-change tick streams
  /// ([watchDivesChanges] and [watchDiveDetailChanges]).
  ///
  /// A sync applies remote changes as many per-changeset transactions, each
  /// committing separately and firing its own Drift table-update tick (see
  /// `ChangesetReader.pull`). Un-coalesced, every tick re-invalidates every
  /// provider listening for a change -- the list, stats, dashboard, sites,
  /// trips, buddies, and (most expensively) the per-dive detail providers that
  /// re-run the Buhlmann analysis in [profileAnalysisProvider]. That is 20-30s
  /// of UI stutter and, while `dive_profile_series` rows are mid-rewrite,
  /// transiently blanks the deco/tissue/O2 cards. Debouncing collapses a write burst into a
  /// single tick that fires only once writes go quiet, so listeners refresh once
  /// on the SETTLED DB state instead of once per intermediate commit.
  static const changeTickDebounce = Duration(milliseconds: 300);

  /// Emits whenever the `dives` table changes so the list, stats, dashboard and
  /// other cross-feature providers can refresh after a sync or any other write.
  /// [changeTickDebounce]-debounced so a multi-changeset sync coalesces into a
  /// single refresh instead of re-querying on every intermediate commit.
  Stream<void> watchDivesChanges() => _db
      .tableUpdates(TableUpdateQuery.onTable(_db.dives))
      .debounce(changeTickDebounce);

  /// Change-tick for what [getNoFlyDiveInputs] reads: a dive, a dive site,
  /// whose position says what zone the dive's times are in, and the profile
  /// that says whether it was a deco dive. A sync pull writes the profile
  /// after the dive, and without its tick the shorter wait would stay.
  Stream<void> watchNoFlyInputChanges() => watchTables(const {
    'dives',
    'dive_sites',
    'dive_profile_series',
    'dive_profile_events',
  });

  /// Change-tick for the dive LIST: fires when a table the list renders from
  /// is written.
  ///
  /// A [DiveSummary] is assembled from THREE queries, not one, which is what
  /// makes this set larger than it first looks: the paginated summary SELECT,
  /// a batched tag fetch (`getTagsForDives`, joining `tags` and `dive_tags`),
  /// and a batched dive-type fetch (`_diveTypesForDives`, over
  /// `dive_dive_types`). Every one of those feeds a visible part of the row,
  /// so every one belongs here.
  ///
  /// Broader than [watchDivesChanges], which watches only `dives`. The
  /// paginated summary query LEFT JOINs `dive_sites` and `trips` to render the
  /// site line and the trip group header (#1193), and carries a correlated
  /// count over `dive_safety_findings` for the row's finding badge. All of
  /// these change what the list displays without touching `dives` at all, so
  /// on the dives-only tick a trip rename, a site rename, a synced safety
  /// review or a tag rename stayed on screen stale until some unrelated dive
  /// write shook the list.
  ///
  /// Deliberately NOT [watchDiveDetailChanges]: that also watches tank
  /// pressures, gas switches, equipment and media, none of which the list
  /// reads, and every one of which would reload the whole list for nothing.
  ///
  /// One known gap, taken on purpose. `dive_profile_events` appears in the
  /// query's `readsFrom` because the decompression filter joins it (see
  /// [decoSignalCondition]), so with that filter active an event write can
  /// change which dives match. It is left out because a profile import writes
  /// many event rows and would otherwise reload the whole list behind them, to
  /// correct a filter most sessions never switch on. This is no worse than the
  /// dives-only tick it replaces. The series and source tables are in the
  /// tick: a row's Runtime reads them ([measuredRuntimeTickTables]), and a
  /// series is one packed row per recording, not one per sample.
  Stream<void> watchDiveListChanges() => _db
      .tableUpdates(TableUpdateQuery.allOf(_diveListTables))
      .debounce(changeTickDebounce);

  /// The tables a hydrated dive reads beyond its own row, by SQL name: what
  /// [_mapRowsWithPreloadedData] embeds. See [watchDiveHydrationWrites].
  static const Set<String> diveHydrationTables = {
    'dive_tanks',
    // A dive's total weight adds its rows to its gear lead (#4442).
    'dive_weights',
    'dive_sites',
    'dive_centers',
    'trips',
    'dive_equipment',
    'equipment',
    'equipment_attributes',
    'tags',
    'dive_tags',
    'dive_dive_types',
    'dive_courses',
    'courses',
    'dive_diver_roles',
    'dive_roles',
    'dive_buddy_roles',
    'dive_custom_fields',
    'dive_buddies',
    'buddies',
    // The profile span of a dive only its samples can measure.
    ...measuredRuntimeTickTables,
    // The stored gas-use window SAC and RMV divide by (#2930).
    ...gasUseTables,
  };

  /// Fires on a write to any of [diveHydrationTables], so a holder of hydrated
  /// dives can tell a dive may be stale though its own row is not: a synced
  /// tank never restamps the parent (#1769), and a site rename reaches every
  /// dive at the site.
  ///
  /// Not debounced, unlike the change ticks: it must have fired by the time
  /// the dives tick for the same burst of writes does. A delete of a dive
  /// fires it too, as does a raw `customUpdate` of `dives`, which drift reads
  /// as possibly cascading into these tables. That costs a whole reload,
  /// never a stale dive.
  Stream<void> watchDiveHydrationWrites() => _db.tableUpdates(
    TableUpdateQuery.allOf([
      for (final t in tablesNamed(diveHydrationTables))
        TableUpdateQuery.onTable(t),
    ]),
  );

  /// What a dive's measured runtime reads beyond its own row, by SQL name: the
  /// profile span step of `measuredRuntimeSecondsSql`. A sync pull or a profile
  /// edit writes these without touching `dives`, so anything reporting a
  /// runtime ticks on them too (issue #3304).
  static const Set<String> measuredRuntimeTickTables = measuredRuntimeTables;

  /// Fires when a dive's measured runtime can change. Takes the place of
  /// [watchDivesChanges] for a provider that reports a runtime: one tick over
  /// the dive row and the [measuredRuntimeTickTables], so a write to both
  /// reloads it once.
  Stream<void> watchMeasuredRuntimeChanges() =>
      watchTables({'dives', ...measuredRuntimeTickTables});

  /// The tables [getStatistics] and [getRecords] read, by SQL name, before
  /// any filter joins: the dives themselves, the `dive_sites` JOIN that names
  /// Most Visited Sites and each record's site, and what a measured runtime
  /// reads. A provider built on either query ticks on all of these plus the
  /// filter's own tables, so a site rename (a `dive_sites`-only write)
  /// refreshes the names it shows.
  static const Set<String> statisticsTickTables = {
    'dives',
    'dive_sites',
    ...measuredRuntimeTickTables,
  };

  /// The tables [getRecords] reads before any filter joins: the
  /// [statisticsTickTables] plus `dive_derived_metrics`, whose in-water
  /// temperature ranks the Warmest dive (issue #5579), so the record follows
  /// the sweep that fills it in.
  static const Set<String> recordsTickTables = {
    ...statisticsTickTables,
    'dive_derived_metrics',
  };

  /// The tables a dive comparison reads, by SQL name: the dive and its site
  /// for the label, the series and source rows for the profile. Narrower than
  /// the detail tick, so viewing a photo elsewhere does not reload the
  /// compared profiles.
  static const Set<String> comparisonTickTables = {
    'dives',
    'dive_sites',
    'dive_profile_series',
    'dive_data_sources',
  };

  /// The tables the dive list renders from, by SQL name: the summary row,
  /// its site and trip joins, the safety badge, and the row chips (tag
  /// membership and names, the dive-type junction; type NAMES resolve
  /// through their own provider). One list, read by [watchDiveListChanges]
  /// and by the paginator to know which filter tables are EXTRA.
  static const Set<String> diveListTickTables = {
    'dives',
    'dive_sites',
    'trips',
    'dive_safety_findings',
    // The badge counts findings only while a review marker exists, and a
    // recompute that reaches the same findings writes only the marker.
    'dive_safety_reviews',
    'dive_tags',
    'tags',
    'dive_dive_types',
    // The row's Runtime.
    ...measuredRuntimeTickTables,
    // The row's SAC and RMV read the stored gas-use window (#2930), which the
    // derived metrics sweep writes after the dive itself.
    ...gasUseTables,
  };

  List<TableUpdateQuery> get _diveListTables => [
    for (final t in tablesNamed(diveListTickTables))
      TableUpdateQuery.onTable(t),
  ];

  /// [watchDiveListChanges] plus the tables the buddy filters read
  /// ([DiveFilterState.readsBuddyLinks]), for a list filtered by buddy.
  /// See [_buddyLinkTables].
  Stream<void> watchDiveListChangesWithBuddyLinks() => _db
      .tableUpdates(
        TableUpdateQuery.allOf([..._diveListTables, ..._buddyLinkTables]),
      )
      .debounce(changeTickDebounce);

  /// [watchDivesChanges] plus the tables the buddy filters read, for a
  /// dives-tick consumer filtered by buddy. See [_buddyLinkTables].
  Stream<void> watchDivesChangesWithBuddyLinks() => _db
      .tableUpdates(
        TableUpdateQuery.allOf([
          TableUpdateQuery.onTable(_db.dives),
          ..._buddyLinkTables,
        ]),
      )
      .debounce(changeTickDebounce);

  /// The `dive_buddies` junction and `buddies`, whose name the buddy-name
  /// filter matches. A sync pull of a buddy link writes only `dive_buddies`
  /// (the parent dive is never restamped, #1769), and a merge or rename
  /// writes no `dives` row either, so no plain dive tick sees them (#1915).
  ///
  /// They join a consumer's own tick rather than forming a second one: the
  /// dive editor's link writers touch `dive_buddies` and then bump the dive
  /// row outside a transaction, and two separately debounced ticks would
  /// reload the list once for each write.
  List<TableUpdateQuery> get _buddyLinkTables => [
    TableUpdateQuery.onTable(_db.diveBuddies),
    TableUpdateQuery.onTable(_db.buddies),
    // The role junctions (#1221): a non-primary role change, or a synced
    // role row, writes only these.
    TableUpdateQuery.onTable(_db.diveDiverRoles),
    TableUpdateQuery.onTable(_db.diveBuddyRoles),
  ];

  /// Aggregate change-tick for the dive DETAIL page: fires when ANY table that
  /// feeds a dive's detail view is written -- including a sync applying remote
  /// changes directly to the DB (which bypasses the notifier paths that
  /// invalidate per-dive providers on local edits). Every per-dive detail
  /// provider subscribes to this (via [diveRepositoryProvider], the shared
  /// cross-feature tick source) and self-invalidates, so the whole detail page
  /// refreshes after a sync the same way the dive list already does.
  ///
  /// Ticks are [changeTickDebounce]-debounced so a multi-changeset sync
  /// refreshes the detail page once on the settled state instead of flickering
  /// and re-running the Buhlmann analysis on every intermediate commit.
  ///
  /// Broader than [watchDivesChanges] because a single `Dive` entity hydrates
  /// tanks, tank pressures, profile, and equipment (see [_mapRowToDive]) and the
  /// detail page also renders gas switches, data sources, buddies, marine-life
  /// sightings, media, and tide records. Watches BOTH the link tables and the
  /// base-entity tables they join against (dive_tags + tags, dive_buddies +
  /// buddies, sightings + species, dive_equipment + equipment, dive_data_sources
  /// + dive_computers, plus dive_sites/dive_centers/trips/courses) so a synced
  /// edit to a tag/buddy/species/equipment/site/center/trip/computer NAME also
  /// refreshes the rendered detail, not just changes to the link rows.
  ///
  /// Also watches the two post-dive safety-review tables (dive_safety_reviews +
  /// dive_safety_findings). They carry no HLC of their own, so a sync imports
  /// them with a raw insertOnConflictUpdate straight into the tables; the one-
  /// shot safetyReviewProvider self-invalidates on this stream so a freshly
  /// synced (or batch-analyzed) review becomes visible without an app restart.
  ///
  /// Also watches `dive_sensor_summaries`, which the condition sweep fills
  /// outside any notifier.
  ///
  /// Also watches `equipment_attributes`: each gear item is hydrated with its
  /// attributes, and its colour tints the diver figure in the equipment card
  /// (issue #2326). A synced colour edit writes only this table.
  ///
  /// Also watches `dive_weights`: the Weights card and the buoyancy model add
  /// the rows to the lead carried as gear (issue #4442), and a synced row
  /// never restamps its dive (#1769).
  Stream<void> watchDiveDetailChanges() => _db
      .tableUpdates(
        TableUpdateQuery.allOf([
          TableUpdateQuery.onTable(_db.dives),
          TableUpdateQuery.onTable(_db.diveProfileSeries),
          TableUpdateQuery.onTable(_db.diveTanks),
          TableUpdateQuery.onTable(_db.tankPressureSeries),
          TableUpdateQuery.onTable(_db.diveEquipment),
          TableUpdateQuery.onTable(_db.equipment),
          TableUpdateQuery.onTable(_db.equipmentAttributes),
          TableUpdateQuery.onTable(_db.diveWeights),
          TableUpdateQuery.onTable(_db.gasSwitches),
          TableUpdateQuery.onTable(_db.diveDataSources),
          TableUpdateQuery.onTable(_db.diveComputers),
          TableUpdateQuery.onTable(_db.diveTags),
          TableUpdateQuery.onTable(_db.tags),
          TableUpdateQuery.onTable(_db.diveSites),
          TableUpdateQuery.onTable(_db.diveCenters),
          TableUpdateQuery.onTable(_db.trips),
          TableUpdateQuery.onTable(_db.courses),
          TableUpdateQuery.onTable(_db.diveCourses),
          TableUpdateQuery.onTable(_db.diveBuddies),
          TableUpdateQuery.onTable(_db.buddies),
          // Role sets (#1221): a non-primary role writes only these.
          TableUpdateQuery.onTable(_db.diveDiverRoles),
          TableUpdateQuery.onTable(_db.diveBuddyRoles),
          TableUpdateQuery.onTable(_db.sightings),
          TableUpdateQuery.onTable(_db.species),
          TableUpdateQuery.onTable(_db.media),
          TableUpdateQuery.onTable(_db.tideRecords),
          TableUpdateQuery.onTable(_db.diveSafetyReviews),
          TableUpdateQuery.onTable(_db.diveSafetyFindings),
          // The sensor summary cache (condition phase 2): written by the
          // sweep and the scheduler outside any notifier, read by the
          // chart host through diveSensorSummaryProvider.
          TableUpdateQuery.onTable(_db.diveSensorSummaries),
        ]),
      )
      .debounce(changeTickDebounce);

  /// Change tick for the Buhlmann analysis chain and its input providers:
  /// exactly the tables the pipeline reads, nothing else.
  ///
  /// The analysis providers used to subscribe to [watchDiveDetailChanges],
  /// which includes `media`. Viewing a photo writes media rows (orphan
  /// reconciliation, enrichment backfill), so every cached analysis in the
  /// app was discarded and recomputed on the UI isolate -- the recursive
  /// residual-CNS/tissue lookback across a whole trip included. That
  /// recompute wave is the "20-30s of UI stutter" [changeTickDebounce]
  /// documents, and it fired for writes the analysis never reads.
  ///
  /// Table set = the reads of [getDiveForAnalysis] (dives,
  /// dive_profile_series, dive_tanks, plus dive_data_sources/dive_computers
  /// for primary-source resolution in [getMergedProfile]), the pipeline's
  /// direct queries (gas_switches, tank_pressure_series), and
  /// dive_profile_events, which the detail tick never covered at all,
  /// leaving `diveComputerEventsProvider` blind to writes of its own table.
  ///
  /// `dives` also covers FK cascades: SQLite performs a cascade delete of
  /// child rows without Drift seeing a write on the child tables, so the
  /// parent tick is what keeps child readers from going stale.
  Stream<void> watchAnalysisInputChanges() => _db
      .tableUpdates(
        TableUpdateQuery.allOf([
          TableUpdateQuery.onTable(_db.dives),
          TableUpdateQuery.onTable(_db.diveProfileSeries),
          TableUpdateQuery.onTable(_db.diveTanks),
          TableUpdateQuery.onTable(_db.tankPressureSeries),
          TableUpdateQuery.onTable(_db.gasSwitches),
          TableUpdateQuery.onTable(_db.diveDataSources),
          TableUpdateQuery.onTable(_db.diveComputers),
          TableUpdateQuery.onTable(_db.diveProfileEvents),
        ]),
      )
      .debounce(changeTickDebounce);

  /// Emits when the water type or altitude of [diveId]'s site changes, the
  /// values the dive reads through for its deco environment when it has none
  /// of its own (issues #3196, #5040). Deliberately not part of
  /// [watchAnalysisInputChanges]: that tick fans out to every analysis input
  /// provider, and `dive_sites` is written in bulk (a sync, the altitude
  /// backfill after site matching). This query re-reads the two values on
  /// such a write and emits only when one changed.
  ///
  /// Built on table updates, not a query stream, which would emit on
  /// subscribe (see test/architecture/query_stream_tick_test.dart). A change
  /// of the dive's own site link already ticks through `dives`.
  Stream<void> watchSiteAnalysisValueChanges(String diveId) => whenValueChanges(
    _db
        .tableUpdates(TableUpdateQuery.onTable(_db.diveSites))
        .debounce(changeTickDebounce),
    () => _siteAnalysisValuesOf(diveId),
  );

  // stats-scope-exempt: reads one dive's site values for its analysis
  Future<({String? waterType, double? altitude})> _siteAnalysisValuesOf(
    String diveId,
  ) async {
    final row = await _db
        .customSelect(
          'SELECT s.water_type AS water_type, s.altitude AS altitude '
          'FROM dives d JOIN dive_sites s ON s.id = d.site_id WHERE d.id = ?',
          variables: [Variable.withString(diveId)],
          readsFrom: {_db.dives, _db.diveSites},
        )
        .getSingleOrNull();
    return (
      waterType: row?.readNullable<String>('water_type'),
      altitude: row?.readNullable<double>('altitude'),
    );
  }

  /// Get all dives, ordered by date (newest first)
  /// This method is optimized to avoid N+1 queries by batch loading related data
  /// Optionally filter by [diverId] for multi-diver support
  Future<List<domain.Dive>> getAllDives({String? diverId}) async {
    try {
      return await PerfTimer.measure('getAllDives', () async {
        final query = _db.select(_db.dives)
          ..orderBy([
            // Order by entry time (preferred), falling back to dive date time
            (t) => OrderingTerm.desc(coalesce([t.entryTime, t.diveDateTime])),
            // Use dive number as secondary sort for dives with same timestamp
            (t) => OrderingTerm.desc(t.diveNumber),
          ]);

        if (diverId != null) {
          query.where((t) => t.diverId.equals(diverId));
        }

        return _mapRowsWithPreloadedData(await query.get());
      });
    } catch (e, stackTrace) {
      _log.error('Failed to get all dives', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// The list [getAllDives] loads, at the cost of what changed since
  /// [previous]: every row is digested in SQL, and only rows whose digest moved
  /// are read and hydrated. Returns [previous] itself when nothing did.
  ///
  /// The digest covers the whole row rather than `updated_at`, which a trip
  /// assignment, a reparse and the dive-type mirror all leave alone. A change
  /// outside the row is the caller's to notice, through
  /// [watchDiveHydrationWrites], by passing no [previous].
  Future<DiveListSnapshot> getDiveListSnapshot({
    String? diverId,
    DiveListSnapshot? previous,
  }) async {
    try {
      return await PerfTimer.measure('getDiveListSnapshot', () async {
        final rows = await _diveRowDigests(diverId);
        if (previous != null && previous.isCurrentFor(rows)) return previous;
        final base = previous ?? const DiveListSnapshot.empty();
        return base.advancedTo(
          rows,
          hydrated: await _hydratedDives(base.staleIdsFor(rows)),
        );
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive list snapshot',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// `row_digest` over every column of `dives`, grouped so that a table wider
  /// than SQLite's per-function argument limit still digests whole.
  late final String _diveRowDigestSql = () {
    final columns = [for (final c in _db.dives.$columns) '"${c.$name}"'];
    final groups = [
      for (final chunk in seriesIdChunks(columns, size: 100))
        '$kRowDigestFunction(${chunk.join(', ')})',
    ];
    return groups.length == 1
        ? groups.single
        : '$kRowDigestFunction(${groups.join(', ')})';
  }();

  /// Each dive's id and row digest, in [getAllDives] order.
  // stats-scope-exempt: change detection for the displayed list
  Future<List<DiveRowDigest>> _diveRowDigests(String? diverId) async {
    final rows = await _db
        .customSelect(
          'SELECT id, $_diveRowDigestSql AS digest FROM dives '
          '${diverId != null ? 'WHERE diver_id = ? ' : ''}'
          'ORDER BY COALESCE(entry_time, dive_date_time) DESC, '
          'dive_number DESC',
          variables: [if (diverId != null) Variable.withString(diverId)],
          readsFrom: {_db.dives},
        )
        .get();
    return [
      for (final row in rows)
        (id: row.read<String>('id'), digest: row.read<int>('digest')),
    ];
  }

  /// The dives [ids] name, hydrated as [getAllDives] hydrates them.
  Future<List<domain.Dive>> _hydratedDives(List<String> ids) async {
    final rows = <Dive>[];
    for (final chunk in seriesIdChunks(ids)) {
      rows.addAll(
        await (_db.select(_db.dives)..where((t) => t.id.isIn(chunk))).get(),
      );
    }
    return _mapRowsWithPreloadedData(rows);
  }

  /// [rows] as domain dives, each relation read in one statement rather than
  /// the one per dive [_mapRowToDive] costs.
  ///
  /// No sample is read, so `profile` stays empty and what [_mapRowToDive]
  /// derives from samples stays missing, apart from `profileSpan`, which keeps
  /// [domain.Dive.measuredRuntime] the same on both.
  ///
  /// Weights are always read: [domain.Dive.recordedWeightKg] adds them to the
  /// lead carried as gear, which is hydrated here too, so a dive without its
  /// rows would report the gear's share alone as its total weight (#4442).
  Future<List<domain.Dive>> _mapRowsWithPreloadedData(List<Dive> rows) async {
    if (rows.isEmpty) return [];

    final diveIds = rows.map((r) => r.id).toList();
    final weightsByDive = await _weightsForDives(diveIds);

    // Load all tanks for these dives in one query
    final allTanks =
        await (_db.select(_db.diveTanks)
              ..where((t) => t.diveId.isIn(diveIds))
              ..orderBy([(t) => OrderingTerm.asc(t.tankOrder)]))
            .get();
    final tanksByDive = <String, List<DiveTank>>{};
    for (final tank in allTanks) {
      tanksByDive.putIfAbsent(tank.diveId, () => []).add(tank);
    }

    // Load all sites for these dives in one query
    final siteIds = rows
        .where((r) => r.siteId != null)
        .map((r) => r.siteId!)
        .toSet()
        .toList();
    final allSites = siteIds.isNotEmpty
        ? await (_db.select(
            _db.diveSites,
          )..where((t) => t.id.isIn(siteIds))).get()
        : <DiveSite>[];
    final sitesById = {for (final s in allSites) s.id: s};

    // Load all dive centers for these dives in one query
    final centerIds = rows
        .where((r) => r.diveCenterId != null)
        .map((r) => r.diveCenterId!)
        .toSet()
        .toList();
    final allCenters = centerIds.isNotEmpty
        ? await (_db.select(
            _db.diveCenters,
          )..where((t) => t.id.isIn(centerIds))).get()
        : <DiveCenter>[];
    final centersById = {for (final c in allCenters) c.id: c};

    // Load all trips for these dives in one query
    final tripIds = rows
        .where((r) => r.tripId != null)
        .map((r) => r.tripId!)
        .toSet()
        .toList();
    final allTrips = tripIds.isNotEmpty
        ? await (_db.select(_db.trips)..where((t) => t.id.isIn(tripIds))).get()
        : <Trip>[];
    final tripsById = {for (final t in allTrips) t.id: t};

    // Load all equipment for these dives in one query.
    //
    // The ORDER BY is a DETERMINISM guarantee, not a display order:
    // without it SQLite may emit join rows in whatever order its plan
    // produces, which is what made a dive's gear list look random (#1486,
    // #1576) and what let export output churn between devices. The
    // diver's chosen arrangement is applied in the presentation layer by
    // arrangeEquipment(); this only guarantees that two reads agree.
    // Sorting down to id keeps the order total.
    final allDiveEquipment =
        await (_db.select(_db.diveEquipment).join([
                innerJoin(
                  _db.equipment,
                  _db.equipment.id.equalsExp(_db.diveEquipment.equipmentId),
                ),
              ])
              ..where(_db.diveEquipment.diveId.isIn(diveIds))
              ..orderBy([
                OrderingTerm.asc(_db.equipment.type),
                OrderingTerm.asc(_db.equipment.name),
                OrderingTerm.asc(_db.equipment.id),
              ]))
            .get();
    final equipmentByDive = <String, List<EquipmentItem>>{};
    // Where each row came from (issue #1487), joined back onto the
    // attribute-hydrated items at the mapper call below.
    final provenanceByDive = <String, List<GearProvenance>>{};
    for (final joinRow in allDiveEquipment) {
      final link = joinRow.readTable(_db.diveEquipment);
      final diveId = link.diveId;
      final e = joinRow.readTable(_db.equipment);
      provenanceByDive
          .putIfAbsent(diveId, () => [])
          .add(
            GearProvenance(
              equipmentId: link.equipmentId,
              viaEquipmentId: link.viaEquipmentId,
              viaSetId: link.viaSetId,
            ),
          );
      equipmentByDive
          .putIfAbsent(diveId, () => [])
          .add(
            EquipmentItem(
              id: e.id,
              diverId: e.diverId,
              name: e.name,
              type: EquipmentType.values.firstWhere(
                (t) => t.name == e.type,
                orElse: () => EquipmentType.other,
              ),
              brand: e.brand,
              model: e.model,
              serialNumber: e.serialNumber,
              status: EquipmentStatus.values.firstWhere(
                (s) => s.name == e.status,
                orElse: () => EquipmentStatus.active,
              ),
              purchaseDate: e.purchaseDate != null
                  ? DateTime.fromMillisecondsSinceEpoch(e.purchaseDate!)
                  : null,
              purchasePrice: e.purchasePrice,
              purchaseCurrency: e.purchaseCurrency,
              lastServiceDate: e.lastServiceDate != null
                  ? DateTime.fromMillisecondsSinceEpoch(e.lastServiceDate!)
                  : null,
              serviceIntervalDays: e.serviceIntervalDays,
              notes: e.notes,
              isActive: e.isActive,
              // The column is non-nullable, so no guard is needed. Kept
              // because the "date added" gear sort reads it and would
              // silently tie every item on null without it.
              createdAt: DateTime.fromMillisecondsSinceEpoch(e.createdAt),
            ),
          );
    }
    final equipmentAttrs = await _equipmentAttributesFor(
      equipmentByDive.values.expand((list) => list).map((e) => e.id),
    );
    for (final entry in equipmentByDive.entries.toList()) {
      equipmentByDive[entry.key] = entry.value
          .map((i) => i.copyWith(attributes: equipmentAttrs[i.id] ?? const []))
          .toList();
    }

    // Note: Profile data is NOT loaded for list views to improve performance
    // Profile data should only be loaded for individual dive detail views

    // Load all tags for these dives in one query
    final tagsByDive = await _tagRepository.getTagsForDives(diveIds);
    final diveTypesByDive = await _diveTypesForDives(diveIds);
    final coursesByDive = await _courseLinks.courseIdsForDives(diveIds);
    final diverRolesByDive = await _roleLinks.resolveDiverRoleIds({
      for (final row in rows) row.id: row.diverRole,
    });

    // Load all custom fields for these dives in one query
    final customFieldsByDive = await _customFieldRepository.getFieldsForDiveIds(
      diveIds,
    );

    // Load all buddies (junction) for these dives in one query so the
    // table view's Buddy / Dive Master columns render recorded people
    // (issue #626). Scalar buddy/diveMaster remain the fallback.
    final buddiesByDive = await _buddyRepository.getBuddiesForDives(diveIds);

    final profileSpans = await _profileSpansFor(rows);
    final gasUses = await _gasUsesFor(diveIds);
    final loggedTankIds = await _loggedTankIdsFor(diveIds);

    return rows
        .map(
          (row) => _mapRowToDiveWithPreloadedData(
            row,
            tanks: tanksByDive[row.id] ?? [],
            gear: gearLinksFor(
              equipmentByDive[row.id] ?? const [],
              provenanceByDive[row.id] ?? const [],
            ),
            site: row.siteId != null ? sitesById[row.siteId] : null,
            center: row.diveCenterId != null
                ? centersById[row.diveCenterId]
                : null,
            trip: row.tripId != null ? tripsById[row.tripId] : null,
            tags: tagsByDive[row.id] ?? [],
            diveTypeIds: diveTypesByDive[row.id],
            courseIds: coursesByDive[row.id] ?? const [],
            diverRoleIds: diverRolesByDive[row.id],
            customFields: customFieldsByDive[row.id] ?? [],
            buddies: buddiesByDive[row.id] ?? const [],
            weights: weightsByDive[row.id] ?? const [],
            profileSpan: profileSpans[row.id],
            storedGasUse: gasUses[row.id]?.use,
            surfaceBreathing: gasUses[row.id]?.breathing,
            loggedTankIds: loggedTankIds,
          ),
        )
        .toList();
  }

  /// The profile span of each of [rows] that only its samples can measure: no
  /// runtime and no exit after the entry, the steps of
  /// `measuredRuntimeSecondsSql` before the span. Most logs have none, and then
  /// this runs no statement.
  // stats-scope-exempt: hydrates the dives of a list, and aggregates nothing
  Future<Map<String, Duration>> _profileSpansFor(List<Dive> rows) async {
    final ids = [
      for (final row in rows)
        if (row.runtime == null &&
            (row.entryTime == null ||
                row.exitTime == null ||
                row.exitTime! <= row.entryTime!))
          row.id,
    ];
    final spans = <String, Duration>{};
    for (final chunk in seriesIdChunks(ids)) {
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final result = await _db
          .customSelect(
            "SELECT d.id, ${profileSpanSecondsSql('d')} AS profile_span "
            'FROM dives d WHERE d.id IN ($placeholders)',
            variables: [for (final id in chunk) Variable<String>(id)],
            readsFrom: {_db.dives, _db.diveProfileSeries},
          )
          .get();
      for (final row in result) {
        final span = row.readNullable<int>('profile_span');
        // Matches Dive.calculateRuntimeFromProfile: null unless positive.
        if (span != null && span > 0) {
          spans[row.read<String>('id')] = Duration(seconds: span);
        }
      }
    }
    return spans;
  }

  /// The stored gas-use window of each of [diveIds] that has one (issue
  /// #2930): what `Dive.sac` and `Dive.rmvFor` divide by on a dive read
  /// without its samples, so a list row reports the rate the detail page
  /// works out from the profile.
  // stats-scope-exempt: hydrates the dives of a list, and aggregates nothing
  Future<Map<String, ({GasUse? use, SurfaceBreathing? breathing})>> _gasUsesFor(
    List<String> diveIds,
  ) async {
    final uses = <String, ({GasUse? use, SurfaceBreathing? breathing})>{};
    for (final chunk in seriesIdChunks(diveIds)) {
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final result = await _db
          .customSelect(
            'SELECT dive_id, gas_use_s, gas_use_avg_depth_m, '
            'surface_breathed_from_s, surface_breathed_until_s '
            'FROM dive_derived_metrics '
            'WHERE dive_id IN ($placeholders) '
            'AND ((gas_use_s > 0 AND gas_use_avg_depth_m IS NOT NULL) '
            'OR surface_breathed_from_s IS NOT NULL '
            'OR surface_breathed_until_s IS NOT NULL)',
            variables: [for (final id in chunk) Variable<String>(id)],
            readsFrom: {_db.diveDerivedMetricsRows},
          )
          .get();
      for (final row in result) {
        final seconds = row.read<int?>('gas_use_s');
        final depth = row.read<double?>('gas_use_avg_depth_m');
        final from = row.read<int?>('surface_breathed_from_s');
        final until = row.read<int?>('surface_breathed_until_s');
        uses[row.read<String>('dive_id')] = (
          use: seconds != null && seconds > 0 && depth != null
              ? GasUse(seconds: seconds, avgDepth: depth)
              : null,
          // A profile attached to this dive later stretches its own window
          // alike (see [domain.Dive.gasUse]).
          breathing: from == null && until == null
              ? null
              : SurfaceBreathing(from: from, until: until),
        );
      }
    }
    return uses;
  }

  /// The ids of the cylinders of [diveIds] that a transmitter logged (issue
  /// #2930): their end pressure is the last reading, so entered surface
  /// minutes do not count on them (see `DiveTank.hasPressureSeries`). Reads
  /// no samples.
  // stats-scope-exempt: hydrates the dives of a list, and aggregates nothing
  Future<Set<String>> _loggedTankIdsFor(List<String> diveIds) async {
    final ids = <String>{};
    for (final chunk in seriesIdChunks(diveIds)) {
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final result = await _db
          .customSelect(
            'SELECT DISTINCT tank_id FROM tank_pressure_series '
            'WHERE dive_id IN ($placeholders)',
            variables: [for (final id in chunk) Variable<String>(id)],
            readsFrom: {_db.tankPressureSeries},
          )
          .get();
      ids.addAll(result.map((row) => row.read<String>('tank_id')));
    }
    return ids;
  }

  /// Get a single dive by ID
  Future<domain.Dive?> getDiveById(String id) async {
    try {
      return await PerfTimer.measure('getDiveById', () async {
        final query = _db.select(_db.dives)..where((t) => t.id.equals(id));

        final row = await query.getSingleOrNull();
        if (row == null) return null;

        return _mapRowToDive(row, offUiIsolate: true);
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive by id: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Sets (or clears, when [siteId] is null) the site association of a dive,
  /// and snaps the site's water type, entry/exit methods and dive types onto
  /// it as the dive form's site picker does (issue #3196). A partial update:
  /// only the site link and the columns the snap changes are written.
  ///
  /// Dive types are only added here. The form can take back what the previous
  /// site added in the same edit; a link made outside the form has no record
  /// of that, so it never removes a type.
  Future<void> setSite(String diveId, String? siteId) =>
      _linkSite(diveId, siteId);

  /// [setSite], only while the dive still points at [expectedSiteId] (null
  /// for no site). The check and the write share one transaction, so a site
  /// that a sync or an edit set after the caller read the dive is never
  /// overwritten. Returns whether it wrote.
  Future<bool> setSiteIfUnchanged(
    String diveId,
    String? siteId, {
    required String? expectedSiteId,
  }) => _linkSite(
    diveId,
    siteId,
    onlyWhen: (dive) => dive.siteId == expectedSiteId,
  );

  /// Writes the site link of [setSite] and marks the dive pending, unless
  /// [onlyWhen] turns the dive's current row down. Returns whether it wrote.
  Future<bool> _linkSite(
    String diveId,
    String? siteId, {
    bool Function(Dive dive)? onlyWhen,
  }) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final written = await _db.transaction(() async {
        final dive = await (_db.select(
          _db.dives,
        )..where((t) => t.id.equals(diveId))).getSingleOrNull();
        if (dive == null) return onlyWhen == null;
        if (onlyWhen != null && !onlyWhen(dive)) return false;
        await _writeSiteLink(dive, siteId, await _siteRowOrNull(siteId), now);
        return true;
      });
      if (!written) return false;
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      return true;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set site on dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// [setSite] for every dive in [diveIds], for the bulk edit Site row
  /// (issue #3657): each dive is linked to [siteId] (or unlinked when it is
  /// null) and gets the site's snap from its own current values. Marks each
  /// dive pending. Does NOT open a transaction or notify sync;
  /// BulkDiveEditService owns those.
  Future<void> bulkSetSite(List<String> diveIds, String? siteId) =>
      ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.bulkEdit,
        body: () => _bulkSetSiteInner(diveIds, siteId),
      );

  Future<void> _bulkSetSiteInner(List<String> diveIds, String? siteId) async {
    if (diveIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final siteRow = await _siteRowOrNull(siteId);
    final dives = await (_db.select(
      _db.dives,
    )..where((t) => t.id.isIn(diveIds))).get();
    // One site, so its dive types are looked up once per diver, not per dive.
    final siteTypeIdsByDiver = <String?, List<String>>{};
    for (final dive in dives) {
      await _writeSiteLink(
        dive,
        siteId,
        siteRow,
        now,
        siteTypeIdsByDiver: siteTypeIdsByDiver,
      );
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: dive.id,
        localUpdatedAt: now,
      );
    }
  }

  Future<DiveSite?> _siteRowOrNull(String? siteId) async => siteId == null
      ? null
      : await (_db.select(
          _db.diveSites,
        )..where((t) => t.id.equals(siteId))).getSingleOrNull();

  /// Links [dive] to [siteId] and writes the snap of [siteRow] onto it: only
  /// the site link and the columns the snap changes, plus any dive types the
  /// site adds. Shared by [setSite] and [bulkSetSite]; the latter passes
  /// [siteTypeIdsByDiver] to reuse the site's dive types across its dives.
  Future<void> _writeSiteLink(
    Dive dive,
    String? siteId,
    DiveSite? siteRow,
    int now, {
    Map<String?, List<String>>? siteTypeIdsByDiver,
  }) async {
    await (_db.update(_db.dives)..where((t) => t.id.equals(dive.id))).write(
      siteSnapColumns(
        dive,
        siteRow == null ? null : mapDiveSiteRow(siteRow),
      ).copyWith(siteId: Value(siteId), updatedAt: Value(now)),
    );
    if (siteRow == null) return;
    final siteTypeIds = siteTypeIdsByDiver == null
        ? await diveTypeIdsForSite(siteRow.id, dive.diverId)
        : siteTypeIdsByDiver[dive.diverId] ??= await diveTypeIdsForSite(
            siteRow.id,
            dive.diverId,
          );
    await _addSiteDiveTypes(dive, siteTypeIds, now);
  }

  /// Records (or clears, when [dismissed] is false) the diver's dismissal of
  /// the site suggestion for this dive. Single-column update; the dive row
  /// carries its own HLC, so marking it pending is what syncs the flag.
  Future<void> setSiteSuggestionDismissed(String diveId, bool dismissed) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
        DivesCompanion(
          siteSuggestionDismissedAt: Value(dismissed ? now : null),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set site suggestion dismissal on dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Sets the seconds added to each photo's capture time before it is placed
  /// on [diveId] (issue #4539); 0 removes the shift. Single-column update,
  /// synced the way [setSiteSuggestionDismissed] is. Placing the media again
  /// is the caller's job: this only records the correction.
  ///
  /// A dive that already has this shift is left untouched, so saving the
  /// same value again ships no row to other devices.
  ///
  /// Throws [ArgumentError] for a shift past [DiveMediaClock.maxOffsetSeconds]:
  /// the backup importer and an agent hold to that bound, and a value stored
  /// beyond it would be dropped by the next restore.
  Future<void> setMediaTimeOffsetSeconds(String diveId, int seconds) async {
    if (!DiveMediaClock.isValidOffset(seconds)) {
      throw ArgumentError.value(
        seconds,
        'seconds',
        'a media time shift is at most a century either way',
      );
    }
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final changed =
          await (_db.update(_db.dives)..where(
                (t) =>
                    t.id.equals(diveId) &
                    t.mediaTimeOffsetSeconds.equals(seconds).not(),
              ))
              .write(
                DivesCompanion(
                  mediaTimeOffsetSeconds: Value(seconds),
                  updatedAt: Value(now),
                ),
              );
      if (changed == 0) return;
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set media time shift on dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// When [diveId]'s primary computer began recording, which is the instant
  /// the dive's profile samples count from; null when the dive has no primary
  /// source or that source recorded no entry time (issue #4539).
  ///
  /// The dive's own start is not that instant when a log file or the edit
  /// form gave it at whole minutes. A primary sitting some seconds along the
  /// timeline began that long after its zero, so the offset is taken off.
  Future<DateTime?> getPrimarySourceEntry(String diveId) async {
    try {
      final row =
          await (_db.select(_db.diveDataSources)
                ..where(
                  (t) =>
                      t.diveId.equals(diveId) &
                      t.isPrimary.equals(true) &
                      t.entryTime.isNotNull(),
                )
                ..orderBy([
                  (t) => OrderingTerm.asc(t.entryTime),
                  (t) => OrderingTerm.asc(t.id),
                ])
                ..limit(1))
              .getSingleOrNull();
      final entry = row?.entryTime;
      if (row == null || entry == null) return null;
      return entry.toUtc().subtract(
        Duration(seconds: row.timeOffsetSeconds ?? 0),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get primary source entry for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Ids bound per [getDivesMissingEntryGps] query: one variable each, well
  /// under SQLite's 32,766-variable ceiling, since every import passes all
  /// of its dives (issue #3704).
  static const _missingEntryGpsIdChunk = 900;

  /// Dives lacking an entry GPS position, as (id, start, end) timestamps for
  /// GPS-track matching. Times are wall-clock-as-UTC epoch milliseconds.
  Future<List<({String id, int startMs, int? endMs})>> getDivesMissingEntryGps({
    List<String>? limitToIds,
  }) async {
    // An explicit empty id set means "match nothing" — skip the query.
    if (limitToIds != null && limitToIds.isEmpty) return [];
    try {
      final idChunks = limitToIds == null
          ? const <List<String>?>[null]
          : <List<String>?>[
              for (
                var i = 0;
                i < limitToIds.length;
                i += _missingEntryGpsIdChunk
              )
                limitToIds.sublist(
                  i,
                  i + _missingEntryGpsIdChunk < limitToIds.length
                      ? i + _missingEntryGpsIdChunk
                      : limitToIds.length,
                ),
            ];
      final missing = <({String id, int startMs, int? endMs})>[];
      for (final ids in idChunks) {
        final query = _db.select(_db.dives)
          ..where((t) {
            var cond = t.entryLatitude.isNull() & t.entryLongitude.isNull();
            if (ids != null) cond = cond & t.id.isIn(ids);
            return cond;
          });
        for (final r in await query.get()) {
          missing.add((
            id: r.id,
            startMs: r.entryTime ?? r.diveDateTime,
            endMs:
                r.exitTime ??
                (r.runtime != null
                    ? (r.entryTime ?? r.diveDateTime) + r.runtime! * 1000
                    : null),
          ));
        }
      }
      return missing;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives missing entry GPS',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Stamps GPS coordinates onto a dive (GPS-track matching). Fills only
  /// columns that are currently NULL: a dive selected for its missing entry
  /// GPS may still carry a computer-provided exit fix, which must never be
  /// overwritten. No-ops entirely when nothing is fillable.
  Future<void> setDiveGps(
    String diveId, {
    double? entryLatitude,
    double? entryLongitude,
    double? exitLatitude,
    double? exitLongitude,
  }) async {
    try {
      final row = await (_db.select(
        _db.dives,
      )..where((t) => t.id.equals(diveId))).getSingleOrNull();
      if (row == null) return;

      Value<double> fill(double? current, double? incoming) =>
          current == null && incoming != null
          ? Value(incoming)
          : const Value.absent();

      final entryLat = fill(row.entryLatitude, entryLatitude);
      final entryLon = fill(row.entryLongitude, entryLongitude);
      final exitLat = fill(row.exitLatitude, exitLatitude);
      final exitLon = fill(row.exitLongitude, exitLongitude);
      if (!entryLat.present &&
          !entryLon.present &&
          !exitLat.present &&
          !exitLon.present) {
        return;
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
        DivesCompanion(
          entryLatitude: entryLat,
          entryLongitude: entryLon,
          exitLatitude: exitLat,
          exitLongitude: exitLon,
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set GPS on dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Ticks on any write that can change [countDivesNeedingConditions]: a
  /// dive's weather, GPS fix or site, or a site's coordinates (#5336).
  Stream<void> watchConditionsInputs() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([_db.dives, _db.diveSites]),
  );

  /// How many dives a conditions fetch could still fill something in for:
  /// those with an empty weather column and a location, restricted to
  /// [diveIds] when given.
  ///
  /// A COUNT rather than `getDivesNeedingConditions().length`: the confirm
  /// dialog only needs the number, and a large logbook should not be
  /// materialised to produce it.
  Future<int> countDivesNeedingConditions({
    String? diverId,
    Set<String>? diveIds,
  }) async {
    try {
      return await _countConditionsGaps(
        located: true,
        diverId: diverId,
        diveIds: diveIds,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to count dives needing conditions',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// How many dives are missing conditions but have nowhere to fetch them
  /// for: no site coordinates and no GPS fix of their own. The selection's
  /// confirm dialog says these will be skipped.
  Future<int> countDivesMissingConditionsWithoutLocation({
    String? diverId,
    Set<String>? diveIds,
  }) async {
    try {
      return await _countConditionsGaps(
        located: false,
        diverId: diverId,
        diveIds: diveIds,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to count dives missing conditions without a location',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// How many of [diveIds] are logged dives: neither planned nor gone. A
  /// selection's conditions fetch states its share against this, since
  /// planned dives are never fetched for.
  Future<int> countLoggedDives(Set<String> diveIds) async {
    try {
      var total = 0;
      for (final chunk in seriesIdChunks(diveIds.toList())) {
        final countExpr = _db.dives.id.count();
        final query = _db.selectOnly(_db.dives)
          ..addColumns([countExpr])
          ..where(_db.dives.id.isIn(chunk) & _db.dives.isPlanned.equals(false));
        final row = await query.getSingle();
        total += row.read(countExpr) ?? 0;
      }
      return total;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to count logged dives',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Dives a conditions fetch can still fill something in for: the dive has a
  /// location and at least one empty weather column, restricted to [diveIds]
  /// when given. Newest first.
  ///
  /// Projects only the id, sample time and coordinates rather than selecting
  /// whole `dives` and `dive_sites` rows, so scanning a large logbook neither
  /// transfers nor deserialises columns nobody reads.
  Future<List<ConditionsCandidate>> getDivesNeedingConditions({
    String? diverId,
    Set<String>? diveIds,
  }) => getConditionsCandidates(diverId: diverId, diveIds: diveIds);

  /// Logged dives a conditions fetch has a location for, restricted to
  /// [diveIds] when given, newest first. With [missingOnly], only those with
  /// an empty weather column, as [getDivesNeedingConditions]; without it,
  /// complete ones too, for a fetch that replaces their weather.
  Future<List<ConditionsCandidate>> getConditionsCandidates({
    String? diverId,
    Set<String>? diveIds,
    bool missingOnly = true,
  }) async {
    try {
      final sites = _db.diveSites;
      final dives = _db.dives;
      // Paired with the dive date, which orders the result across chunks.
      final rows = <(int, ConditionsCandidate)>[];
      for (final chunk in _conditionsIdChunks(diveIds)) {
        final query = _db.selectOnly(dives)
          ..addColumns([
            dives.id,
            dives.siteId,
            dives.entryTime,
            dives.diveDateTime,
            dives.entryLatitude,
            dives.entryLongitude,
            dives.exitLatitude,
            dives.exitLongitude,
            sites.latitude,
            sites.longitude,
          ])
          ..where(
            _conditionsScope(
                  diverId: diverId,
                  diveIds: chunk,
                  missingOnly: missingOnly,
                ) &
                _hasConditionsLocation(sites),
          );
        query.join([leftOuterJoin(sites, sites.id.equalsExp(dives.siteId))]);

        for (final row in await query.get()) {
          final id = row.read(dives.id);
          final diveDateTime = row.read(dives.diveDateTime);
          final location = _conditionsLocation(row, sites);
          if (id == null || diveDateTime == null || location == null) {
            continue;
          }
          rows.add((
            diveDateTime,
            (
              id: id,
              siteId: row.read(dives.siteId),
              dateTime: DateTime.fromMillisecondsSinceEpoch(
                row.read(dives.entryTime) ?? diveDateTime,
                isUtc: true,
              ),
              latitude: location.latitude,
              longitude: location.longitude,
            ),
          ));
        }
      }
      rows.sort((a, b) => b.$1.compareTo(a.$1));
      return [for (final (_, candidate) in rows) candidate];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives needing conditions',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Stamps fetched conditions onto a dive, filling only columns that are
  /// currently NULL. Anything the diver already recorded survives untouched:
  /// an absent [Value] is left out of the UPDATE entirely rather than rewritten.
  ///
  /// The read and the write run in one transaction. Deciding what to fill needs
  /// the current row, so without it another write landing in the await gap
  /// could fill a column between the two and have this update overwrite it.
  ///
  /// The provenance stamp is only applied when the dive carries no
  /// [WeatherSource] yet, so hand-entered weather is never relabelled as
  /// provider data. With [fetchedFor], nothing is written when the dive is no
  /// longer at that site and entry time, and with [place], when that is no
  /// longer the location a fetch would use for it. Returns whether anything
  /// was written.
  Future<bool> fillDiveConditions(
    String diveId, {
    WeatherFetchedFor? fetchedFor,
    ConditionsPlace? place,
    double? windSpeed,
    CurrentDirection? windDirection,
    CloudCover? cloudCover,
    Precipitation? precipitation,
    double? humidity,
    int? weatherCode,
    double? airTemp,
    double? surfacePressure,
    required WeatherSource source,
    required DateTime fetchedAt,
  }) async {
    try {
      final wrote = await _db.transaction(() async {
        final row = await (_db.select(
          _db.dives,
        )..where((t) => t.id.equals(diveId))).getSingleOrNull();
        if (row == null) return false;
        if (fetchedFor != null && !_stillFetchedFor(row, fetchedFor)) {
          return false;
        }
        if (place != null && await _conditionsPlaceOf(diveId) != place) {
          return false;
        }

        Value<T> fill<T extends Object>(T? current, T? incoming) =>
            current == null && incoming != null
            ? Value(incoming)
            : const Value.absent();

        final wind = fill(row.windSpeed, windSpeed);
        final windDir = fill(row.windDirection, windDirection?.name);
        final cloud = fill(row.cloudCover, cloudCover?.name);
        final precip = fill(row.precipitation, precipitation?.name);
        final hum = fill(row.humidity, humidity);
        final code = fill(row.weatherCode, weatherCode);
        final air = fill(row.airTemp, airTemp);
        final pressure = fill(row.surfacePressure, surfacePressure);

        final filledAny = [
          wind,
          windDir,
          cloud,
          precip,
          hum,
          code,
          air,
          pressure,
        ].any((value) => value.present);
        if (!filledAny) return false;

        // Fog or thunderstorm the forecast's code implies join the dive's
        // own conditions, only beside a code this fill writes and only on a
        // dive with no sky of its own: a code already set, or a cloud cover
        // or precipitation stored (a sky the diver set drops the code), keeps
        // the conditions as they are (issue #5578).
        final skyStored = row.cloudCover != null || row.precipitation != null;
        final conditions = code.present && !skyStored
            ? _withConditions(
                row.weatherConditions,
                add: weatherConditionsForCode(weatherCode),
              )
            : const Value<String?>.absent();

        final stampProvenance = row.weatherSource == null;
        final now = DateTime.now().millisecondsSinceEpoch;
        await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
          DivesCompanion(
            windSpeed: wind,
            windDirection: windDir,
            cloudCover: cloud,
            precipitation: precip,
            humidity: hum,
            weatherCode: code,
            weatherConditions: conditions,
            airTemp: air,
            surfacePressure: pressure,
            weatherSource: stampProvenance
                ? Value(source.name)
                : const Value.absent(),
            weatherFetchedAt: stampProvenance
                ? Value(weatherStamp(fetchedAt))
                : const Value.absent(),
            updatedAt: Value(now),
          ),
        );
        // Inside the transaction so the row and its pending marker either both
        // land or neither does.
        await _syncRepository.markRecordPending(
          entityType: 'dives',
          recordId: diveId,
          localUpdatedAt: now,
        );
        return true;
      });

      // In-memory notification: only meaningful once the write has committed.
      if (wrote) SyncEventBus.notifyLocalChange();
      return wrote;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to fill conditions on dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Whether [row] is still at the site and entry time a weather fetch was
  /// made for. A dive saved again since, at another site or time, would be
  /// given weather for a place it is no longer at (#5427).
  bool _stillFetchedFor(Dive row, WeatherFetchedFor fetchedFor) =>
      row.siteId == fetchedFor.siteId &&
      (row.entryTime ?? row.diveDateTime) ==
          fetchedFor.entryTime.millisecondsSinceEpoch;

  /// [stored] conditions less [remove] plus [add], as the column's value:
  /// absent when that changes nothing, so an unchanged column is not
  /// rewritten.
  Value<String?> _withConditions(
    String? stored, {
    Set<WeatherCondition> remove = const {},
    Set<WeatherCondition> add = const {},
  }) {
    final before = decodeWeatherConditions(stored);
    final after = {...before.difference(remove), ...add};
    final encoded = encodeWeatherConditions(after);
    return encoded == encodeWeatherConditions(before) && encoded == stored
        ? const Value.absent()
        : Value(encoded);
  }

  ReplacedWeather _storedReplacedWeather(Dive row) => (
    windSpeed: row.windSpeed,
    windDirection: row.windDirection,
    cloudCover: row.cloudCover,
    precipitation: row.precipitation,
    humidity: row.humidity,
    weatherCode: row.weatherCode,
    // In the form replacedWeatherOf gives it, so a set stored out of order
    // (a peer, a hand edit) still matches the snapshot.
    weatherConditions: encodeWeatherConditions(
      decodeWeatherConditions(row.weatherConditions),
    ),
  );

  /// Replaces a dive's weather with fetched conditions, for a dive the diver
  /// moved to another site and asked to have the weather there (#5427).
  ///
  /// The fetched columns (wind, direction, cloud, precipitation, humidity,
  /// code) are set to what the fetch returned, a missing value clearing the
  /// stored one. Air temperature and surface pressure are only filled when
  /// empty, as the manual fetch does: they are often the dive computer's own
  /// readings. The description is never touched. The source and fetch time
  /// are stamped with the write. Writes nothing when the dive is gone, when
  /// it is no longer where [fetchedFor] says (saved again meanwhile), when
  /// [place] is given and no longer the location a fetch would use, or when
  /// its weather is no longer [replacing], the weather it held when the fetch
  /// started: a weather edit saved meanwhile is the diver's newer word.
  ///
  /// With [keepOwnDescription], manual weather the diver described stays
  /// manual: the read card shows their words only then (issue #6273).
  /// Returns whether it wrote.
  Future<bool> replaceDiveConditions(
    String diveId, {
    required WeatherFetchedFor fetchedFor,
    ConditionsPlace? place,
    required ReplacedWeather replacing,
    bool keepOwnDescription = false,
    double? windSpeed,
    CurrentDirection? windDirection,
    CloudCover? cloudCover,
    Precipitation? precipitation,
    double? humidity,
    int? weatherCode,
    double? airTemp,
    double? surfacePressure,
    required WeatherSource source,
    required DateTime fetchedAt,
  }) async {
    try {
      final wrote = await _db.transaction(() async {
        final row = await (_db.select(
          _db.dives,
        )..where((t) => t.id.equals(diveId))).getSingleOrNull();
        if (row == null) return false;
        if (!_stillFetchedFor(row, fetchedFor)) return false;
        if (place != null && await _conditionsPlaceOf(diveId) != place) {
          return false;
        }
        if (_storedReplacedWeather(row) != replacing) return false;

        Value<T> fill<T extends Object>(T? current, T? incoming) =>
            current == null && incoming != null
            ? Value(incoming)
            : const Value.absent();

        final keepManual =
            keepOwnDescription &&
            row.weatherSource == WeatherSource.manual.name &&
            (row.weatherDescription ?? '').trim().isNotEmpty;
        final now = DateTime.now().millisecondsSinceEpoch;
        await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
          DivesCompanion(
            // The new site's weather whole: a column the archive had
            // nothing for is cleared, not left with the old site's value.
            windSpeed: Value(windSpeed),
            windDirection: Value(windDirection?.name),
            cloudCover: Value(cloudCover?.name),
            precipitation: Value(precipitation?.name),
            humidity: Value(humidity),
            weatherCode: Value(weatherCode),
            // The conditions the old code implied came from the forecast
            // being replaced: a hand edit to the conditions drops the code.
            // They go, the new code's come in, the diver's own stay (#5578).
            weatherConditions: _withConditions(
              row.weatherConditions,
              remove: weatherConditionsForCode(row.weatherCode),
              add: weatherConditionsForCode(weatherCode),
            ),
            airTemp: fill(row.airTemp, airTemp),
            surfacePressure: fill(row.surfacePressure, surfacePressure),
            weatherSource: keepManual
                ? const Value.absent()
                : Value(source.name),
            weatherFetchedAt: Value(weatherStamp(fetchedAt)),
            updatedAt: Value(now),
          ),
        );
        // Inside the transaction so the row and its pending marker either both
        // land or neither does.
        await _syncRepository.markRecordPending(
          entityType: 'dives',
          recordId: diveId,
          localUpdatedAt: now,
        );
        return true;
      });

      if (wrote) SyncEventBus.notifyLocalChange();
      return wrote;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to replace conditions on dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Dives that could be given a site from a GPS point (dive-computer entry
  /// or exit fix, or a GPS-tagged photo) and still need one: no site, or a
  /// site without coordinates. Dives whose suggestion was dismissed are
  /// excluded. When [limitToIds] is provided, restricts to that id set.
  /// [alsoPositioned] names dives the caller holds a point for that the
  /// database does not, such as the phone's position during a download
  /// (issue #5967); they count as positioned.
  Future<List<domain.Dive>> getDivesNeedingSiteMatch({
    String? diverId,
    List<String>? limitToIds,
    Iterable<String> alsoPositioned = const [],
  }) async {
    // An explicit empty id set means "match nothing"; skip the query.
    if (limitToIds != null && limitToIds.isEmpty) return [];
    try {
      final query = _db.select(_db.dives)
        ..where((t) {
          final hasDiveGps =
              (t.entryLatitude.isNotNull() & t.entryLongitude.isNotNull()) |
              (t.exitLatitude.isNotNull() & t.exitLongitude.isNotNull());
          // Mirrors MediaRepository.getBestPhotoGpsForDives exactly, taken_at
          // included: that query picks the photo nearest the dive's entry
          // time, so a row without one yields no point. Counting it here
          // would inflate the post-import offer and then hand the review
          // page a dive it cannot place.
          final ownerLinks = _db.mediaOwnerLinks;
          final hasPhotoGps = existsQuery(
            _db.select(_db.media)..where(
              (m) =>
                  existsQuery(
                    _db.selectOnly(ownerLinks)
                      ..addColumns([ownerLinks.id])
                      ..where(
                        ownerLinks.mediaId.equalsExp(m.id) &
                            ownerLinks.diveId.equalsExp(t.id),
                      ),
                  ) &
                  m.latitude.isNotNull() &
                  m.longitude.isNotNull() &
                  m.takenAt.isNotNull() &
                  (m.latitude.equals(0) & m.longitude.equals(0)).not(),
            ),
          );
          final siteLacksCoordinates = existsQuery(
            _db.select(_db.diveSites)..where(
              (s) =>
                  s.id.equalsExp(t.siteId) &
                  (s.latitude.isNull() | s.longitude.isNull()),
            ),
          );
          var cond =
              (t.siteId.isNull() | siteLacksCoordinates) &
              (alsoPositioned.isEmpty
                  ? (hasDiveGps | hasPhotoGps)
                  : (hasDiveGps | hasPhotoGps | t.id.isIn(alsoPositioned))) &
              t.siteSuggestionDismissedAt.isNull();
          if (diverId != null) cond = cond & t.diverId.equals(diverId);
          if (limitToIds != null) cond = cond & t.id.isIn(limitToIds);
          return cond;
        })
        ..orderBy([(t) => OrderingTerm.desc(t.diveDateTime)]);

      final rows = await query.get();
      if (rows.isEmpty) return [];
      return await Future.wait(rows.map(_mapRowToDive));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives needing site match',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get profile data for a single dive (for lazy loading in list views).
  ///
  /// Reads the dive's primary series only, interleaved by timestamp; a dive
  /// with no series returns an empty list.
  Future<List<domain.DiveProfilePoint>> getDiveProfile(String diveId) async {
    return await PerfTimer.measure('getDiveProfile', () async {
      try {
        // Primary rows only in SQL, not a filter here: the rows this drops
        // are packed blobs, and an edited two-computer dive carries three
        // demoted ones that were being inflated and decoded only to be
        // thrown away on the next line. This runs on the dive-detail tick
        // and on the dashboard's first frame.
        final rows = await _profileSeries.getPrimaryRowsForDives([diveId]);
        return await _reduceRows(rows, mergeSeriesPoints, offUiIsolate: true);
      } catch (e, stackTrace) {
        _log.error(
          'Failed to get profile for dive: $diveId',
          error: e,
          stackTrace: stackTrace,
        );
        return [];
      }
    });
  }

  /// Save an edited profile for a dive.
  ///
  /// Demotes all existing profiles to non-primary, then inserts
  /// the edited points as the new primary profile with null computerId.
  Future<void> saveEditedProfile(
    String diveId,
    List<domain.DiveProfilePoint> editedPoints,
  ) => saveEditedProfileWithKind(
    diveId: diveId,
    editedPoints: editedPoints,
    editKind: 'profile_editor',
  );

  /// Saves an edited profile and records the edit source in revision history.
  ///
  /// Revision kind is persisted as `Edit: <editKind>` (for example
  /// `Edit: profile_editor` or `Edit: data_quality_repair`).
  ///
  /// [sourceId] names the data source the edit started from. When it is not
  /// the dive's primary source, that source is promoted first, in the same
  /// transaction, so the edit still belongs to the primary (issue #3066).
  /// A [sourceId] that names no source of this dive (deleted since the
  /// editor opened, or a stale deep link) throws [StateError] before
  /// anything is written, rather than saving the edit to another source.
  Future<void> saveEditedProfileWithKind({
    required String diveId,
    required List<domain.DiveProfilePoint> editedPoints,
    required String editKind,
    String? sourceId,
  }) async {
    try {
      _log.info('Saving edited profile for dive: $diveId');
      final now = DateTime.now().millisecondsSinceEpoch;
      final revisionKind = _composeEditRevisionKind(editKind);

      await _db.transaction(() async {
        if (sourceId != null) {
          final chosen =
              await (_db.select(_db.diveDataSources)..where(
                    (t) => t.id.equals(sourceId) & t.diveId.equals(diveId),
                  ))
                  .getSingleOrNull();
          if (chosen == null) {
            throw StateError('Dive $diveId has no data source $sourceId');
          }
          if (!chosen.isPrimary) {
            await setPrimaryDataSource(
              diveId: diveId,
              computerReadingId: sourceId,
            );
          }
        }

        // The edit belongs to whichever source is primary right now: it is a
        // correction of that source's samples, not a new source. Read the id
        // before the demote so setPrimaryDataSource can later promote the
        // edit by identity (issue #1149).
        final primarySource =
            await (_db.select(_db.diveDataSources)
                  ..where(
                    (t) => t.diveId.equals(diveId) & t.isPrimary.equals(true),
                  )
                  ..limit(1))
                .getSingleOrNull();
        final parentSeriesId = await _profileSeries.primarySeriesIdForDive(
          diveId,
        );

        // Demote every series, then the edit becomes the one primary series
        // of the dive: no computer (a manual correction), owned by the source
        // that was primary at the time (issue #1149).
        await _profileSeries.demoteAll(diveId, now: now);
        if (editedPoints.isNotEmpty) {
          await _profileSeries.insertSeries(
            diveId: diveId,
            sourceId: primarySource?.id,
            isPrimary: true,
            parentSeriesId: parentSeriesId,
            revisionKind: revisionKind,
            // Synced, so a re-parse on any device keeps this edit once a
            // re-activated original demotes it (issue #4386).
            isEdit: true,
            samples: [
              for (final point in editedPoints) profileSampleFromPoint(point),
            ],
            now: now,
          );
          // As for a new dive: the data repairs give it its source.
          if (primarySource == null) await RepairDebt.leaveToNextOpen(_db);
        }

        // Recalculate dive stats from edited profile
        final depths = profileDepthSummary(editedPoints);
        if (depths != null) {
          await _writeDepthSummary(diveId, depths, now: now);
        }
      });

      // Profile changed: drop the stored safety review so it recomputes.
      await SafetyFindingsRepository.clearReviewForDive(
        _db,
        _syncRepository,
        diveId,
      );

      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Saved edited profile for dive: $diveId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to save edited profile for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Rewrites a planned dive's profile from its plan (issue #3565). The plan
  /// is regenerated, not edited, so a primary series no computer recorded is
  /// replaced in place: each update adds no demoted copy and no revision.
  /// One from a computer is kept, and the plan becomes an edit over it, as
  /// [saveEditedProfileWithKind] makes one.
  Future<void> replacePlannedProfile({
    required String diveId,
    required List<domain.DiveProfilePoint> points,
  }) async {
    final primaryId = await _profileSeries.primarySeriesIdForDive(diveId);
    final primary = primaryId == null
        ? null
        : await _profileSeries.getSeriesById(primaryId);
    if (primary == null || primary.computerId != null || points.isEmpty) {
      return saveEditedProfileWithKind(
        diveId: diveId,
        editedPoints: points,
        editKind: 'plan_update',
      );
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await _profileSeries.replaceSamples(primary.id, [
        for (final point in points) profileSampleFromPoint(point),
      ], now: now);
      final depths = profileDepthSummary(points);
      if (depths != null) {
        await _writeDepthSummary(diveId, depths, now: now);
      }
    });
    // Profile changed: drop the stored safety review so it recomputes.
    await SafetyFindingsRepository.clearReviewForDive(
      _db,
      _syncRepository,
      diveId,
    );
    await _syncRepository.markRecordPending(
      entityType: 'dives',
      recordId: diveId,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
  }

  static String _composeEditRevisionKind(String editKind) {
    final normalized = editKind.trim().toLowerCase();
    if (normalized.isEmpty) return 'edit';
    return 'Edit: $normalized';
  }

  /// Collapses [rows] so at most one dive_data_sources row survives per
  /// strand, keeping the first row encountered -- since every caller queries
  /// in `desc(isPrimary), asc(createdAt)` order, that's the primary if one
  /// exists, else the earliest-created.
  ///
  /// A row's strand is its computerId when it has one, else its
  /// mergeSourceSlot when a sequential Combine carried it here, else nothing
  /// at all: a manual entry or an edited profile has neither, so there is
  /// nothing for it to collide on and it always survives, unless another
  /// such row is the same recording of the same computer (issue #3654; see
  /// [dataSourceStrandKeysById]).
  ///
  /// A sequential merge (DiveMergeService.apply, step 10) carries over every
  /// original dive's data source row as provenance, so a merged dive holds
  /// one row per combined segment. When both originals were logged by the
  /// same physical computer those rows share a computerId; without this,
  /// getProfilesByDataSource's computerId -> sourceId lookup collides and
  /// silently misroutes every profile point to whichever row is iterated
  /// last, and getDataSources shows a second, empty, selectable chip for the
  /// row that lost the collision.
  ///
  /// Segments imported from a file or a cloud service carry no computerId at
  /// all, so before v184 nothing collapsed them: the merged dive reported two
  /// sources, and the detail chart's multi-source branch drew only the active
  /// half of the dive (issue #1451). mergeSourceSlot closes that gap. It is
  /// the row's position among its own segment's sources, so two segments each
  /// contributing one source share slot 0 and collapse, while a dive that was
  /// consolidated before it was combined keeps one surviving row per computer.
  ///
  /// Canonicalizing on READ is deliberate, not a stopgap for a bad write
  /// (#1045): the row that loses here still owns the only copy of its half's
  /// rawData/rawFingerprint/sourceUuid, which reparse and the import
  /// duplicate checker (getSourceKeysByDiveId) both read directly. It must
  /// stay in the table -- only the display collapses it.
  List<DiveDataSourcesData> _canonicalDataSourceRows(
    List<DiveDataSourcesData> rows,
  ) {
    final strandOf = dataSourceStrandKeysById(rows);
    final seenStrands = <String>{};
    final result = <DiveDataSourcesData>[];
    for (final row in rows) {
      if (seenStrands.add(strandOf[row.id]!)) result.add(row);
    }
    return result;
  }

  /// The id of the row each of [rows] (in shown order) shows as: the first
  /// row of its strand, which is itself for a row that did not collapse.
  static Map<String, String> _shownIdByRow(List<DiveDataSourcesData> rows) {
    final strandOf = dataSourceStrandKeysById(rows);
    final shownIdByStrand = <String, String>{};
    return {
      for (final row in rows)
        row.id: shownIdByStrand.putIfAbsent(strandOf[row.id]!, () => row.id),
    };
  }

  /// Every source row of [diveId], primary first and then oldest: the order
  /// [_canonicalDataSourceRows] needs to keep the shown row of each strand.
  Future<List<DiveDataSourcesData>> _sourceRowsInShownOrder(
    String diveId,
  ) async =>
      (await _sourceRowsInShownOrderForDives([diveId]))[diveId] ?? const [];

  /// Get profile samples grouped by owning data source.
  ///
  /// Keys are dive_data_sources ids, primary source first. Rows with a null
  /// computerId belong to the primary source (schema convention). Rows whose
  /// computerId matches no source also fall back to the primary source so no
  /// data is ever dropped or bucketed under an invented key. When an edited
  /// profile exists, the primary source carries only the edited rows
  /// (isEdited: true).
  ///
  /// A dive with no dive_data_sources row and no primary series returns an
  /// empty map; one with sources but no series returns one entry per source,
  /// each with an empty points list.
  Future<Map<String, domain.SourceProfile>> getProfilesByDataSource(
    String diveId,
  ) async {
    try {
      final rows = await _profileSeries.getRowsForDives([diveId]);
      final shown = _shownSourcesOf(await _sourceRowsInShownOrder(diveId));
      return await _reduceRows(
        rows,
        sourceProfilesReduction(
          diveId: diveId,
          shownSources: shown.shownSources,
          shownIdByRow: shown.shownIdByRow,
        ),
        offUiIsolate: true,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get profiles by data source for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      return {};
    }
  }

  /// How many samples [getProfilesByDataSource] would give the primary source
  /// of each of [diveIds], by dive id, for a selection too large to load
  /// (issue #3856). A dive with no series is absent.
  ///
  /// It is that read's answer without its cost: the same series and source
  /// rows go through the same reduction, with no blob read or decoded and a
  /// fixed set of statements per [kSeriesIdChunkSize] ids.
  Future<Map<String, int>> getPrimarySourceSampleCounts(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return const {};
    try {
      return await PerfTimer.measure('getPrimarySourceSampleCounts', () async {
        final seriesByDive = <String, List<ProfileSeries>>{};
        for (final s in await _profileSeries.getUndecodedSeriesForDives(
          diveIds,
        )) {
          (seriesByDive[s.diveId] ??= []).add(s);
        }
        final rowsByDive = await _sourceRowsInShownOrderForDives([
          ...seriesByDive.keys,
        ]);
        return {
          for (final MapEntry(key: diveId, value: series)
              in seriesByDive.entries)
            diveId: _primarySampleCount(series, rowsByDive[diveId] ?? const []),
        };
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to count primary source samples',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Which of [diveIds] the dive-level analysis has no one recording to
  /// replay for ([hasNoRecordingToAnalyse]), and so the safety review never
  /// writes a review of: for a count over a whole selection, like
  /// [getPrimarySourceSampleCounts], with no blob read or decoded and a
  /// fixed set of statements per [kSeriesIdChunkSize] ids.
  Future<Set<String>> getDivesWithNoRecordingToAnalyse(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return const {};
    try {
      final seriesByDive = <String, List<ProfileSeries>>{};
      for (final s in await _profileSeries.getUndecodedSeriesForDives(
        diveIds,
      )) {
        (seriesByDive[s.diveId] ??= []).add(s);
      }
      final rowsByDive = await _sourceRowsInShownOrderForDives([
        ...seriesByDive.keys,
      ]);
      final none = <String>{};
      for (final MapEntry(key: diveId, value: series) in seriesByDive.entries) {
        final shown = _shownSourcesOf(rowsByDive[diveId] ?? const []);
        if (hasNoRecordingToAnalyse(
          series: series,
          shownSources: shown.shownSources,
          shownIdByRow: shown.shownIdByRow,
        )) {
          none.add(diveId);
        }
      }
      return none;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to find dives with no recording to analyse',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  int _primarySampleCount(
    List<ProfileSeries> series,
    List<DiveDataSourcesData> rows,
  ) {
    final shown = _shownSourcesOf(rows);
    return primaryProfileSampleCount(
      series: series,
      shownSources: shown.shownSources,
      shownIdByRow: shown.shownIdByRow,
    );
  }

  /// [reduce] over the primary source's profile of each of [diveIds]: the
  /// first entry [getProfilesByDataSource] returns for that dive, samples for
  /// samples, read for every dive at once rather than one dive per round
  /// trip (issue #3857).
  ///
  /// Two statements per chunk of [kSeriesIdChunkSize] dives (so two in all
  /// for any set the terrain draws), and the decoding, grouping and
  /// [reduce] all run off the UI isolate
  /// once the blobs are worth the hand-off ([reduceSeriesRowsInBackground]
  /// keeps a read under [kInlineSeriesSampleLimit] samples inline), so
  /// [reduce] must be a top-level function (see [SeriesReduce]): a closure
  /// over the caller's state cannot be sent there.
  ///
  /// Every id gets an entry; a dive with no series, or whose sources own
  /// none, reduces an empty list, so a caller that drops some dives decides
  /// that itself rather than inferring it from a missing key. An unreadable
  /// blob skips its own series, as every read does. Empty on a failed read,
  /// like [getProfilesByDataSource].
  Future<Map<String, R>> reducePrimarySourceProfiles<R>(
    List<String> diveIds,
    R Function(List<domain.DiveProfilePoint> points) reduce,
  ) async {
    if (diveIds.isEmpty) return {};
    try {
      return await PerfTimer.measure('primarySourceProfiles', () async {
        final rows = await _profileSeries.getRowsForDives(diveIds);
        final sourceRows = await _sourceRowsInShownOrderForDives(diveIds);
        return await _reduceRows(
          rows,
          primarySourceProfilesReduction(
            shownByDive: {
              for (final id in diveIds)
                id: _shownSourcesOf(sourceRows[id] ?? const []),
            },
            reduce: reduce,
          ),
          offUiIsolate: true,
        );
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get primary source profiles for ${diveIds.length} dives',
        error: e,
        stackTrace: stackTrace,
      );
      return {};
    }
  }

  /// The sources one dive's [allRows] (in shown order) show, and the shown
  /// row each row speaks through.
  ///
  /// A series owned by a row that collapsed into another's chip belongs to
  /// the row that speaks for that strand (issue #3654), not to the primary,
  /// which may be a different computer.
  static DiveShownSources _shownSourcesOf(List<DiveDataSourcesData> allRows) {
    final shownIdByRow = _shownIdByRow(allRows);
    return (
      shownSources: [
        for (final row in allRows)
          if (shownIdByRow[row.id] == row.id)
            (id: row.id, computerId: row.computerId),
      ],
      shownIdByRow: shownIdByRow,
    );
  }

  /// Every source row of each dive of [diveIds], keyed by dive and in shown
  /// order within it (primary first, then oldest), one chunked statement; a
  /// dive with no source row is absent. The single-dive
  /// [_sourceRowsInShownOrder] reads through this so the two cannot drift.
  ///
  /// The raw download columns are left out: a row can carry a whole computer
  /// download, which the column converter inflates on every read, and the
  /// labels, strand routing and primary switches built on these rows read
  /// only scalars (issue #4253). Those fields read as null, so never write a
  /// row back; reparse, export and sync read the full row themselves.
  Future<Map<String, List<DiveDataSourcesData>>>
  _sourceRowsInShownOrderForDives(List<String> diveIds) async {
    final table = _db.diveDataSources;
    final columns = [
      for (final column in table.$columns)
        if (column != table.rawData && column != table.rawFingerprint)
          column.$name,
    ].join(', ');
    final byDive = <String, List<DiveDataSourcesData>>{};
    for (final chunk in seriesIdChunks(diveIds)) {
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final rows = await _db
          .customSelect(
            'SELECT $columns FROM ${table.actualTableName} '
            'WHERE dive_id IN ($placeholders) '
            // Combine copies rows with one createdAt; the id keeps the row
            // that speaks for a strand the same on every read.
            'ORDER BY dive_id, is_primary DESC, created_at ASC, id ASC',
            variables: [for (final diveId in chunk) Variable<String>(diveId)],
            readsFrom: {table},
          )
          .get();
      for (final row in rows) {
        final source = table.map(row.data);
        (byDive[source.diveId] ??= []).add(source);
      }
    }
    return byDive;
  }

  /// Restore the original profile as primary.
  ///
  /// Activates the previous profile state.
  ///
  /// When history has a parent for the active profile, that parent is
  /// activated directly (no blob copy) and the undone edit is deleted. If the
  /// active profile has no parent, the legacy ownership-based fallback
  /// deletes the edited primary row and picks the original source rows.
  ///
  /// The undone edit must not survive as a demoted series: it still has no
  /// computer and is owned by the primary source, so
  /// [ProfileSeriesRepository.promoteWinnerOwnedBy] would rank it first and
  /// a later primary-source swap would bring the undone edit back.
  Future<void> restoreOriginalProfile(String diveId) async {
    try {
      _log.info('Restoring original profile for dive: $diveId');
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final activeSeriesId = await _profileSeries.primarySeriesIdForDive(
          diveId,
        );
        final parentSeriesId = activeSeriesId == null
            ? null
            : await _profileSeries.parentSeriesIdOf(activeSeriesId);

        if (parentSeriesId != null) {
          await _profileSeries.activateSeriesForDive(
            diveId: diveId,
            seriesId: parentSeriesId,
            now: now,
          );
          await _profileSeries.deleteUndoneEdit(activeSeriesId!);
          return;
        }

        // Legacy / root fallback: remove the manual edited primary row first.
        // Without this, restore can re-promote the same edited series and
        // become a no-op for dives without parent-linked history.
        await _profileSeries.deleteEditedSeries(diveId);
        await _profileSeries.demoteAll(diveId, now: now);

        // Find the primary computer from dive_data_sources
        final primaryReading =
            await (_db.select(_db.diveDataSources)
                  ..where((t) => t.diveId.equals(diveId))
                  ..where((t) => t.isPrimary.equals(true))
                  ..limit(1))
                .getSingleOrNull();

        final primaryComputerId = primaryReading?.computerId;

        // Take the by-computer branch only when that computer actually owns a
        // series. Deleting the edit and then promoting nothing leaves the
        // dive with zero primary series: it keeps rendering, because
        // getDiveById and getMergedProfile ignore the flag, while
        // getDiveProfile, getAscentDescentRates, getTimeAtDepthRanges and the
        // data-quality prefilters all silently skip it. That is reachable
        // whenever the primary source names a computer that owns no samples
        // (a metadata-only source, or one whose samples a consolidation
        // re-stamped onto a different computer). setPrimaryDataSource
        // guards its own demote-then-promote pair the same way (issue
        // #1149).
        if (primaryComputerId != null &&
            await _profileSeries.ownsComputer(diveId, primaryComputerId)) {
          // Multi-computer dive: only the previously-primary computer's
          // series come back.
          await _profileSeries.promoteByComputer(
            diveId,
            primaryComputerId,
            now: now,
          );
        } else {
          // Single-computer dive (or no computer reading, or a primary
          // computer that owns nothing): everything left is the live profile.
          await _profileSeries.promoteAll(diveId, now: now);
        }
      });

      await _refreshDiveAfterProfileSwitch(diveId, now: now);
      _log.info('Restored original profile for dive: $diveId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to restore original profile for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Metadata-only profile history for [diveId], newest first.
  ///
  /// Each revision's `sourceId` names the source as [getDataSources] shows
  /// it: a series whose own row collapsed into its strand's chip names the
  /// row that speaks for the strand, so a caller matching revisions to the
  /// shown sources finds the right one (issue #3067).
  Future<List<ProfileSeriesRevision>> getProfileHistory(String diveId) async {
    final revisions = await _profileSeries.getRevisionsForDive(diveId);
    final shownIdByRow = _shownIdByRow(await _sourceRowsInShownOrder(diveId));
    return [
      for (final revision in revisions)
        switch (shownIdByRow[revision.sourceId]) {
          final String shownId when shownId != revision.sourceId =>
            revision.copyWith(sourceId: shownId),
          _ => revision,
        },
    ];
  }

  /// Makes [seriesId] the active profile for [diveId] without copying blobs.
  ///
  /// A series that another data source owns makes that source primary too,
  /// as "Set as primary" does, so the live profile and the primary source
  /// never name two different computers (issue #3067).
  Future<void> setActiveProfileSeries(String diveId, String seriesId) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        final newPrimary = await _sourceToPromoteForSeries(diveId, seriesId);
        if (newPrimary != null) {
          await _makeDataSourcePrimary(diveId, newPrimary, now: now);
        }
        await _profileSeries.activateSeriesForDive(
          diveId: diveId,
          seriesId: seriesId,
          now: now,
        );
      });
      await _refreshDiveAfterProfileSwitch(diveId, now: now);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to activate profile series $seriesId for dive $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The source row that must become primary for [seriesId] to go live, or
  /// null when its owner already is primary, shares the primary's strand
  /// (another segment of the same recording), or no source owns it.
  Future<DiveDataSourcesData?> _sourceToPromoteForSeries(
    String diveId,
    String seriesId,
  ) async {
    final series =
        await (_db.select(_db.diveProfileSeries)
              ..where((t) => t.id.equals(seriesId) & t.diveId.equals(diveId)))
            .getSingleOrNull();
    if (series == null) return null;
    final rows = await _sourceRowsInShownOrder(diveId);
    final owner = owningDataSource(
      sourceId: series.sourceId,
      computerId: series.computerId,
      sources: [for (final row in rows) _mapRowToDataSource(row)],
    );
    if (owner == null || owner.isPrimary) return null;
    final ownerRow = rows.firstWhere((row) => row.id == owner.id);
    final primaryRow = rows.where((row) => row.isPrimary).firstOrNull;
    final strandOf = dataSourceStrandKeysById(rows);
    if (primaryRow != null &&
        strandOf[primaryRow.id] == strandOf[ownerRow.id]) {
      return null;
    }
    return ownerRow;
  }

  /// Deletes the profile revision [seriesId] of [diveId]: its series rows
  /// (tombstoned for sync) and their local history nodes. A revision split
  /// into disjoint segments is one revision, so every segment that goes live
  /// with [seriesId] goes with it (see
  /// [ProfileSeriesRepository.segmentsOfRevision]).
  ///
  /// Throws [ArgumentError] when [seriesId] is not a revision of [diveId], or
  /// when no other revision would remain. Both checks run inside the
  /// transaction that deletes, so two deletes racing on a dive with two
  /// revisions cannot remove both.
  ///
  /// When the deleted revision was live, the newest remaining revision goes
  /// live in its place, and the data source that owns it becomes primary as
  /// [setActiveProfileSeries] does (issue #3067). Profile events and gas
  /// switches belong to the dive, not to a series, so they stay.
  Future<void> deleteProfileSeriesWithHistoryForDive(
    String diveId,
    String seriesId,
  ) async {
    _log.info('Deleting profile series $seriesId for dive $diveId');
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        final revisions = await getProfileHistory(diveId);
        final segments = await _profileSeries.segmentsOfRevision(
          diveId,
          seriesId,
        );
        if (segments.isEmpty || !revisions.any((r) => r.seriesId == seriesId)) {
          throw ArgumentError(
            'Series $seriesId not found in revisions for dive $diveId',
          );
        }
        final segmentIds = {for (final row in segments) row.id};
        final remaining = [
          for (final r in revisions)
            if (!segmentIds.contains(r.seriesId)) r,
        ];
        if (remaining.isEmpty) {
          throw ArgumentError(
            'Cannot delete the only profile revision. At least 1 revision '
            'must remain.',
          );
        }

        if (segments.any((row) => row.isPrimary)) {
          // History is newest first.
          final replacement = remaining.first.seriesId;
          final newPrimary = await _sourceToPromoteForSeries(
            diveId,
            replacement,
          );
          if (newPrimary != null) {
            await _makeDataSourcePrimary(diveId, newPrimary, now: now);
          }
          await _profileSeries.activateSeriesForDive(
            diveId: diveId,
            seriesId: replacement,
            now: now,
          );
        }

        for (final id in segmentIds) {
          await _profileSeries.deleteSeriesWithHistory(id);
        }
      });
      await _refreshDiveAfterProfileSwitch(diveId, now: now);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete profile series $seriesId for dive $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Brings the dive in line with a profile that a restore or a revision
  /// switch just made live, as [saveEditedProfileWithKind] does for an edit:
  /// depth stats from the live samples, the safety review dropped so it
  /// recomputes, and the dive stamped for sync.
  Future<void> _refreshDiveAfterProfileSwitch(
    String diveId, {
    required int now,
  }) async {
    final depths = profileDepthSummary(await getDiveProfile(diveId));
    if (depths != null) await _writeDepthSummary(diveId, depths, now: now);
    await SafetyFindingsRepository.clearReviewForDive(
      _db,
      _syncRepository,
      diveId,
    );
    await _syncRepository.markRecordPending(
      entityType: 'dives',
      recordId: diveId,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
  }

  Future<void> _writeDepthSummary(
    String diveId,
    ProfileDepthSummary depths, {
    required int now,
    PrimarySwitchKeeper? keep,
  }) {
    final companion = DivesCompanion(
      maxDepth: Value(depths.maxDepth),
      avgDepth: Value(depths.avgDepth),
      updatedAt: Value(now),
    );
    return (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
      keep?.apply(companion) ?? companion,
    );
  }

  /// What a bulk switch of [diveId] leaves as it is, read now, before the
  /// switch's own writes: the values the diver set by hand, and the ones they
  /// set before marks existed, found against what the dive shows now (issues
  /// #5528 and #6318). [sources] is every source row of the dive in shown
  /// order, [series] every profile series.
  Future<PrimarySwitchKeeper> _switchKeeperOf(
    String diveId,
    List<DiveDataSourcesData> sources,
    List<ProfileSeries> series,
  ) async {
    final stored = await (_db.select(
      _db.dives,
    )..where((t) => t.id.equals(diveId))).getSingle();
    final edited = (await _profileSeries.liveEditIds(diveId)).isNotEmpty;
    final shownRows = shownDataSourceRows(
      sources,
      liveSourceIds: {
        for (final s in series)
          if (s.isPrimary) ?s.sourceId,
      },
    );
    final shown = wholeRecording(shownRows, series: series);
    DiveDataSourcesData filled(DiveDataSourcesData row) =>
        withDerivedFigures(row, series);
    final recorded = [for (final row in sources) filled(row)];
    final source = filled(shown.source);
    return PrimarySwitchKeeper(
      stored,
      corrected: correctedBeforeSwitch(
        stored,
        shown: source,
        recorded: recorded,
        segments: shown.segmentCount > 1
            ? [for (final row in shownRows) filled(row)]
            : const [],
        averages: shown.segmentCount > 1
            ? [
                for (final row in sources)
                  ?wholeRecording(
                    dataSourceStrandOf(sources, row),
                    series: series,
                  ).source.avgDepth,
              ]
            : const [],
        depthsFromEdit: edited,
      ),
      keepsSurfaceInterval: surfaceIntervalSetByHand(
        stored,
        shown: source,
        recorded: recorded,
      ),
    );
  }

  /// Load downsampled profile points for multiple dives in a single query.
  ///
  /// Returns a map of `diveId` to `List<DiveProfilePoint>` where each profile
  /// is downsampled to at most [maxSamples] evenly-spaced points. This is
  /// used for mini-charts in the dive list to avoid N+1 queries.
  ///
  /// The mini chart is up to 120 logical pixels wide, so 120 samples lands at
  /// roughly one point per pixel — enough resolution to render the dive's
  /// shape (descents, safety stops, multilevel profiles) without spline
  /// smoothing flattening short features.
  ///
  /// Summarises a dive's primary series only when it has any, every series
  /// otherwise. A dive with no series maps to an empty list, so the list can
  /// tell it has no samples from not fetched yet and draw an estimated
  /// outline (#4112); a dive whose every series is unreadable, and every
  /// dive when the read fails, is absent instead, since it may well have
  /// samples. The blobs are decoded, merged and downsampled on a background
  /// isolate ([summarizeSparklinesInBackground]), since a page's worth on
  /// the UI isolate dropped frames mid-scroll (#3506).
  Future<Map<String, List<domain.DiveProfilePoint>>> getBatchProfileSummaries(
    List<String> diveIds, {
    int maxSamples = 120,
  }) async {
    if (diveIds.isEmpty) return {};
    try {
      return await PerfTimer.measure('batchProfileSummaries', () async {
        final rows = await _profileSeries.getRowsForDives(diveIds);
        final summaries = await summarizeSparklinesInBackground(
          rows,
          maxSamples: maxSamples,
        );
        _logUnreadableSeries(summaries.unreadable);
        final withSeries = {for (final row in rows) row.diveId};
        return {
          ...summaries.result,
          for (final id in diveIds)
            if (!withSeries.contains(id)) id: const <domain.DiveProfilePoint>[],
        };
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get batch profiles',
        error: e,
        stackTrace: stackTrace,
      );
      return {};
    }
  }

  /// Whether [diveId] has any stored profile series, readable or not.
  ///
  /// [getDiveById] reads an unreadable series as an empty profile, which
  /// looks like a dive logged without samples; this tells the two apart,
  /// so only the second gets an estimated outline (#4112). It counts rows
  /// without reading a blob.
  Future<bool> hasProfileSeries(String diveId) async {
    try {
      return await _profileSeries.hasAnySeries(diveId);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to check for stored profile series: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Create a new dive
  Future<domain.Dive> createDive(domain.Dive dive) async {
    try {
      _log.info('Creating dive: ${dive.diveNumber ?? "new"}');
      final id = dive.id.isEmpty ? _uuid.v4() : dive.id;
      final now = DateTime.now().millisecondsSinceEpoch;

      // One transaction for the dive and every child it owns. The profile
      // used to be written inside the child batch below and is now a
      // separate series insert, so without this a failing profile write
      // would leave the dive committed with its tanks and weights and no
      // samples, while createDive rethrows and the caller reports that
      // nothing was saved.
      await _db.transaction(() async {
        // A tank may only link a slot on the dive's own trip, and a fill card
        // the dive's diver may use. Checked before the tank rows are written:
        // a link to a missing row would otherwise fail the save on the
        // foreign key. Checked inside the transaction, so neither can go, nor
        // a card be unshared, between the check and the write. The trip
        // resolves as the row write resolves it, since the editor saves
        // Dive(trip: selected) with a null tripId.
        final validSlots = await tripCylinderIdsForTrip(
          _db,
          dive.tripId ?? dive.trip?.id,
        );
        final cardLinks = await loadFillCardLinkCheck(
          _db,
          diverId: dive.diverId,
        );
        await _db
            .into(_db.dives)
            .insert(
              DivesCompanion(
                id: Value(id),
                diverId: Value(dive.diverId),
                diveNumber: Value(dive.diveNumber),
                diveDateTime: Value(dive.dateTime.millisecondsSinceEpoch),
                entryTime: Value(dive.entryTime?.millisecondsSinceEpoch),
                exitTime: Value(dive.exitTime?.millisecondsSinceEpoch),
                bottomTime: Value(dive.bottomTime?.inSeconds),
                runtime: Value(dive.runtime?.inSeconds),
                maxDepth: Value(dive.maxDepth),
                avgDepth: Value(dive.avgDepth),
                waterTemp: Value(dive.waterTemp),
                airTemp: Value(dive.airTemp),
                visibilityMeters: Value(dive.visibilityMeters),
                // One visibility shape per dive (issue #3226): a measured distance
                // wins over a range, and either supersedes the legacy bucket.
                // Value(null) rather than Value.absent(): absent() preserves the
                // existing column on a companion write, which would leave the dive
                // carrying two shapes.
                visibilityMinMeters: Value(
                  dive.visibilityMeters == null
                      ? dive.visibilityMinMeters
                      : null,
                ),
                visibilityMaxMeters: Value(
                  dive.visibilityMeters == null
                      ? dive.visibilityMaxMeters
                      : null,
                ),
                visibility:
                    dive.visibilityMeters != null ||
                        dive.visibilityRange != null
                    ? const Value(null)
                    : Value(dive.visibility?.name),
                diveType: Value(dive.diveTypeId),
                buddy: Value(dive.buddy),
                diveMaster: Value(dive.diveMaster),
                diveOperator: Value(dive.diveOperator),
                boatName: Value(dive.boatName),
                boatCaptain: Value(dive.boatCaptain),
                surfaceConditions: Value(dive.surfaceConditions),
                diverRole: Value(DiveRoleSet.primary(dive.diverRoleIds)),
                notes: Value(dive.notes),
                name: Value(dive.name),
                siteId: Value(dive.site?.id),
                diveCenterId: Value(dive.diveCenter?.id),
                tripId: Value(dive.tripId ?? dive.trip?.id),
                rating: Value(dive.rating),
                // Conditions fields
                currentDirection: Value(dive.currentDirection?.name),
                currentStrength: Value(dive.currentStrength?.name),
                swellHeight: Value(dive.swellHeight),
                // One swell shape per dive (issue #5197): a height wins over
                // a range, written as Value(null) for the same reason as
                // visibility above.
                swellMinMeters: Value(
                  dive.swellHeight == null ? dive.swellMinMeters : null,
                ),
                swellMaxMeters: Value(
                  dive.swellHeight == null ? dive.swellMaxMeters : null,
                ),
                entryMethod: Value(dive.entryMethod?.name),
                exitMethod: Value(dive.exitMethod?.name),
                waterType: Value(dive.waterType?.name),
                exposureProtection: Value(dive.exposureProtection?.name),
                altitude: Value(dive.altitude),
                surfacePressure: Value(dive.surfacePressure),
                // Entry/exit GPS (previously dropped on create, so file-imported
                // dives never became eligible for site matching).
                entryLatitude: Value(dive.entryLocation?.latitude),
                entryLongitude: Value(dive.entryLocation?.longitude),
                exitLatitude: Value(dive.exitLocation?.latitude),
                exitLongitude: Value(dive.exitLocation?.longitude),
                // Weather conditions
                windSpeed: Value(dive.windSpeed),
                windDirection: Value(dive.windDirection?.name),
                cloudCover: Value(dive.cloudCover?.name),
                precipitation: Value(dive.precipitation?.name),
                weatherConditions: Value(
                  encodeWeatherConditions(dive.weatherConditions),
                ),
                humidity: Value(dive.humidity),
                weatherDescription: Value(dive.weatherDescription),
                weatherCode: Value(dive.weatherCode),
                weatherSource: Value(dive.weatherSource?.name),
                weatherFetchedAt: Value(weatherStamp(dive.weatherFetchedAt)),
                // Surface interval and deco settings
                surfaceIntervalSeconds: Value(dive.surfaceInterval?.inSeconds),
                gradientFactorLow: Value(dive.gradientFactorLow),
                gradientFactorHigh: Value(dive.gradientFactorHigh),
                decoAlgorithm: Value(dive.decoAlgorithm),
                decoConservatism: Value(dive.decoConservatism),
                computerTissueJson: Value(dive.computerTissue?.encode()),
                diveComputerModel: Value(dive.diveComputerModel),
                diveComputerSerial: Value(dive.diveComputerSerial),
                diveComputerFirmware: Value(dive.diveComputerFirmware),
                // Weight system fields
                weightAmount: Value(dive.weightAmount),
                weightType: Value(dive.weightType?.name),
                weightingFeedback: Value(dive.weightingFeedback?.name),
                weightingFeedbackKg: Value(dive.weightingFeedbackKg),
                cost: Value(dive.cost),
                costCurrency: Value(dive.costCurrency),
                // Favorite flag
                isFavorite: Value(dive.isFavorite),
                excludedFromStats: Value(dive.excludedFromStats),
                excludedFromGasStats: Value(dive.excludedFromGasStats),
                recordingValidity: Value(dive.recordingValidity.name),
                // A restored backup brings the diver-owned switch list
                // flag with it (issue #32); an edit never rewrites it.
                gasSwitchesEdited: Value(dive.gasSwitchesEdited),
                // And the values the diver set by hand (issue #4909).
                handSetFields: Value(dive.handSetFields),
                // As is the media time shift (issue #4539).
                mediaTimeOffsetSeconds: Value(dive.mediaTimeOffsetSeconds),
                // CCR/SCR rebreather fields (v1.5)
                diveMode: Value(dive.diveMode.code),
                setpointLow: Value(dive.setpointLow),
                setpointHigh: Value(dive.setpointHigh),
                setpointDeco: Value(dive.setpointDeco),
                scrType: Value(dive.scrType?.code),
                scrInjectionRate: Value(dive.scrInjectionRate),
                scrAdditionRatio: Value(dive.scrAdditionRatio),
                scrOrificeSize: Value(dive.scrOrificeSize),
                assumedVo2: Value(dive.assumedVo2),
                diluentO2: Value(dive.diluentGas?.o2),
                diluentHe: Value(dive.diluentGas?.he),
                loopO2Min: Value(dive.loopO2Min),
                loopO2Max: Value(dive.loopO2Max),
                loopO2Avg: Value(dive.loopO2Avg),
                loopVolume: Value(dive.loopVolume),
                scrubberType: Value(dive.scrubber?.type),
                scrubberDurationMinutes: Value(dive.scrubber?.ratedMinutes),
                scrubberRemainingMinutes: Value(
                  dive.scrubber?.remainingMinutes,
                ),
                // Dive planner (v1.5)
                // Never both (issue #637): a draft happened, so it wins.
                isPlanned: Value(dive.isPlanned && !dive.isDraft),
                isDraft: Value(dive.isDraft),
                outingId: Value(dive.outingId),
                // Training course (v1.5)
                courseId: Value(dive.courseId),
                // Import source tracking
                importSource: Value(dive.importSource),
                importId: Value(dive.importId),
                importVersion: const Value(1),
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
            );
        await _syncRepository.markRecordPending(
          entityType: 'dives',
          recordId: id,
          localUpdatedAt: now,
        );
        await _replaceDiveTypeRows(id, dive.diveTypeIds, now);
        await _courseLinks.writeCourseSet(id, dive.courseIds, now: now);
        await _roleLinks.writeDiverRoles(id, dive.diverRoleIds, now: now);

        // Child ids are resolved before the batch rather than inside it:
        // _db.batch takes a synchronous closure, so an id minted in there is
        // unreachable from the async markRecordPending calls below and the
        // rows would only ever publish on a full base export.
        final tankIds = [
          for (final tank in dive.tanks)
            tank.id.isNotEmpty ? tank.id : _uuid.v4(),
        ];
        final weightIds = [
          for (final weight in dive.weights)
            weight.id.isNotEmpty ? weight.id : _uuid.v4(),
        ];
        final customFieldIds = [
          for (final field in dive.customFields)
            field.id.isNotEmpty ? field.id : _uuid.v4(),
        ];

        // Batch insert all child records for performance
        // Profile points, tanks, weights, and equipment are inserted in a single
        // transaction, which is ~100x faster than individual inserts.
        await _db.batch((batch) {
          // Insert tanks (preserve provided IDs if not empty, otherwise generate)
          for (var i = 0; i < dive.tanks.length; i++) {
            final tank = dive.tanks[i];
            final regs = _regulatorValues(tank);
            final card = cardLinks.resolve(
              cardId: tank.fillCardId,
              fills: tank.fillCardFills,
            );
            batch.insert(
              _db.diveTanks,
              // A hose row stores no cylinder data (issue #5753).
              withHoseRowRule(
                DiveTanksCompanion(
                  id: Value(tankIds[i]),
                  diveId: Value(id),
                  volume: Value(tank.volume),
                  workingPressure: Value(tank.workingPressure),
                  startPressure: Value(tank.startPressure),
                  endPressure: Value(tank.endPressure),
                  o2Percent: Value(tank.gasMix.o2),
                  hePercent: Value(tank.gasMix.he),
                  tankOrder: Value(tank.order),
                  tankRole: Value(tank.role.name),
                  // Whoever built the tank says where its role came from:
                  // null for one the diver made (issue #2595).
                  roleSource: Value(tank.roleSource?.name),
                  tankMaterial: Value(tank.material?.name),
                  tankName: Value(tank.name),
                  presetName: Value(tank.presetName),
                  computerId: Value(tank.computerId),
                  transmitterSerial: Value(tank.transmitterSerial),
                  regulatorEquipmentId: regs.first,
                  extraRegulatorIds: regs.extras,
                  tripCylinderId: Value(
                    validTripCylinderLink(tank.tripCylinderId, validSlots),
                  ),
                  fillCardId: Value(card.cardId),
                  fillCardFills: Value(card.fills),
                  passportId: Value(tank.passportId),
                  twinPassportId: Value(tank.twinPassportId),
                  sourceTankIndex: Value(tank.sourceTankIndex),
                  sharedComputerIds: Value(
                    encodeSharedComputerIds(tank.sharedComputerIds),
                  ),
                  // What the source log recorded (issue #1496).
                  usageDuration: Value(tank.usageDuration?.inSeconds),
                  surfaceBreathingDuration: Value(
                    tank.surfaceBreathingDuration?.inSeconds,
                  ),
                  // A restored backup brings the values the diver set by
                  // hand with it (issue #5057); an edit never rewrites them.
                  handSetFields: Value(tank.handSetFields),
                ),
              ),
            );
          }

          // Insert weights
          for (var i = 0; i < dive.weights.length; i++) {
            final weight = dive.weights[i];
            batch.insert(
              _db.diveWeights,
              DiveWeightsCompanion(
                id: Value(weightIds[i]),
                diveId: Value(id),
                weightType: Value(weight.weightType.name),
                amountKg: Value(weight.amountKg),
                notes: Value(weight.notes),
                label: Value(normalizeWeightLabel(weight.label)),
                side: Value(weight.side?.name),
                createdAt: Value(now),
              ),
            );
          }

          // Insert custom fields
          for (var i = 0; i < dive.customFields.length; i++) {
            final field = dive.customFields[i];
            batch.insert(
              _db.diveCustomFields,
              DiveCustomFieldsCompanion(
                id: Value(customFieldIds[i]),
                diveId: Value(id),
                fieldKey: Value(field.key),
                fieldValue: Value(field.value),
                sortOrder: Value(field.sortOrder),
                createdAt: Value(now),
              ),
            );
          }

          // Insert equipment associations with their provenance.
          for (final g in dive.gear) {
            batch.insert(
              _db.diveEquipment,
              DiveEquipmentCompanion(
                diveId: Value(id),
                equipmentId: Value(g.item.id),
                viaEquipmentId: Value(g.viaEquipmentId),
                viaSetId: Value(g.viaSetId),
              ),
            );
          }
        });

        // The rows above were batched, so nothing in the closure could mark
        // them. Mark them here, like updateDive does, so a new dive's tanks,
        // weights, custom fields and gear reach peers incrementally instead
        // of waiting for a full snapshot.
        for (final tankId in tankIds) {
          await _syncRepository.markRecordPending(
            entityType: 'diveTanks',
            recordId: tankId,
            localUpdatedAt: now,
          );
        }
        for (final weightId in weightIds) {
          await _syncRepository.markRecordPending(
            entityType: 'diveWeights',
            recordId: weightId,
            localUpdatedAt: now,
          );
        }
        for (final fieldId in customFieldIds) {
          await _syncRepository.markRecordPending(
            entityType: 'diveCustomFields',
            recordId: fieldId,
            localUpdatedAt: now,
          );
        }
        for (final g in dive.gear) {
          await _syncRepository.markRecordPending(
            entityType: 'diveEquipment',
            recordId: '$id|${g.item.id}',
            localUpdatedAt: now,
          );
        }

        // Profile samples: one packed primary series with no computer and no
        // source, the same identity the legacy rows carried for a manual dive.
        if (dive.profile.isNotEmpty) {
          await _profileSeries.insertSeries(
            diveId: id,
            // The dive's first profile, so not an edit (issue #4386).
            isEdit: false,
            samples: [
              for (final point in dive.profile) profileSampleFromPoint(point),
            ],
            now: now,
          );
        }
        // Its data source, and the link to a computer it only names, are the
        // caller's to write. One that writes neither leaves them to the data
        // repairs (issue #6053).
        if (dive.profile.isNotEmpty ||
            (dive.diveComputerModel?.trim().isNotEmpty ?? false)) {
          await RepairDebt.leaveToNextOpen(_db);
        }

        // Insert tag associations
        if (dive.tags.isNotEmpty) {
          await _tagRepository.setTagsForDive(id, dive.tags);
        }
      });

      SyncEventBus.notifyLocalChange();
      _log.info('Created dive with id: $id');
      return dive.copyWith(id: id);
    } catch (e, stackTrace) {
      _log.error('Failed to create dive', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// Update an existing dive
  Future<void> updateDive(domain.Dive dive) async {
    try {
      _log.info('Updating dive: ${dive.id}');

      // Validate that all tanks have non-empty IDs on update to prevent data loss
      // (If a tank ID is empty, it would generate a new UUID and cause the old tank to be deleted)
      final emptyTankIndices = dive.tanks
          .asMap()
          .entries
          .where((e) => e.value.id.isEmpty)
          .map((e) => e.key);
      if (emptyTankIndices.isNotEmpty) {
        throw ArgumentError(
          'Cannot update dive: tank(s) at index(es) ${emptyTankIndices.join(', ')} '
          'have empty IDs. All tanks must have valid IDs when updating a dive.',
        );
      }

      final now = DateTime.now().millisecondsSinceEpoch;

      // One transaction for the dive and every child it owns, the way
      // createDive already does it. Without one, a throw partway through
      // left the dive committed with some children rewritten and others
      // not, and the gear write was the worst of them: it deletes the rows
      // it is replacing before inserting the replacements one at a time, so
      // a failure mid-loop kept a strict PREFIX of the diver's gear. The
      // next read then reported that truncation as the truth, and a retry
      // saved it (#1720).
      await _db.transaction(() async {
        // A tank may only link a slot on the dive's own trip, and a fill card
        // the dive's diver may use. Checked before the tank rows are written:
        // a link to a missing row would otherwise fail the save on the
        // foreign key. Checked inside the transaction, so neither can go, nor
        // a card be unshared, between the check and the write. The trip
        // resolves as the row write resolves it, since the editor saves
        // Dive(trip: selected) with a null tripId.
        final validSlots = await tripCylinderIdsForTrip(
          _db,
          dive.tripId ?? dive.trip?.id,
        );
        final cardLinks = await loadFillCardLinkCheck(
          _db,
          diverId: dive.diverId,
        );
        await (_db.update(_db.dives)..where((t) => t.id.equals(dive.id))).write(
          DivesCompanion(
            diverId: Value(dive.diverId),
            diveNumber: Value(dive.diveNumber),
            diveDateTime: Value(dive.dateTime.millisecondsSinceEpoch),
            entryTime: Value(dive.entryTime?.millisecondsSinceEpoch),
            exitTime: Value(dive.exitTime?.millisecondsSinceEpoch),
            bottomTime: Value(dive.bottomTime?.inSeconds),
            runtime: Value(dive.runtime?.inSeconds),
            maxDepth: Value(dive.maxDepth),
            avgDepth: Value(dive.avgDepth),
            waterTemp: Value(dive.waterTemp),
            airTemp: Value(dive.airTemp),
            visibilityMeters: Value(dive.visibilityMeters),
            // One visibility shape per dive (issue #3226): a measured distance
            // wins over a range, and either supersedes the legacy bucket.
            // Value(null) rather than Value.absent(): absent() preserves the
            // existing column on a companion write, which would leave the dive
            // carrying two shapes.
            visibilityMinMeters: Value(
              dive.visibilityMeters == null ? dive.visibilityMinMeters : null,
            ),
            visibilityMaxMeters: Value(
              dive.visibilityMeters == null ? dive.visibilityMaxMeters : null,
            ),
            visibility:
                dive.visibilityMeters != null || dive.visibilityRange != null
                ? const Value(null)
                : Value(dive.visibility?.name),
            diveType: Value(dive.diveTypeId),
            buddy: Value(dive.buddy),
            diveMaster: Value(dive.diveMaster),
            diveOperator: Value(dive.diveOperator),
            boatName: Value(dive.boatName),
            boatCaptain: Value(dive.boatCaptain),
            surfaceConditions: Value(dive.surfaceConditions),
            diverRole: Value(DiveRoleSet.primary(dive.diverRoleIds)),
            notes: Value(dive.notes),
            name: Value(dive.name),
            siteId: Value(dive.site?.id),
            diveCenterId: Value(dive.diveCenter?.id),
            tripId: Value(dive.tripId ?? dive.trip?.id),
            rating: Value(dive.rating),
            // Conditions fields
            currentDirection: Value(dive.currentDirection?.name),
            currentStrength: Value(dive.currentStrength?.name),
            swellHeight: Value(dive.swellHeight),
            // One swell shape per dive (issue #5197).
            swellMinMeters: Value(
              dive.swellHeight == null ? dive.swellMinMeters : null,
            ),
            swellMaxMeters: Value(
              dive.swellHeight == null ? dive.swellMaxMeters : null,
            ),
            entryMethod: Value(dive.entryMethod?.name),
            exitMethod: Value(dive.exitMethod?.name),
            waterType: Value(dive.waterType?.name),
            exposureProtection: Value(dive.exposureProtection?.name),
            altitude: Value(dive.altitude),
            surfacePressure: Value(dive.surfacePressure),
            // Weather conditions
            windSpeed: Value(dive.windSpeed),
            windDirection: Value(dive.windDirection?.name),
            cloudCover: Value(dive.cloudCover?.name),
            precipitation: Value(dive.precipitation?.name),
            weatherConditions: Value(
              encodeWeatherConditions(dive.weatherConditions),
            ),
            humidity: Value(dive.humidity),
            weatherDescription: Value(dive.weatherDescription),
            weatherCode: Value(dive.weatherCode),
            weatherSource: Value(dive.weatherSource?.name),
            weatherFetchedAt: Value(weatherStamp(dive.weatherFetchedAt)),
            // Surface interval and deco settings
            surfaceIntervalSeconds: Value(dive.surfaceInterval?.inSeconds),
            gradientFactorLow: Value(dive.gradientFactorLow),
            gradientFactorHigh: Value(dive.gradientFactorHigh),
            decoAlgorithm: Value(dive.decoAlgorithm),
            decoConservatism: Value(dive.decoConservatism),
            computerTissueJson: Value(dive.computerTissue?.encode()),
            diveComputerModel: Value(dive.diveComputerModel),
            diveComputerSerial: Value(dive.diveComputerSerial),
            diveComputerFirmware: Value(dive.diveComputerFirmware),
            // Weight system fields
            weightAmount: Value(dive.weightAmount),
            weightType: Value(dive.weightType?.name),
            weightingFeedback: Value(dive.weightingFeedback?.name),
            weightingFeedbackKg: Value(dive.weightingFeedbackKg),
            cost: Value(dive.cost),
            costCurrency: Value(dive.costCurrency),
            // Favorite flag
            isFavorite: Value(dive.isFavorite),
            excludedFromStats: Value(dive.excludedFromStats),
            excludedFromGasStats: Value(dive.excludedFromGasStats),
            recordingValidity: Value(dive.recordingValidity.name),
            // CCR/SCR rebreather fields (v1.5)
            diveMode: Value(dive.diveMode.code),
            setpointLow: Value(dive.setpointLow),
            setpointHigh: Value(dive.setpointHigh),
            setpointDeco: Value(dive.setpointDeco),
            scrType: Value(dive.scrType?.code),
            scrInjectionRate: Value(dive.scrInjectionRate),
            scrAdditionRatio: Value(dive.scrAdditionRatio),
            scrOrificeSize: Value(dive.scrOrificeSize),
            assumedVo2: Value(dive.assumedVo2),
            diluentO2: Value(dive.diluentGas?.o2),
            diluentHe: Value(dive.diluentGas?.he),
            loopO2Min: Value(dive.loopO2Min),
            loopO2Max: Value(dive.loopO2Max),
            loopO2Avg: Value(dive.loopO2Avg),
            loopVolume: Value(dive.loopVolume),
            scrubberType: Value(dive.scrubber?.type),
            scrubberDurationMinutes: Value(dive.scrubber?.ratedMinutes),
            scrubberRemainingMinutes: Value(dive.scrubber?.remainingMinutes),
            // Dive planner (v1.5)
            // Never both (issue #637): a draft happened, so it wins.
            isPlanned: Value(dive.isPlanned && !dive.isDraft),
            isDraft: Value(dive.isDraft),
            outingId: Value(dive.outingId),
            // Training course (v1.5)
            courseId: Value(dive.courseId),
            // Import source tracking
            importSource: Value(dive.importSource),
            importId: Value(dive.importId),
            updatedAt: Value(now),
          ),
        );
        await _syncRepository.markRecordPending(
          entityType: 'dives',
          recordId: dive.id,
          localUpdatedAt: now,
        );
        await _replaceDiveTypeRows(dive.id, dive.diveTypeIds, now);
        await _courseLinks.writeCourseSet(dive.id, dive.courseIds, now: now);
        await _roleLinks.writeDiverRoles(dive.id, dive.diverRoleIds, now: now);

        // Update tanks:
        // Try to match existing tanks by ID to do updates instead of delete+insert when possible,
        // to preserve sync records and avoid unnecessary deletions/insertions in the sync engine.
        // Delete tanks that are no longer present.
        // This is more complex but should result in better sync behavior and performance when tanks
        // are edited but not completely changed (which is more likely).

        // Get existing tank IDs for this dive
        final existingTankRows = await (_db.select(
          _db.diveTanks,
        )..where((t) => t.diveId.equals(dive.id))).get();
        final existingTankIds = existingTankRows.map((t) => t.id).toSet();
        final storedRoles = {
          for (final row in existingTankRows) row.id: row.tankRole,
        };
        final storedCards = {
          for (final row in existingTankRows) row.id: row.fillCardId,
        };
        final updatedTankIds = <String>{};

        // Update or insert tanks
        for (final tank in dive.tanks) {
          // Tank ID is guaranteed to be non-empty by validation at start of method
          final tankId = tank.id;
          updatedTankIds.add(tankId);
          final regs = _regulatorValues(tank);
          final card = cardLinks.resolve(
            cardId: tank.fillCardId,
            fills: tank.fillCardFills,
            stored: storedCards[tankId],
          );

          if (existingTankIds.contains(tankId)) {
            // Update existing tank
            await (_db.update(
              _db.diveTanks,
            )..where((t) => t.id.equals(tankId))).write(
              // A hose row stores no cylinder data (issue #5753).
              withHoseRowRule(
                DiveTanksCompanion(
                  volume: Value(tank.volume),
                  workingPressure: Value(tank.workingPressure),
                  startPressure: Value(tank.startPressure),
                  endPressure: Value(tank.endPressure),
                  o2Percent: Value(tank.gasMix.o2),
                  hePercent: Value(tank.gasMix.he),
                  tankOrder: Value(tank.order),
                  tankRole: Value(tank.role.name),
                  // A role the diver changed is theirs, whatever the computer
                  // read off the transmitter's name (issue #2595); one left
                  // alone keeps its source, so the rebuilt tank need not carry
                  // it.
                  roleSource: storedRoles[tankId] != tank.role.name
                      ? const Value(null)
                      : const Value.absent(),
                  tankMaterial: Value(tank.material?.name),
                  tankName: Value(tank.name),
                  presetName: Value(tank.presetName),
                  // computerId and transmitterSerial are computer-owned identity
                  // and deliberately not written here: edit flows rebuild the
                  // tank field by field, and a rebuild that forgot them must not
                  // wipe what the download recorded. The recorded usage
                  // duration (#1496) is import-owned for the same reason.
                  // The regulator link is user-authored, unlike the two above,
                  // so an edit does write it.
                  regulatorEquipmentId: regs.first,
                  extraRegulatorIds: regs.extras,
                  // The slot link is user-authored like the regulator, so an
                  // edit writes it; every rebuild site must carry it.
                  tripCylinderId: Value(
                    validTripCylinderLink(tank.tripCylinderId, validSlots),
                  ),
                  fillCardId: Value(card.cardId),
                  fillCardFills: Value(card.fills),
                  // The tagged cylinder is user-authored like the slot, so an
                  // edit writes it (issue #2650).
                  passportId: Value(tank.passportId),
                  twinPassportId: Value(tank.twinPassportId),
                  // Minutes the diver entered for breathing at the surface
                  // (issue #2930): user-authored, so an edit writes them.
                  surfaceBreathingDuration: Value(
                    tank.surfaceBreathingDuration?.inSeconds,
                  ),
                ),
              ),
            );
            // Log as pending update (assuming sync handles updates)
            await _syncRepository.markRecordPending(
              entityType: 'diveTanks',
              recordId: tankId,
              localUpdatedAt: now,
            );
          } else {
            // Insert new tank
            await _db
                .into(_db.diveTanks)
                .insert(
                  withHoseRowRule(
                    DiveTanksCompanion(
                      id: Value(tankId),
                      diveId: Value(dive.id),
                      volume: Value(tank.volume),
                      workingPressure: Value(tank.workingPressure),
                      startPressure: Value(tank.startPressure),
                      endPressure: Value(tank.endPressure),
                      o2Percent: Value(tank.gasMix.o2),
                      hePercent: Value(tank.gasMix.he),
                      tankOrder: Value(tank.order),
                      tankRole: Value(tank.role.name),
                      // As in createDive: a tank the diver added carries none,
                      // a downloaded one appended by a fill carries its own.
                      roleSource: Value(tank.roleSource?.name),
                      tankMaterial: Value(tank.material?.name),
                      tankName: Value(tank.name),
                      presetName: Value(tank.presetName),
                      computerId: Value(tank.computerId),
                      transmitterSerial: Value(tank.transmitterSerial),
                      regulatorEquipmentId: regs.first,
                      extraRegulatorIds: regs.extras,
                      tripCylinderId: Value(
                        validTripCylinderLink(tank.tripCylinderId, validSlots),
                      ),
                      fillCardId: Value(card.cardId),
                      fillCardFills: Value(card.fills),
                      passportId: Value(tank.passportId),
                      twinPassportId: Value(tank.twinPassportId),
                      sourceTankIndex: Value(tank.sourceTankIndex),
                      sharedComputerIds: Value(
                        encodeSharedComputerIds(tank.sharedComputerIds),
                      ),
                      usageDuration: Value(tank.usageDuration?.inSeconds),
                      surfaceBreathingDuration: Value(
                        tank.surfaceBreathingDuration?.inSeconds,
                      ),
                    ),
                  ),
                );
            await _syncRepository.markRecordPending(
              entityType: 'diveTanks',
              recordId: tankId,
              localUpdatedAt: now,
            );
          }
        }

        // Delete tanks that are no longer present
        // This will cascade to both tank_pressure_series and gas_switches for removed tanks
        final tanksToDelete = existingTankIds.difference(updatedTankIds);
        // A cylinder the diver removed stays removed through a resync or
        // re-parse that still reads it (issue #5520).
        if (tanksToDelete.isNotEmpty) {
          await recordRemovedCylinders(
            _db,
            _syncRepository,
            diveId: dive.id,
            rows: await (_db.select(
              _db.diveTanks,
            )..where((t) => t.id.isIn(tanksToDelete))).get(),
            now: now,
          );
        }
        for (final tankId in tanksToDelete) {
          // SQLite cascades the cylinder's gas switches without Drift seeing
          // a write, so their tombstones are logged here, whichever computer
          // they belong to (issue #32); without them a peer keeps the rows.
          final cascadedSwitches = await (_db.select(
            _db.gasSwitches,
          )..where((t) => t.tankId.equals(tankId))).get();
          await (_db.delete(
            _db.diveTanks,
          )..where((t) => t.id.equals(tankId))).go();
          await _syncRepository.logDeletion(
            entityType: 'diveTanks',
            recordId: tankId,
          );
          await _syncRepository.logDeletions(
            entityType: 'gasSwitches',
            recordIds: cascadedSwitches.map((s) => s.id),
          );
        }

        // Weights: a diff keyed by row id, so an unchanged row is neither
        // tombstoned nor re-marked pending (issue #1727).
        await _writeWeightDiff(dive.id, dive.weights, now);

        // Equipment: a diff keyed by equipment id, shared with the bulk
        // operations, so an unchanged row is neither tombstoned nor
        // re-marked pending (issue #1487).
        final desiredGear = [for (final g in dive.gear) g.provenance];
        await _writeGearDiff(dive.id, desiredGear, now);

        // Custom fields: the same id-keyed diff, for the same reason.
        await _writeCustomFieldDiff(dive.id, dive.customFields, now);

        // Update tags
        await _tagRepository.setTagsForDive(dive.id, dive.tags);
      });

      SyncEventBus.notifyLocalChange();
      _log.info('Updated dive: ${dive.id}');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update dive: ${dive.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Cascade a dying dive's media (orphan-prevention spec 4.2): dive-only
  /// non-library rows die with the dive (rows + tombstones + blob-delete
  /// intents via the coordinator's enqueue-before-delete path); site-linked
  /// and library-level rows survive with diveId nulled and HLC-stamped.
  ///
  /// Deliberately NOT wrapped in a transaction with the dive delete: the
  /// coordinator's queue writes live in another database, and every step is
  /// individually idempotent/tombstoned - a crash between cascade and dive
  /// delete leaves a re-deletable dive, never an orphan. Merge and
  /// consolidation services reassign media to the surviving dive BEFORE
  /// deleting sources, so this sees no doomed media for merged-away dives.
  ///
  /// [holdRemoteDelete] is for a delete the diver can still undo: see
  /// [MediaDeletionCoordinator.deleteMediaItems].
  Future<void> _cascadeMediaForDiveDeletion(
    List<String> ids, {
    bool holdRemoteDelete = false,
  }) async {
    final split = await _mediaRepository.partitionMediaForDiveDeletion(ids);
    if (split.doomed.isNotEmpty) {
      // Items, not ids: the partition already read these rows, and the
      // blob-delete intent needs exactly the fields it carries.
      await _mediaDeletionCoordinator.deleteMediaItems(
        split.doomed,
        holdRemoteDelete: holdRemoteDelete,
      );
    }
    if (split.unlinkIds.isNotEmpty) {
      await _mediaRepository.unlinkMediaFromDeletedDives(split.unlinkIds, ids);
    }
  }

  /// Deletes the dive rows (their children cascade), first clearing the
  /// dive plans built from or linked to them: those links have no ON DELETE
  /// action and would fail the delete. One transaction, so a failed delete
  /// leaves the plans linked. Chunked, so "select all" on a logbook past
  /// SQLite's bound-variable limit still deletes (issue #1953).
  Future<void> _deleteDiveRows(
    List<String> ids, {
    required bool deleteDocuments,
  }) => _db.transaction(() async {
    await clearPlanLinksToDives(
      _db,
      _syncRepository,
      ids,
      now: DateTime.now().millisecondsSinceEpoch,
    );
    // The dives' documents go with them, tombstoned (issue #2613). A merge
    // re-points them to the merged dive first, so it never loses them here.
    // A restore-safe delete (a merge undo) leaves them to the FK's SET NULL
    // and points them back at the restored dives itself, as it does media.
    if (deleteDocuments) {
      for (final chunk in seriesIdChunks(ids)) {
        await DocumentRepository().deleteForOwners(
          DocumentOwnerKind.dive,
          chunk,
        );
      }
    }
    await _profileSeries.deleteRevisionsForDives(ids);
    for (final chunk in seriesIdChunks(ids)) {
      await (_db.delete(_db.dives)..where((t) => t.id.isIn(chunk))).go();
    }
  });

  /// Delete a dive.
  ///
  /// [cascadeMedia] is true for user-intent deletions (the dive's media
  /// goes with the dive). Restore/undo flows that re-point media
  /// afterwards (e.g. merge undo) pass false so the cascade cannot eat
  /// rows they are about to restore.
  Future<void> deleteDive(String id, {bool cascadeMedia = true}) async {
    try {
      _log.info('Deleting dive: $id');
      if (cascadeMedia) await _cascadeMediaForDiveDeletion([id]);
      // Check-ins on the dive stay as bench notes; staged, not just nulled.
      await _observationRepository.unlinkFromDeletedDives([id]);
      // Captured before the delete: the nav_tracks.dive_id FK's own SET NULL
      // fires as part of the dive row's removal, so afterwards there is no
      // way to tell which routes it just unlinked from which were already
      // unlinked.
      final linkedRouteIds = await _navTrackRepository.routeIdsLinkedToDive(id);
      await _deleteDiveRows([id], deleteDocuments: cascadeMedia);
      await _navTrackRepository.normalizeAfterDiveDeletion(linkedRouteIds);
      // The FK cascade took this dive's dive_data_sources rows, which may
      // have held the last reference to a stored import file (issue #478).
      // Gated on cascadeMedia for the same reason the media cascade is: a
      // restore-safe delete is about to re-insert source rows naming that
      // file, and reclaiming it here would leave them pointing at nothing.
      if (cascadeMedia) await _importedFileReclaimer.reclaimOrphans();
      await _syncRepository.logDeletion(entityType: 'dives', recordId: id);
      SyncEventBus.notifyLocalChange();
      _log.info('Deleted dive: $id');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete dive: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Bulk delete multiple dives
  /// Returns the list of deleted dive IDs for potential undo
  ///
  /// [holdRemoteMedia] leaves the media's remote blobs alone for now, for a
  /// delete the diver can still undo.
  Future<List<String>> bulkDeleteDives(
    List<String> ids, {
    bool cascadeMedia = true,
    bool holdRemoteMedia = false,
  }) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.bulkDelete,
    body: () => _bulkDeleteDivesInner(
      ids,
      cascadeMedia: cascadeMedia,
      holdRemoteMedia: holdRemoteMedia,
    ),
  );

  Future<List<String>> _bulkDeleteDivesInner(
    List<String> ids, {
    bool cascadeMedia = true,
    bool holdRemoteMedia = false,
  }) async {
    if (ids.isEmpty) return [];

    try {
      _log.info('Bulk deleting ${ids.length} dives');
      // Once each: a single `IN (...)` collapsed a repeated id, but chunked
      // statements can each match it, doubling the rows they return.
      final dives = ids.toSet().toList();
      if (cascadeMedia) {
        await _cascadeMediaForDiveDeletion(
          dives,
          holdRemoteDelete: holdRemoteMedia,
        );
      }
      // Check-ins on the dives stay as bench notes; staged, not just nulled.
      await _observationRepository.unlinkFromDeletedDives(dives);
      // See deleteDive: must be captured before the delete removes the
      // dives that the nav_tracks.dive_id FK's SET NULL is about to unlink.
      final linkedRouteIds = await _navTrackRepository.routeIdsLinkedToDives(
        dives,
      );
      await _deleteDiveRows(dives, deleteDocuments: cascadeMedia);
      await _navTrackRepository.normalizeAfterDiveDeletion(linkedRouteIds);
      // See deleteDive: the cascade may have orphaned a stored import file.
      if (cascadeMedia) await _importedFileReclaimer.reclaimOrphans();
      // One transaction for every tombstone, not one per dive.
      await _syncRepository.logDeletions(entityType: 'dives', recordIds: dives);
      SyncEventBus.notifyLocalChange();
      _log.info('Bulk deleted ${ids.length} dives');
      return ids;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to bulk delete dives',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get dives by their IDs (for undo functionality), newest first.
  ///
  /// Read in chunks, since the list view's bulk delete reads every selected
  /// dive first (issue #1953), and sorted here because no one statement
  /// sees them all. A repeated id is read once, as one `IN (...)` read it.
  Future<List<domain.Dive>> getDivesByIds(List<String> ids) async {
    if (ids.isEmpty) return [];

    try {
      final rows = <Dive>[];
      for (final chunk in seriesIdChunks(ids.toSet().toList())) {
        rows.addAll(
          await (_db.select(_db.dives)..where((t) => t.id.isIn(chunk))).get(),
        );
      }
      rows.sort(_newestFirst);
      return await Future.wait(rows.map(_mapRowToDive));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives by ids',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// [getDivesByIds] for a screen that lists dives rather than drawing them
  /// (issue #3831): the same dives in the same order with
  /// [domain.Dive.buddies] loaded, read in a fixed set of statements per
  /// [chunkSize] ids instead of a full set per dive, with no series decoded.
  ///
  /// Every value matches [getDivesByIds]. A dive whose row leaves one to its
  /// samples ([_diveIdsNeedingSamples]) goes through [_mapRowToDive] alone,
  /// so such a dive costs what it always did and the rest cost almost
  /// nothing. [domain.Dive.profile] is therefore empty on nearly every dive
  /// returned: never draw it, or derive anything else from it, here.
  ///
  /// [offUiIsolate] decodes each such dive's samples on a background isolate,
  /// as [getDiveById] does. It suits a read of a handful of dives, such as
  /// Home's cards (issue #4251); a bulk read leaves it off, since it starts
  /// one isolate per dive at once (see [_reduceRows]).
  Future<List<domain.Dive>> getDivesByIdsWithoutSamples(
    List<String> ids, {
    bool offUiIsolate = false,
    @visibleForTesting int chunkSize = kSeriesIdChunkSize,
  }) async {
    if (ids.isEmpty) return [];

    try {
      return await PerfTimer.measure('getDivesByIdsWithoutSamples', () async {
        final rows = <Dive>[];
        final divesById = <String, domain.Dive>{};
        for (final chunk in seriesIdChunks(
          ids.toSet().toList(),
          size: chunkSize,
        )) {
          final chunkRows = await (_db.select(
            _db.dives,
          )..where((t) => t.id.isIn(chunk))).get();
          final needSamples = await _diveIdsNeedingSamples(chunk);
          final lean = [
            for (final row in chunkRows)
              if (!needSamples.contains(row.id)) row,
          ];
          final sampled = await Future.wait(
            chunkRows
                .where((r) => needSamples.contains(r.id))
                .map((r) => _mapRowToDive(r, offUiIsolate: offUiIsolate)),
          );
          final chunkDives = [
            ...await _mapRowsWithPreloadedData(lean),
            // [_mapRowToDive] leaves the buddy junction unloaded.
            ...await _buddyRepository.withBuddies(sampled),
          ];
          rows.addAll(chunkRows);
          divesById.addAll({for (final dive in chunkDives) dive.id: dive});
        }
        rows.sort(_newestFirst);
        return [for (final row in rows) divesById[row.id]!];
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives without samples',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Which of [diveIds] leave a shown value to their samples, in one statement
  /// that reads no series blob. Each arm is a fallback in the full read:
  ///
  /// - no `water_temp`, which [_mapRowToDive] takes from the profile;
  /// - no `runtime` and no usable exit time, where
  ///   [domain.Dive.measuredRuntime] measures the profile;
  /// - a tank with no stored start or end pressure, which [_mapRowToDive]
  ///   takes from the pressure series.
  ///
  /// Each arm needs a series to read, so a hand-logged dive with the same
  /// gap stays out: its samples could not fill it. A new fallback in those
  /// reads needs an arm here, or this path silently blanks it.
  // stats-scope-exempt: routes a list's dives, and aggregates nothing
  Future<Set<String>> _diveIdsNeedingSamples(List<String> diveIds) async {
    const hasProfile =
        'EXISTS (SELECT 1 FROM dive_profile_series s '
        'WHERE s.dive_id = d.id AND s.sample_count > 0)';
    final placeholders = List.filled(diveIds.length, '?').join(', ');
    final rows = await _db
        .customSelect(
          'SELECT d.id AS id FROM dives d '
          'WHERE d.id IN ($placeholders) AND ('
          '(d.water_temp IS NULL AND $hasProfile) '
          "OR (d.runtime IS NULL AND ${timestampRuntimeSecondsSql('d')} IS NULL "
          'AND $hasProfile) '
          'OR EXISTS (SELECT 1 FROM dive_tanks t '
          'JOIN tank_pressure_series p '
          'ON p.dive_id = t.dive_id AND p.tank_id = t.id '
          'WHERE t.dive_id = d.id '
          'AND (t.start_pressure IS NULL OR t.end_pressure IS NULL)))',
          variables: [for (final id in diveIds) Variable.withString(id)],
          readsFrom: {
            _db.dives,
            _db.diveProfileSeries,
            _db.diveTanks,
            _db.tankPressureSeries,
          },
        )
        .get();
    return {for (final row in rows) row.read<String>('id')};
  }

  /// Entry time (else the logged date/time) descending, then dive number
  /// descending with unnumbered dives last: the order SQL's
  /// `ORDER BY COALESCE(entry_time, dive_date_time) DESC, dive_number DESC`
  /// gives, since SQLite sorts NULL lowest.
  static int _newestFirst(Dive a, Dive b) {
    final byTime = (b.entryTime ?? b.diveDateTime).compareTo(
      a.entryTime ?? a.diveDateTime,
    );
    if (byTime != 0) return byTime;
    final an = a.diveNumber;
    final bn = b.diveNumber;
    if (an == null || bn == null) {
      return an == bn ? 0 : (an == null ? 1 : -1);
    }
    return bn.compareTo(an);
  }

  // ============================================================================
  // Paginated Queries
  // ============================================================================

  /// Get paginated dive summaries with SQL-level filtering.
  ///
  /// Uses cursor-based pagination for stable page boundaries even when
  /// rows are inserted or deleted between page loads.
  /// Returns lightweight [DiveSummary] objects optimized for list display.
  /// Builds the `AND sf.rule_id NOT IN (...)` fragment and its bound args for
  /// the safety-finding count subquery, so the dive-list badge counts only
  /// findings whose rule is enabled (matching SafetyReviewSection). Returns an
  /// empty fragment and no args when the diver has disabled no rules.
  (String, List<Variable<Object>>) _disabledRulesCountFilter(
    Set<String> disabledRules,
  ) {
    if (disabledRules.isEmpty) return ('', const []);
    final placeholders = List.filled(disabledRules.length, '?').join(', ');
    return (
      ' AND sf.rule_id NOT IN ($placeholders)',
      disabledRules.map((r) => Variable<Object>(r)).toList(),
    );
  }

  // stats-scope-exempt: the logbook list itself. It SELECTS the exclusion
  // columns so the row can render its badge, but must never filter on them:
  // an excluded dive is still in the logbook and still shown.
  //
  // [loggedOnly] leaves planned dives out, for a reader that wants the
  // diver's newest dives that happened: a plan can be dated months ahead
  // (issue #5166), so it would otherwise always come first.
  Future<List<DiveSummary>> getDiveSummaries({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    DiveSummaryCursor? cursor,
    int? offset,
    int limit = 50,
    SortState<DiveSortField>? sort,
    Set<String> disabledSafetyRules = const {},
    bool loggedOnly = false,
  }) async {
    try {
      return await PerfTimer.measure('getDiveSummaries', () async {
        final whereClauses = <String>[];
        final args = <Variable<Object>>[];

        if (diverId != null) {
          whereClauses.add('d.diver_id = ?');
          args.add(Variable(diverId));
        }
        if (loggedOnly) whereClauses.add('d.is_planned = 0');

        // Cursor-based pagination only works with default date sort.
        // For other sorts, use offset-based pagination instead.
        final isDateSort = sort == null || sort.field == DiveSortField.date;
        if (cursor != null && isDateSort) {
          final cmp = sort?.direction == SortDirection.ascending ? '>' : '<';
          final cmpNum = sort?.direction == SortDirection.ascending ? '>' : '<';
          whereClauses.add(
            '('
            'COALESCE(d.entry_time, d.dive_date_time) $cmp ? '
            'OR (COALESCE(d.entry_time, d.dive_date_time) = ? '
            'AND COALESCE(d.dive_number, 0) $cmpNum ?) '
            'OR (COALESCE(d.entry_time, d.dive_date_time) = ? '
            'AND COALESCE(d.dive_number, 0) = ? AND d.id $cmp ?)'
            ')',
          );
          args.add(Variable(cursor.sortTimestamp));
          args.add(Variable(cursor.sortTimestamp));
          args.add(Variable(cursor.diveNumber));
          args.add(Variable(cursor.sortTimestamp));
          args.add(Variable(cursor.diveNumber));
          args.add(Variable(cursor.id));
        }

        final compiled = compileDiveFilter(filter, rootAlias: 'd');
        _buildFilterWhereClauses(compiled, whereClauses, args);

        final whereClause = whereClauses.isNotEmpty
            ? 'WHERE ${whereClauses.join(' AND ')}'
            : '';

        final orderByClause = _buildSortOrderBy(sort);

        final offsetClause = (!isDateSort && offset != null && offset > 0)
            ? 'OFFSET $offset'
            : '';

        // Exclude findings for rules the diver has disabled so the badge count
        // matches what SafetyReviewSection actually renders. The subquery lives
        // in the SELECT list, so its placeholders bind BEFORE the WHERE/LIMIT
        // args and must be prepended to the variable list.
        final (safetyCountFilter, safetyCountArgs) = _disabledRulesCountFilter(
          disabledSafetyRules,
        );

        final sql =
            'SELECT '
            'd.id, d.dive_number, d.name AS dive_name, '
            'd.dive_date_time, d.entry_time, '
            'd.max_depth, d.bottom_time, '
            '${measuredRuntimeSecondsSql('d')} AS runtime, '
            'd.water_temp, d.rating, '
            'd.is_favorite, d.excluded_from_stats, d.excluded_from_gas_stats, '
            'd.is_planned, d.is_draft, '
            '(d.is_draft = 1 AND d.exit_time IS NULL) AS is_open_draft, '
            'd.dive_type, d.dive_mode, '
            'COALESCE(d.entry_time, d.dive_date_time) AS sort_timestamp, '
            's.name AS site_name, s.country AS site_country, s.country_code AS site_country_code, '
            's.region AS site_region, s.city AS site_city, s.island AS site_island, '
            's.latitude AS site_latitude, '
            's.longitude AS site_longitude, '
            // Trip identity for the list's group headers (#1193). Four
            // scalars off a primary-key lookup, not a hydrated Trip.
            't.id AS trip_id, t.name AS trip_name, '
            't.start_date AS trip_start_date, t.end_date AS trip_end_date, '
            // Correlated count keyed by d.id so SQLite uses
            // idx_dive_safety_findings_dive_id and only counts findings for the
            // page's dives, instead of grouping the whole findings table.
            '(SELECT COUNT(*) FROM dive_safety_findings sf '
            'WHERE sf.dive_id = d.id AND sf.dismissed_at IS NULL '
            // A dive whose review was invalidated (clearReviewForDive keeps
            // its findings for the next recompute to diff against) shows no
            // badge until it is recomputed.
            'AND EXISTS (SELECT 1 FROM dive_safety_reviews sr '
            'WHERE sr.dive_id = d.id)'
            '$safetyCountFilter) '
            'AS safety_finding_count '
            'FROM dives d '
            'LEFT JOIN dive_sites s ON d.site_id = s.id '
            'LEFT JOIN trips t ON d.trip_id = t.id '
            '$whereClause '
            'ORDER BY $orderByClause '
            'LIMIT ? $offsetClause';
        args.add(Variable(limit));

        final rows = await _db
            .customSelect(
              sql,
              variables: [...safetyCountArgs, ...args],
              readsFrom: {
                _db.dives,
                _db.diveSites,
                // The measured runtime's profile step.
                _db.diveProfileSeries,
                _db.diveDataSources,
                // Renaming a trip changes a header the list is showing.
                _db.trips,
                _db.diveSafetyFindings,
                _db.diveSafetyReviews,
                // Whatever the filter joined (#2365).
                ...tablesNamed(compiled.tablesTouched),
              },
            )
            .get();

        if (rows.isEmpty) return [];

        // Batch load tags for all returned dive IDs
        final diveIds = rows.map((r) => r.read<String>('id')).toList();
        final tagsByDive = await _tagRepository.getTagsForDives(diveIds);
        final diveTypesByDive = await _diveTypesForDives(diveIds);

        return _mapSummaryRows(rows, tagsByDive, diveTypesByDive);
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive summaries',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Returns every dive id matching [filter] in [sort] order -- the same order
  /// as [getDiveSummaries] but without pagination and selecting only the id.
  ///
  /// Used to compute previous/next navigation from the detail page. Distinct
  /// from [getPreviousDiveTimes], the chronological surface-interval query.
  // stats-scope-exempt: drives detail-page next/prev over the displayed list
  Future<List<String>> getOrderedDiveIds({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    SortState<DiveSortField>? sort,
  }) async {
    try {
      return await PerfTimer.measure('getOrderedDiveIds', () async {
        final whereClauses = <String>[];
        final args = <Variable<Object>>[];

        if (diverId != null) {
          whereClauses.add('d.diver_id = ?');
          args.add(Variable(diverId));
        }

        final compiled = compileDiveFilter(filter, rootAlias: 'd');
        _buildFilterWhereClauses(compiled, whereClauses, args);

        final whereClause = whereClauses.isNotEmpty
            ? 'WHERE ${whereClauses.join(' AND ')}'
            : '';
        final orderByClause = _buildSortOrderBy(sort);

        // sort_timestamp / s.name aliases are referenced by _buildSortOrderBy,
        // so they must appear here even though only id is read back.
        final sql =
            'SELECT d.id, '
            'COALESCE(d.entry_time, d.dive_date_time) AS sort_timestamp '
            'FROM dives d '
            'LEFT JOIN dive_sites s ON d.site_id = s.id '
            '$whereClause '
            'ORDER BY $orderByClause';

        final rows = await _db
            .customSelect(
              sql,
              variables: args,
              readsFrom: {
                _db.dives,
                _db.diveSites,
                ...tablesNamed(compiled.tablesTouched),
              },
            )
            .get();

        return rows.map((r) => r.read<String>('id')).toList();
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get ordered dive ids',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// One [DiveScrubberEntry] per dive [filter] keeps, in [sort] order: the
  /// order of [getDiveSummaries], unpaginated and with only the columns the
  /// list scrubber reads.
  // stats-scope-exempt: backs the dive list scrubber over the displayed list
  Future<List<DiveScrubberEntry>> getDiveScrubberIndex({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    SortState<DiveSortField>? sort,
  }) async {
    try {
      return await PerfTimer.measure('getDiveScrubberIndex', () async {
        final whereClauses = <String>[];
        final args = <Variable<Object>>[];

        if (diverId != null) {
          whereClauses.add('d.diver_id = ?');
          args.add(Variable(diverId));
        }

        final compiled = compileDiveFilter(filter, rootAlias: 'd');
        _buildFilterWhereClauses(compiled, whereClauses, args);

        final whereClause = whereClauses.isNotEmpty
            ? 'WHERE ${whereClauses.join(' AND ')}'
            : '';

        final sql =
            'SELECT d.id, t.id AS trip_id, t.name AS trip_name, '
            'd.dive_number, d.max_depth, '
            'd.bottom_time, d.rating, d.is_favorite, '
            'COALESCE(d.entry_time, d.dive_date_time) AS sort_timestamp, '
            's.name AS site_name, '
            // The dive's gas class from its bottom gas (issue #5510),
            // correlated on d.id so SQLite reads only the kept dives' tanks
            // through idx_dive_tanks_dive_id.
            '${diveGasClassSql('d')} AS gas_class '
            'FROM dives d '
            'LEFT JOIN dive_sites s ON d.site_id = s.id '
            'LEFT JOIN trips t ON d.trip_id = t.id '
            '$whereClause '
            'ORDER BY ${_buildSortOrderBy(sort)}';

        final rows = await _db
            .customSelect(
              sql,
              variables: args,
              readsFrom: {
                _db.dives,
                _db.diveSites,
                _db.trips,
                _db.diveTanks,
                ...tablesNamed(compiled.tablesTouched),
              },
            )
            .get();

        return [
          for (final row in rows)
            DiveScrubberEntry(
              id: row.read<String>('id'),
              tripId: row.readNullable<String>('trip_id'),
              tripName: row.readNullable<String>('trip_name'),
              sortTimestamp: row.read<int>('sort_timestamp'),
              diveNumber: row.readNullable<int>('dive_number'),
              siteName: row.readNullable<String>('site_name'),
              maxDepth: row.readNullable<double>('max_depth'),
              bottomTime: switch (row.readNullable<int>('bottom_time')) {
                final s? => Duration(seconds: s),
                null => null,
              },
              rating: row.readNullable<int>('rating'),
              isFavorite: row.read<int>('is_favorite') == 1,
              gas: DiveScrubberGas.ofClass(switch (row.readNullable<String>(
                'gas_class',
              )) {
                final name? => DiveGasClass.values.asNameMap()[name],
                null => null,
              }),
            ),
        ];
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive scrubber index',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get total count of dives matching the given filters.
  ///
  /// Used to display "X dives" in the UI header without loading all data.
  ///
  /// Deliberately does NOT apply [DiveStatsScope]: an excluded dive is still
  /// in the logbook and the list still shows it, so the header still counts
  /// it. Only descriptive *statistics* honour the exclusion. Do not "fix"
  /// this; see the design doc and the census test's exemption list.
  // stats-scope-exempt: logbook list header, not a statistic
  Future<int> getDiveCount({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      return await PerfTimer.measure('getDiveCount', () async {
        final whereClauses = <String>[];
        final args = <Variable<Object>>[];

        if (diverId != null) {
          whereClauses.add('d.diver_id = ?');
          args.add(Variable(diverId));
        }

        final compiled = compileDiveFilter(filter, rootAlias: 'd');
        _buildFilterWhereClauses(compiled, whereClauses, args);

        final whereClause = whereClauses.isNotEmpty
            ? 'WHERE ${whereClauses.join(' AND ')}'
            : '';

        final result = await _db
            .customSelect(
              'SELECT COUNT(*) AS count FROM dives d $whereClause',
              variables: args,
              readsFrom: {_db.dives, ...tablesNamed(compiled.tablesTouched)},
            )
            .getSingle();
        return result.read<int>('count');
      });
    } catch (e, stackTrace) {
      _log.error('Failed to get dive count', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// Build SQL WHERE clauses from a [DiveFilterState].
  ///
  /// Builds the SQL ORDER BY clause from the sort state.
  ///
  /// Each sort field maps to a SQL expression with a tiebreaker on
  /// sort_timestamp DESC and id DESC to ensure stable ordering.
  String _buildSortOrderBy(SortState<DiveSortField>? sort) {
    final dir =
        (sort?.direction ?? SortDirection.descending) == SortDirection.ascending
        ? 'ASC'
        : 'DESC';
    final field = sort?.field ?? DiveSortField.date;
    // Tiebreaker ensures stable ordering across pages.
    const tiebreaker = 'sort_timestamp DESC, d.id DESC';

    switch (field) {
      case DiveSortField.date:
        return 'sort_timestamp $dir, '
            'COALESCE(d.dive_number, 0) $dir, d.id $dir';
      case DiveSortField.site:
        // NOCASE so "plage" sorts beside "Plage", not after "Z" (#2038).
        return 'COALESCE(s.name, \'\') COLLATE NOCASE $dir, $tiebreaker';
      case DiveSortField.depth:
        return 'COALESCE(d.max_depth, 0) $dir, $tiebreaker';
      case DiveSortField.bottomTime:
        return 'COALESCE(d.bottom_time, 0) $dir, $tiebreaker';
      case DiveSortField.rating:
        return 'COALESCE(d.rating, 0) $dir, $tiebreaker';
      case DiveSortField.diveNumber:
        return 'COALESCE(d.dive_number, 0) $dir, $tiebreaker';
    }
  }

  /// Splices the filter, compiled once by the caller from
  /// `DiveFilterState.toQuery()` (#2365), into the `d`-aliased WHERE list.
  /// Every axis, old or typed, lives in the dive query registry; nothing is
  /// hand-written here any more.
  // stats-scope-exempt: this IS the view filter; the scope is applied alongside it
  void _buildFilterWhereClauses(
    CompiledQuery compiled,
    List<String> clauses,
    List<Variable<Object>> args,
  ) {
    if (compiled.isEmpty) return;
    clauses.add(compiled.where);
    args.addAll(compiled.params.map((p) => Variable<Object>(p as Object)));
  }

  /// The ids of every dive [filter] keeps, for the entity-backed views
  /// (table, maps, export) that hold hydrated dives and narrow them by id.
  // stats-scope-exempt: backs a view-filter axis; consumers apply the scope themselves
  Future<Set<String>> getDiveIdsMatching(
    DiveFilterState filter, {
    String? diverId,
  }) => getDiveIdsForQuery(
    compileDiveFilter(filter, rootAlias: 'd'),
    diverId: diverId,
  );

  /// [getDiveIdsMatching] for a filter the caller already compiled (with
  /// the `d` alias), so a provider that also needs `tablesTouched` compiles
  /// once.
  // stats-scope-exempt: backs a view-filter axis; consumers apply the scope themselves
  Future<Set<String>> getDiveIdsForQuery(
    CompiledQuery compiled, {
    String? diverId,
  }) async {
    try {
      return await PerfTimer.measure('getDiveIdsMatching', () async {
        final clauses = <String>[
          if (diverId != null) 'd.diver_id = ?',
          if (!compiled.isEmpty) compiled.where,
        ];
        final args = <Variable<Object>>[
          if (diverId != null) Variable(diverId),
          ...compiled.params.map((p) => Variable<Object>(p as Object)),
        ];
        final where = clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}';
        final rows = await _db
            .customSelect(
              'SELECT d.id AS id FROM dives d $where',
              variables: args,
              readsFrom: tablesNamed(compiled.tablesTouched),
            )
            .get();
        return rows.map((r) => r.read<String>('id')).toSet();
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to resolve query-filtered dive ids',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Distinct legacy free-text buddy names (`dives.buddy`), for name
  /// matching. Names only, never a count.
  // stats-scope-exempt: a name list, not an aggregate; an excluded dive's
  // buddy is still a name the diver may type.

  /// The diver's distinct non-blank values of one free-text column, most
  /// recently used first, for the dive editor's suggestions (#3229). Values
  /// that differ only by surrounding whitespace collapse into one.
  // stats-scope-exempt: a suggestion list, not an aggregate; an excluded
  // dive's boat is still one the diver may type again. So is a plan's, but
  // a plan can be dated months ahead (issue #5166): a value's last logged
  // use ranks it, and one only ever planned follows those.
  Future<List<String>> getRecentTextValues(
    DiveTextSuggestionField field, {
    String? diverId,
    int limit = 50,
  }) async {
    final column = field.column;
    final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
    final rows = await _db
        .customSelect(
          'SELECT TRIM($column) AS value FROM dives '
          "WHERE $column IS NOT NULL AND TRIM($column) <> '' $diverFilter "
          'GROUP BY TRIM($column) '
          'ORDER BY MAX(CASE WHEN is_planned = 0 THEN dive_date_time END) '
          'DESC, MAX(dive_date_time) DESC, value '
          'LIMIT ?',
          variables: [if (diverId != null) Variable(diverId), Variable(limit)],
          readsFrom: {_db.dives},
        )
        .get();
    return rows.map((r) => r.read<String>('value')).toList();
  }

  /// Drift tables by their SQL names, for `readsFrom` and [watchTables].
  Set<TableInfo> tablesNamed(Set<String> names) => {
    for (final n in names)
      _db.allTables.firstWhere(
        (t) => t.actualTableName == n,
        orElse: () => throw ArgumentError.value(n, 'names', 'unknown table'),
      ),
  };

  /// A debounced change tick over exactly [tableNames]: the tables a
  /// compiled query read (`CompiledQuery.tablesTouched`), so a list follows
  /// every table its filter joins and no other. Replaces the hand-kept
  /// per-axis ticks (#1915, #1817).
  Stream<void> watchTables(Set<String> tableNames) {
    final tables = tablesNamed(tableNames);
    return _db
        .tableUpdates(
          TableUpdateQuery.allOf([
            for (final t in tables) TableUpdateQuery.onTable(t),
          ]),
        )
        .debounce(changeTickDebounce);
  }

  // ============================================================================
  // Query Operations
  // ============================================================================

  /// Every dive in an outing: the siblings mirrored from one save (issue
  /// #2002) plus the source dive itself. Ordered newest first like the
  /// other per-parent lists. Crosses profiles on purpose: the caller shows
  /// each sibling with its owner's name.
  // stats-scope-exempt: navigation between sibling dives, not a statistic.
  Future<List<domain.Dive>> getDivesByOutingId(String outingId) async {
    try {
      final query = _db.select(_db.dives)
        ..where((t) => t.outingId.equals(outingId))
        ..orderBy([
          (t) => OrderingTerm.desc(coalesce([t.entryTime, t.diveDateTime])),
          (t) => OrderingTerm.desc(t.diveNumber),
        ]);
      final rows = await query.get();
      return await Future.wait(rows.map(_mapRowToDive));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives for outing: $outingId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get dives for a specific site
  Future<List<domain.Dive>> getDivesForSite(String siteId) async {
    try {
      final query = _db.select(_db.dives)
        ..where((t) => t.siteId.equals(siteId))
        ..orderBy([
          (t) => OrderingTerm.desc(coalesce([t.entryTime, t.diveDateTime])),
          (t) => OrderingTerm.desc(t.diveNumber),
        ]);

      final rows = await query.get();
      return await Future.wait(rows.map(_mapRowToDive));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives for site: $siteId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The ids of the divers with a dive at [siteId], each once, read without
  /// hydrating the dives (issue #4252). Dives with no diver are left out.
  Future<Set<String>> getDiverIdsAtSite(String siteId) async {
    try {
      final diverId = _db.dives.diverId;
      final query = _db.selectOnly(_db.dives, distinct: true)
        ..addColumns([diverId])
        ..where(_db.dives.siteId.equals(siteId) & diverId.isNotNull());
      final rows = await query.get();
      return {for (final row in rows) row.read(diverId)!};
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get diver ids at site: $siteId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The [limit] newest dives at [siteId], or when it is null the newest
  /// that started between [from] and [to] (each bound optional, inclusive),
  /// as id and start only, newest first.
  ///
  /// The start is `entry_time`, else the dive date, the key [getAllDives]
  /// orders by; ties fall to the higher dive number. [diverId] scopes the
  /// read to one diver as every diverId-scoped query here does, and null
  /// reads every diver's dives.
  ///
  /// One statement with the window applied in SQL, for a reader such as the
  /// career terrain (issue #3857) that wants a bounded, ordered set of dives
  /// and will fetch what it draws separately: nothing is hydrated, and only
  /// id and start leave the database. The site form seeks
  /// `idx_dives_site_id`; the date form compares the coalesced start, which
  /// no index serves, so it scans `dives` once. Empty for a [limit] of zero
  /// or less, which SQLite would otherwise read as no limit at all.
  // stats-scope-exempt: backs a displayed set (the career terrain's ribbons),
  // not a statistic; an excluded dive is still a dive the diver made there.
  // A planned dive is not one the diver made, and can be dated months ahead
  // (issue #5166), so it is left out.
  Future<List<domain.DiveStart>> getNewestDiveStarts({
    String? diverId,
    String? siteId,
    DateTime? from,
    DateTime? to,
    required int limit,
  }) async {
    if (limit <= 0) return const [];
    try {
      final start = diveStartMillisSql('d');
      final clauses = <String>['d.is_planned = 0'];
      final args = <Variable<Object>>[];
      if (diverId != null) {
        clauses.add('d.diver_id = ?');
        args.add(Variable<String>(diverId));
      }
      if (siteId != null) {
        clauses.add('d.site_id = ?');
        args.add(Variable<String>(siteId));
      } else {
        if (from != null) {
          clauses.add('$start >= ?');
          args.add(Variable<int>(from.millisecondsSinceEpoch));
        }
        if (to != null) {
          clauses.add('$start <= ?');
          args.add(Variable<int>(to.millisecondsSinceEpoch));
        }
      }
      args.add(Variable<int>(limit));
      final rows = await _db
          .customSelect(
            'SELECT d.id, $start AS start_ms FROM dives d '
            'WHERE ${clauses.join(' AND ')} '
            'ORDER BY start_ms DESC, d.dive_number DESC LIMIT ?',
            variables: args,
            readsFrom: {_db.dives},
          )
          .get();
      return [
        for (final row in rows)
          (
            id: row.read<String>('id'),
            start: wallClockUtcFromMillis(row.read<int>('start_ms')),
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get newest dive starts',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get dives for a specific training course
  Future<List<domain.Dive>> getDivesForCourse(String courseId) async {
    try {
      final query = _db.select(_db.dives)
        ..where(
          (t) => existsQuery(
            _db.select(_db.diveCourses)..where(
              (j) => j.diveId.equalsExp(t.id) & j.courseId.equals(courseId),
            ),
          ),
        )
        ..orderBy([
          (t) => OrderingTerm.desc(coalesce([t.entryTime, t.diveDateTime])),
          (t) => OrderingTerm.desc(t.diveNumber),
        ]);

      final rows = await query.get();
      return await Future.wait(rows.map(_mapRowToDive));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives for course: $courseId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get dives within a date range.
  ///
  /// Optionally filter by [diverId] for per-diver queries.
  Future<List<domain.Dive>> getDivesInRange(
    DateTime start,
    DateTime end, {
    String? diverId,
  }) async {
    try {
      final query = _db.select(_db.dives)
        ..where(
          (t) =>
              t.diveDateTime.isBiggerOrEqualValue(start.millisecondsSinceEpoch),
        )
        ..where(
          (t) =>
              t.diveDateTime.isSmallerOrEqualValue(end.millisecondsSinceEpoch),
        )
        ..orderBy([
          (t) => OrderingTerm.desc(coalesce([t.entryTime, t.diveDateTime])),
          (t) => OrderingTerm.desc(t.diveNumber),
        ]);

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final rows = await query.get();
      return await Future.wait(rows.map(_mapRowToDive));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dives in range: $start - $end',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Newest dive start time for [diverId], or null when the log is empty.
  ///
  /// Scoped strictly to [diverId]: `t.diverId.equals(diverId)` only, no
  /// `isNull()` fallback for legacy null-diverId dives. This matches every
  /// other diverId-scoped query against the `dives` table in this
  /// repository (see [getAllDives], [getDivesInRange], [getNextDiveNumber]),
  /// none of which OR in an isNull() arm. (Some other repositories -- e.g.
  /// pre-dive templates, checklists, safety records -- do fall back to
  /// isNull() for their own diverId columns, but that convention was never
  /// applied to the dives table itself.)
  ///
  /// A planned dive is left out: it has not happened, and it can be dated
  /// months ahead (issue #5166).
  Future<DateTime?> getNewestDiveDateTime({required String diverId}) async {
    final row =
        await (_db.select(_db.dives)
              ..where(
                (t) => t.diverId.equals(diverId) & t.isPlanned.equals(false),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.diveDateTime)])
              ..limit(1))
            .getSingleOrNull();
    if (row == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(row.diveDateTime, isUtc: true);
  }

  /// Get the next dive number based on MAX(dive_number) + 1
  /// Optionally filter by [diverId] for per-diver numbering
  /// Note: This returns the next number after the highest existing number,
  /// which may not be chronologically correct. Use [getDiveNumberForDate]
  /// for chronologically-based numbering.
  // stats-scope-exempt: numbering integrity, must see every dive or it reuses a number
  Future<int> getNextDiveNumber({String? diverId}) async {
    try {
      final String sql;
      final List<Object> args;

      if (diverId != null) {
        sql =
            'SELECT MAX(dive_number) as max_num FROM dives WHERE diver_id = ?';
        args = [diverId];
      } else {
        sql = 'SELECT MAX(dive_number) as max_num FROM dives';
        args = [];
      }

      final result = await _db
          .customSelect(sql, variables: args.map((a) => Variable(a)).toList())
          .getSingle();

      final maxNum = result.data['max_num'] as int?;
      return (maxNum ?? 0) + 1;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get next dive number',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// How many of [diveIds] carry a dive number that another dive of the same
  /// diver also carries.
  ///
  /// Reports the clashes "Retain source dive numbers" can leave behind, with
  /// an existing dive or between two dives of the same import, so the diver
  /// is told instead of the number being silently changed (issue #1832).
  /// Unnumbered dives never count.
  // stats-scope-exempt: numbering integrity, must see every dive or it misses a clash
  Future<int> countDivesSharingDiveNumber(List<String> diveIds) async {
    try {
      var count = 0;
      for (final chunk in seriesIdChunks(diveIds.toSet().toList())) {
        final placeholders = List.filled(chunk.length, '?').join(', ');
        // The shared numbers are found in ONE grouped pass over `dives`,
        // then joined to the imported rows. A correlated EXISTS per imported
        // dive has no (diver_id, dive_number) index to use, so it scanned
        // the whole table once per row: 0.68 s against 0.01 s for 900
        // imported dives in a 50,000-dive log.
        final row = await _db
            .customSelect(
              'SELECT COUNT(*) AS n FROM dives d '
              'JOIN (SELECT diver_id, dive_number FROM dives '
              'WHERE dive_number IS NOT NULL '
              'GROUP BY diver_id, dive_number HAVING COUNT(*) > 1) shared '
              'ON shared.dive_number = d.dive_number '
              'AND shared.diver_id IS d.diver_id '
              'WHERE d.id IN ($placeholders)',
              variables: [for (final id in chunk) Variable.withString(id)],
            )
            .getSingle();
        count += row.data['n'] as int;
      }
      return count;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to count dives sharing a dive number',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get the next dive number for a given date.
  ///
  /// Delegates to [getNextDiveNumber] (MAX + 1) to avoid duplicate numbers
  /// when importing from multiple computers with overlapping dates.
  Future<int> getDiveNumberForDate(
    DateTime dateTime, {
    String? diverId,
    int startFrom = 1,
  }) async {
    return getNextDiveNumber(diverId: diverId);
  }

  /// Search dives by name, notes, buddy, dive master, site name/country/
  /// region, dive center name, linked buddy names, tag names, custom fields,
  /// dive types, or dive number, returning lightweight [DiveSummary] rows.
  ///
  /// Matches through the Dives search row's own text search
  /// (`textSearchSql` and `textSearchExpansions` on `diveQueryEntity`), so the
  /// two can never disagree on what a term finds (issue #2884).
  ///
  /// Exactly four SQL statements regardless of match count (match ids,
  /// summary rows, batched tags, batched dive types), bounded to the [limit]
  /// most recent matches ([kDiveSearchResultLimit] by default). Callers that
  /// need to detect truncation pass `limit + 1` and treat a full-length
  /// result as "more matches exist". Replaces the unbounded full-Dive-
  /// hydrating search whose roughly-ten-queries-per-match N+1 dominated
  /// search cost on large databases (docs/design/specs/2026-07-10-
  /// large-db-performance-findings.md).
  // stats-scope-exempt: search results are a displayed list, like the logbook
  Future<List<DiveSummary>> searchDiveSummaries(
    String query, {
    String? diverId,
    int limit = kDiveSearchResultLimit,
    Set<String> disabledSafetyRules = const {},
  }) async {
    try {
      return await PerfTimer.measure('searchDiveSummaries', () async {
        // Empty/whitespace queries match everything ('%%'); the provider
        // already treats them as "no search", so return nothing here too.
        // Guarding limit <= 0 also avoids SQLite's negative-LIMIT (unbounded)
        // case, which would defeat the bound this method exists to enforce.
        final trimmed = query.trim();
        if (trimmed.isEmpty || limit <= 0) return <DiveSummary>[];
        // Match on the trimmed term so incidental leading/trailing whitespace
        // (e.g. "manta ") does not silently exclude otherwise-matching dives.
        // One text node is one phrase, as the old LIKE was.
        final text = compileQuery(
          TextNode([trimmed]),
          diveQueryEntity,
          appQueryRegistry,
          rootAlias: 'd',
        );
        final diverClause = diverId != null ? 'AND d.diver_id = ?' : '';
        final diverArgs = diverId != null
            ? [Variable<String>(diverId)]
            : <Variable<String>>[];

        final matchingIds = await _db
            .customSelect(
              '''
              SELECT d.id,
                COALESCE(d.entry_time, d.dive_date_time) AS sort_ts,
                d.dive_number AS dive_number
              FROM dives d
              WHERE ${text.where}
              $diverClause
              ORDER BY sort_ts DESC,
                COALESCE(d.dive_number, 0) DESC, d.id DESC
              LIMIT ?
              ''',
              variables: [
                for (final p in text.params) Variable(p),
                ...diverArgs,
                Variable<int>(limit),
              ],
            )
            .get();

        if (matchingIds.isEmpty) return <DiveSummary>[];

        final ids = matchingIds.map((r) => r.read<String>('id')).toList();
        return _summariesForIds(ids, disabledSafetyRules: disabledSafetyRules);
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to search dive summaries: $query',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Loads [DiveSummary] rows for an arbitrary set of dive ids.
  ///
  /// One batched slim SELECT, for callers that hold ids and need only to name
  /// and describe those dives. Prefer this over a [getDiveById] per id: that
  /// hydrates tanks, tank pressures, the profile, and equipment, which is far
  /// more than a display label needs.
  ///
  /// Ids that no longer exist are simply absent from the result, so callers
  /// must handle a missing dive rather than assuming a row per id.
  // stats-scope-exempt: hydrates rows for an already-chosen id set.
  Future<List<DiveSummary>> getSummariesByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    try {
      return await _summariesForIds(ids);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to load dive summaries by id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// One page of the dive picker, for a sheet that only names and dates a
  /// dive (see [divePickerRows]). Pass the last row's cursor for the next page.
  Future<List<DivePickerRow>> getDivePickerRows({
    String? diverId,
    String query = '',
    DiveSummaryCursor? cursor,
    int limit = kDivePickerPageSize,
    bool loggedOnly = false,
  }) async {
    try {
      return await PerfTimer.measure(
        'getDivePickerRows',
        () => divePickerRows(
          _db,
          diverId: diverId,
          query: query,
          cursor: cursor,
          limit: limit,
          loggedOnly: loggedOnly,
        ),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to load dive picker rows',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Loads [DiveSummary] rows for [ids] (slim SELECT plus batched tags and
  /// dive types), ordered most recent first.
  // stats-scope-exempt: hydrates rows for an already-chosen id set. It
  // SELECTS the exclusion columns for the list badge and must not filter on
  // them; whoever produced the ids decided what belongs.
  Future<List<DiveSummary>> _summariesForIds(
    List<String> ids, {
    Set<String> disabledSafetyRules = const {},
  }) async {
    final placeholders = List.filled(ids.length, '?').join(', ');
    // Count subquery lives in the SELECT list, so its placeholders bind BEFORE
    // the WHERE id args and must be prepended to the variable list.
    final (safetyCountFilter, safetyCountArgs) = _disabledRulesCountFilter(
      disabledSafetyRules,
    );
    final rows = await _db
        .customSelect(
          'SELECT '
          'd.id, d.dive_number, d.name AS dive_name, '
          'd.dive_date_time, d.entry_time, '
          'd.max_depth, d.bottom_time, '
          '${measuredRuntimeSecondsSql('d')} AS runtime, '
          'd.water_temp, d.rating, '
          'd.is_favorite, d.excluded_from_stats, d.excluded_from_gas_stats, '
          'd.is_planned, d.is_draft, '
          '(d.is_draft = 1 AND d.exit_time IS NULL) AS is_open_draft, '
          'd.dive_type, d.dive_mode, '
          'COALESCE(d.entry_time, d.dive_date_time) AS sort_timestamp, '
          's.name AS site_name, s.country AS site_country, s.country_code AS site_country_code, '
          's.region AS site_region, s.city AS site_city, s.island AS site_island, '
          's.latitude AS site_latitude, '
          's.longitude AS site_longitude, '
          // Trip identity for the list's group headers (#1193).
          't.id AS trip_id, t.name AS trip_name, '
          't.start_date AS trip_start_date, t.end_date AS trip_end_date, '
          // Correlated count keyed by d.id so SQLite uses
          // idx_dive_safety_findings_dive_id and only counts findings for the
          // requested dives, instead of grouping the whole findings table.
          '(SELECT COUNT(*) FROM dive_safety_findings sf '
          'WHERE sf.dive_id = d.id AND sf.dismissed_at IS NULL '
          // A dive whose review was invalidated (clearReviewForDive keeps
          // its findings for the next recompute to diff against) shows no
          // badge until it is recomputed.
          'AND EXISTS (SELECT 1 FROM dive_safety_reviews sr '
          'WHERE sr.dive_id = d.id)'
          '$safetyCountFilter) '
          'AS safety_finding_count '
          'FROM dives d '
          'LEFT JOIN dive_sites s ON d.site_id = s.id '
          'LEFT JOIN trips t ON d.trip_id = t.id '
          'WHERE d.id IN ($placeholders) '
          'ORDER BY sort_timestamp DESC, '
          'COALESCE(d.dive_number, 0) DESC, d.id DESC',
          variables: [
            ...safetyCountArgs,
            for (final id in ids) Variable<String>(id),
          ],
          readsFrom: {
            _db.dives,
            _db.diveSites,
            _db.diveProfileSeries,
            _db.diveDataSources,
            _db.trips,
            _db.diveSafetyFindings,
            _db.diveSafetyReviews,
          },
        )
        .get();

    if (rows.isEmpty) return [];

    final diveIds = rows.map((r) => r.read<String>('id')).toList();
    final tagsByDive = await _tagRepository.getTagsForDives(diveIds);
    final diveTypesByDive = await _diveTypesForDives(diveIds);
    return _mapSummaryRows(rows, tagsByDive, diveTypesByDive);
  }

  /// Total dives per trip, keyed by trip id, for the dive list's group
  /// headers (#1193).
  ///
  /// One grouped count for the whole list rather than a query per header, and
  /// deliberately unfiltered: the header contrasts how many of a trip are in
  /// the list right now against the trip's real size, so this side of that
  /// comparison has to ignore the view filter. Trips with no dives are absent
  /// rather than zero, which is what the header wants anyway.
  // stats-scope-exempt: a structural count for list chrome, not a statistic.
  Future<Map<String, int>> getTripDiveCounts({String? diverId}) async {
    // Scoped to the active diver like every other list query: without it a
    // shared library counts other divers' dives into the header and reads
    // more rows than the list will ever show.
    final whereClauses = <String>['trip_id IS NOT NULL'];
    final args = <Variable<Object>>[];
    if (diverId != null) {
      whereClauses.add('diver_id = ?');
      args.add(Variable(diverId));
    }

    final rows = await _db
        .customSelect(
          'SELECT trip_id, COUNT(*) AS n FROM dives '
          'WHERE ${whereClauses.join(' AND ')} GROUP BY trip_id',
          variables: args,
          readsFrom: {_db.dives},
        )
        .get();
    return {
      for (final row in rows) row.read<String>('trip_id'): row.read<int>('n'),
    };
  }

  /// Shared row mapper for the summary SELECT column list (used by
  /// [getDiveSummaries] and [_summariesForIds]).
  List<DiveSummary> _mapSummaryRows(
    List<QueryRow> rows,
    Map<String, List<domain.Tag>> tagsByDive,
    Map<String, List<String>> diveTypesByDive,
  ) {
    return rows.map((row) {
      final id = row.read<String>('id');
      final entryTime = row.readNullable<int>('entry_time');
      final bottomTime = row.readNullable<int>('bottom_time');
      final runtime = row.readNullable<int>('runtime');

      return DiveSummary(
        id: id,
        diveNumber: row.readNullable<int>('dive_number'),
        name: row.readNullable<String>('dive_name'),
        dateTime: DateTime.fromMillisecondsSinceEpoch(
          row.read<int>('dive_date_time'),
          isUtc: true,
        ),
        entryTime: entryTime != null
            ? DateTime.fromMillisecondsSinceEpoch(entryTime, isUtc: true)
            : null,
        maxDepth: row.readNullable<double>('max_depth'),
        bottomTime: bottomTime != null ? Duration(seconds: bottomTime) : null,
        runtime: runtime != null ? Duration(seconds: runtime) : null,
        waterTemp: row.readNullable<double>('water_temp'),
        rating: row.readNullable<int>('rating'),
        isFavorite: row.read<int>('is_favorite') == 1,
        excludedFromStats: row.read<int>('excluded_from_stats') == 1,
        excludedFromGasStats: row.read<int>('excluded_from_gas_stats') == 1,
        isPlanned: row.read<int>('is_planned') == 1,
        isDraft: row.read<int>('is_draft') == 1,
        isOpenDraft: row.read<int>('is_open_draft') == 1,
        diveMode: DiveMode.fromCode(row.read<String>('dive_mode')),
        diveTypeIds: diveTypesByDive[id] ?? [row.read<String>('dive_type')],
        tags: tagsByDive[id] ?? [],
        siteName: row.readNullable<String>('site_name'),
        siteCountry: row.readNullable<String>('site_country'),
        siteCountryCode: row.readNullable<String>('site_country_code'),
        siteRegion: row.readNullable<String>('site_region'),
        siteCity: row.readNullable<String>('site_city'),
        siteIsland: row.readNullable<String>('site_island'),
        siteLatitude: row.readNullable<double>('site_latitude'),
        siteLongitude: row.readNullable<double>('site_longitude'),
        tripId: row.readNullable<String>('trip_id'),
        tripName: row.readNullable<String>('trip_name'),
        tripStartDate: _epochOrNull(row.readNullable<int>('trip_start_date')),
        tripEndDate: _epochOrNull(row.readNullable<int>('trip_end_date')),
        sortTimestamp: row.read<int>('sort_timestamp'),
        safetyFindingCount: row.readNullable<int>('safety_finding_count') ?? 0,
      );
    }).toList();
  }

  /// Trip dates are stored as epoch milliseconds; null stays null.
  static DateTime? _epochOrNull(int? ms) =>
      ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);

  // ============================================================================
  // Statistics
  // ============================================================================

  /// Get statistics for dives
  /// Optionally filter by [diverId] for per-diver statistics
  Future<DiveStatistics> getStatistics({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final whereClause = diverId != null ? 'WHERE diver_id = ?' : '';
      // Explicitly typed List<Variable<Object>>: a bare `[Variable<String>(...)]`
      // literal would reify as List<Variable<String>>, and the later
      // `vars.addAll(filterVars)` (filterVars is List<Variable<Object>>) would
      // then throw a runtime type error whenever diverId is non-null.
      final List<Variable<Object>> vars = [
        if (diverId != null) Variable<String>(diverId),
      ];

      final df = buildFilteredDiveIdSubquery(filter);
      // params are always non-null so `p!` is safe.
      final filterVars = df.params.map((p) => Variable<Object>(p!)).toList();
      // Clause fragments per table alias used below. The statistics scope is
      // unconditional; the diver's view filter is appended only when active.
      final scopeBare = DiveStatsScope.and(alias: 'dives');
      final scopeAliasD = DiveStatsScope.and(alias: 'd');
      final fBare = df.subquery.isEmpty
          ? scopeBare
          : '$scopeBare AND id IN (${df.subquery})';
      final fAliasD = df.subquery.isEmpty
          ? scopeAliasD
          : '$scopeAliasD AND d.id IN (${df.subquery})';
      // WHERE-prefix helpers so an empty base WHERE still starts correctly.
      // Always emits a WHERE now, because the scope is never empty.
      final basicWhere = whereClause.isEmpty
          ? 'WHERE 1=1 $fBare'
          : '$whereClause $fBare';
      vars.addAll(filterVars);

      // This calendar year as a half-open [Jan 1, next Jan 1) range, built in
      // UTC because dive_date_time stores wall clock encoded as UTC; the same
      // bounds getYearStats uses, so this count matches the year-in-review
      // card. Its placeholders precede the WHERE clause's, so they go first.
      final year = clock.now().year;
      final yearVars = <Variable<Object>>[
        Variable<int>(DateTime.utc(year).millisecondsSinceEpoch),
        Variable<int>(DateTime.utc(year + 1).millisecondsSinceEpoch),
      ];

      // Basic stats
      final stats = await _db
          .customSelect(
            '''
      SELECT
        COUNT(*) as total_dives,
        COALESCE(SUM(
          CASE WHEN dive_date_time >= ? AND dive_date_time < ? THEN 1 ELSE 0 END
        ), 0) as dives_this_year,
        SUM(${measuredRuntimeSecondsSql('dives')}) as total_time,
        MAX(max_depth) as max_depth,
        AVG(max_depth) as avg_max_depth,
        AVG(water_temp) as avg_temp,
        COUNT(DISTINCT site_id) as total_sites,
        MIN(dive_date_time) as first_dive_date
      FROM dives
      $basicWhere
    ''',
            variables: [...yearVars, ...vars],
          )
          .getSingle();

      // Dives by month (last 12 months)
      final monthlyWhereClause = diverId != null
          ? 'WHERE dive_date_time >= strftime(\'%s\', \'now\', \'-12 months\') * 1000 AND diver_id = ?'
          : 'WHERE dive_date_time >= strftime(\'%s\', \'now\', \'-12 months\') * 1000';
      final monthlyStats = await _db.customSelect('''
      SELECT
        strftime('%Y', dive_date_time / 1000, 'unixepoch') as year,
        strftime('%m', dive_date_time / 1000, 'unixepoch') as month,
        COUNT(*) as count
      FROM dives
      $monthlyWhereClause $fBare
      GROUP BY year, month
      ORDER BY year, month
    ''', variables: vars).get();

      final divesByMonth = monthlyStats
          .map(
            (row) => MonthlyDiveCount(
              year: int.parse(row.data['year'] as String),
              month: int.parse(row.data['month'] as String),
              count: row.data['count'] as int,
            ),
          )
          .toList();

      // Depth distribution: 10 m buckets from the surface to 130 m, plus an
      // open-ended bucket for anything deeper (issue #641). A dive lands in
      // a bucket by its max depth, the same rule the old 0-40 m version used.
      //
      // Per-bucket duration resolves `Dive.measuredRuntime` in SQL (see
      // `measuredRuntimeSecondsSql`), so a dive that only has a profile is
      // not reported as zero minutes. Bucketing stays in SQL so the whole
      // distribution comes back as at most 14 rows, not one row per dive.
      final depthWhereClause = diverId != null
          ? 'WHERE d.max_depth IS NOT NULL AND d.diver_id = ?'
          : 'WHERE d.max_depth IS NOT NULL';
      final depthRows = await _db
          .customSelect(
            'SELECT $depthBucketSql AS bucket, '
            'COUNT(*) AS count, '
            'SUM(${measuredRuntimeSecondsSql('d')}) AS total_time '
            'FROM dives d '
            '$depthWhereClause $fAliasD '
            'GROUP BY bucket',
            variables: vars,
            readsFrom: {_db.dives, _db.diveProfileSeries},
          )
          .get();

      final bucketCounts = List<int>.filled(depthBucketCount + 1, 0);
      final bucketDurationSeconds = List<int>.filled(depthBucketCount + 1, 0);
      for (final row in depthRows) {
        final bucket = row.read<int>('bucket');
        bucketCounts[bucket] = row.read<int>('count');
        // NULL when no dive in the bucket measured a runtime, which reads as
        // zero minutes logged at that depth.
        bucketDurationSeconds[bucket] =
            row.readNullable<int>('total_time') ?? 0;
      }

      final depthDistribution = [
        for (var i = 0; i < depthBucketCount; i++)
          DepthRangeStat(
            label:
                '${i * depthBucketSizeMeters}-${(i + 1) * depthBucketSizeMeters}m',
            minDepth: i * depthBucketSizeMeters,
            maxDepth: (i + 1) * depthBucketSizeMeters,
            count: bucketCounts[i],
            totalDurationSeconds: bucketDurationSeconds[i],
          ),
        DepthRangeStat(
          label: '${depthBucketCount * depthBucketSizeMeters}m+',
          minDepth: depthBucketCount * depthBucketSizeMeters,
          maxDepth: depthBucketCount * depthBucketSizeMeters,
          count: bucketCounts[depthBucketCount],
          totalDurationSeconds: bucketDurationSeconds[depthBucketCount],
          openEnded: true,
        ),
      ];

      // Top sites
      final siteWhereClause = diverId != null
          ? 'WHERE d.diver_id = ? $fAliasD'
          : 'WHERE 1=1 $fAliasD';
      final siteStats = await _db.customSelect('''
      SELECT
        s.id as site_id,
        s.name as site_name,
        COUNT(*) as dive_count,
        MAX(d.dive_date_time) as last_dive_date
      FROM dives d
      INNER JOIN dive_sites s ON d.site_id = s.id
      $siteWhereClause
      GROUP BY d.site_id
      ORDER BY dive_count DESC
      LIMIT 5
    ''', variables: vars).get();

      final topSites = siteStats
          .map(
            (row) => TopSiteStat(
              siteId: row.data['site_id'] as String,
              siteName: row.data['site_name'] as String,
              diveCount: row.data['dive_count'] as int,
              lastDiveDate: switch (row.data['last_dive_date']) {
                final int ms => DateTime.fromMillisecondsSinceEpoch(
                  ms,
                  isUtc: true,
                ),
                _ => null,
              },
            ),
          )
          .toList();

      final firstDiveEpochMs = stats.data['first_dive_date'] as int?;
      final firstDiveDate = firstDiveEpochMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(firstDiveEpochMs, isUtc: true);

      return DiveStatistics(
        totalDives: stats.data['total_dives'] as int? ?? 0,
        totalTimeSeconds: stats.data['total_time'] as int? ?? 0,
        maxDepth: stats.data['max_depth'] as double? ?? 0,
        avgMaxDepth: stats.data['avg_max_depth'] as double? ?? 0,
        avgTemperature: stats.data['avg_temp'] as double?,
        totalSites: stats.data['total_sites'] as int? ?? 0,
        firstDiveDate: firstDiveDate,
        divesThisYear: stats.data['dives_this_year'] as int? ?? 0,
        divesByMonth: divesByMonth,
        depthDistribution: depthDistribution,
        topSites: topSites,
      );
    } catch (e, stackTrace) {
      _log.error('Failed to get statistics', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// Get dive records (superlatives)
  ///
  /// Optionally filter by [diverId] for per-diver records, and by [filter] for
  /// a narrowed scope. Issue #1028: the Insights tab shows these superlatives
  /// beside totals that already honour its filter, so a deepest dive drawn from
  /// the whole logbook contradicted the panel right above it.
  Future<DiveRecords> getRecords({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      // Explicitly typed List<Variable<Object>>: a bare `[Variable<String>(...)]`
      // literal would reify as List<Variable<String>>, and the later addAll of
      // the filter binds would then throw (mirrors getStatistics).
      final List<Variable<Object>> vars = [
        if (diverId != null) Variable<String>(diverId),
      ];
      final df = buildFilteredDiveIdSubquery(filter);
      // params are always non-null so `p!` is safe.
      vars.addAll(df.params.map((p) => Variable<Object>(p!)));

      // Every statement below binds the same `vars` list, so the diver `?` must
      // always precede the filter `?`s -- hence the fixed clause order.
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      // The statistics scope is unconditional: an excluded dive must never
      // surface as a personal record. The view filter is appended only when
      // the diver has active axes.
      final filterClause = df.subquery.isEmpty
          ? DiveStatsScope.and(alias: 'd')
          : '${DiveStatsScope.and(alias: 'd')} '
                'AND d.id IN (${df.subquery})';
      // The first/last statements have no WHERE of their own, so their scope
      // clauses have to open one. The scope predicate binds no placeholders,
      // so listing it first cannot disturb the fixed `?` order.
      final scopeConditions = [
        DiveStatsScope.predicate(alias: 'd'),
        if (diverId != null) 'd.diver_id = ?',
        if (df.subquery.isNotEmpty) 'd.id IN (${df.subquery})',
      ];
      final diverFilterFirst = 'WHERE ${scopeConditions.join(' AND ')}';

      // Deepest dive
      final deepestResult = await _db.customSelect('''
      SELECT d.*, s.name as site_name
      FROM dives d
      LEFT JOIN dive_sites s ON d.site_id = s.id
      WHERE d.max_depth IS NOT NULL $diverFilter $filterClause
      ORDER BY d.max_depth DESC
      LIMIT 1
    ''', variables: vars).getSingleOrNull();

      // Longest dive, by what it measured: a bottom time is not a runtime
      // (issue #3304).
      final longestResult = await _db.customSelect('''
      SELECT d.*, s.name as site_name,
        ${measuredRuntimeSecondsSql('d')} as measured_runtime
      FROM dives d
      LEFT JOIN dive_sites s ON d.site_id = s.id
      WHERE measured_runtime > 0 $diverFilter $filterClause
      ORDER BY measured_runtime DESC
      LIMIT 1
    ''', variables: vars).getSingleOrNull();

      // Coldest dive, by the temperature its page shows: the stored one,
      // else the profile's coldest reading (issues #5273, #5663).
      final coldestResult = await _db.customSelect('''
      SELECT d.*, s.name as site_name,
        ${_coldestTempOf('cdm.profile_min_temp_c')} as coldest_temp
      FROM dives d
      LEFT JOIN dive_sites s ON d.site_id = s.id
      LEFT JOIN dive_derived_metrics cdm ON cdm.dive_id = d.id
      WHERE coldest_temp IS NOT NULL $diverFilter $filterClause
      ORDER BY coldest_temp ASC
      LIMIT 1
    ''', variables: vars).getSingleOrNull();

      // Warmest dive, by the water the dive was spent in: the stored water
      // temperature is the coldest reading, which for a dive that warms
      // with depth is the moment at the surface (issue #5579). A dive with
      // no profile, or not yet swept, keeps its stored temperature.
      // The metrics row is joined once rather than looked up per reference:
      // the alias below is evaluated again by the WHERE and the ORDER BY.
      final warmestResult = await _db.customSelect('''
      SELECT d.*, s.name as site_name,
        ${_warmestTempOf('wdm.in_water_temp_c')} as warmest_temp
      FROM dives d
      LEFT JOIN dive_sites s ON d.site_id = s.id
      LEFT JOIN dive_derived_metrics wdm ON wdm.dive_id = d.id
      WHERE warmest_temp IS NOT NULL $diverFilter $filterClause
      ORDER BY warmest_temp DESC
      LIMIT 1
    ''', variables: vars).getSingleOrNull();

      // First dive
      final firstResult = await _db.customSelect('''
      SELECT d.*, s.name as site_name
      FROM dives d
      LEFT JOIN dive_sites s ON d.site_id = s.id
      $diverFilterFirst
      ORDER BY d.dive_date_time ASC
      LIMIT 1
    ''', variables: vars).getSingleOrNull();

      // Most recent dive
      final lastResult = await _db.customSelect('''
      SELECT d.*, s.name as site_name
      FROM dives d
      LEFT JOIN dive_sites s ON d.site_id = s.id
      $diverFilterFirst
      ORDER BY d.dive_date_time DESC
      LIMIT 1
    ''', variables: vars).getSingleOrNull();

      // Shallowest dive (with max_depth recorded)
      final shallowestResult = await _db.customSelect('''
      SELECT d.*, s.name as site_name
      FROM dives d
      LEFT JOIN dive_sites s ON d.site_id = s.id
      WHERE d.max_depth IS NOT NULL AND d.max_depth > 0 $diverFilter $filterClause
      ORDER BY d.max_depth ASC
      LIMIT 1
    ''', variables: vars).getSingleOrNull();

      return DiveRecords(
        deepestDive: deepestResult != null
            ? _mapRecordRow(deepestResult)
            : null,
        longestDive: longestResult != null
            ? _mapRecordRow(longestResult)
            : null,
        coldestDive: coldestResult != null
            ? _mapRecordRow(coldestResult, waterTempColumn: 'coldest_temp')
            : null,
        warmestDive: warmestResult != null
            ? _mapRecordRow(warmestResult, waterTempColumn: 'warmest_temp')
            : null,
        firstDive: firstResult != null ? _mapRecordRow(firstResult) : null,
        lastDive: lastResult != null ? _mapRecordRow(lastResult) : null,
        shallowestDive: shallowestResult != null
            ? _mapRecordRow(shallowestResult)
            : null,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive records',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// [waterTempColumn] names the column the record's temperature is read
  /// from: the Warmest and Coldest dives show the temperature they were
  /// ranked by.
  DiveRecord _mapRecordRow(
    QueryRow row, {
    String waterTempColumn = 'water_temp',
  }) {
    return DiveRecord(
      diveId: row.data['id'] as String,
      diveNumber: row.data['dive_number'] as int?,
      siteName: row.data['site_name'] as String?,
      dateTime: DateTime.fromMillisecondsSinceEpoch(
        row.data['dive_date_time'] as int,
        isUtc: true,
      ),
      maxDepth: row.data['max_depth'] as double?,
      bottomTime: row.data['bottom_time'] != null
          ? Duration(seconds: row.data['bottom_time'] as int)
          : null,
      runtime: switch (row.data['measured_runtime'] ?? row.data['runtime']) {
        final int seconds => Duration(seconds: seconds),
        _ => null,
      },
      waterTemp: row.data[waterTempColumn] as double?,
    );
  }

  /// The temperature the Coldest dive record ranks the `dives` row aliased
  /// `d` by, given [profileMin], an SQL expression for its
  /// `dive_derived_metrics.profile_min_temp_c`: the stored water
  /// temperature, else the profile's coldest reading, the Min Temp the dive
  /// page shows either way (issues #5273, #5663).
  static String _coldestTempOf(String profileMin) =>
      '(COALESCE(d.water_temp, $profileMin))';

  /// The temperature the Warmest dive record ranks the `dives` row aliased
  /// `d` by, given [inWater], an SQL expression for its
  /// `dive_derived_metrics.in_water_temp_c`: the water its profile says the
  /// dive was spent in, or its stored water temperature when that is warmer
  /// (a hand-entered value, or a computer's own summary), so the record
  /// never reads colder than the dive's page. Either alone when the other is
  /// missing (issue #5579).
  static String _warmestTempOf(String inWater) =>
      '(MAX(COALESCE($inWater, d.water_temp), '
      'COALESCE(d.water_temp, $inWater)))';

  /// Dive ids from prior years sharing the given month/day ("on this
  /// day" dashboard card). Newest first, capped at [limit].
  Future<List<String>> getOnThisDayDiveIds({
    required int month,
    required int day,
    required int excludeYear,
    String? diverId,
    int limit = 5,
  }) async {
    final monthDay =
        "${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}";
    final diverFilter = diverId != null ? 'AND diver_id = ? ' : '';
    final rows = await _db
        .customSelect(
          "SELECT id FROM dives "
          "WHERE strftime('%m-%d', dive_date_time / 1000, 'unixepoch') = ? "
          "AND CAST(strftime('%Y', dive_date_time / 1000, 'unixepoch') "
          "AS INTEGER) != ? "
          "$diverFilter"
          "${DiveStatsScope.and(alias: 'dives')} "
          "ORDER BY dive_date_time DESC LIMIT ?",
          variables: [
            Variable<String>(monthDay),
            Variable<int>(excludeYear),
            if (diverId != null) Variable<String>(diverId),
            Variable<int>(limit),
          ],
          readsFrom: {_db.dives},
        )
        .get();
    return rows.map((r) => r.read<String>('id')).toList();
  }

  /// SQL expression mirroring [domain.Dive.measuredRuntime]'s resolution
  /// order in seconds: runtime, exit - entry (when positive), profile span.
  ///
  /// Delegates to the shared fragment rather than spelling the chain out a
  /// second time. This constant and the statistics aggregates have to agree
  /// on what a dive's duration is, and two hand-written copies of a
  /// three-step COALESCE are how they stop agreeing.
  static final _measuredRuntimeSql = measuredRuntimeSecondsSql('d');

  /// Deterministic tie-break for the personal-record winners, matching the
  /// most-recent-first order [getAllDives] used before WS4: the old in-memory
  /// loops scanned that order with a strict `>` (`<` for coldest), so ties
  /// implicitly resolved to the most recent dive. Appending this keeps a tied
  /// depth/runtime/temperature on the same visible winner.
  static const _recencyTieBreak =
      'COALESCE(d.entry_time, d.dive_date_time) DESC, d.dive_number DESC';

  /// Winner ids for the dashboard personal records (deepest / longest /
  /// coldest / warmest) plus the most visited site: six small indexed
  /// statements. Callers hydrate the handful of winner dives individually
  /// instead of loading the whole table (WS4, large-DB performance).
  Future<
    ({
      String? deepestId,
      String? longestId,
      String? coldestId,
      String? warmestId,
      String? mostVisitedSiteId,
      String? mostVisitedSiteName,
      int? mostVisitedSiteCount,
    })
  >
  getPersonalRecordIds({String? diverId}) async {
    final vars = diverId != null
        ? [Variable<String>(diverId)]
        : <Variable<Object>>[];
    // The statistics scope rides along with the diver filter, which every
    // statement below already interpolates: an excluded or planned dive must
    // never win a personal record.
    final diverFilter = diverId != null
        ? 'AND d.diver_id = ?${DiveStatsScope.and(alias: 'd')}'
        : DiveStatsScope.and(alias: 'd');

    Future<String?> winner(String where, String orderBy) async {
      final row = await _db
          .customSelect(
            'SELECT d.id FROM dives d WHERE $where $diverFilter '
            'ORDER BY $orderBy LIMIT 1',
            variables: vars,
            readsFrom: {
              _db.dives,
              _db.diveProfileSeries,
              _db.diveDerivedMetricsRows,
            },
          )
          .getSingleOrNull();
      return row?.read<String>('id');
    }

    // The > 0 guards mirror the old in-memory loops' strict-greater seeding
    // (a lone dive with zero depth/runtime produced no record).
    final deepestId = await winner(
      'd.max_depth IS NOT NULL AND d.max_depth > 0',
      'd.max_depth DESC, $_recencyTieBreak',
    );
    // Longest evaluates the measured-runtime expression (a correlated
    // dive_profile_series subquery) once in a derived table and orders on
    // the alias, rather than paying for the subquery twice (WHERE + ORDER BY)
    // -- this is the dashboard hot path the PR is optimizing.
    final longestRow = await _db
        .customSelect(
          'SELECT id FROM ('
          'SELECT d.id AS id, $_measuredRuntimeSql AS er, '
          'COALESCE(d.entry_time, d.dive_date_time) AS recency, '
          'd.dive_number AS dn FROM dives d WHERE 1 = 1 $diverFilter'
          ') WHERE er > 0 ORDER BY er DESC, recency DESC, dn DESC LIMIT 1',
          variables: vars,
          readsFrom: {_db.dives, _db.diveProfileSeries},
        )
        .getSingleOrNull();
    final longestId = longestRow?.read<String>('id');
    // The winner statement has no join, so the metrics row is looked up.
    final coldestTemp = _coldestTempOf(
      '(SELECT m.profile_min_temp_c FROM dive_derived_metrics m '
      'WHERE m.dive_id = d.id)',
    );
    final coldestId = await winner(
      '$coldestTemp IS NOT NULL',
      '$coldestTemp ASC, $_recencyTieBreak',
    );
    final warmestTemp = _warmestTempOf(
      '(SELECT m.in_water_temp_c FROM dive_derived_metrics m '
      'WHERE m.dive_id = d.id)',
    );
    final warmestId = await winner(
      '$warmestTemp IS NOT NULL',
      '$warmestTemp DESC, $_recencyTieBreak',
    );

    // On a count tie, keep the site whose most recent dive is latest -- the
    // old loop scanned most-recent-first and kept the first site to reach the
    // max count, i.e. the one owning the newest dive among the tied sites. The
    // trailing site_id is a final deterministic key so an exact recency tie
    // cannot flap across SQLite query plans.
    final siteRow = await _db
        .customSelect(
          'SELECT d.site_id AS site_id, s.name AS site_name, COUNT(*) AS c '
          'FROM dives d JOIN dive_sites s ON d.site_id = s.id '
          'WHERE d.site_id IS NOT NULL $diverFilter '
          'GROUP BY d.site_id ORDER BY c DESC, '
          'MAX(COALESCE(d.entry_time, d.dive_date_time)) DESC, d.site_id '
          'LIMIT 1',
          variables: vars,
          readsFrom: {_db.dives, _db.diveSites},
        )
        .getSingleOrNull();

    return (
      deepestId: deepestId,
      longestId: longestId,
      coldestId: coldestId,
      warmestId: warmestId,
      mostVisitedSiteId: siteRow?.readNullable<String>('site_id'),
      mostVisitedSiteName: siteRow?.readNullable<String>('site_name'),
      mostVisitedSiteCount: siteRow?.readNullable<int>('c'),
    );
  }

  // ============================================================================
  // Mapping Helpers
  // ============================================================================

  /// Map dive row to domain entity with pre-loaded related data (for batch loading)
  domain.Dive _mapRowToDiveWithPreloadedData(
    Dive row, {
    required List<DiveTank> tanks,
    required List<GearLink> gear,
    DiveSite? site,
    DiveCenter? center,
    Trip? trip,
    List<domain.Tag> tags = const [],
    List<String>? diveTypeIds,
    List<String>? courseIds,
    List<String>? diverRoleIds,
    List<domain.DiveCustomField> customFields = const [],
    List<domain.BuddyWithRole> buddies = const [],
    List<domain.DiveWeight> weights = const [],
    Duration? profileSpan,
    GasUse? storedGasUse,
    SurfaceBreathing? surfaceBreathing,
    Set<String> loggedTankIds = const {},
  }) {
    // Map site if exists
    final domainSite = site == null ? null : mapDiveSiteRow(site);

    // Map dive center if exists
    domain.DiveCenter? domainCenter;
    if (center != null) {
      domainCenter = domain.DiveCenter(
        id: center.id,
        name: center.name,
        street: center.street,
        city: center.city,
        stateProvince: center.stateProvince,
        postalCode: center.postalCode,
        latitude: center.latitude,
        longitude: center.longitude,
        country: center.country,
        phone: center.phone,
        whatsapp: center.whatsapp,
        email: center.email,
        website: center.website,
        affiliations:
            center.affiliations
                ?.split(',')
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList() ??
            [],
        rating: center.rating,
        notes: center.notes,
        isPermanentlyClosed: center.isPermanentlyClosed,
        logo: center.logo,
        stampSvg: center.stampSvg,
        createdAt: DateTime.fromMillisecondsSinceEpoch(center.createdAt),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(center.updatedAt),
      );
    }

    // Map trip if exists
    domain.Trip? domainTrip;
    if (trip != null) {
      domainTrip = domain.Trip(
        id: trip.id,
        name: trip.name,
        startDate: storedTripDay(trip.startDate, trip.endDate),
        endDate: storedTripDay(trip.endDate, trip.startDate),
        location: trip.location,
        resortName: trip.resortName,
        liveaboardName: trip.liveaboardName,
        notes: trip.notes,
        expectedDives: trip.expectedDives,
        expectedRuntimeMinutes: trip.expectedRuntimeMinutes,
        // The trip's own visibility scale (issue #5543), which the dive
        // form stands in while the trip's resolved scale is read.
        visibilityScalePreset: tripVisibilityPresetFrom(trip.visibilityScale),
        visibilityExcellentM: trip.visibilityExcellentM,
        visibilityGoodM: trip.visibilityGoodM,
        visibilityModerateM: trip.visibilityModerateM,
        createdAt: DateTime.fromMillisecondsSinceEpoch(trip.createdAt),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(trip.updatedAt),
      );
    }

    return domain.Dive(
      id: row.id,
      diverId: row.diverId,
      diveNumber: row.diveNumber,
      dateTime: DateTime.fromMillisecondsSinceEpoch(
        row.diveDateTime,
        isUtc: true,
      ),
      entryTime: row.entryTime != null
          ? DateTime.fromMillisecondsSinceEpoch(row.entryTime!, isUtc: true)
          : null,
      exitTime: row.exitTime != null
          ? DateTime.fromMillisecondsSinceEpoch(row.exitTime!, isUtc: true)
          : null,
      bottomTime: row.bottomTime != null
          ? Duration(seconds: row.bottomTime!)
          : null,
      runtime: row.runtime != null ? Duration(seconds: row.runtime!) : null,
      profileSpan: profileSpan,
      storedGasUse: storedGasUse,
      surfaceBreathing: surfaceBreathing,
      maxDepth: row.maxDepth,
      avgDepth: row.avgDepth,
      entryLocation: row.entryLatitude != null && row.entryLongitude != null
          ? domain.GeoPoint(row.entryLatitude!, row.entryLongitude!)
          : null,
      exitLocation: row.exitLatitude != null && row.exitLongitude != null
          ? domain.GeoPoint(row.exitLatitude!, row.exitLongitude!)
          : null,
      waterTemp: row.waterTemp,
      airTemp: row.airTemp,
      visibility: row.visibility != null
          ? Visibility.values.firstWhere(
              (v) => v.name == row.visibility,
              orElse: () => Visibility.unknown,
            )
          : null,
      visibilityMeters: row.visibilityMeters,
      visibilityMinMeters: row.visibilityMinMeters,
      visibilityMaxMeters: row.visibilityMaxMeters,
      diveTypeIds: diveTypeIds ?? [row.diveType],
      buddy: row.buddy,
      diveMaster: row.diveMaster,
      diveOperator: row.diveOperator,
      boatName: row.boatName,
      boatCaptain: row.boatCaptain,
      surfaceConditions: row.surfaceConditions,
      buddies: buddies,
      diverRoleIds: diverRoleIds ?? [?row.diverRole],
      notes: row.notes,
      name: row.name,
      site: domainSite,
      diveCenter: domainCenter,
      trip: domainTrip,
      tripId: row.tripId,
      rating: row.rating,
      currentDirection: row.currentDirection != null
          ? CurrentDirection.values.firstWhere(
              (c) => c.name == row.currentDirection,
              orElse: () => CurrentDirection.none,
            )
          : null,
      currentStrength: row.currentStrength != null
          ? CurrentStrength.values.firstWhere(
              (c) => c.name == row.currentStrength,
              orElse: () => CurrentStrength.none,
            )
          : null,
      swellHeight: row.swellHeight,
      // A height beside a range (an older device's sync) reads as a height.
      swellMinMeters: row.swellHeight == null ? row.swellMinMeters : null,
      swellMaxMeters: row.swellHeight == null ? row.swellMaxMeters : null,
      entryMethod: row.entryMethod != null
          ? EntryMethod.values.firstWhere(
              (e) => e.name == row.entryMethod,
              orElse: () => EntryMethod.other,
            )
          : null,
      exitMethod: row.exitMethod != null
          ? EntryMethod.values.firstWhere(
              (e) => e.name == row.exitMethod,
              orElse: () => EntryMethod.other,
            )
          : null,
      // A legacy empty string reads as none recorded, as the query fields and
      // the statistics read it, so the dive takes its site's.
      waterType: WaterType.values.asNameMap()[row.waterType],
      exposureProtection: ExposureProtection.values
          .asNameMap()[row.exposureProtection],
      altitude: row.altitude,
      surfacePressure: row.surfacePressure,
      surfaceInterval: row.surfaceIntervalSeconds != null
          ? Duration(seconds: row.surfaceIntervalSeconds!)
          : null,
      gradientFactorLow: row.gradientFactorLow,
      gradientFactorHigh: row.gradientFactorHigh,
      decoAlgorithm: row.decoAlgorithm,
      decoConservatism: row.decoConservatism,
      computerTissue: ComputerTissueSnapshot.tryDecode(row.computerTissueJson),
      diveComputerModel: row.diveComputerModel,
      diveComputerSerial: row.diveComputerSerial,
      diveComputerFirmware: row.diveComputerFirmware,
      computerId: row.computerId,
      weightAmount: row.weightAmount,
      weightType: row.weightType != null
          ? WeightType.values.firstWhere(
              (w) => w.name == row.weightType,
              orElse: () => WeightType.belt,
            )
          : null,
      weightingFeedback: row.weightingFeedback != null
          ? WeightingFeedback.values.firstWhere(
              (f) => f.name == row.weightingFeedback,
              orElse: () => WeightingFeedback.correct,
            )
          : null,
      weightingFeedbackKg: row.weightingFeedbackKg,
      cost: row.cost,
      costCurrency: row.costCurrency,
      // Weather conditions
      windSpeed: row.windSpeed,
      windDirection: row.windDirection != null
          ? CurrentDirection.values.firstWhere(
              (c) => c.name == row.windDirection,
              orElse: () => CurrentDirection.none,
            )
          : null,
      cloudCover: row.cloudCover != null
          ? CloudCover.values.firstWhere(
              (c) => c.name == row.cloudCover,
              orElse: () => CloudCover.clear,
            )
          : null,
      precipitation: row.precipitation != null
          ? Precipitation.values.firstWhere(
              (p) => p.name == row.precipitation,
              orElse: () => Precipitation.none,
            )
          : null,
      weatherConditions: decodeWeatherConditions(row.weatherConditions),
      humidity: row.humidity,
      weatherDescription: row.weatherDescription,
      weatherCode: row.weatherCode,
      weatherSource: row.weatherSource != null
          ? WeatherSource.values.firstWhere(
              (w) => w.name == row.weatherSource,
              orElse: () => WeatherSource.manual,
            )
          : null,
      weatherFetchedAt: _weatherStampTime(row.weatherFetchedAt),
      tanks: tanks
          .map(
            (t) => domain.DiveTank(
              id: t.id,
              name: t.tankName,
              volume: t.volume,
              workingPressure: t.workingPressure,
              startPressure: t.startPressure,
              endPressure: t.endPressure,
              gasMix: domain.GasMix(o2: t.o2Percent, he: t.hePercent),
              role: TankRole.values.firstWhere(
                (r) => r.name == t.tankRole,
                orElse: () => TankRole.backGas,
              ),
              material: t.tankMaterial != null
                  ? TankMaterial.values.firstWhere(
                      (m) => m.name == t.tankMaterial,
                      orElse: () => TankMaterial.aluminum,
                    )
                  : null,
              roleSource: TankRoleSource.fromName(t.roleSource),
              handSetFields: t.handSetFields,
              order: t.tankOrder,
              presetName: t.presetName,
              computerId: t.computerId,
              transmitterSerial: t.transmitterSerial,
              sourceId: t.sourceId,
              regulatorEquipmentId: t.regulatorEquipmentId,
              extraRegulatorIds: decodeExtraRegulatorIds(t.extraRegulatorIds),
              tripCylinderId: t.tripCylinderId,
              fillCardId: t.fillCardId,
              fillCardFills: t.fillCardFills,
              passportId: t.passportId,
              twinPassportId: t.twinPassportId,
              equipmentId: t.equipmentId,
              sourceTankIndex: t.sourceTankIndex,
              sharedComputerIds: decodeSharedComputerIds(t.sharedComputerIds),
              usageDuration: t.usageDuration != null
                  ? Duration(seconds: t.usageDuration!)
                  : null,
              surfaceBreathingDuration: t.surfaceBreathingDuration != null
                  ? Duration(seconds: t.surfaceBreathingDuration!)
                  : null,
              hasPressureSeries: loggedTankIds.contains(t.id),
            ),
          )
          .toList(),
      profile: const [], // Profile not loaded for list views
      gear: gear,
      weights: weights, // Only callers that show them preload them
      isFavorite: row.isFavorite,
      excludedFromStats: row.excludedFromStats,
      excludedFromGasStats: row.excludedFromGasStats,
      recordingValidity: DiveRecordingValidity.values.firstWhere(
        (v) => v.name == row.recordingValidity,
        orElse: () => DiveRecordingValidity.valid,
      ),
      gasSwitchesEdited: row.gasSwitchesEdited,
      handSetFields: row.handSetFields,
      mediaTimeOffsetSeconds: row.mediaTimeOffsetSeconds,
      coverMediaId: row.coverMediaId,
      tags: tags,
      // CCR/SCR rebreather fields (v1.5)
      diveMode: DiveMode.fromCode(row.diveMode),
      setpointLow: row.setpointLow,
      setpointHigh: row.setpointHigh,
      setpointDeco: row.setpointDeco,
      scrType: ScrType.fromCode(row.scrType),
      scrInjectionRate: row.scrInjectionRate,
      scrAdditionRatio: row.scrAdditionRatio,
      scrOrificeSize: row.scrOrificeSize,
      assumedVo2: row.assumedVo2,
      diluentGas: row.diluentO2 != null
          ? domain.GasMix(o2: row.diluentO2!, he: row.diluentHe ?? 0)
          : null,
      loopO2Min: row.loopO2Min,
      loopO2Max: row.loopO2Max,
      loopO2Avg: row.loopO2Avg,
      loopVolume: row.loopVolume,
      scrubber: row.scrubberType != null
          ? domain.ScrubberInfo(
              type: row.scrubberType!,
              ratedMinutes: row.scrubberDurationMinutes,
              remainingMinutes: row.scrubberRemainingMinutes,
            )
          : null,
      // Dive planner (v1.5)
      isPlanned: row.isPlanned,
      isDraft: row.isDraft,
      outingId: row.outingId,
      // Training courses (issue #2515); callers that do not preload the set
      // get the representative alone.
      courseIds: courseIds ?? [?row.courseId],
      // Import source tracking
      importSource: row.importSource,
      importId: row.importId,
      // User-defined custom fields
      customFields: customFields,
    );
  }

  /// Legacy method that loads all related data for a single dive (used for detail views)
  ///
  /// [offUiIsolate] is for a read of one dive; see [_reduceRows].
  Future<domain.Dive> _mapRowToDive(
    Dive row, {
    bool offUiIsolate = false,
  }) async {
    // Get tanks for this dive
    final tanksQuery = _db.select(_db.diveTanks)
      ..where((t) => t.diveId.equals(row.id))
      ..orderBy([(t) => OrderingTerm.asc(t.tankOrder)]);
    final tankRows = await tanksQuery.get();

    // Get per-tank pressure data to derive start/end pressure when the dive
    // computer provided time-series readings.
    // One source per stretch of a tank, never two interleaved (#2440), and
    // no signal dropout standing in for either endpoint (#2441).
    final tankSeries = selectTankSeriesPerSource(
      await _tankSeries.getSeriesForDive(row.id),
      preferredSourceId: await _tankSeries.primarySourceId(row.id),
    );
    final startPressureByTank = <String, double>{};
    final endPressureByTank = <String, double>{};
    final byTank = <String, List<dynamic>>{};
    final pressuresByTank = <String, List<domain.TankPressurePoint>>{};
    for (final s in tankSeries) {
      byTank.putIfAbsent(s.tankId, () => []).add(s);
    }
    for (final entry in byTank.entries) {
      final merged = mergeTankSeriesPoints(entry.value.cast());
      pressuresByTank[entry.key] = [
        for (final p in merged)
          domain.TankPressurePoint(
            tankId: entry.key,
            timestamp: p.timestamp,
            pressure: p.pressure,
          ),
      ];
      final endpoints = cleanSeriesEndpoints([
        for (final p in merged) (t: p.timestamp, bar: p.pressure),
      ]);
      if (endpoints == null) continue;
      startPressureByTank[entry.key] = endpoints.start;
      endPressureByTank[entry.key] = endpoints.end;
    }

    // Which cylinders a transmitter logged, from whether a series row exists
    // rather than from the series decoded above, which drops a row it cannot
    // read: the list read and the SQL ask the same question (issue #2930).
    final loggedTankIds = await _loggedTankIdsFor([row.id]);

    // Get profile for this dive from [_mergedSeriesPoints].
    // [getMergedProfile] mirrors this read and the two must stay in step.
    final seriesProfile = await _mergedSeriesPoints(
      row.id,
      offUiIsolate: offUiIsolate,
    );

    // Get equipment for this dive. See [_mapRowsWithPreloadedData] for why
    // this is ordered.
    final equipmentQuery =
        _db.select(_db.diveEquipment).join([
            innerJoin(
              _db.equipment,
              _db.equipment.id.equalsExp(_db.diveEquipment.equipmentId),
            ),
          ])
          ..where(_db.diveEquipment.diveId.equals(row.id))
          ..orderBy([
            OrderingTerm.asc(_db.equipment.type),
            OrderingTerm.asc(_db.equipment.name),
            OrderingTerm.asc(_db.equipment.id),
          ]);
    final equipmentRows = await equipmentQuery.get();
    final equipmentItems = equipmentRows.map((joinRow) {
      final e = joinRow.readTable(_db.equipment);
      return EquipmentItem(
        id: e.id,
        diverId: e.diverId,
        name: e.name,
        type: EquipmentType.values.firstWhere(
          (t) => t.name == e.type,
          orElse: () => EquipmentType.other,
        ),
        brand: e.brand,
        model: e.model,
        serialNumber: e.serialNumber,
        status: EquipmentStatus.values.firstWhere(
          (s) => s.name == e.status,
          orElse: () => EquipmentStatus.active,
        ),
        purchaseDate: e.purchaseDate != null
            ? DateTime.fromMillisecondsSinceEpoch(e.purchaseDate!)
            : null,
        purchasePrice: e.purchasePrice,
        purchaseCurrency: e.purchaseCurrency,
        lastServiceDate: e.lastServiceDate != null
            ? DateTime.fromMillisecondsSinceEpoch(e.lastServiceDate!)
            : null,
        serviceIntervalDays: e.serviceIntervalDays,
        notes: e.notes,
        isActive: e.isActive,
        // See [_mapRowsWithPreloadedData]: the "date added" gear sort reads
        // this and ties on null without it.
        createdAt: DateTime.fromMillisecondsSinceEpoch(e.createdAt),
      );
    }).toList();
    final singleDiveEquipmentAttrs = await _equipmentAttributesFor(
      equipmentItems.map((i) => i.id),
    );
    final hydratedEquipmentItems = equipmentItems
        .map(
          (i) => i.copyWith(
            attributes: singleDiveEquipmentAttrs[i.id] ?? const [],
          ),
        )
        .toList();
    final singleDiveProvenance = <GearProvenance>[];
    for (final joinRow in equipmentRows) {
      final link = joinRow.readTable(_db.diveEquipment);
      singleDiveProvenance.add(
        GearProvenance(
          equipmentId: link.equipmentId,
          viaEquipmentId: link.viaEquipmentId,
          viaSetId: link.viaSetId,
        ),
      );
    }

    // Get weights for this dive
    final weights = await _loadWeightsForDive(row.id);

    // Get custom fields for this dive
    final customFields = await _loadCustomFieldsForDive(row.id);

    // Get site if exists
    domain.DiveSite? site;
    if (row.siteId != null) {
      final siteQuery = _db.select(_db.diveSites)
        ..where((t) => t.id.equals(row.siteId!));
      final siteRow = await siteQuery.getSingleOrNull();
      if (siteRow != null) {
        site = mapDiveSiteRow(siteRow);
      }
    }

    // Get dive center if exists
    domain.DiveCenter? diveCenter;
    if (row.diveCenterId != null) {
      final centerQuery = _db.select(_db.diveCenters)
        ..where((t) => t.id.equals(row.diveCenterId!));
      final centerRow = await centerQuery.getSingleOrNull();
      if (centerRow != null) {
        diveCenter = domain.DiveCenter(
          id: centerRow.id,
          name: centerRow.name,
          street: centerRow.street,
          city: centerRow.city,
          stateProvince: centerRow.stateProvince,
          postalCode: centerRow.postalCode,
          latitude: centerRow.latitude,
          longitude: centerRow.longitude,
          country: centerRow.country,
          phone: centerRow.phone,
          whatsapp: centerRow.whatsapp,
          email: centerRow.email,
          website: centerRow.website,
          affiliations:
              centerRow.affiliations
                  ?.split(',')
                  .map((s) => s.trim())
                  .where((s) => s.isNotEmpty)
                  .toList() ??
              [],
          rating: centerRow.rating,
          notes: centerRow.notes,
          isPermanentlyClosed: centerRow.isPermanentlyClosed,
          logo: centerRow.logo,
          stampSvg: centerRow.stampSvg,
          createdAt: DateTime.fromMillisecondsSinceEpoch(centerRow.createdAt),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(centerRow.updatedAt),
        );
      }
    }

    // Get trip if exists
    domain.Trip? trip;
    if (row.tripId != null) {
      final tripQuery = _db.select(_db.trips)
        ..where((t) => t.id.equals(row.tripId!));
      final tripRow = await tripQuery.getSingleOrNull();
      if (tripRow != null) {
        trip = domain.Trip(
          id: tripRow.id,
          name: tripRow.name,
          startDate: storedTripDay(tripRow.startDate, tripRow.endDate),
          endDate: storedTripDay(tripRow.endDate, tripRow.startDate),
          location: tripRow.location,
          resortName: tripRow.resortName,
          liveaboardName: tripRow.liveaboardName,
          notes: tripRow.notes,
          expectedDives: tripRow.expectedDives,
          expectedRuntimeMinutes: tripRow.expectedRuntimeMinutes,
          // The trip's own visibility scale (issue #5543), which the dive
          // form stands in while the trip's resolved scale is read.
          visibilityScalePreset: tripVisibilityPresetFrom(
            tripRow.visibilityScale,
          ),
          visibilityExcellentM: tripRow.visibilityExcellentM,
          visibilityGoodM: tripRow.visibilityGoodM,
          visibilityModerateM: tripRow.visibilityModerateM,
          createdAt: DateTime.fromMillisecondsSinceEpoch(tripRow.createdAt),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(tripRow.updatedAt),
        );
      }
    }

    // Get tags for this dive
    final tags = await _tagRepository.getTagsForDive(row.id);
    final diveTypesByDive = await _diveTypesForDives([row.id]);
    final diveTypeIds = diveTypesByDive[row.id] ?? [row.diveType];
    final courseIds =
        (await _courseLinks.courseIdsForDives([row.id]))[row.id] ??
        const <String>[];
    final diverRoleIds =
        (await _roleLinks.resolveDiverRoleIds({
          row.id: row.diverRole,
        }))[row.id] ??
        const <String>[];

    // Derive waterTemp from the profile if not set on the dive row. Some
    // imports populate per-sample temperature but miss the dive-level field.
    final effectiveWaterTemp =
        row.waterTemp ?? ProfileWaterTemperature.minimumOf(seriesProfile);

    final dive = domain.Dive(
      id: row.id,
      diverId: row.diverId,
      diveNumber: row.diveNumber,
      dateTime: DateTime.fromMillisecondsSinceEpoch(
        row.diveDateTime,
        isUtc: true,
      ),
      entryTime: row.entryTime != null
          ? DateTime.fromMillisecondsSinceEpoch(row.entryTime!, isUtc: true)
          : null,
      exitTime: row.exitTime != null
          ? DateTime.fromMillisecondsSinceEpoch(row.exitTime!, isUtc: true)
          : null,
      bottomTime: row.bottomTime != null
          ? Duration(seconds: row.bottomTime!)
          : null,
      runtime: row.runtime != null ? Duration(seconds: row.runtime!) : null,
      maxDepth: row.maxDepth,
      avgDepth: row.avgDepth,
      entryLocation: row.entryLatitude != null && row.entryLongitude != null
          ? domain.GeoPoint(row.entryLatitude!, row.entryLongitude!)
          : null,
      exitLocation: row.exitLatitude != null && row.exitLongitude != null
          ? domain.GeoPoint(row.exitLatitude!, row.exitLongitude!)
          : null,
      waterTemp: effectiveWaterTemp,
      airTemp: row.airTemp,
      visibility: row.visibility != null
          ? Visibility.values.firstWhere(
              (v) => v.name == row.visibility,
              orElse: () => Visibility.unknown,
            )
          : null,
      visibilityMeters: row.visibilityMeters,
      visibilityMinMeters: row.visibilityMinMeters,
      visibilityMaxMeters: row.visibilityMaxMeters,
      diveTypeIds: diveTypeIds,
      buddy: row.buddy,
      diveMaster: row.diveMaster,
      diveOperator: row.diveOperator,
      boatName: row.boatName,
      boatCaptain: row.boatCaptain,
      surfaceConditions: row.surfaceConditions,
      diverRoleIds: diverRoleIds,
      notes: row.notes,
      name: row.name,
      site: site,
      diveCenter: diveCenter,
      trip: trip,
      tripId: row.tripId,
      rating: row.rating,
      // Conditions fields
      currentDirection: row.currentDirection != null
          ? CurrentDirection.values.firstWhere(
              (c) => c.name == row.currentDirection,
              orElse: () => CurrentDirection.none,
            )
          : null,
      currentStrength: row.currentStrength != null
          ? CurrentStrength.values.firstWhere(
              (c) => c.name == row.currentStrength,
              orElse: () => CurrentStrength.none,
            )
          : null,
      swellHeight: row.swellHeight,
      // A height beside a range (an older device's sync) reads as a height.
      swellMinMeters: row.swellHeight == null ? row.swellMinMeters : null,
      swellMaxMeters: row.swellHeight == null ? row.swellMaxMeters : null,
      entryMethod: row.entryMethod != null
          ? EntryMethod.values.firstWhere(
              (e) => e.name == row.entryMethod,
              orElse: () => EntryMethod.other,
            )
          : null,
      exitMethod: row.exitMethod != null
          ? EntryMethod.values.firstWhere(
              (e) => e.name == row.exitMethod,
              orElse: () => EntryMethod.other,
            )
          : null,
      // A legacy empty string reads as none recorded, as the query fields and
      // the statistics read it, so the dive takes its site's.
      waterType: WaterType.values.asNameMap()[row.waterType],
      exposureProtection: ExposureProtection.values
          .asNameMap()[row.exposureProtection],
      altitude: row.altitude,
      surfacePressure: row.surfacePressure,
      surfaceInterval: row.surfaceIntervalSeconds != null
          ? Duration(seconds: row.surfaceIntervalSeconds!)
          : null,
      gradientFactorLow: row.gradientFactorLow,
      gradientFactorHigh: row.gradientFactorHigh,
      decoAlgorithm: row.decoAlgorithm,
      decoConservatism: row.decoConservatism,
      computerTissue: ComputerTissueSnapshot.tryDecode(row.computerTissueJson),
      diveComputerModel: row.diveComputerModel,
      diveComputerSerial: row.diveComputerSerial,
      diveComputerFirmware: row.diveComputerFirmware,
      computerId: row.computerId,
      // Weight system fields
      weightAmount: row.weightAmount,
      weightType: row.weightType != null
          ? WeightType.values.firstWhere(
              (w) => w.name == row.weightType,
              orElse: () => WeightType.belt,
            )
          : null,
      weightingFeedback: row.weightingFeedback != null
          ? WeightingFeedback.values.firstWhere(
              (f) => f.name == row.weightingFeedback,
              orElse: () => WeightingFeedback.correct,
            )
          : null,
      weightingFeedbackKg: row.weightingFeedbackKg,
      cost: row.cost,
      costCurrency: row.costCurrency,
      // Weather conditions
      windSpeed: row.windSpeed,
      windDirection: row.windDirection != null
          ? CurrentDirection.values.firstWhere(
              (c) => c.name == row.windDirection,
              orElse: () => CurrentDirection.none,
            )
          : null,
      cloudCover: row.cloudCover != null
          ? CloudCover.values.firstWhere(
              (c) => c.name == row.cloudCover,
              orElse: () => CloudCover.clear,
            )
          : null,
      precipitation: row.precipitation != null
          ? Precipitation.values.firstWhere(
              (p) => p.name == row.precipitation,
              orElse: () => Precipitation.none,
            )
          : null,
      weatherConditions: decodeWeatherConditions(row.weatherConditions),
      humidity: row.humidity,
      weatherDescription: row.weatherDescription,
      weatherCode: row.weatherCode,
      weatherSource: row.weatherSource != null
          ? WeatherSource.values.firstWhere(
              (w) => w.name == row.weatherSource,
              orElse: () => WeatherSource.manual,
            )
          : null,
      weatherFetchedAt: _weatherStampTime(row.weatherFetchedAt),
      tanks: tankRows.map((t) {
        return domain.DiveTank(
          id: t.id,
          name: t.tankName,
          volume: t.volume,
          workingPressure: t.workingPressure,
          startPressure: t.startPressure ?? startPressureByTank[t.id],
          endPressure: t.endPressure ?? endPressureByTank[t.id],
          gasMix: domain.GasMix(o2: t.o2Percent, he: t.hePercent),
          role: TankRole.values.firstWhere(
            (r) => r.name == t.tankRole,
            orElse: () => TankRole.backGas,
          ),
          material: t.tankMaterial != null
              ? TankMaterial.values.firstWhere(
                  (m) => m.name == t.tankMaterial,
                  orElse: () => TankMaterial.aluminum,
                )
              : null,
          roleSource: TankRoleSource.fromName(t.roleSource),
          handSetFields: t.handSetFields,
          order: t.tankOrder,
          presetName: t.presetName,
          computerId: t.computerId,
          transmitterSerial: t.transmitterSerial,
          sourceId: t.sourceId,
          regulatorEquipmentId: t.regulatorEquipmentId,
          extraRegulatorIds: decodeExtraRegulatorIds(t.extraRegulatorIds),
          tripCylinderId: t.tripCylinderId,
          fillCardId: t.fillCardId,
          fillCardFills: t.fillCardFills,
          passportId: t.passportId,
          twinPassportId: t.twinPassportId,
          equipmentId: t.equipmentId,
          sourceTankIndex: t.sourceTankIndex,
          sharedComputerIds: decodeSharedComputerIds(t.sharedComputerIds),
          usageDuration: t.usageDuration != null
              ? Duration(seconds: t.usageDuration!)
              : null,
          surfaceBreathingDuration: t.surfaceBreathingDuration != null
              ? Duration(seconds: t.surfaceBreathingDuration!)
              : null,
          hasPressureSeries: loggedTankIds.contains(t.id),
        );
      }).toList(),
      profile: seriesProfile,
      gear: gearLinksFor(hydratedEquipmentItems, singleDiveProvenance),
      weights: weights,
      isFavorite: row.isFavorite,
      excludedFromStats: row.excludedFromStats,
      excludedFromGasStats: row.excludedFromGasStats,
      recordingValidity: DiveRecordingValidity.values.firstWhere(
        (v) => v.name == row.recordingValidity,
        orElse: () => DiveRecordingValidity.valid,
      ),
      gasSwitchesEdited: row.gasSwitchesEdited,
      handSetFields: row.handSetFields,
      mediaTimeOffsetSeconds: row.mediaTimeOffsetSeconds,
      coverMediaId: row.coverMediaId,
      tags: tags,
      // CCR/SCR rebreather fields (v1.5)
      diveMode: DiveMode.fromCode(row.diveMode),
      setpointLow: row.setpointLow,
      setpointHigh: row.setpointHigh,
      setpointDeco: row.setpointDeco,
      scrType: ScrType.fromCode(row.scrType),
      scrInjectionRate: row.scrInjectionRate,
      scrAdditionRatio: row.scrAdditionRatio,
      scrOrificeSize: row.scrOrificeSize,
      assumedVo2: row.assumedVo2,
      diluentGas: row.diluentO2 != null
          ? domain.GasMix(o2: row.diluentO2!, he: row.diluentHe ?? 0)
          : null,
      loopO2Min: row.loopO2Min,
      loopO2Max: row.loopO2Max,
      loopO2Avg: row.loopO2Avg,
      loopVolume: row.loopVolume,
      scrubber: row.scrubberType != null
          ? domain.ScrubberInfo(
              type: row.scrubberType!,
              ratedMinutes: row.scrubberDurationMinutes,
              remainingMinutes: row.scrubberRemainingMinutes,
            )
          : null,
      // Dive planner (v1.5)
      isPlanned: row.isPlanned,
      isDraft: row.isDraft,
      outingId: row.outingId,
      // Training courses (issue #2515)
      courseIds: courseIds,
      // Import source tracking
      importSource: row.importSource,
      importId: row.importId,
      // User-defined custom fields
      customFields: customFields,
    );

    // Surface time a switch logged on the surface or a pressure still falling
    // there says a cylinder was breathed in, worked out from the same series
    // and switches the dive page reads so SAC by cylinder agrees (#2930).
    final switchRows = await (_db.select(
      _db.gasSwitches,
    )..where((t) => t.diveId.equals(row.id))).get();
    return dive.copyWith(
      surfaceBreathing: diveSurfaceBreathing(
        profile: dive.profile,
        tanks: dive.tanks,
        switches: [
          for (final sw in switchRows)
            (tankId: sw.tankId, timestamp: sw.timestamp),
        ],
        tankPressures: pressuresByTank,
      ),
    );
  }

  // ============================================================================
  // Import ID Operations
  // ============================================================================

  /// Get all import IDs that have already been imported.
  ///
  /// Used for fast duplicate detection during imports.
  Future<Set<String>> getImportIds({String? diverId}) async {
    final query = _db.selectOnly(_db.dives)
      ..addColumns([_db.dives.importId])
      ..where(_db.dives.importId.isNotNull());
    if (diverId != null) {
      query.where(_db.dives.diverId.equals(diverId));
    }
    final rows = await query.get();
    return rows
        .map((row) => row.read(_db.dives.importId))
        .whereType<String>()
        .toSet();
  }

  // ============================================================================
  // Favorite Operations
  // ============================================================================

  /// Toggle favorite status for a dive
  Future<void> toggleFavorite(String diveId) async {
    try {
      _log.info('Toggling favorite for dive: $diveId');
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.customStatement(
        '''
        UPDATE dives SET is_favorite = NOT is_favorite, updated_at = ?
        WHERE id = ?
      ''',
        [now, diveId],
      );
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Toggled favorite for dive: $diveId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to toggle favorite for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Set favorite status for a dive
  Future<void> setFavorite(String diveId, bool isFavorite) async {
    try {
      _log.info('Setting favorite=$isFavorite for dive: $diveId');
      final now = DateTime.now().millisecondsSinceEpoch;
      final updated =
          await (_db.update(
            _db.dives,
          )..where((t) => t.id.equals(diveId))).write(
            DivesCompanion(
              isFavorite: Value(isFavorite),
              updatedAt: Value(now),
            ),
          );
      // A stale or deleted diveId updates nothing; marking it pending would
      // leave a sync record pointing at a row that does not exist.
      if (updated == 0) {
        _log.info('No dive matched id, skipping favorite update: $diveId');
        return;
      }
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Set favorite=$isFavorite for dive: $diveId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set favorite for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get all favorite dives
  Future<List<domain.Dive>> getFavoriteDives({String? diverId}) async {
    try {
      final query = _db.select(_db.dives)
        ..where((t) => t.isFavorite.equals(true))
        ..orderBy([
          (t) => OrderingTerm.desc(coalesce([t.entryTime, t.diveDateTime])),
          (t) => OrderingTerm.desc(t.diveNumber),
        ]);

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final rows = await query.get();
      return await Future.wait(rows.map(_mapRowToDive));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get favorite dives',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Planned Dive Operations (v1.5)
  // ============================================================================

  /// The drafts (issue #637) of [diverId], every diver's when null, newest
  /// entry first. Only `is_draft` rows, read without their samples: the
  /// draft listings (the Home card, the reminders, the conditions fill, the
  /// open dive) run on every dive change and draw no profile.
  Future<List<domain.Dive>> getDraftDives({String? diverId}) async {
    final query = _db.selectOnly(_db.dives)
      ..addColumns([_db.dives.id])
      ..where(_db.dives.isDraft.equals(true))
      ..orderBy([
        OrderingTerm.desc(
          coalesce([_db.dives.entryTime, _db.dives.diveDateTime]),
        ),
      ]);
    if (diverId != null) query.where(_db.dives.diverId.equals(diverId));
    final ids = [for (final row in await query.get()) row.read(_db.dives.id)!];
    final byId = {
      for (final dive in await getDivesByIdsWithoutSamples(ids)) dive.id: dive,
    };
    return [for (final id in ids) ?byId[id]];
  }

  /// The plans and drafts a download may fill (issue #637): every dive of
  /// [diverId] still waiting for its dive computer readings, newest first,
  /// scoped as [getPlannedDives] is. The fill pass reads its targets only
  /// through this.
  Future<List<domain.Dive>> getUnfilledDives({String? diverId}) async {
    try {
      final query = _db.select(_db.dives)
        ..where((t) => t.isPlanned.equals(true) | t.isDraft.equals(true))
        ..orderBy([
          (t) => OrderingTerm.desc(coalesce([t.entryTime, t.diveDateTime])),
        ]);

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final rows = await query.get();
      return await Future.wait(rows.map(_mapRowToDive));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get unfilled dives',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get all planned dives (not yet executed)
  Future<List<domain.Dive>> getPlannedDives({String? diverId}) async {
    try {
      final query = _db.select(_db.dives)
        ..where((t) => t.isPlanned.equals(true))
        ..orderBy([
          (t) => OrderingTerm.desc(coalesce([t.entryTime, t.diveDateTime])),
        ]);

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final rows = await query.get();
      return await Future.wait(rows.map(_mapRowToDive));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get planned dives',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Create a new planned dive
  Future<domain.Dive> createPlannedDive(domain.Dive plan) async {
    try {
      // Ensure isPlanned is true
      final plannedDive = plan.copyWith(isPlanned: true);
      return await createDive(plannedDive);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create planned dive',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Convert a planned dive to an actual dive
  /// Sets isPlanned to false and optionally updates the dateTime
  Future<String> convertPlanToActualDive(
    String planId, {
    DateTime? actualDateTime,
  }) async {
    try {
      _log.info('Converting planned dive to actual: $planId');

      // Get the planned dive first
      final plannedDive = await getDiveById(planId);
      if (plannedDive == null) {
        throw Exception('Planned dive not found: $planId');
      }

      if (!plannedDive.isPlanned) {
        throw Exception('Dive is not a planned dive: $planId');
      }

      await _promote(plannedDive, actualDateTime: actualDateTime);
      _log.info('Converted planned dive to actual: $planId');
      return planId;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to convert planned dive: $planId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Makes the plan or draft [diveId] an ordinary logged dive (issue #637):
  /// clears both flags and gives it the next free number of its diver, as
  /// [convertPlanToActualDive] does for a plan. [actualDateTime], when given,
  /// becomes its start. Throws a [StateError] for a dive that is neither.
  Future<String> promoteToLoggedDive(
    String diveId, {
    DateTime? actualDateTime,
  }) async {
    final dive = await getDiveById(diveId);
    if (dive == null || !(dive.isPlanned || dive.isDraft)) {
      throw StateError('Dive $diveId is neither a plan nor a draft');
    }
    await _promote(dive, actualDateTime: actualDateTime);
    return diveId;
  }

  Future<void> _promote(domain.Dive dive, {DateTime? actualDateTime}) async {
    final diveNumber = await getNextDiveNumber(diverId: dive.diverId);
    final now = DateTime.now().millisecondsSinceEpoch;
    await (_db.update(_db.dives)..where((t) => t.id.equals(dive.id))).write(
      DivesCompanion(
        isPlanned: const Value(false),
        isDraft: const Value(false),
        diveDateTime: actualDateTime != null
            ? Value(actualDateTime.millisecondsSinceEpoch)
            : const Value.absent(),
        entryTime: actualDateTime != null
            ? Value(actualDateTime.millisecondsSinceEpoch)
            : const Value.absent(),
        diveNumber: Value(diveNumber),
        updatedAt: Value(now),
      ),
    );
    await _syncRepository.markRecordPending(
      entityType: 'dives',
      recordId: dive.id,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
  }

  /// Delete a planned dive
  Future<void> deletePlannedDive(String planId) async {
    try {
      _log.info('Deleting planned dive: $planId');

      // Verify it's a planned dive
      final dive = await getDiveById(planId);
      if (dive == null) {
        throw Exception('Planned dive not found: $planId');
      }

      if (!dive.isPlanned) {
        throw Exception('Dive is not a planned dive: $planId');
      }

      // Delete using existing delete method
      await deleteDive(planId);
      _log.info('Deleted planned dive: $planId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete planned dive: $planId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Load weights for a dive
  Future<List<domain.DiveWeight>> _loadWeightsForDive(String diveId) async {
    try {
      final query = _db.select(_db.diveWeights)
        ..where((w) => w.diveId.equals(diveId));
      final rows = await query.get();
      return rows.map(_mapWeightRow).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to load weights for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  /// [_loadWeightsForDive] for [diveIds] in one statement, grouped by dive.
  /// A dive with no weights has no entry.
  Future<Map<String, List<domain.DiveWeight>>> _weightsForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return const {};
    final rows = await (_db.select(
      _db.diveWeights,
    )..where((w) => w.diveId.isIn(diveIds))).get();
    final byDive = <String, List<domain.DiveWeight>>{};
    for (final row in rows) {
      byDive.putIfAbsent(row.diveId, () => []).add(_mapWeightRow(row));
    }
    return byDive;
  }

  /// The type of the weight row on [diverId]'s most recent dive that has one,
  /// or null when they have none (issue #3422). Asks the log rather than a
  /// sheet, since a sheet filtered to weightless dives holds no answer. A
  /// logged dive's weight comes before a plan's, which can be dated months
  /// ahead (issue #5166); a plan answers only when nothing logged does.
  Future<WeightType?> latestWeightType(String? diverId) async {
    final query =
        _db.select(_db.diveWeights).join([
            innerJoin(
              _db.dives,
              _db.dives.id.equalsExp(_db.diveWeights.diveId),
            ),
          ])
          ..orderBy([
            OrderingTerm.asc(_db.dives.isPlanned),
            OrderingTerm.desc(_db.dives.diveDateTime),
          ])
          ..limit(1);
    if (diverId != null) query.where(_db.dives.diverId.equals(diverId));
    final row = await query.getSingleOrNull();
    return row == null
        ? null
        : _mapWeightRow(row.readTable(_db.diveWeights)).weightType;
  }

  /// Sets the amount of a dive's single weight row in place, keeping its id
  /// (issue #3422). No rows: inserts one of [newRowType]. One row: updates
  /// it, or deletes it (tombstoned) when [amountKg] is null. Two or more
  /// rows: throws [StateError], since the cell cannot say which row it
  /// means. No transaction, no notify: the caller owns those.
  Future<void> setSingleWeightAmount(
    String diveId,
    double? amountKg, {
    required WeightType newRowType,
  }) async {
    final existing = await _loadWeightsForDive(diveId);
    if (existing.length > 1) {
      throw StateError(
        'Dive $diveId has ${existing.length} weight rows; '
        'a single amount cannot choose one',
      );
    }
    final List<domain.DiveWeight> desired;
    if (amountKg == null) {
      desired = const [];
    } else if (existing.isEmpty) {
      desired = [
        domain.DiveWeight(
          id: '',
          diveId: diveId,
          weightType: newRowType,
          amountKg: amountKg,
        ),
      ];
    } else {
      desired = [existing.single.copyWith(amountKg: amountKg)];
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    await _writeWeightDiff(diveId, desired, now);
    _tickDives();
  }

  domain.DiveWeight _mapWeightRow(DiveWeight row) => domain.DiveWeight(
    id: row.id,
    diveId: row.diveId,
    weightType: WeightType.values.firstWhere(
      (w) => w.name == row.weightType,
      orElse: () => WeightType.belt,
    ),
    amountKg: row.amountKg,
    notes: row.notes,
    label: row.label,
    side: weightSideFromName(row.side),
  );

  /// Load custom fields for a dive
  Future<List<domain.DiveCustomField>> _loadCustomFieldsForDive(
    String diveId,
  ) async {
    try {
      return await _customFieldRepository.getFieldsForDive(diveId);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to load custom fields for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  // ============================================================================
  // Gas Switch Operations
  // ============================================================================

  /// Get gas switches for a dive, ordered by timestamp
  /// Returns gas switches with full tank info for display purposes
  Future<List<GasSwitchWithTank>> getGasSwitchesForDive(String diveId) async {
    try {
      // Join gas_switches with dive_tanks to get full tank info
      final query =
          _db.select(_db.gasSwitches).join([
              innerJoin(
                _db.diveTanks,
                _db.diveTanks.id.equalsExp(_db.gasSwitches.tankId),
              ),
            ])
            ..where(_db.gasSwitches.diveId.equals(diveId))
            ..orderBy([OrderingTerm.asc(_db.gasSwitches.timestamp)]);

      final rows = await query.get();
      final numbers = await _numbersOfUnnamedCylinders(rows);
      return [for (final row in rows) _mapGasSwitchRow(row, numbers)];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get gas switches for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  /// [getGasSwitchesForDive] for many dives at once, keyed by dive id; a
  /// dive without switches is absent.
  ///
  /// One statement per [kSeriesIdChunkSize] ids instead of one per dive, so
  /// the full UDDF export costs the same for any logbook size (issue #1867),
  /// and one more for all of them where a switch names an unnamed cylinder.
  /// Each dive keeps the per-dive read's timestamp order, and a failure is
  /// logged and yields no switches, as that read's does.
  Future<Map<String, List<GasSwitchWithTank>>> getGasSwitchesForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return {};
    try {
      final rows = [
        for (final chunk in seriesIdChunks(diveIds))
          ...await (_db.select(_db.gasSwitches).join([
                  innerJoin(
                    _db.diveTanks,
                    _db.diveTanks.id.equalsExp(_db.gasSwitches.tankId),
                  ),
                ])
                ..where(_db.gasSwitches.diveId.isIn(chunk))
                ..orderBy([OrderingTerm.asc(_db.gasSwitches.timestamp)]))
              .get(),
      ];
      final numbers = await _numbersOfUnnamedCylinders(rows);
      final byDive = <String, List<GasSwitchWithTank>>{};
      for (final row in rows) {
        final gasSwitch = _mapGasSwitchRow(row, numbers);
        byDive.putIfAbsent(gasSwitch.gasSwitch.diveId, () => []).add(gasSwitch);
      }
      return byDive;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get gas switches for ${diveIds.length} dives',
        error: e,
        stackTrace: stackTrace,
      );
      return {};
    }
  }

  /// The dive page's number for each cylinder of the dives on which a switch
  /// in [rows] names one without a name of its own, by tank id: it goes by
  /// that number (issue #5806). Nothing is read when every one has a name.
  Future<Map<String, int>> _numbersOfUnnamedCylinders(List<TypedResult> rows) =>
      cylinderNumbersOfDives(_db, {
        for (final row in rows)
          if (row.readTable(_db.diveTanks) case final tank
              when tank.tankName == null)
            tank.diveId,
      });

  /// A `gas_switches` row joined to its `dive_tanks` row. [numbers] are
  /// [_numbersOfUnnamedCylinders].
  GasSwitchWithTank _mapGasSwitchRow(
    TypedResult row,
    Map<String, int> numbers,
  ) {
    final gs = row.readTable(_db.gasSwitches);
    final tank = row.readTable(_db.diveTanks);

    return GasSwitchWithTank(
      gasSwitch: GasSwitch(
        id: gs.id,
        diveId: gs.diveId,
        timestamp: gs.timestamp,
        tankId: gs.tankId,
        depth: gs.depth,
        createdAt: DateTime.fromMillisecondsSinceEpoch(gs.createdAt),
        computerId: gs.computerId,
      ),
      tankName: tank.tankName ?? 'Cylinder ${numbers[tank.id] ?? 1}',
      gasMix: _formatGasMixName(tank.o2Percent, tank.hePercent),
      o2Fraction: tank.o2Percent / 100.0,
      heFraction: tank.hePercent / 100.0,
    );
  }

  /// Format gas mix as a readable name (e.g., "Air", "EAN32", "Tx 21/35")
  String _formatGasMixName(double o2, double he) {
    return domain.GasMix(o2: o2, he: he).name;
  }

  /// Create a gas switch record
  Future<GasSwitch> createGasSwitch(GasSwitch gasSwitch) async {
    try {
      final id = gasSwitch.id.isEmpty ? _uuid.v4() : gasSwitch.id;
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db
          .into(_db.gasSwitches)
          .insert(
            GasSwitchesCompanion(
              id: Value(id),
              diveId: Value(gasSwitch.diveId),
              timestamp: Value(gasSwitch.timestamp),
              tankId: Value(gasSwitch.tankId),
              depth: Value(gasSwitch.depth),
              createdAt: Value(now),
              computerId: Value(gasSwitch.computerId),
            ),
          );

      await _syncRepository.markRecordPending(
        entityType: 'gasSwitches',
        recordId: id,
        localUpdatedAt: now,
      );
      await (_db.update(_db.dives)..where((t) => t.id.equals(gasSwitch.diveId)))
          .write(DivesCompanion(updatedAt: Value(now)));
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: gasSwitch.diveId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();

      _log.info('Created gas switch for dive: ${gasSwitch.diveId}');
      return gasSwitch.copyWith(id: id);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create gas switch',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Delete a gas switch
  Future<void> deleteGasSwitch(String id) async {
    try {
      final existing = await (_db.select(
        _db.gasSwitches,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      await (_db.delete(_db.gasSwitches)..where((t) => t.id.equals(id))).go();
      if (existing != null) {
        await _syncRepository.logDeletion(
          entityType: 'gasSwitches',
          recordId: existing.id,
        );
        final now = DateTime.now().millisecondsSinceEpoch;
        await (_db.update(_db.dives)
              ..where((t) => t.id.equals(existing.diveId)))
            .write(DivesCompanion(updatedAt: Value(now)));
        await _syncRepository.markRecordPending(
          entityType: 'dives',
          recordId: existing.diveId,
          localUpdatedAt: now,
        );
      }
      SyncEventBus.notifyLocalChange();
      _log.info('Deleted gas switch: $id');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete gas switch: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Delete all gas switches for a dive
  Future<void> deleteGasSwitchesForDive(String diveId) async {
    try {
      final existing = await (_db.select(
        _db.gasSwitches,
      )..where((t) => t.diveId.equals(diveId))).get();
      await (_db.delete(
        _db.gasSwitches,
      )..where((t) => t.diveId.equals(diveId))).go();
      for (final row in existing) {
        await _syncRepository.logDeletion(
          entityType: 'gasSwitches',
          recordId: row.id,
        );
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
        DivesCompanion(updatedAt: Value(now)),
      );
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Deleted gas switches for dive: $diveId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete gas switches for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Bulk insert gas switches (for dive computer imports)
  Future<void> insertGasSwitches(List<GasSwitch> switches) async {
    if (switches.isEmpty) return;

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final diveIds = <String>{};
      for (final gs in switches) {
        final id = gs.id.isEmpty ? _uuid.v4() : gs.id;
        diveIds.add(gs.diveId);
        await _db
            .into(_db.gasSwitches)
            .insert(
              GasSwitchesCompanion(
                id: Value(id),
                diveId: Value(gs.diveId),
                timestamp: Value(gs.timestamp),
                tankId: Value(gs.tankId),
                depth: Value(gs.depth),
                createdAt: Value(now),
                computerId: Value(gs.computerId),
              ),
            );
        await _syncRepository.markRecordPending(
          entityType: 'gasSwitches',
          recordId: id,
          localUpdatedAt: now,
        );
      }
      for (final diveId in diveIds) {
        await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
          DivesCompanion(updatedAt: Value(now)),
        );
        await _syncRepository.markRecordPending(
          entityType: 'dives',
          recordId: diveId,
          localUpdatedAt: now,
        );
      }
      SyncEventBus.notifyLocalChange();
      _log.info('Inserted ${switches.length} gas switches');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to bulk insert gas switches',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Profile Event Operations
  // ============================================================================

  /// Which of [ids] already name a profile event row, on any dive. A backup
  /// restore carries each event's own id (#4109), and gives its new dive a
  /// fresh one in place of any of these.
  Future<Set<String>> existingProfileEventIds(Iterable<String> ids) =>
      takenProfileEventIds(_db, ids);

  /// Bulk insert profile events (for dive computer imports and analysis
  /// results). Duplicate ids throw, so a write that must be all or nothing
  /// fails loudly.
  Future<void> insertProfileEvents(List<ProfileEvent> events) async {
    if (events.isEmpty) return;

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final diveIds = <String>{};
      for (final event in events) {
        final id = event.id.isEmpty ? _uuid.v4() : event.id;
        diveIds.add(event.diveId);
        // Drift's default conflict mode is `insertOrFail`: callers pass unique
        // ids (fresh, or a domain entity's own).
        await _db
            .into(_db.diveProfileEvents)
            .insert(
              DiveProfileEventsCompanion(
                id: Value(id),
                diveId: Value(event.diveId),
                timestamp: Value(event.timestamp),
                eventType: Value(event.eventType.name),
                severity: Value(event.severity.name),
                description: Value(event.description),
                depth: Value(event.depth),
                value: Value(event.value),
                tankId: Value(event.tankId),
                source: Value(event.source.name),
                // Which computer logged it; null reads as the primary's.
                computerId: Value(event.computerId),
                // Preserve the domain entity's own createdAt (e.g., from dive computer
                // clock) rather than substituting wall-clock `now` — unlike GasSwitches,
                // profile events carry meaningful source timestamps used for sync dedup.
                createdAt: Value(event.createdAt.millisecondsSinceEpoch),
              ),
            );
        await _syncRepository.markRecordPending(
          entityType: 'diveProfileEvents',
          recordId: id,
          localUpdatedAt: now,
        );
      }
      for (final diveId in diveIds) {
        await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
          DivesCompanion(updatedAt: Value(now)),
        );
        await _syncRepository.markRecordPending(
          entityType: 'dives',
          recordId: diveId,
          localUpdatedAt: now,
        );
      }
      SyncEventBus.notifyLocalChange();
      _log.info('Inserted ${events.length} profile events');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to bulk insert profile events',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Surface Interval Operations
  // ============================================================================

  /// Lightweight trailing-window query for the flying-after-diving
  /// classifier: end time (exit time, else entry/date + runtime) plus a
  /// had-deco flag derived from the recorded profile: a recorded deco stop
  /// or `decoStopStart` event, or a positive ceiling on a series that
  /// records no deco type. A series that records deco types says what its
  /// stops were, so a safety stop stored as a ceiling before #2550 does not
  /// make a no-deco dive a deco dive. Unlike the Deco filter
  /// ([decoSignalCondition]) the ceiling rule is applied per series, never
  /// across them: a second computer's deco types must not cancel the
  /// obligation a ceiling-only source (a FIT file) recorded, since that
  /// would shorten the no-fly window.
  ///
  /// A plan nobody has dived ([diveUndivedSql]) is left out: one whose time
  /// has passed still restricts nothing until it is marked executed (issue
  /// #3924). A dive mirrored from a logged dive counts, since it happened, and
  /// reads that dive's deco obligation and end, having none of its own.
  ///
  /// A draft (issue #637) happened but has no readings, so it counts as a
  /// deco dive, and one still in the water ends at [now], wall clock
  /// flagged UTC like the stored times (the device's clock by default). It
  /// also reports since when it has been in the water.
  ///
  /// Each comes with where it took place, for the zone its times are in: its
  /// entry position, else its dive site.
  // stats-scope-exempt: flying-after-diving safety, an excluded dive still off-gassed
  Future<List<NoFlyDiveInput>> getNoFlyDiveInputs({
    required DateTime since,
    String? diverId,
    DateTime? now,
  }) async {
    try {
      final diverClause = diverId != null ? 'AND d.diver_id = ?' : '';
      // A mirrored dive holds no profile or runtime, and an exit time only if
      // its source had one then, so the logged dive it came from says what it
      // left behind.
      const loggedSource =
          'd.is_planned = 1 AND source.outing_id = d.outing_id '
          'AND source.is_planned = 0';
      const profileDives =
          'SELECT d.id UNION ALL '
          'SELECT source.id FROM dives source WHERE $loggedSource';
      // A draft still in the water (no exit tapped yet) ends now, so its
      // wait counts from the moment the diver surfaces (issue #637).
      const endMs =
          'CASE WHEN d.is_draft = 1 AND d.exit_time IS NULL THEN ? ELSE '
          'COALESCE(d.exit_time, '
          '(SELECT MAX(source.exit_time) FROM dives source '
          'WHERE $loggedSource), '
          'COALESCE(d.entry_time, d.dive_date_time) '
          '+ COALESCE(d.runtime, (SELECT MAX(source.runtime) '
          'FROM dives source WHERE $loggedSource), 0) * 1000) END';
      final nowMs =
          (now ?? asWallClockUtc(DateTime.now())).millisecondsSinceEpoch;
      final rows = await _db
          .customSelect(
            'SELECT '
            '$endMs AS end_ms, '
            // A draft has no readings to say whether it needed deco, so it
            // counts as a deco dive, the longest wait (issue #637).
            '(d.is_draft = 1 OR EXISTS(SELECT 1 FROM dive_profile_series s '
            'WHERE s.dive_id IN ($profileDives) AND (s.has_deco_stop = 1 '
            'OR (s.has_deco_type = 0 AND s.has_positive_ceiling = 1))) '
            'OR EXISTS(SELECT 1 FROM dive_profile_events e '
            'WHERE e.dive_id IN ($profileDives) '
            "AND e.event_type = 'decoStopStart')) "
            'AS had_deco, '
            'CASE WHEN d.is_draft = 1 AND d.exit_time IS NULL '
            'THEN COALESCE(d.entry_time, d.dive_date_time) END AS in_water_ms, '
            'd.entry_latitude, d.entry_longitude, '
            'site.latitude AS site_latitude, '
            'site.longitude AS site_longitude '
            'FROM dives d '
            'LEFT JOIN dive_sites site ON site.id = d.site_id '
            'WHERE $endMs >= ? '
            'AND NOT ${diveUndivedSql('d')} '
            '$diverClause',
            variables: [
              Variable(nowMs),
              Variable(nowMs),
              Variable(since.millisecondsSinceEpoch),
              if (diverId != null) Variable(diverId),
            ],
            readsFrom: {
              _db.dives,
              _db.diveSites,
              _db.diveProfileSeries,
              _db.diveProfileEvents,
            },
          )
          .get();
      return [for (final row in rows) _noFlyDiveInput(row)];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to load no-fly dive inputs',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  static NoFlyDiveInput _noFlyDiveInput(QueryRow row) {
    // A stored 0,0 is no place: read as one, it puts the dive on UTC and can
    // hide a restriction.
    ({double latitude, double longitude})? position(String lat, String lng) =>
        parsedGpsFix(
          row.readNullable<double>(lat),
          row.readNullable<double>(lng),
        );

    final place =
        position('entry_latitude', 'entry_longitude') ??
        position('site_latitude', 'site_longitude');
    final inWaterMs = row.readNullable<int>('in_water_ms');
    return NoFlyDiveInput(
      endTime: wallClockUtcFromMillis(row.read<int>('end_ms')),
      hadDecoObligation: row.read<int>('had_deco') == 1,
      latitude: place?.latitude,
      longitude: place?.longitude,
      inWaterSince: inWaterMs == null
          ? null
          : wallClockUtcFromMillis(inWaterMs),
    );
  }

  /// Calculate surface interval between this dive and the previous dive
  /// Returns null if there is no previous dive
  ///
  /// Runs on the times-only projection ([getDiveTimes] /
  /// [getPreviousDiveTimes]) rather than full hydration: the formula needs
  /// only timestamps and effective runtime, and this method sits on the
  /// residual-decompression lookback hot path (WS2, large-DB performance).
  ///
  /// It measures from the dive's own diver's previous dive, as
  /// [getPreviousDiveTimes] picks it: the interval off-gasses one person's
  /// tissues, and a buddy's paired dive is not the diver's previous dive.
  // stats-scope-exempt: physiological interval between real dives, not a statistic
  Future<Duration?> getSurfaceInterval(String diveId) async {
    try {
      final current = await getDiveTimes(diveId);
      if (current == null) return null;

      final previous = await getPreviousDiveTimes(diveId);
      if (previous == null) return null;

      // Calculate interval: from previous dive exit to current dive entry
      final interval = current.effectiveEntryTime.difference(
        previous.effectiveExitTime,
      );
      return interval.isNegative ? Duration.zero : interval;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to calculate surface interval for: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Every dive's surface interval keyed by id (#2984): the stored value,
  /// else the gap [diveSurfaceIntervalSecondsSql] computes, which is what
  /// [getSurfaceInterval] gives the detail page. One statement over the
  /// whole log, so filtering the table never changes the dive a gap is
  /// measured from.
  // stats-scope-exempt: physiological interval between real dives, not a statistic
  Future<Map<String, Duration?>> getSurfaceIntervals() async {
    try {
      final rows = await _db
          .customSelect(
            'SELECT d.id AS id, ${diveSurfaceIntervalSecondsSql('d')} AS si '
            'FROM dives d',
            readsFrom: {_db.dives, _db.diveProfileSeries},
          )
          .get();
      return {
        for (final row in rows)
          row.read<String>('id'): switch (row.readNullable<int>('si')) {
            null => null,
            final seconds => Duration(seconds: seconds),
          },
      };
    } catch (e, stackTrace) {
      _log.error(
        'Failed to calculate surface intervals',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Shared SELECT for the times-only dive projection. The scalar subquery
  /// carries the profile-derived runtime fallback so
  /// [DiveTimes.effectiveRuntime] can mirror [domain.Dive.effectiveRuntime]
  /// without loading profile rows.
  ///
  /// Every caller here reads a single dive or a short range, so the subquery
  /// runs a bounded number of times. Aggregates that scan the whole dive
  /// table use [measuredRuntimeSecondsSql] instead, which short-circuits past
  /// the profile scan.
  static final _diveTimesSelect =
      'SELECT d.id, d.diver_id, d.dive_date_time, d.entry_time, d.exit_time, '
      'd.runtime, d.bottom_time, '
      "${diveUndivedSql('d')} AS is_undived, "
      "${profileSpanSecondsSql('d')} AS profile_span "
      'FROM dives d';

  domain.DiveTimes _mapDiveTimesRow(QueryRow row) {
    final entry = row.readNullable<int>('entry_time');
    final exit = row.readNullable<int>('exit_time');
    final runtime = row.readNullable<int>('runtime');
    final bottom = row.readNullable<int>('bottom_time');
    final span = row.readNullable<int>('profile_span');
    return domain.DiveTimes(
      id: row.read<String>('id'),
      dateTime: DateTime.fromMillisecondsSinceEpoch(
        row.read<int>('dive_date_time'),
        isUtc: true,
      ),
      entryTime: entry != null
          ? DateTime.fromMillisecondsSinceEpoch(entry, isUtc: true)
          : null,
      exitTime: exit != null
          ? DateTime.fromMillisecondsSinceEpoch(exit, isUtc: true)
          : null,
      runtime: runtime != null ? Duration(seconds: runtime) : null,
      bottomTime: bottom != null ? Duration(seconds: bottom) : null,
      // Matches Dive.calculateRuntimeFromProfile: null unless positive.
      profileSpan: span != null && span > 0 ? Duration(seconds: span) : null,
      diverId: row.readNullable<String>('diver_id'),
      isUndivedPlan: row.read<int>('is_undived') == 1,
    );
  }

  /// Times-only projection of one dive: a single SQL statement.
  Future<domain.DiveTimes?> getDiveTimes(String diveId) async {
    final rows = await _db
        .customSelect(
          '$_diveTimesSelect WHERE d.id = ?',
          variables: [Variable<String>(diveId)],
          readsFrom: {_db.dives, _db.diveProfileSeries},
        )
        .get();
    if (rows.isEmpty) return null;
    return _mapDiveTimesRow(rows.first);
  }

  /// The id of the chronologically earliest EXECUTED dive of [diverId]
  /// (excludes planner rows with `isPlanned = true`, which have no crew,
  /// gear or checklist tied to them yet and must never steal a checklist
  /// link meant for the real dive) whose effective start (entryTime,
  /// falling back to the legacy diveDateTime) is at or after [notBefore].
  /// Mirrors [getPreviousDiveTimes]'s predicate and ordering in reverse, with
  /// an explicit diver filter where [getPreviousDiveTimes] takes the dive's
  /// own diver.
  ///
  /// Returns only the id, not a hydrated [domain.Dive]: the sole caller,
  /// [ChecklistDiveLinker], only compares identity, and that linker runs
  /// this lookup once per checklist session on every dive import, so
  /// hydrating tanks/profile/equipment (see [_mapRowToDive]) for every
  /// candidate would be wasted work on every import.
  Future<String?> getNextDive({
    required String? diverId,
    required DateTime notBefore,
  }) async {
    try {
      final cutoffMs = notBefore.millisecondsSinceEpoch;
      final query = _db.selectOnly(_db.dives)
        ..addColumns([_db.dives.id])
        ..where(
          _db.dives.isPlanned.equals(false) &
              (_db.dives.entryTime.isBiggerOrEqualValue(cutoffMs) |
                  (_db.dives.entryTime.isNull() &
                      _db.dives.diveDateTime.isBiggerOrEqualValue(cutoffMs))),
        )
        ..orderBy([
          OrderingTerm.asc(
            coalesce([_db.dives.entryTime, _db.dives.diveDateTime]),
          ),
        ])
        ..limit(1);
      if (diverId != null) {
        query.where(_db.dives.diverId.equals(diverId));
      } else {
        query.where(_db.dives.diverId.isNull());
      }

      final row = await query.getSingleOrNull();
      return row?.read(_db.dives.id);
    } catch (e, stackTrace) {
      _log.error('Failed to get next dive', error: e, stackTrace: stackTrace);
      return null;
    }
  }

  /// The dive before [diveId] by entry time, for surface intervals and
  /// lookback chains, which need only id and timestamps. Null for the first
  /// dive.
  ///
  /// A plan nobody has dived ([diveUndivedSql]) is the previous dive of another
  /// such plan only: a dive that happened looks past it (issue #3924).
  ///
  /// It is the dive's own diver's previous dive, whichever diver is active
  /// (#3923): a surface interval and a residual load are one person's, and a
  /// buddy's copy of the same dive, logged a minute earlier, would otherwise
  /// make the gap zero. `IS` matches a null owner: unassigned dives are one
  /// implicit diver's, as in `quality_prefilters.dart`, and never pair with an
  /// assigned diver's.
  Future<domain.DiveTimes?> getPreviousDiveTimes(String diveId) async {
    final current = await getDiveTimes(diveId);
    if (current == null) return null;

    final cutoff = current.effectiveEntryTime.millisecondsSinceEpoch;
    final rows = await _db
        .customSelect(
          '$_diveTimesSelect '
          'WHERE d.id != ? AND (d.entry_time < ? OR '
          '(d.entry_time IS NULL AND d.dive_date_time < ?)) '
          'AND d.diver_id IS ? '
          '${current.isUndivedPlan ? '' : 'AND NOT ${diveUndivedSql('d')} '}'
          'ORDER BY d.entry_time DESC, d.dive_date_time DESC LIMIT 1',
          variables: [
            Variable<String>(diveId),
            Variable<int>(cutoff),
            Variable<int>(cutoff),
            Variable<String>(current.diverId),
          ],
          readsFrom: {_db.dives, _db.diveProfileSeries},
        )
        .get();
    if (rows.isEmpty) return null;
    return _mapDiveTimesRow(rows.first);
  }

  /// The most recent EXECUTED dive of [diverId] (excludes plans nobody has
  /// dived, [diveUndivedSql]) whose effective start
  /// (entryTime, falling back to the legacy diveDateTime) is at or before
  /// [notAfter]. Reverse of [getNextDive]'s predicate and ordering.
  ///
  /// Used for "current state" readouts (e.g. live CNS/OTU decay since the
  /// last dive): without the isPlanned filter, a dive planned for a future
  /// date would otherwise sort ahead of the diver's actual last dive.
  ///
  /// Unlike most lookups in this file, a query failure is rethrown rather
  /// than mapped to null: callers use null to mean "no executed dive", and
  /// masking a real error the same way would render as "no load" on a
  /// safety readout instead of surfacing the failure.
  Future<domain.DiveTimes?> getMostRecentDiveTimes({
    required String? diverId,
    required DateTime notAfter,
  }) async {
    try {
      final cutoffMs = notAfter.millisecondsSinceEpoch;
      final clauses = <String>[
        'NOT ${diveUndivedSql('d')}',
        '(d.entry_time <= ? OR (d.entry_time IS NULL AND d.dive_date_time <= ?))',
      ];
      final args = <Variable<Object>>[
        Variable<int>(cutoffMs),
        Variable<int>(cutoffMs),
      ];
      if (diverId != null) {
        clauses.add('d.diver_id = ?');
        args.add(Variable<String>(diverId));
      } else {
        clauses.add('d.diver_id IS NULL');
      }

      final rows = await _db
          .customSelect(
            '$_diveTimesSelect WHERE ${clauses.join(' AND ')} '
            'ORDER BY COALESCE(d.entry_time, d.dive_date_time) DESC, '
            'd.dive_number DESC LIMIT 1',
            variables: args,
            readsFrom: {_db.dives, _db.diveProfileSeries},
          )
          .get();
      if (rows.isEmpty) return null;
      return _mapDiveTimesRow(rows.first);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get most recent dive for diver: $diverId',
        error: e,
        stackTrace: stackTrace,
      );
      // Rethrows rather than returning null like most lookups here: this
      // feeds a safety readout (cnsOtuSnapshotProvider) where null is
      // overloaded to also mean "no executed dive on record". Swallowing a
      // real DB failure into that same null would render as "all clear"
      // instead of the page's explicit error state.
      rethrow;
    }
  }

  /// The logged dive that ended last after [endedAfter] and at or before
  /// [notAfter], or null when none did: what the planner offers to follow
  /// (issue #4250). See [latestEndedDiveId].
  ///
  /// Read as [_mapRowsWithPreloadedData] reads a dive, so no sample is
  /// decoded, even for a downloaded dive that only its profile measures.
  /// `profile` is empty, and a water temperature or tank pressure taken from
  /// the samples is missing, but `profileSpan` keeps its end where the SQL
  /// put it. The prompt shows only the dive's name, number and times.
  Future<domain.Dive?> getLatestEndedDive({
    String? diverId,
    required DateTime endedAfter,
    required DateTime notAfter,
  }) async {
    try {
      final id = await latestEndedDiveId(
        _db,
        diverId: diverId,
        endedAfter: endedAfter,
        notAfter: notAfter,
      );
      if (id == null) return null;
      final row = await (_db.select(
        _db.dives,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      // Null when the dive went between the lookup and this read.
      return (await _mapRowsWithPreloadedData([?row])).firstOrNull;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get the latest ended dive for diver: $diverId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// A version token for what [diveId]'s residual load reads: the dives in its
  /// lookback ([earlierDivesRevisionSql]), and whether it is a plan nobody has
  /// dived, which decides which of them count. 0 when it has no such history.
  /// Compare it only for equality.
  ///
  /// Rethrows like [getMostRecentDiveTimes]: it feeds a safety readout, and
  /// reading a failure as "nothing changed" would serve a stale review.
  // stats-scope-exempt: reads one dive's write stamps, not a statistic
  Future<int> getResidualHistoryRevision(String diveId) async {
    try {
      final row = await _db
          .customSelect(
            'SELECT ${earlierDivesRevisionSql('d')} '
            '+ ${diveUndivedSql('d')} AS revision '
            'FROM dives d WHERE d.id = ?',
            variables: [Variable<String>(diveId)],
            readsFrom: {
              ...diveSourceStampTables(_db),
              ...diveAnalysisInputsStampTables(_db),
              _db.diveProfileEvents,
            },
          )
          .getSingleOrNull();
      return row?.read<int>('revision') ?? 0;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to read the residual history revision for: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Times-only equivalent of [getDivesInRange] (identical window and
  /// ordering), for same-day and weekly exposure aggregation.
  ///
  /// [diverId] is required because exposure is one person's (#3923), and unlike
  /// [getDivesInRange] a null one is not "every diver": it reads the unassigned
  /// dives, for a dive that is itself unassigned.
  Future<List<domain.DiveTimes>> getDiveTimesInRange(
    DateTime start,
    DateTime end, {
    required String? diverId,
  }) => _diveTimesInRange(start, end, diverId: diverId);

  /// [getDiveTimesInRange] for [diverId], excluding plans nobody has dived
  /// ([diveUndivedSql]), for "current state" totals such as the live weekly
  /// OTU readout: a saved plan has not been dived, so its exposure must not
  /// count.
  Future<List<domain.DiveTimes>> getExecutedDiveTimesInRange(
    DateTime start,
    DateTime end, {
    required String diverId,
  }) => _diveTimesInRange(start, end, diverId: diverId, executedOnly: true);

  Future<List<domain.DiveTimes>> _diveTimesInRange(
    DateTime start,
    DateTime end, {
    required String? diverId,
    bool executedOnly = false,
  }) async {
    final clauses = <String>[
      'd.dive_date_time >= ?',
      'd.dive_date_time <= ?',
      'd.diver_id IS ?',
    ];
    final args = <Variable<Object>>[
      Variable<int>(start.millisecondsSinceEpoch),
      Variable<int>(end.millisecondsSinceEpoch),
      Variable<String>(diverId),
    ];
    if (executedOnly) clauses.add('NOT ${diveUndivedSql('d')}');
    final rows = await _db
        .customSelect(
          '$_diveTimesSelect WHERE ${clauses.join(' AND ')} '
          'ORDER BY COALESCE(d.entry_time, d.dive_date_time) DESC, '
          'd.dive_number DESC',
          variables: args,
          readsFrom: {_db.dives, _db.diveProfileSeries},
        )
        .get();
    return rows.map(_mapDiveTimesRow).toList();
  }

  /// All profile samples for [diveId] across every source, ordered by
  /// timestamp (one SQL statement, two for an edited dive). Matches the shape
  /// of `Dive.profile`.
  ///
  /// Every source is kept (this is NOT the `isPrimary`-filtered view used by
  /// [getDiveProfile]), except for the demoted series an active one
  /// superseded in the primary family (a saved edit's originals, or the
  /// revisions an activated one replaced), which [dropSupersededSeries]
  /// removes. It mirrors the profile read in
  /// [getDiveById] exactly: [getDiveForAnalysis] must feed the analysis
  /// pipeline the same samples the `diveProvider` -> [getDiveById] path
  /// shows, which the parity test locks in. Any change to that merge
  /// semantics must be made in both places together rather than diverging
  /// here.
  Future<List<domain.DiveProfilePoint>> getMergedProfile(String diveId) async {
    return _mergedSeriesPoints(diveId, offUiIsolate: true);
  }

  /// Merged profiles for many dives, keyed by dive id.
  ///
  /// The batch form of [getMergedProfile], for the PDF exporter: [getAllDives]
  /// skips profile hydration for performance, so a logbook export has to load
  /// profiles itself, and doing that one dive at a time is an N+1 query.
  ///
  /// Deliberately not a primary-only read. That keeps only `is_primary`
  /// series, and per #623 a file-imported dive can end up with no primary
  /// series at all, which would render a blank chart for exactly the dives
  /// imported from another logbook. Sharing [mergedPointsReduction] with
  /// [getMergedProfile] is what keeps the export and the on-screen chart on
  /// the same samples: every source, minus the demoted series an active one
  /// superseded in the primary family.
  ///
  /// Dives with no samples are absent from the result rather than mapped to an
  /// empty list. [ProfileSeriesRepository.getSeriesForDives] chunks the id
  /// list so the `IN` clause stays bounded, but the returned map still holds
  /// every sample of every id passed in: a caller that cares about peak memory
  /// should call this in batches and reduce each batch before requesting the
  /// next (see `_buildLogbookPdfBytes`).
  Future<Map<String, List<domain.DiveProfilePoint>>> getMergedProfilesForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return {};

    final byDive = await _profileSeries.getSeriesForDives(diveIds);
    final needsHistory = [
      for (final entry in byDive.entries)
        if (entry.value.any((s) => !s.isPrimary)) entry.key,
    ];
    final revisionsByDive = needsHistory.isEmpty
        ? const <String, List<ProfileSeriesRevision>>{}
        : await _profileSeries.getRevisionsForDives(needsHistory);

    // The primary-source read is the only SQL the per-dive merge performs, and
    // only for mixed-source dives. Batching it here keeps the loop below free
    // of round trips, so a bulk export costs two statements rather than one
    // per dive.
    final primaries = await _primarySourceComputers([
      for (final entry in byDive.entries)
        if (_needsPrimarySource(entry.value.map((s) => s.isPrimary))) entry.key,
    ]);

    final result = <String, List<domain.DiveProfilePoint>>{};
    for (final entry in byDive.entries) {
      final hiddenRevisionIds = {
        for (final revision in revisionsByDive[entry.key] ?? const [])
          if (revision.parentSeriesId != null && !revision.isActive)
            revision.seriesId,
      };
      // Absent for a dive that never needed the lookup, which resolves the
      // same way the single-dive path does when it skips the query.
      final primary = primaries[entry.key];
      final reduce = mergedPointsReduction(
        hasSources: primary?.hasSources ?? true,
        primaryComputerId: primary?.computerId,
        sourceRowIds: primary?.sourceRowIds ?? const {},
        primarySourceRowIds: primary?.primarySourceRowIds ?? const {},
      );
      final points = reduce([
        for (final s in entry.value)
          if (!hiddenRevisionIds.contains(s.id)) s,
      ]);
      if (points.isNotEmpty) result[entry.key] = points;
    }
    return result;
  }

  /// The merged profile from series rows; an empty list when [diveId] has
  /// none.
  ///
  /// Shared by [getMergedProfile] and [_mapRowToDive] so `getDiveById`,
  /// [getMergedProfile], and [getDiveForAnalysis] return the same list by
  /// construction (the parity test locks this in). Every source is kept,
  /// except the demoted series an active one superseded in the primary family
  /// ([dropSupersededSeries]). [profileSpanSecondsSql] drops the same series,
  /// hidden revisions too, so a change here goes there as well.
  ///
  /// [offUiIsolate] is for a read of one dive; see [_reduceRows].
  ///
  /// The extra [_primarySourceComputer] query is skipped unless the series set
  /// mixes promoted and demoted rows, which is the only state where
  /// supersession may need the primary computer to decide family membership.
  Future<List<domain.DiveProfilePoint>> _mergedSeriesPoints(
    String diveId, {
    bool offUiIsolate = false,
  }) async {
    final rows = await _profileSeries.getRowsForDives([diveId]);
    // History metadata is only needed to identify inactive child revisions,
    // which are always represented as demoted rows.
    final revisions = rows.any((r) => !r.isPrimary)
        ? await _profileSeries.getRevisionsForDive(diveId)
        : const <ProfileSeriesRevision>[];
    final hiddenRevisionIds = {
      for (final revision in revisions)
        if (revision.parentSeriesId != null && !revision.isActive)
          revision.seriesId,
    };
    final shown = [
      for (final r in rows)
        if (!hiddenRevisionIds.contains(r.id)) r,
    ];
    final primary = _needsPrimarySource(shown.map((r) => r.isPrimary))
        ? await _primarySourceComputer(diveId)
        : null;
    return _reduceRows(
      shown,
      mergedPointsReduction(
        hasSources: primary?.hasSources ?? true,
        primaryComputerId: primary?.computerId,
        sourceRowIds: primary?.sourceRowIds ?? const {},
        primarySourceRowIds: primary?.primarySourceRowIds ?? const {},
      ),
      offUiIsolate: offUiIsolate,
    );
  }

  /// Runs [reduce] over the series in [rows], logging each blob that did not
  /// decode.
  ///
  /// [offUiIsolate] hands the decoding and [reduce] to a background isolate
  /// (see [reduceSeriesRowsInBackground]) and suits a read of one dive, which
  /// is what the dive detail page does several times as it opens (#3820). A
  /// bulk read leaves it off: [_mapRowToDive] runs once per row under
  /// `Future.wait`, which would start an isolate per dive at the same time.
  ///
  /// [reduce] must come from a top-level function; see [SeriesReduce].
  Future<R> _reduceRows<R>(
    List<DiveProfileSeriesRow> rows,
    SeriesReduce<R> reduce, {
    required bool offUiIsolate,
  }) async {
    final reduction = offUiIsolate
        ? await reduceSeriesRowsInBackground(rows, reduce)
        : reduceSeriesRows(rows, reduce);
    _logUnreadableSeries(reduction.unreadable);
    return reduction.result;
  }

  /// Logs each series of a [SeriesReduction] whose blob did not decode.
  void _logUnreadableSeries(Map<String, String> unreadable) {
    for (final MapEntry(key: id, value: reason) in unreadable.entries) {
      _log.warning('Skipping unreadable diveProfileSeries $id: $reason');
    }
  }

  /// Whether series with these primary flags need the primary
  /// `dive_data_sources` row to resolve.
  ///
  /// Supersession runs only when promoted and demoted rows coexist. In that
  /// state, a demoted edited row often has no computer id while the active
  /// original row does; resolving the primary computer is still required to
  /// place both in one family and drop the demoted edit from merged reads.
  /// Shared by the single-dive and batched paths so the condition cannot
  /// drift.
  bool _needsPrimarySource(Iterable<bool> primaryFlags) =>
      primaryFlags.contains(true) && primaryFlags.contains(false);

  /// The computer owning [diveId]'s primary data source, whether the dive
  /// has any `dive_data_sources` rows to read that from, and which of those
  /// rows show as the primary source.
  Future<PrimarySourceFamily> _primarySourceComputer(String diveId) async {
    return _primaryFromRows(await _sourceRowsInShownOrder(diveId));
  }

  /// [_primarySourceComputer] for many dives in one statement.
  ///
  /// The per-dive read is the only SQL a merge performs, so hoisting it out
  /// of [getMergedProfilesForDives] turns that loop into pure
  /// computation instead of one round trip per dive.
  ///
  /// Every requested id gets an entry: a dive with no `dive_data_sources` rows
  /// answers `hasSources: false`, which is what decides family membership, so
  /// a missing key would silently read as "has sources".
  Future<Map<String, PrimarySourceFamily>> _primarySourceComputers(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return const {};

    final byDive = await _sourceRowsInShownOrderForDives(diveIds);
    return {
      for (final id in diveIds) id: _primaryFromRows(byDive[id] ?? const []),
    };
  }

  /// The primary-source answer for one dive's `dive_data_sources` [rows].
  ///
  /// [rows] come in shown order from [_sourceRowsInShownOrderForDives], which
  /// the batched and the single-dive reads share, so both pick the same row:
  /// that is what keeps the export and the on-screen chart on the same
  /// samples. The first row in shown order is always the one the dive's
  /// first source shows, and the rows of its strand are the ones
  /// `_liveSeriesByShownSource` files under the primary source, which is what
  /// keeps the merged read and the per-source read on one family.
  PrimarySourceFamily _primaryFromRows(List<DiveDataSourcesData> rows) {
    if (rows.isEmpty) {
      return (
        hasSources: false,
        computerId: null,
        sourceRowIds: const {},
        primarySourceRowIds: const {},
      );
    }
    final shownIdByRow = _shownIdByRow(rows);
    return (
      hasSources: true,
      computerId: rows.first.computerId,
      sourceRowIds: shownIdByRow.keys.toSet(),
      primarySourceRowIds: {
        for (final MapEntry(key: row, value: shown) in shownIdByRow.entries)
          if (shown == rows.first.id) row,
      },
    );
  }

  /// Lean hydration for decompression/exposure analysis: the dive row's
  /// scalars plus tanks and the merged profile (three SQL statements).
  /// Joined display entities (site, center, trip, equipment, weights, tags,
  /// dive types, custom fields) are left at their defaults -- the analysis
  /// pipeline reads only row scalars, tanks, and profile (see the WS2
  /// findings doc). Never use the result for display.
  Future<domain.Dive?> getDiveForAnalysis(String diveId) async {
    try {
      final row = await (_db.select(
        _db.dives,
      )..where((t) => t.id.equals(diveId))).getSingleOrNull();
      if (row == null) return null;

      final tankRows =
          await (_db.select(_db.diveTanks)
                ..where((t) => t.diveId.equals(diveId))
                ..orderBy([(t) => OrderingTerm.asc(t.tankOrder)]))
              .get();
      final profile = await getMergedProfile(diveId);
      // The site rides along so `effectiveWaterType` can fall back to its
      // water type for the deco environment (issue #3196).
      final siteId = row.siteId;
      final site = siteId == null
          ? null
          : await (_db.select(
              _db.diveSites,
            )..where((t) => t.id.equals(siteId))).getSingleOrNull();

      return _mapRowToDiveWithPreloadedData(
        row,
        tanks: tankRows,
        gear: const [],
        site: site,
      ).copyWith(profile: profile);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive for analysis: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Dive Numbering Operations
  // ============================================================================

  /// Get all dive numbers with gaps detected
  /// Returns a list of DiveNumberInfo including gaps. A planned dive or a
  /// draft holds no number until it is logged or filled, so both are left
  /// out, as [renumberAllDives] leaves them out.
  Future<DiveNumberingInfo> getDiveNumberingInfo({String? diverId}) async {
    try {
      final query = _db.select(_db.dives)
        ..where((t) => t.isPlanned.equals(false) & t.isDraft.equals(false))
        ..orderBy([
          (t) => OrderingTerm.asc(t.entryTime),
          (t) => OrderingTerm.asc(t.diveDateTime),
        ]);

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final rows = await query.get();

      final dives = <DiveNumberEntry>[];
      final gaps = <DiveNumberGap>[];

      int? lastNumber;
      for (final row in rows) {
        final entryTime = row.entryTime != null
            ? DateTime.fromMillisecondsSinceEpoch(row.entryTime!, isUtc: true)
            : DateTime.fromMillisecondsSinceEpoch(
                row.diveDateTime,
                isUtc: true,
              );

        dives.add(
          DiveNumberEntry(
            diveId: row.id,
            currentNumber: row.diveNumber,
            entryTime: entryTime,
          ),
        );

        // Check for gaps
        if (row.diveNumber != null && lastNumber != null) {
          final expected = lastNumber + 1;
          if (row.diveNumber! > expected) {
            gaps.add(
              DiveNumberGap(
                afterDiveId: dives.length > 1
                    ? dives[dives.length - 2].diveId
                    : null,
                missingStart: expected,
                missingEnd: row.diveNumber! - 1,
              ),
            );
          }
        }
        lastNumber = row.diveNumber;
      }

      return DiveNumberingInfo(
        dives: dives,
        gaps: gaps,
        hasGaps: gaps.isNotEmpty,
        hasUnnumbered: dives.any((d) => d.currentNumber == null),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive numbering info',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Renumber all dives sequentially based on entry time
  /// [startFrom] - The starting dive number (default 1)
  /// [diverId] - If non-null, only renumbers dives belonging to this diver.
  /// Dive numbers are a per-diver lifetime counter, so callers editing a
  /// single diver's numbering must pass their ID or the other diver's
  /// sequence will be overwritten.
  Future<void> renumberAllDives({int startFrom = 1, String? diverId}) =>
      ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.bulkEdit,
        body: () =>
            _renumberAllDivesInner(startFrom: startFrom, diverId: diverId),
      );

  Future<void> _renumberAllDivesInner({
    int startFrom = 1,
    String? diverId,
  }) async {
    try {
      _log.info(
        'Renumbering dives starting from $startFrom'
        '${diverId != null ? ' for diver $diverId' : ''}',
      );

      // A planned dive holds no number until it is promoted (issue #2002),
      // and a draft none until it is filled (issue #637), so neither takes
      // a slot nor shifts the numbers around it.
      final query = _db.select(_db.dives)
        ..where((t) => t.isPlanned.equals(false) & t.isDraft.equals(false))
        ..orderBy([
          (t) => OrderingTerm.asc(t.entryTime),
          (t) => OrderingTerm.asc(t.diveDateTime),
        ]);

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final rows = await query.get();

      int number = startFrom;
      for (final row in rows) {
        final now = DateTime.now().millisecondsSinceEpoch;
        await (_db.update(_db.dives)..where((t) => t.id.equals(row.id))).write(
          DivesCompanion(diveNumber: Value(number), updatedAt: Value(now)),
        );
        await _syncRepository.markRecordPending(
          entityType: 'dives',
          recordId: row.id,
          localUpdatedAt: now,
        );
        number++;
      }

      SyncEventBus.notifyLocalChange();
      _log.info('Renumbered ${rows.length} dives');
    } catch (e, stackTrace) {
      _log.error('Failed to renumber dives', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// Fill gaps in dive numbers by renumbering all dives chronologically
  /// This ensures dive numbers match chronological order
  /// [diverId] - If non-null, only operates on that diver's dives. The
  /// MIN(dive_number) used as the starting point is also scoped, so each
  /// diver preserves their own numbering baseline.
  // stats-scope-exempt: renumbering integrity, must see every dive
  Future<void> assignMissingDiveNumbers({String? diverId}) async {
    try {
      _log.info(
        'Assigning missing dive numbers by renumbering chronologically'
        '${diverId != null ? ' for diver $diverId' : ''}',
      );

      // Find the minimum existing dive number to preserve as the starting point.
      // Scope by diverId so one diver's baseline doesn't override another's.
      final minResult = diverId != null
          ? await _db
                .customSelect(
                  'SELECT MIN(dive_number) as min_num FROM dives '
                  'WHERE dive_number IS NOT NULL AND diver_id = ?',
                  variables: [Variable<String>(diverId)],
                )
                .getSingleOrNull()
          : await _db
                .customSelect(
                  'SELECT MIN(dive_number) as min_num FROM dives '
                  'WHERE dive_number IS NOT NULL',
                )
                .getSingleOrNull();

      final startFrom = (minResult?.data['min_num'] as int?) ?? 1;

      await renumberAllDives(startFrom: startFrom, diverId: diverId);

      _log.info(
        'Dive numbers assigned chronologically starting from $startFrom',
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to assign missing dive numbers',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Bulk Operations
  // ============================================================================

  /// Bulk-set the columns present in [partial] on every dive in [diveIds].
  /// Absent columns are left untouched (Drift writes only present columns).
  /// Forces `updatedAt = now` and marks each dive pending. Does NOT open a
  /// transaction or notify sync — BulkDiveEditService owns those.
  Future<void> bulkUpdateFields(List<String> diveIds, DivesCompanion partial) =>
      ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.bulkEdit,
        body: () => _bulkUpdateFieldsInner(diveIds, partial),
      );

  Future<void> _bulkUpdateFieldsInner(
    List<String> diveIds,
    DivesCompanion partial,
  ) async {
    // No-op when there's nothing to write; an all-absent companion must not
    // produce a sync-visible "touch" (updatedAt bump + pending mark).
    if (diveIds.isEmpty || partial.toColumns(false).isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await (_db.update(_db.dives)..where((t) => t.id.isIn(diveIds))).write(
      partial.copyWith(updatedAt: Value(now)),
    );
    // A computer named here is only text until the data repairs link the
    // dive to it, which the computer filter reads (issue #6053).
    if (partial.diveComputerModel.value?.trim().isNotEmpty ?? false) {
      await RepairDebt.leaveToNextOpen(_db);
    }
    for (final diveId in diveIds) {
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
      // A dive that moves to another trip, or leaves its trip, keeps no
      // tank link into the old trip's slots, as with [bulkUpdateTrip] (bulk
      // edit's Trip row and a logbook rule both set the trip here).
      if (partial.tripId.present) {
        await clearForeignTripCylinderLinks(
          _db,
          _syncRepository,
          diveId,
          tripId: partial.tripId.value,
          now: now,
        );
      }
    }
  }

  /// Append [textToAppend] to the notes of every dive in [diveIds] as a new
  /// Markdown paragraph: a blank line after existing notes, so it never
  /// joins their last paragraph or list item (#3683). Empty existing notes
  /// receive just the text. No transaction/notify.
  Future<void> bulkAppendNotes(List<String> diveIds, String textToAppend) =>
      ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.bulkEdit,
        body: () => _bulkAppendNotesInner(diveIds, textToAppend),
      );

  Future<void> _bulkAppendNotesInner(
    List<String> diveIds,
    String textToAppend,
  ) async {
    if (diveIds.isEmpty || textToAppend.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final placeholders = List.filled(diveIds.length, '?').join(', ');
    await _db.customUpdate(
      "UPDATE dives SET notes = CASE WHEN COALESCE(notes, '') = '' THEN ? "
      'ELSE notes || char(10) || char(10) || ? END, updated_at = ? '
      'WHERE id IN ($placeholders)',
      variables: [
        Variable.withString(textToAppend),
        Variable.withString(textToAppend),
        Variable.withInt(now),
        ...diveIds.map(Variable.withString),
      ],
      updates: {_db.dives},
    );
    for (final diveId in diveIds) {
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
    }
  }

  /// Write [notes] onto dive [diveId] only when its notes are blank, so a
  /// cloud import can bring in the notes the diver wrote in the source app
  /// without overwriting any written in Submersion (issue #2410). Returns
  /// whether anything was written; a blank [notes] writes nothing.
  Future<bool> fillNotesIfEmpty(String diveId, String notes) async {
    final text = notes.trim();
    if (text.isEmpty) return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    final changed = await _db.customUpdate(
      'UPDATE dives SET notes = ?, updated_at = ? '
      // TRIM strips only spaces by default, so tabs and newlines are named.
      "WHERE id = ? AND TRIM(COALESCE(notes, ''), ' ' || char(9, 10, 13)) = ''",
      variables: [
        Variable.withString(text),
        Variable.withInt(now),
        Variable.withString(diveId),
      ],
      updates: {_db.dives},
    );
    if (changed == 0) return false;
    await _syncRepository.markRecordPending(
      entityType: 'dives',
      recordId: diveId,
      localUpdatedAt: now,
    );
    return true;
  }

  /// Add [weight] to dive [diveId] only when the dive records no weight yet,
  /// the weight counterpart of [fillNotesIfEmpty]. Returns whether it was
  /// added.
  Future<bool> addWeightIfNone(String diveId, domain.DiveWeight weight) async {
    final existing =
        await (_db.select(_db.diveWeights)
              ..where((t) => t.diveId.equals(diveId))
              ..limit(1))
            .get();
    if (existing.isNotEmpty) return false;
    await bulkAddWeights([diveId], [weight]);
    return true;
  }

  /// Shift dive times of every dive in [diveIds] by [offset].
  /// Shifts dive_date_time always, entry_time/exit_time only when non-null.
  /// Forces `updated_at = now` and marks each dive pending. Does NOT open a
  /// transaction or notify sync -- the repair executor owns those.
  Future<void> bulkShiftDiveTimes(List<String> diveIds, Duration offset) =>
      ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.bulkEdit,
        body: () => _bulkShiftDiveTimesInner(diveIds, offset),
      );

  Future<void> _bulkShiftDiveTimesInner(
    List<String> diveIds,
    Duration offset,
  ) async {
    if (diveIds.isEmpty || offset == Duration.zero) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final ms = offset.inMilliseconds;
    // In chunks: "shift the whole import" binds one variable per dive.
    for (final chunk in seriesIdChunks(diveIds)) {
      final placeholders = List.filled(chunk.length, '?').join(', ');
      await _db.customUpdate(
        'UPDATE dives SET '
        'dive_date_time = dive_date_time + ?, '
        'entry_time = CASE WHEN entry_time IS NULL THEN NULL '
        'ELSE entry_time + ? END, '
        'exit_time = CASE WHEN exit_time IS NULL THEN NULL '
        'ELSE exit_time + ? END, '
        'updated_at = ? '
        'WHERE id IN ($placeholders)',
        variables: [
          Variable.withInt(ms),
          Variable.withInt(ms),
          Variable.withInt(ms),
          Variable.withInt(now),
          ...chunk.map(Variable.withString),
        ],
        updates: {_db.dives},
      );
    }
    for (final diveId in diveIds) {
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
    }
  }

  /// [bulkShiftDiveTimes] in its own transaction, telling sync once it has
  /// committed, for callers that are not the repair executor.
  Future<void> shiftDiveTimes(List<String> diveIds, Duration offset) async {
    if (diveIds.isEmpty || offset == Duration.zero) return;
    await _db.transaction(() => bulkShiftDiveTimes(diveIds, offset));
    SyncEventBus.notifyLocalChange();
  }

  /// Prior time columns for [diveIds]; feed to [restoreDiveTimes] for undo.
  Future<List<({String id, int diveDateTime, int? entryTime, int? exitTime})>>
  getDiveTimesSnapshot(List<String> diveIds) async {
    return [
      for (final chunk in seriesIdChunks(diveIds))
        for (final r in await (_db.select(
          _db.dives,
        )..where((t) => t.id.isIn(chunk))).get())
          (
            id: r.id,
            diveDateTime: r.diveDateTime,
            entryTime: r.entryTime,
            exitTime: r.exitTime,
          ),
    ];
  }

  /// Exact-restore of a [getDiveTimesSnapshot] result (repair undo).
  Future<void> restoreDiveTimes(
    List<({String id, int diveDateTime, int? entryTime, int? exitTime})>
    snapshot,
  ) async {
    if (snapshot.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final s in snapshot) {
      await (_db.update(_db.dives)..where((t) => t.id.equals(s.id))).write(
        DivesCompanion(
          diveDateTime: Value(s.diveDateTime),
          entryTime: Value(s.entryTime),
          exitTime: Value(s.exitTime),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: s.id,
        localUpdatedAt: now,
      );
    }
  }

  /// Narrow tank-record fix for pressure repairs: writes only the provided
  /// pressures on one tank. Marks the tank row and parent dive pending.
  /// No transaction/notify -- the repair executor owns those.
  Future<void> updateTankRecordPressures({
    required String diveId,
    required String tankId,
    double? startPressure,
    double? endPressure,
  }) async {
    if (startPressure == null && endPressure == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await (_db.update(_db.diveTanks)..where((t) => t.id.equals(tankId))).write(
      DiveTanksCompanion(
        startPressure: startPressure != null
            ? Value(startPressure)
            : const Value.absent(),
        endPressure: endPressure != null
            ? Value(endPressure)
            : const Value.absent(),
      ),
    );
    await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
      DivesCompanion(updatedAt: Value(now)),
    );
    await _syncRepository.markRecordPending(
      entityType: 'diveTanks',
      recordId: tankId,
      localUpdatedAt: now,
    );
    await _syncRepository.markRecordPending(
      entityType: 'dives',
      recordId: diveId,
      localUpdatedAt: now,
    );
  }

  /// Load each dive's ordered dive-type slugs from the junction, keyed by dive
  /// id. Used by the mappers and the summary query to hydrate `diveTypeIds`.
  Future<Map<String, List<String>>> _diveTypesForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return {};
    final rows =
        await (_db.select(_db.diveDiveTypes)
              ..where((t) => t.diveId.isIn(diveIds))
              // `id` breaks the tie: rows written in the same millisecond
              // (a seed pass, a multi-type save) would otherwise read back in
              // an order SQLite is free to vary, and the FIRST row is the
              // dive's representative type.
              ..orderBy([
                (t) => OrderingTerm(expression: t.createdAt),
                (t) => OrderingTerm(expression: t.id),
              ]))
            .get();
    final map = <String, List<String>>{};
    for (final r in rows) {
      (map[r.diveId] ??= <String>[]).add(r.diveTypeId);
    }
    return map;
  }

  /// Load each dive's representative `dives.dive_type` slug, keyed by id. Used
  /// to seed the base set for bulk add/remove on legacy dives that have no
  /// junction rows yet (sync transition window).
  Future<Map<String, String>> _representativeDiveTypeColumn(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return {};
    final rows = await (_db.select(
      _db.dives,
    )..where((t) => t.id.isIn(diveIds))).get();
    return {for (final r in rows) r.id: r.diveType};
  }

  /// Make [diveId]'s dive-type rows exactly [typeIds] (>= 1 enforced), in
  /// that order, and write the representative `dives.dive_type` column.
  ///
  /// Only what changed is written (issue #4477): a type that stays keeps its
  /// row, a dropped type's row is deleted, and an added type gets a row under
  /// a fresh UUID, so a reinsert never collides with a replaced row's
  /// tombstone (#347). Rewriting every row on each save made a revert of the
  /// save restore the old rows beside the new ones, which the unique index
  /// refuses. Read-back order is `created_at`, so when the kept rows no longer
  /// lead in the wanted order, every row is renumbered in place.
  ///
  /// [typeIds] is deduped first, keeping the first occurrence so the
  /// representative type (the first row) is unchanged. The junction carries a
  /// unique index on (dive, type) since v178, so a repeated id here would
  /// throw rather than duplicate -- and a caller passing one is asking for a
  /// set it already believes it has (issue #1360).
  ///
  /// Returns whether anything was written, and whether that included the
  /// dive's own representative `dive_type` column: a bulk edit restamps only
  /// the dives whose column changed, and ticks the rest (issue #4651).
  Future<({bool changed, bool representativeChanged})> _replaceDiveTypeRows(
    String diveId,
    List<String> typeIds,
    int now,
  ) async {
    // `Iterable.toSet()` builds a LinkedHashSet, which iterates in insertion
    // order, so this keeps the FIRST occurrence of each id. That ordering is
    // load-bearing, not incidental: the first row becomes the dive's
    // representative type. Do not swap in an unordered Set implementation.
    final deduped = typeIds.toSet().toList();
    final types = deduped.isEmpty ? const ['recreational'] : deduped;
    final existing =
        await (_db.select(_db.diveDiveTypes)
              ..where((t) => t.diveId.equals(diveId))
              // The order the types are read back in.
              ..orderBy([
                (t) => OrderingTerm(expression: t.createdAt),
                (t) => OrderingTerm(expression: t.id),
              ]))
            .get();
    final rowsChanged = !_listEquals.equals([
      for (final r in existing) r.diveTypeId,
    ], types);
    if (rowsChanged) {
      await _writeDiveTypeChanges(diveId, existing, types, now);
    }
    // Keep the denormalized representative column in lockstep with the set,
    // writing it only when it differs.
    final repWritten =
        await (_db.update(_db.dives)..where(
              (t) => t.id.equals(diveId) & t.diveType.equals(types.first).not(),
            ))
            .write(DivesCompanion(diveType: Value(types.first)));
    return (
      changed: rowsChanged || repWritten > 0,
      representativeChanged: repWritten > 0,
    );
  }

  /// Turns [existing], [diveId]'s rows in read-back order, into [types]. Each
  /// row ends with a `created_at` above every row before it in [types]; one
  /// millisecond apart, so several written at once still read back in order.
  Future<void> _writeDiveTypeChanges(
    String diveId,
    List<DiveDiveType> existing,
    List<String> types,
    int now,
  ) async {
    final kept = {
      for (final row in existing)
        if (types.contains(row.diveTypeId)) row.diveTypeId: row,
    };
    for (final row in existing) {
      if (kept.containsKey(row.diveTypeId)) continue;
      await (_db.delete(
        _db.diveDiveTypes,
      )..where((t) => t.id.equals(row.id))).go();
      await _syncRepository.logDeletion(
        entityType: 'diveDiveTypes',
        recordId: row.id,
      );
    }
    // Kept rows that already lead in the wanted order stay as they are, and
    // the added types follow them; otherwise every row takes its place anew.
    final inPlace = _listEquals.equals(
      kept.keys.toList(),
      types.take(kept.length).toList(),
    );
    var base = now;
    for (final row in existing) {
      if (row.createdAt >= base) base = row.createdAt + 1;
    }
    for (final (i, type) in types.indexed) {
      final row = kept[type];
      if (row != null && inPlace) continue;
      final id = row?.id ?? _uuid.v4();
      if (row == null) {
        await _db
            .into(_db.diveDiveTypes)
            .insert(
              DiveDiveTypesCompanion(
                id: Value(id),
                diveId: Value(diveId),
                diveTypeId: Value(type),
                createdAt: Value(base + i),
              ),
            );
      } else {
        await (_db.update(_db.diveDiveTypes)..where((t) => t.id.equals(id)))
            .write(DiveDiveTypesCompanion(createdAt: Value(base + i)));
      }
      await _syncRepository.markRecordPending(
        entityType: 'diveDiveTypes',
        recordId: id,
        localUpdatedAt: now,
      );
    }
  }

  static const _listEquals = ListEquality<String>();

  /// Replace each dive's tag membership with exactly [tagIds]. No notify/txn.
  ///
  /// Only what changed is written (issue #4477): a tag that stays on a dive
  /// keeps its row, a dropped tag's row is deleted, and an added tag gets a
  /// row under a fresh id, so a revert never restores a row beside its
  /// replacement.
  /// Only the dives whose tags changed are bumped.
  Future<void> bulkReplaceTags(
    List<String> diveIds,
    List<String> tagIds,
  ) async {
    if (diveIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    // Deduplicated: `dive_tags` is uniquely indexed on (dive_id, tag_id)
    // since v149, so a repeated id in the selection would throw (#1032).
    // Hoisted out of the loop -- the selection does not change per dive, and a
    // bulk edit multiplies this by the number of dives (PR #1033 review).
    final uniqueTagIds = tagIds.toSet();
    final existing = await (_db.select(
      _db.diveTags,
    )..where((t) => t.diveId.isIn(diveIds))).get();
    final haveByDive = <String, Set<String>>{};
    final changedDives = <String>{};
    for (final row in existing) {
      if (uniqueTagIds.contains(row.tagId)) {
        (haveByDive[row.diveId] ??= {}).add(row.tagId);
        continue;
      }
      await (_db.delete(_db.diveTags)..where((t) => t.id.equals(row.id))).go();
      await _syncRepository.logDeletion(
        entityType: 'diveTags',
        recordId: row.id,
      );
      changedDives.add(row.diveId);
    }
    for (final diveId in diveIds) {
      final have = haveByDive[diveId] ?? const <String>{};
      for (final tagId in uniqueTagIds) {
        if (have.contains(tagId)) continue;
        changedDives.add(diveId);
        final id = _uuid.v4();
        await _db
            .into(_db.diveTags)
            .insert(
              DiveTagsCompanion(
                id: Value(id),
                diveId: Value(diveId),
                tagId: Value(tagId),
                createdAt: Value(now),
              ),
            );
        await _syncRepository.markRecordPending(
          entityType: 'diveTags',
          recordId: id,
          localUpdatedAt: now,
        );
      }
    }
    if (changedDives.isEmpty) return;
    _tickDives();
  }

  /// Tells open screens that watch only `dives` that some dives' child rows
  /// changed, without writing the dives (issue #4651).
  ///
  /// A bulk edit of tanks, weights, tags, dive types, courses or gear stages
  /// each child row on its own clock, so the change reaches peers without the
  /// dive. Restamping the dive as well would let this device's copy of it
  /// win over a newer edit made on another device (the dive merges as a whole
  /// row). Many providers, the dive list among them, refresh only on a
  /// `dives` tick, so the tick is kept; inside a transaction it is delivered
  /// on commit, like a write's.
  void _tickDives() => _db.notifyUpdates({
    TableUpdate.onTable(_db.dives, kind: UpdateKind.update),
  });

  /// Bump updatedAt + mark pending for a set of dives. Only for an edit that
  /// changed a column of the dive itself; a child-only edit calls
  /// [_tickDives] instead.
  Future<void> _bumpDives(List<String> diveIds, int now) async {
    await (_db.update(_db.dives)..where((t) => t.id.isIn(diveIds))).write(
      DivesCompanion(updatedAt: Value(now)),
    );
    for (final diveId in diveIds) {
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
    }
  }

  /// Each dive's course ids, representative first (#2515).
  Future<Map<String, List<String>>> courseIdsForDives(List<String> diveIds) =>
      _courseLinks.courseIdsForDives(diveIds);

  /// Each dive's dive types in order, the representative first; a dive with
  /// no junction rows (a legacy dive) is absent.
  Future<Map<String, List<String>>> diveTypeIdsForDives(List<String> diveIds) =>
      _diveTypesForDives(diveIds);

  /// {courseId: how many of [diveIds] are in it}, for the bulk editor.
  Future<Map<String, int>> courseCountsForDives(List<String> diveIds) =>
      _courseLinks.courseCountsForDives(diveIds);

  /// Add [courseIds] to each dive's courses. No notify/txn.
  Future<void> bulkAddCourses(
    List<String> diveIds,
    List<String> courseIds,
  ) async {
    if (diveIds.isEmpty || courseIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _courseLinks.addCourses(
      diveIds,
      courseIds,
      now: now,
      markPending: true,
    );
    _tickDives();
  }

  /// Remove [courseIds] from each dive's courses. No notify/txn.
  Future<void> bulkRemoveCourses(
    List<String> diveIds,
    List<String> courseIds,
  ) async {
    if (diveIds.isEmpty || courseIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _courseLinks.removeCourses(
      diveIds,
      courseIds,
      now: now,
      markPending: true,
    );
    _tickDives();
  }

  /// Make each dive's courses exactly [courseIds]. No notify/txn.
  Future<void> bulkReplaceCourses(
    List<String> diveIds,
    List<String> courseIds,
  ) async {
    if (diveIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final diveId in diveIds) {
      await _courseLinks.writeCourseSet(
        diveId,
        courseIds,
        now: now,
        markPending: true,
      );
    }
    _tickDives();
  }

  /// Replace each dive's dive-type membership with exactly [typeIds] (coerced
  /// to a single recreational type if empty). No notify/txn.
  Future<void> bulkReplaceDiveTypes(
    List<String> diveIds,
    List<String> typeIds,
  ) async {
    if (diveIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _finishDiveTypeEdit({
      for (final diveId in diveIds)
        diveId: await _replaceDiveTypeRows(diveId, typeIds, now),
    }, now);
  }

  /// Ends a bulk dive type edit: restamps only the dives whose own
  /// representative `dive_type` column changed, and ticks `dives` for the
  /// rest, whose type rows travel on their own clocks (issue #4651).
  Future<void> _finishDiveTypeEdit(
    Map<String, ({bool changed, bool representativeChanged})> results,
    int now,
  ) async {
    final restamp = [
      for (final e in results.entries)
        if (e.value.representativeChanged) e.key,
    ];
    if (restamp.isNotEmpty) await _bumpDives(restamp, now);
    // A restamp's write already ticks; tick for the dives it did not cover.
    if (results.values.any((r) => r.changed && !r.representativeChanged)) {
      _tickDives();
    }
  }

  /// Add [typeIds] to each dive's set (union, deduped). No notify/txn.
  Future<void> bulkAddDiveTypes(
    List<String> diveIds,
    List<String> typeIds,
  ) async {
    if (diveIds.isEmpty || typeIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final current = await _diveTypesForDives(diveIds);
    final reps = await _representativeDiveTypeColumn(diveIds);
    final results = <String, ({bool changed, bool representativeChanged})>{};
    for (final diveId in diveIds) {
      // Seed from the representative column for legacy dives with no junction
      // rows, so adding a type does not drop the existing representative.
      final merged = [
        ...(current[diveId] ?? [reps[diveId] ?? 'recreational']),
      ];
      for (final t in typeIds) {
        if (!merged.contains(t)) merged.add(t);
      }
      results[diveId] = await _replaceDiveTypeRows(diveId, merged, now);
    }
    await _finishDiveTypeEdit(results, now);
  }

  /// Adds [siteTypeIds], the dive types a site's types stand for, to [dive]'s
  /// set, for [setSite] and [bulkSetSite]. Rewrites the junction only when a
  /// type is actually new.
  Future<void> _addSiteDiveTypes(
    Dive dive,
    List<String> siteTypeIds,
    int now,
  ) async {
    if (siteTypeIds.isEmpty) return;
    final current =
        (await _diveTypesForDives([dive.id]))[dive.id] ?? [dive.diveType];
    final added = siteTypeIds.where((t) => !current.contains(t)).toList();
    if (added.isEmpty) return;
    await _replaceDiveTypeRows(dive.id, [...current, ...added], now);
  }

  /// Remove [typeIds] from each dive's set. Never empties a dive: a removal
  /// that would clear the last type falls back to a single recreational type.
  Future<void> bulkRemoveDiveTypes(
    List<String> diveIds,
    List<String> typeIds,
  ) async {
    if (diveIds.isEmpty || typeIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final current = await _diveTypesForDives(diveIds);
    final reps = await _representativeDiveTypeColumn(diveIds);
    final results = <String, ({bool changed, bool representativeChanged})>{};
    for (final diveId in diveIds) {
      // Seed from the representative column for legacy dives with no junction
      // rows, so a remove does not silently reset the type to recreational.
      final existing = current[diveId] ?? [reps[diveId] ?? 'recreational'];
      final remaining = existing.where((t) => !typeIds.contains(t)).toList();
      results[diveId] = await _replaceDiveTypeRows(
        diveId,
        remaining.isEmpty ? const ['recreational'] : remaining,
        now,
      );
    }
    await _finishDiveTypeEdit(results, now);
  }

  Future<List<GearProvenance>> _provenanceOf(String diveId) async {
    final rows = await (_db.select(
      _db.diveEquipment,
    )..where((t) => t.diveId.equals(diveId))).get();
    return [
      for (final r in rows)
        GearProvenance(
          equipmentId: r.equipmentId,
          viaEquipmentId: r.viaEquipmentId,
          viaSetId: r.viaSetId,
        ),
    ];
  }

  /// Makes the dive's gear rows equal to [desired]: rows whose provenance
  /// changed are updated, added rows inserted, removed rows deleted with a
  /// tombstone, and every written row marked pending. (Delete-all-then-
  /// reinsert produced a payload where one key was both live and
  /// tombstoned in the same sync round.)
  Future<void> _writeGearDiff(
    String diveId,
    List<GearProvenance> desired,
    int now,
  ) async {
    final existing = await (_db.select(
      _db.diveEquipment,
    )..where((t) => t.diveId.equals(diveId))).get();
    final existingById = {for (final r in existing) r.equipmentId: r};
    final desiredIds = {for (final p in desired) p.equipmentId};
    for (final row in existing) {
      if (desiredIds.contains(row.equipmentId)) continue;
      await (_db.delete(_db.diveEquipment)..where(
            (t) =>
                t.diveId.equals(diveId) & t.equipmentId.equals(row.equipmentId),
          ))
          .go();
      await _syncRepository.logDeletion(
        entityType: 'diveEquipment',
        recordId: '$diveId|${row.equipmentId}',
      );
    }
    for (final p in desired) {
      final current = existingById[p.equipmentId];
      if (current != null &&
          current.viaEquipmentId == p.viaEquipmentId &&
          current.viaSetId == p.viaSetId) {
        continue;
      }
      await _db
          .into(_db.diveEquipment)
          .insertOnConflictUpdate(
            DiveEquipmentCompanion(
              diveId: Value(diveId),
              equipmentId: Value(p.equipmentId),
              viaEquipmentId: Value(p.viaEquipmentId),
              viaSetId: Value(p.viaSetId),
            ),
          );
      await _syncRepository.markRecordPending(
        entityType: 'diveEquipment',
        recordId: '$diveId|${p.equipmentId}',
        localUpdatedAt: now,
      );
    }
  }

  /// Makes the dive's weight rows equal to [desired]: rows whose values
  /// changed are updated in place, added rows inserted, removed rows deleted
  /// with a tombstone, and every written row marked pending.
  ///
  /// Delete-all-then-reinsert published a deletion and a pending mark for the
  /// same key in one sync round, and `dive_weights` carries no `updatedAt` for
  /// the merge to order them by, so whichever a peer applied last decided
  /// whether the row lived. It also re-stamped `createdAt` on rows the diver
  /// never touched (issue #1727).
  Future<void> _writeWeightDiff(
    String diveId,
    List<domain.DiveWeight> desired,
    int now,
  ) async {
    final existing = await (_db.select(
      _db.diveWeights,
    )..where((t) => t.diveId.equals(diveId))).get();
    final existingById = {for (final r in existing) r.id: r};
    final desiredIds = {
      for (final w in desired)
        if (w.id.isNotEmpty) w.id,
    };
    for (final row in existing) {
      if (desiredIds.contains(row.id)) continue;
      await (_db.delete(
        _db.diveWeights,
      )..where((t) => t.id.equals(row.id))).go();
      await _syncRepository.logDeletion(
        entityType: 'diveWeights',
        recordId: row.id,
      );
    }
    for (final weight in desired) {
      final current = weight.id.isNotEmpty ? existingById[weight.id] : null;
      final label = normalizeWeightLabel(weight.label);
      if (current != null &&
          current.weightType == weight.weightType.name &&
          current.amountKg == weight.amountKg &&
          current.notes == weight.notes &&
          current.label == label &&
          current.side == weight.side?.name) {
        continue;
      }
      final rowId = weight.id.isNotEmpty ? weight.id : _uuid.v4();
      if (current != null) {
        await (_db.update(
          _db.diveWeights,
        )..where((t) => t.id.equals(rowId))).write(
          DiveWeightsCompanion(
            weightType: Value(weight.weightType.name),
            amountKg: Value(weight.amountKg),
            notes: Value(weight.notes),
            label: Value(label),
            side: Value(weight.side?.name),
          ),
        );
      } else {
        await _db
            .into(_db.diveWeights)
            .insert(
              DiveWeightsCompanion(
                id: Value(rowId),
                diveId: Value(diveId),
                weightType: Value(weight.weightType.name),
                amountKg: Value(weight.amountKg),
                notes: Value(weight.notes),
                label: Value(label),
                side: Value(weight.side?.name),
                createdAt: Value(now),
              ),
            );
      }
      await _syncRepository.markRecordPending(
        entityType: 'diveWeights',
        recordId: rowId,
        localUpdatedAt: now,
      );
    }
  }

  /// Makes the dive's custom fields equal to [desired], on the same id-keyed
  /// diff as [_writeWeightDiff] and for the same reason: `dive_custom_fields`
  /// has no `updatedAt` either, so a tombstone racing its own re-insert was
  /// resolved by apply order (issue #1727).
  Future<void> _writeCustomFieldDiff(
    String diveId,
    List<domain.DiveCustomField> desired,
    int now,
  ) async {
    final existing = await (_db.select(
      _db.diveCustomFields,
    )..where((t) => t.diveId.equals(diveId))).get();
    final existingById = {for (final r in existing) r.id: r};
    final desiredIds = {
      for (final f in desired)
        if (f.id.isNotEmpty) f.id,
    };
    for (final row in existing) {
      if (desiredIds.contains(row.id)) continue;
      await (_db.delete(
        _db.diveCustomFields,
      )..where((t) => t.id.equals(row.id))).go();
      await _syncRepository.logDeletion(
        entityType: 'diveCustomFields',
        recordId: row.id,
      );
    }
    for (final field in desired) {
      final current = field.id.isNotEmpty ? existingById[field.id] : null;
      if (current != null &&
          current.fieldKey == field.key &&
          current.fieldValue == field.value &&
          current.sortOrder == field.sortOrder) {
        continue;
      }
      final rowId = field.id.isNotEmpty ? field.id : _uuid.v4();
      if (current != null) {
        await (_db.update(
          _db.diveCustomFields,
        )..where((t) => t.id.equals(rowId))).write(
          DiveCustomFieldsCompanion(
            fieldKey: Value(field.key),
            fieldValue: Value(field.value),
            sortOrder: Value(field.sortOrder),
          ),
        );
      } else {
        await _db
            .into(_db.diveCustomFields)
            .insert(
              DiveCustomFieldsCompanion(
                id: Value(rowId),
                diveId: Value(diveId),
                fieldKey: Value(field.key),
                fieldValue: Value(field.value),
                sortOrder: Value(field.sortOrder),
                createdAt: Value(now),
              ),
            );
      }
      await _syncRepository.markRecordPending(
        entityType: 'diveCustomFields',
        recordId: rowId,
        localUpdatedAt: now,
      );
    }
  }

  /// Writes [rows] as the dive's exact gear list, with provenance (the
  /// bulk-edit, rule and repair undo paths). A set deleted since the rows
  /// were captured cannot be named again: such a row comes back untagged,
  /// as the delete left every other row of that set (#4284). No notify/txn.
  Future<void> replaceGearRows(String diveId, List<GearProvenance> rows) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final liveSets = await existingRowIds(_db, _db.equipmentSets, [
      for (final r in rows) ?r.viaSetId,
    ]);
    await _writeGearDiff(diveId, [
      for (final r in rows)
        r.viaSetId == null || liveSets.contains(r.viaSetId)
            ? r
            : r.copyWith(clearViaSetId: true),
    ], now);
    _tickDives();
  }

  /// How many logged dives carry [assemblyId] as a gear row: the dives
  /// [rewriteAssemblyOnDives] visits with `alsoLogged`, so the "also update
  /// N dives" question names the dives the answer changes (issue #4283).
  Future<int> countLoggedDivesWithAssembly(String assemblyId) =>
      _gearTemplates.countWithAssembly(assemblyId, planned: false);

  /// How many planned dives carry [assemblyId]: the ones every template
  /// change reaches.
  Future<int> countPlannedDivesWithAssembly(String assemblyId) =>
      _gearTemplates.countWithAssembly(assemblyId, planned: true);

  /// How many logged dives carry any of [setIds]. A dive carrying gear
  /// under two of them, as a set and a set that includes it leave, is one
  /// dive (issue #4525).
  Future<int> countLoggedDivesWithAnySet(Iterable<String> setIds) async {
    final dives = <String>{};
    for (final setId in setIds.toSet()) {
      dives.addAll(await _gearTemplates.loggedDiveIdsWithSet(setId));
    }
    return dives.length;
  }

  /// The planned dives that carry gear set [setId] put there.
  Future<List<String>> plannedDiveIdsWithSet(String setId) =>
      _gearTemplates.diveIdsWithSet(setId, alsoLogged: false);

  GearTemplateDiveQueries get _gearTemplates => GearTemplateDiveQueries(_db);

  /// Replays changes to an assembly's template on the dives that carry the
  /// assembly (issue #1487, "also update N past dives"): the planned ones
  /// always, the logged ones only with [alsoLogged] (issue #4283). One
  /// transaction; each dive whose rows changed goes through the diff
  /// writer, so unchanged rows are neither tombstoned nor re-marked, and
  /// is re-stamped so sync carries it. Returns the dives that changed.
  ///
  /// [rewrites] is the whole batch, replayed in order against each dive,
  /// so adding several parts at once costs one pass over the dives rather
  /// than one pass per part. The result is the same either way: the rules
  /// compose, and the diff writer compares against the rows on disk.
  ///
  /// A new part goes on a dive only as expanding the assembly fresh would
  /// put it there: active, and usable by the dive's diver (an unowned dive:
  /// the assembly owner's).
  ///
  /// With [notify] false the caller tells sync and queues the rescan of the
  /// returned dives once its own transaction commits, as an agent apply
  /// does: the entity rescans in `afterApply`, and `WriteApplier` tells
  /// sync.
  Future<List<String>> rewriteAssemblyOnDives(
    String assemblyId,
    List<GearHistoryRewrite> rewrites, {
    required bool alsoLogged,
    bool notify = true,
  }) async {
    if (rewrites.isEmpty) return const [];
    final templates = _gearTemplates;
    final diveIds = await templates.diveIdsWithAssembly(
      assemblyId,
      alsoLogged: alsoLogged,
    );
    if (diveIds.isEmpty) return const [];
    final incoming = {
      for (final rewrite in rewrites)
        ?switch (rewrite) {
          GearPartAdded(:final partId) => partId,
          GearPartReplaced(:final newPartId) => newPartId,
          GearPartRemoved() => null,
        },
    };
    final active = await _activeIdsAmong(incoming);
    final usable = await templates.usableOnDives(
      diveIds,
      incoming,
      fallbackDiverId: incoming.isEmpty
          ? null
          : await templates.ownerOfEquipment(assemblyId),
    );
    return _rewriteGearOn(diveIds, notify: notify, (rows, diveId) {
      bool canAdd(String id) => active.contains(id) && usable(diveId, id);
      var next = rows;
      for (final rewrite in rewrites) {
        next = rewrite.applyTo(next, assemblyId, canAdd: canAdd);
      }
      return next;
    });
  }

  /// Replays changes to the members of set [setId] on the dives that carry
  /// the set (issue #4283), planned ones always and logged ones only with
  /// [alsoLogged], as [rewriteAssemblyOnDives] does, [notify] included. An
  /// added member goes on a dive only when it is active and its diver may
  /// use it, the filter applying the set already uses.
  Future<List<String>> rewriteSetOnDives(
    String setId,
    List<SetHistoryRewrite> rewrites, {
    required bool alsoLogged,
    bool notify = true,
  }) async {
    if (rewrites.isEmpty) return const [];
    final templates = _gearTemplates;
    final diveIds = await templates.diveIdsWithSet(
      setId,
      alsoLogged: alsoLogged,
    );
    if (diveIds.isEmpty) return const [];
    final members = await templates.membersOfSet(setId);
    final added = [
      for (final r in rewrites)
        if (r is SetItemAdded) r.itemId,
    ];
    // A removal needs only the dive's rows and the members; what an
    // addition puts on a dive is worked out only when there is one.
    var index = ComponentsIndex.empty;
    var active = const <String>{};
    bool Function(String diveId, String id) usable = (_, _) => true;
    if (added.isNotEmpty) {
      index = await _loadComponentsIndex();
      final candidates = {
        for (final id in added) ...[id, ...index.descendantsOf(id)],
      };
      active = await _activeIdsAmong(candidates);
      usable = await templates.usableOnDives(
        diveIds,
        candidates,
        fallbackDiverId: await templates.ownerOfSet(setId),
      );
    }
    return _rewriteGearOn(diveIds, notify: notify, (rows, diveId) {
      var next = rows;
      for (final rewrite in rewrites) {
        next = rewrite.applyTo(
          next,
          setId,
          index: index,
          isActive: active.contains,
          isUsable: (id) => usable(diveId, id),
          isMember: members.contains,
        );
      }
      return next;
    });
  }

  /// Untags set [setId] from every logged dive that carries it, keeping the
  /// gear (issue #4500). The set editor runs it when the diver changes the
  /// set's members and keeps past dives as they were: those dives no longer
  /// match the set, so they stop naming it and keep the gear as their own.
  /// Planned dives follow the set instead ([rewriteSetOnDives]). Returns the
  /// dives that changed.
  Future<List<String>> unlinkSetFromLoggedDives(String setId) async {
    final diveIds = await _gearTemplates.loggedDiveIdsWithSet(setId);
    final touched = await _rewriteGearOn(
      diveIds,
      notify: false,
      (rows, _) => GearExpander.unlinkSet(rows, setId),
    );
    // Sync carries the untagged rows, but no rescan is queued: the same
    // gear is on each dive, so no quality finding can change.
    if (touched.isNotEmpty) SyncEventBus.notifyLocalChange();
    return touched;
  }

  /// Writes [change] of each of [diveIds]' gear rows in one transaction,
  /// skipping the dives it leaves as they were. Returns the dives that
  /// changed. With [notify] false, sync and the rescan are the caller's.
  Future<List<String>> _rewriteGearOn(
    List<String> diveIds,
    List<GearProvenance> Function(List<GearProvenance> rows, String diveId)
    change, {
    required bool notify,
  }) async {
    if (diveIds.isEmpty) return const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    final touched = <String>[];
    await _db.transaction(() async {
      for (final diveId in diveIds) {
        final rows = await _provenanceOf(diveId);
        final next = change(rows, diveId);
        if (_sameRows(rows, next)) continue;
        await _writeGearDiff(diveId, next, now);
        touched.add(diveId);
      }
      if (touched.isNotEmpty) _tickDives();
    });
    if (notify && touched.isNotEmpty) {
      SyncEventBus.notifyLocalChange();
      // The gear changed without a save, so queue the rescan a save would
      // (issue #2853): a shared gear overlap can appear or go with it.
      scheduleQualityScan(touched);
    }
    return List.unmodifiable(touched);
  }

  static bool _sameRows(List<GearProvenance> a, List<GearProvenance> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// The assembly template as an adjacency index, read directly rather than
  /// through EquipmentComponentRepository to keep this repository free of a
  /// sibling repository dependency.
  Future<ComponentsIndex> _loadComponentsIndex() async {
    final rows =
        await (_db.select(_db.equipmentComponents)..orderBy([
              (t) => OrderingTerm.asc(t.parentEquipmentId),
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.id),
            ]))
            .get();
    return ComponentsIndex.fromRows([
      for (final r in rows)
        EquipmentComponent(
          id: r.id,
          parentEquipmentId: r.parentEquipmentId,
          componentEquipmentId: r.componentEquipmentId,
          role: r.role,
          sortOrder: r.sortOrder,
          createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAt),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAt),
        ),
    ]);
  }

  /// Which of [ids] are active gear (not retired, sold, lost, wanted or not
  /// owned, still flagged active): the expander skips the rest, as
  /// `isGearActive` does.
  Future<Set<String>> _activeIdsAmong(Set<String> ids) async {
    if (ids.isEmpty) return const {};
    final rows =
        await (_db.select(_db.equipment)..where(
              (t) =>
                  t.id.isIn(ids.toList()) &
                  t.isActive.equals(true) &
                  t.status.isNotIn([
                    EquipmentStatus.retired.name,
                    EquipmentStatus.sold.name,
                    EquipmentStatus.lost.name,
                    EquipmentStatus.wanted.name,
                  ]),
            ))
            .get();
    return {for (final r in rows) r.id};
  }

  /// Add each equipment id to each dive, expanding assemblies into their
  /// active parts and tagging every written row with [viaSetId] when the
  /// addition came from a set. Writes and bumps only the dives whose rows
  /// change: a bulk "Use Set" re-adds items every dive already has (#4284),
  /// and those dives must not be re-stamped for sync. No notify/txn.
  Future<void> bulkAddEquipment(
    List<String> diveIds,
    List<String> equipmentIds, {
    String? viaSetId,
  }) async {
    if (diveIds.isEmpty || equipmentIds.isEmpty) return;
    final index = await _loadComponentsIndex();
    final candidates = {
      for (final id in equipmentIds) ...[id, ...index.descendantsOf(id)],
    };
    final active = await _activeIdsAmong(candidates);
    final additions = [
      for (final id in equipmentIds) (equipmentId: id, viaSetId: viaSetId),
    ];
    await _rewriteGear(
      diveIds,
      (rows) => GearExpander.expand(
        additions: additions,
        index: index,
        existing: rows,
        isActive: active.contains,
      ),
    );
  }

  /// Remove each equipment id, and everything attached through it, from
  /// each dive. No notify/txn.
  Future<void> bulkRemoveEquipment(
    List<String> diveIds,
    List<String> equipmentIds,
  ) async {
    if (diveIds.isEmpty || equipmentIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final diveId in diveIds) {
      var rows = await _provenanceOf(diveId);
      for (final id in equipmentIds) {
        rows = GearExpander.removeSubtree(rows, id);
      }
      await _writeGearDiff(diveId, rows, now);
    }
    _tickDives();
  }

  /// Replace each dive's equipment with exactly [equipmentIds], expanded
  /// the same way an add is. No notify/txn.
  Future<void> bulkReplaceEquipment(
    List<String> diveIds,
    List<String> equipmentIds,
  ) async {
    if (diveIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final index = await _loadComponentsIndex();
    final candidates = {
      for (final id in equipmentIds) ...[id, ...index.descendantsOf(id)],
    };
    final active = await _activeIdsAmong(candidates);
    final expanded = GearExpander.expand(
      additions: [
        for (final id in equipmentIds) (equipmentId: id, viaSetId: null),
      ],
      index: index,
      existing: const [],
      isActive: active.contains,
    );
    for (final diveId in diveIds) {
      await _writeGearDiff(diveId, expanded, now);
    }
    _tickDives();
  }

  /// Swap the gear [fromSetId] put on a dive for [equipmentIds] from
  /// [toSetId] in one write, as the edit page does when the diver changes
  /// set: gear both sets hold stays, now tagged with [toSetId], and gear
  /// added any other way is untouched. No notify/txn.
  Future<void> replaceSetEquipment(
    String diveId, {
    required String fromSetId,
    required String toSetId,
    required List<String> equipmentIds,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final index = await _loadComponentsIndex();
    final candidates = {
      for (final id in equipmentIds) ...[id, ...index.descendantsOf(id)],
    };
    final active = await _activeIdsAmong(candidates);
    final expanded = GearExpander.expand(
      additions: [
        for (final id in equipmentIds) (equipmentId: id, viaSetId: toSetId),
      ],
      index: index,
      existing: GearExpander.removeSet(await _provenanceOf(diveId), fromSetId),
      isActive: active.contains,
    );
    await _writeGearDiff(diveId, expanded, now);
    _tickDives();
  }

  /// {equipmentId: number of the given dives that reference it}. Junction PK
  /// is (diveId, equipmentId), so COUNT(diveId) equals the distinct-dive count.
  Future<Map<String, int>> equipmentCountsForDives(List<String> diveIds) async {
    if (diveIds.isEmpty) return {};
    final j = _db.diveEquipment;
    final countExpr = j.diveId.count();
    final rows =
        await (_db.selectOnly(j)
              ..addColumns([j.equipmentId, countExpr])
              ..where(j.diveId.isIn(diveIds))
              ..groupBy([j.equipmentId]))
            .get();
    return {for (final r in rows) r.read(j.equipmentId)!: r.read(countExpr)!};
  }

  /// {tagId: number of the given dives that carry it}.
  Future<Map<String, int>> tagCountsForDives(List<String> diveIds) async {
    if (diveIds.isEmpty) return {};
    final j = _db.diveTags;
    final countExpr = j.diveId.count();
    final rows =
        await (_db.selectOnly(j)
              ..addColumns([j.tagId, countExpr])
              ..where(j.diveId.isIn(diveIds))
              ..groupBy([j.tagId]))
            .get();
    return {for (final r in rows) r.read(j.tagId)!: r.read(countExpr)!};
  }

  /// {diveTypeId: number of the given dives that have it}.
  Future<Map<String, int>> diveTypeCountsForDives(List<String> diveIds) async {
    if (diveIds.isEmpty) return {};
    final j = _db.diveDiveTypes;
    final countExpr = j.diveId.count();
    final rows =
        await (_db.selectOnly(j)
              ..addColumns([j.diveTypeId, countExpr])
              ..where(j.diveId.isIn(diveIds))
              ..groupBy([j.diveTypeId]))
            .get();
    return {for (final r in rows) r.read(j.diveTypeId)!: r.read(countExpr)!};
  }

  /// A whole new tank row from a template, applied to many dives, so it never
  /// writes what is true of one dive or one physical cylinder: the role source,
  /// registry link, trip slot, passport id, shared computers, data source and
  /// recorded usage. An undo puts captured rows back whole instead, through
  /// BulkTankUndoWriter.
  DiveTanksCompanion _tankCompanion(
    String id,
    String diveId,
    domain.DiveTank t,
    int order,
  ) {
    final regs = _regulatorValues(t);
    // A hose row stores no cylinder data (issue #5753).
    return withHoseRowRule(
      DiveTanksCompanion(
        id: Value(id),
        diveId: Value(diveId),
        volume: Value(t.volume),
        workingPressure: Value(t.workingPressure),
        startPressure: Value(t.startPressure),
        endPressure: Value(t.endPressure),
        o2Percent: Value(t.gasMix.o2),
        hePercent: Value(t.gasMix.he),
        tankOrder: Value(order),
        tankRole: Value(t.role.name),
        tankMaterial: Value(t.material?.name),
        tankName: Value(t.name),
        presetName: Value(t.presetName),
        computerId: Value(t.computerId),
        transmitterSerial: Value(t.transmitterSerial),
        regulatorEquipmentId: regs.first,
        extraRegulatorIds: regs.extras,
        sourceTankIndex: Value(t.sourceTankIndex),
      ),
    );
  }

  /// Append [tanks] to each dive (fresh ids, appended after existing tanks).
  /// When [onlyIfEmpty], a dive that already has any tank is skipped entirely.
  /// No notify/txn.
  Future<void> bulkAddTanks(
    List<String> diveIds,
    List<domain.DiveTank> tanks, {
    bool onlyIfEmpty = false,
  }) async {
    if (diveIds.isEmpty || tanks.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final changed = <String>[];
    for (final diveId in diveIds) {
      final existing = await (_db.select(
        _db.diveTanks,
      )..where((t) => t.diveId.equals(diveId))).get();
      // Evaluate emptiness once per dive (before any insert), so a multi-tank
      // add with onlyIfEmpty adds the whole list rather than just the first.
      if (onlyIfEmpty && existing.isNotEmpty) continue;
      var order = existing.length;
      for (final tank in tanks) {
        final tankId = _uuid.v4();
        await _db
            .into(_db.diveTanks)
            .insert(_tankCompanion(tankId, diveId, tank, order));
        order++;
        await _syncRepository.markRecordPending(
          entityType: 'diveTanks',
          recordId: tankId,
          localUpdatedAt: now,
        );
      }
      changed.add(diveId);
    }
    if (changed.isNotEmpty) _tickDives();
  }

  /// Append a single tank to each dive. Convenience wrapper over [bulkAddTanks].
  Future<void> bulkAddTank(
    List<String> diveIds,
    domain.DiveTank tank, {
    bool onlyIfEmpty = false,
  }) => bulkAddTanks(diveIds, [tank], onlyIfEmpty: onlyIfEmpty);

  /// [t]'s regulators as every write stores them: normalised, with the
  /// extras as JSON or null (tank_extra_regulators.dart, issue #3375).
  ({Value<String?> first, Value<String?> extras}) _regulatorValues(
    domain.DiveTank t,
  ) {
    final regs = normalizeTankRegulators(
      t.regulatorEquipmentId,
      t.extraRegulatorIds,
    );
    return (
      first: Value(regs.first),
      extras: Value(encodeExtraRegulatorIds(regs.extras)),
    );
  }

  /// A companion carrying only the columns named in [fields]. Every other
  /// column stays absent, so the generated UPDATE never mentions it and the
  /// stored value survives untouched. This is what separates an in-place spec
  /// edit from [_tankCompanion], which always writes the whole row.
  DiveTanksCompanion _tankSpecsCompanion(
    domain.DiveTank specs,
    Set<domain.TankSpecField> fields,
  ) => DiveTanksCompanion(
    presetName: fields.contains(domain.TankSpecField.preset)
        ? Value(specs.presetName)
        : const Value.absent(),
    tankRole: fields.contains(domain.TankSpecField.role)
        ? Value(specs.role.name)
        : const Value.absent(),
    // A role the diver set is no longer the transmitter name's (#2595).
    roleSource: fields.contains(domain.TankSpecField.role)
        ? const Value(null)
        : const Value.absent(),
    volume: fields.contains(domain.TankSpecField.volume)
        ? Value(specs.volume)
        : const Value.absent(),
    workingPressure: fields.contains(domain.TankSpecField.workingPressure)
        ? Value(specs.workingPressure)
        : const Value.absent(),
    tankMaterial: fields.contains(domain.TankSpecField.material)
        ? Value(specs.material?.name)
        : const Value.absent(),
    o2Percent: fields.contains(domain.TankSpecField.gasMix)
        ? Value(specs.gasMix.o2)
        : const Value.absent(),
    hePercent: fields.contains(domain.TankSpecField.gasMix)
        ? Value(specs.gasMix.he)
        : const Value.absent(),
    tankName: fields.contains(domain.TankSpecField.name)
        ? Value(specs.name)
        : const Value.absent(),
  );

  /// Overwrite the [fields] of every tank each dive already has with the values
  /// from [specs]. Dives with no tanks are skipped rather than given one.
  ///
  /// With [slotRoles] and [domain.TankSpecField.role] in [fields], each tank
  /// takes the role of its position instead of [specs]' role (issue #4412),
  /// and a dive whose tanks do not line up with the positions keeps its roles
  /// while still getting the other fields.
  ///
  /// Start/end pressure, row id, tank order, and computer attribution are never
  /// written, so pressure profiles and gas switches keep pointing at live rows
  /// (#797). Returns the number of dives actually touched. No notify/txn.
  Future<int> bulkUpdateTankSpecs(
    List<String> diveIds,
    domain.DiveTank specs,
    Set<domain.TankSpecField> fields, {
    List<TankRole>? slotRoles,
  }) async {
    if (diveIds.isEmpty || fields.isEmpty) return 0;
    final byPosition =
        slotRoles != null && fields.contains(domain.TankSpecField.role);
    final shared = byPosition
        ? fields.difference(const {domain.TankSpecField.role})
        : fields;
    final companion = _tankSpecsCompanion(specs, shared);
    final now = DateTime.now().millisecondsSinceEpoch;
    // One SELECT for every dive rather than one per dive: a 248-dive import
    // would otherwise cost 248 round-trips before the first write.
    final existing = await (_db.select(
      _db.diveTanks,
    )..where((t) => t.diveId.isIn(diveIds))).get();
    if (existing.isEmpty) return 0;
    final roleOf = byPosition
        ? _slotRolesByTankId(existing, slotRoles)
        : const <String, TankRole>{};
    final changed = <String>{};
    for (final row in existing) {
      final role = roleOf[row.id];
      // A hose row, or one this write makes a hose, stores no cylinder
      // data (issue #5753): a size ticked for every dive skips it.
      final write = withHoseRowRule(
        role == null
            ? companion
            : companion.copyWith(
                tankRole: Value(role.name),
                // A role the diver set is no longer the transmitter name's.
                roleSource: const Value(null),
              ),
        storedRole: row.tankRole,
      );
      // A mismatched dive with only the role ticked has nothing to write.
      if (write.toColumns(false).isEmpty) continue;
      // Nor does a hose row the rule left as it was (issue #5753).
      final writtenRole = write.tankRole.present
          ? write.tankRole.value
          : row.tankRole;
      if (writtenRole == TankRole.surfaceSupply.name) {
        if (changedColumns(write, row).isEmpty) continue;
      }
      await (_db.update(
        _db.diveTanks,
      )..where((t) => t.id.equals(row.id))).write(write);
      await _syncRepository.markRecordPending(
        entityType: 'diveTanks',
        recordId: row.id,
        localUpdatedAt: now,
      );
      changed.add(row.diveId);
    }
    _tickDives();
    return changed.length;
  }

  /// Set the role of exactly the cylinders in [tankIds] to [role], as the
  /// Gas page's twin set re-role offer does (issue #3374). Writes the role
  /// and clears `role_source` through [_tankSpecsCompanion], so nothing
  /// else on the row moves; marks each row and its dive pending for sync.
  /// With [onlyFrom], a row whose role is no longer that one (a sync pull
  /// since the caller chose it, say) is left alone. Owns its transaction,
  /// Drift's table updates notify the dive streams, and the sync bus hears
  /// of a change so auto-sync schedules it. Returns the number of rows
  /// changed.
  Future<int> setTankRoles(
    List<String> tankIds,
    TankRole role, {
    TankRole? onlyFrom,
  }) async {
    if (tankIds.isEmpty) return 0;
    // A row made a hose stores no cylinder data (issue #5753).
    final companion = withHoseRowRule(
      _tankSpecsCompanion(domain.DiveTank(id: '', role: role), const {
        domain.TankSpecField.role,
      }),
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    final changed = await _db.transaction(() async {
      final rows =
          await (_db.select(_db.diveTanks)..where(
                (t) => onlyFrom == null
                    ? t.id.isIn(tankIds)
                    : t.id.isIn(tankIds) & t.tankRole.equals(onlyFrom.name),
              ))
              .get();
      if (rows.isEmpty) return 0;
      // One write per row, each marked pending in the same block: the row
      // keeps a fresh clock, so a peer's older copy cannot undo the role.
      for (final row in rows) {
        await (_db.update(
          _db.diveTanks,
        )..where((t) => t.id.equals(row.id))).write(companion);
        await _syncRepository.markRecordPending(
          entityType: 'diveTanks',
          recordId: row.id,
          localUpdatedAt: now,
        );
      }
      _tickDives();
      return rows.length;
    });
    if (changed > 0) SyncEventBus.notifyLocalChange();
    return changed;
  }

  /// Write [rows] back over the tanks with the same ids, restoring prior NULLs.
  ///
  /// The undo counterpart of [bulkUpdateTankSpecs]. It updates in place instead
  /// of reusing [bulkReplaceTanks], which would re-insert under fresh ids and
  /// so destroy the very pressure profiles the update preserved. No notify/txn.
  Future<void> bulkRestoreTankRows(List<DiveTank> rows) async {
    if (rows.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final slotsByDive = <String, Set<String>>{};
    // Links as captured, so only a card deleted since is dropped.
    final cards = rows.any((r) => r.fillCardId != null)
        ? (await loadFillCardLinkCheck(_db, diverId: null)).existing
        : const <String>{};
    for (final row in rows) {
      var companion = row.toCompanion(false);
      if (row.fillCardId != null && !cards.contains(row.fillCardId)) {
        companion = companion.copyWith(
          fillCardId: const Value(null),
          fillCardFills: const Value(null),
        );
      }
      final link = row.tripCylinderId;
      if (link != null) {
        // The captured link may name a slot deleted since the capture.
        final valid = slotsByDive[row.diveId] ??= await _tripCylinderIdsForDive(
          row.diveId,
        );
        if (!valid.contains(link)) {
          companion = companion.copyWith(tripCylinderId: const Value(null));
        }
      }
      await (_db.update(
        _db.diveTanks,
      )..where((t) => t.id.equals(row.id))).write(companion);
      await _syncRepository.markRecordPending(
        entityType: 'diveTanks',
        recordId: row.id,
        localUpdatedAt: now,
      );
    }
    _tickDives();
  }

  /// The slot ids on [diveId]'s trip: the links a restored tank may keep.
  Future<Set<String>> _tripCylinderIdsForDive(String diveId) async {
    final dive = await (_db.select(
      _db.dives,
    )..where((d) => d.id.equals(diveId))).getSingleOrNull();
    return tripCylinderIdsForTrip(_db, dive?.tripId);
  }

  /// The role of each tank in [rows] by its position on its dive, for the
  /// dives that line up with [slotRoles] (see [slotRolesForDive]).
  Map<String, TankRole> _slotRolesByTankId(
    List<DiveTank> rows,
    List<TankRole> slotRoles,
  ) => {
    for (final tanks in _tankPositionsByDive(rows).values)
      ...?slotRolesForDive(tanks, slotRoles),
  };

  /// Each dive's tanks in [rows] as `slotRolesForDive` reads them.
  Map<String, List<({String id, int order})>> _tankPositionsByDive(
    List<DiveTank> rows,
  ) {
    final byDive = <String, List<({String id, int order})>>{};
    for (final row in rows) {
      (byDive[row.diveId] ??= []).add((id: row.id, order: row.tankOrder));
    }
    return byDive;
  }

  /// How many of [diveIds] have tanks that do not line up with [slotRoles]:
  /// a different count, or two tanks sharing an order (issue #4412). Used to
  /// warn before a by-position role update, which leaves their roles alone.
  /// Dives with no tanks are not counted; [divesWithoutTanksCount] warns of
  /// those.
  Future<int> divesWithSlotRoleMismatchCount(
    List<String> diveIds,
    List<TankRole> slotRoles,
  ) async {
    if (diveIds.isEmpty) return 0;
    final rows = await (_db.select(
      _db.diveTanks,
    )..where((t) => t.diveId.isIn(diveIds))).get();
    return _tankPositionsByDive(rows).values
        .where((tanks) => slotRolesForDive(tanks, slotRoles) == null)
        .length;
  }

  /// How many of [diveIds] have no tank rows at all. Used to warn before an
  /// in-place tank spec update, which skips them.
  Future<int> divesWithoutTanksCount(List<String> diveIds) async {
    if (diveIds.isEmpty) return 0;
    final rows =
        await (_db.selectOnly(_db.diveTanks)
              ..addColumns([_db.diveTanks.diveId])
              ..where(_db.diveTanks.diveId.isIn(diveIds))
              ..groupBy([_db.diveTanks.diveId]))
            .get();
    final withTanks = rows
        .map((r) => r.read(_db.diveTanks.diveId))
        .whereType<String>()
        .toSet();
    return diveIds.toSet().difference(withTanks).length;
  }

  /// Replace each dive's tank list with [tanks] (fresh ids, sequential order).
  /// No notify/txn. Cascades to delete tank_pressure_series/gas_switches.
  Future<void> bulkReplaceTanks(
    List<String> diveIds,
    List<domain.DiveTank> tanks,
  ) async {
    if (diveIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final diveId in diveIds) {
      final existing = await (_db.select(
        _db.diveTanks,
      )..where((t) => t.diveId.equals(diveId))).get();
      // The replaced cylinders stay gone through a resync or re-parse that
      // still reads them (issue #5520).
      await recordRemovedCylinders(
        _db,
        _syncRepository,
        diveId: diveId,
        rows: existing,
        now: now,
      );
      await (_db.delete(
        _db.diveTanks,
      )..where((t) => t.diveId.equals(diveId))).go();
      for (final row in existing) {
        await _syncRepository.logDeletion(
          entityType: 'diveTanks',
          recordId: row.id,
        );
      }
      for (var i = 0; i < tanks.length; i++) {
        final tankId = _uuid.v4();
        await _db
            .into(_db.diveTanks)
            .insert(_tankCompanion(tankId, diveId, tanks[i], i));
        await _syncRepository.markRecordPending(
          entityType: 'diveTanks',
          recordId: tankId,
          localUpdatedAt: now,
        );
      }
    }
    _tickDives();
  }

  DiveWeightsCompanion _weightCompanion(
    String id,
    String diveId,
    domain.DiveWeight w,
    int now,
  ) => DiveWeightsCompanion(
    id: Value(id),
    diveId: Value(diveId),
    weightType: Value(w.weightType.name),
    amountKg: Value(w.amountKg),
    notes: Value(w.notes),
    label: Value(normalizeWeightLabel(w.label)),
    side: Value(w.side?.name),
    createdAt: Value(now),
  );

  /// Append each weight to every dive (fresh id per dive). No notify/txn.
  Future<void> bulkAddWeights(
    List<String> diveIds,
    List<domain.DiveWeight> weights,
  ) async {
    if (diveIds.isEmpty || weights.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final diveId in diveIds) {
      for (final w in weights) {
        final id = _uuid.v4();
        await _db
            .into(_db.diveWeights)
            .insert(_weightCompanion(id, diveId, w, now));
        await _syncRepository.markRecordPending(
          entityType: 'diveWeights',
          recordId: id,
          localUpdatedAt: now,
        );
      }
    }
    _tickDives();
  }

  /// Replace each dive's weight list with [weights]. No notify/txn.
  Future<void> bulkReplaceWeights(
    List<String> diveIds,
    List<domain.DiveWeight> weights,
  ) async {
    if (diveIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final diveId in diveIds) {
      final existing = await (_db.select(
        _db.diveWeights,
      )..where((t) => t.diveId.equals(diveId))).get();
      await (_db.delete(
        _db.diveWeights,
      )..where((t) => t.diveId.equals(diveId))).go();
      for (final row in existing) {
        await _syncRepository.logDeletion(
          entityType: 'diveWeights',
          recordId: row.id,
        );
      }
      for (final w in weights) {
        final id = _uuid.v4();
        await _db
            .into(_db.diveWeights)
            .insert(_weightCompanion(id, diveId, w, now));
        await _syncRepository.markRecordPending(
          entityType: 'diveWeights',
          recordId: id,
          localUpdatedAt: now,
        );
      }
    }
    _tickDives();
  }

  /// Bulk update trip for multiple dives
  Future<void> bulkUpdateTrip(List<String> diveIds, String? tripId) =>
      ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.bulkEdit,
        body: () => _bulkUpdateTripInner(diveIds, tripId),
      );

  Future<void> _bulkUpdateTripInner(
    List<String> diveIds,
    String? tripId,
  ) async {
    if (diveIds.isEmpty) return;

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      // One transaction: the dives move and their stale slot links go
      // together, or nothing changes.
      await _db.transaction(() async {
        await (_db.update(_db.dives)..where((t) => t.id.isIn(diveIds))).write(
          DivesCompanion(tripId: Value(tripId), updatedAt: Value(now)),
        );
        for (final diveId in diveIds) {
          await _syncRepository.markRecordPending(
            entityType: 'dives',
            recordId: diveId,
            localUpdatedAt: now,
          );
          // A tank link into another trip's slot means nothing once the dive
          // has moved; the single-dive paths drop it the same way.
          await clearForeignTripCylinderLinks(
            _db,
            _syncRepository,
            diveId,
            tripId: tripId,
            now: now,
          );
        }
        if (tripId != null) {
          await stretchTripsToCoverDives(
            _db,
            _syncRepository,
            diveIds,
            now: now,
          );
        }
      });
      SyncEventBus.notifyLocalChange();
      _log.info('Bulk updated trip for ${diveIds.length} dives');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to bulk update trip',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Bulk add tags to multiple dives
  /// [notify] false leaves the sync notification to the caller (a rules
  /// run notifies once; its rolled-back preview must not notify at all).
  Future<void> bulkAddTags(
    List<String> diveIds,
    List<String> tagIds, {
    bool notify = true,
  }) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.bulkEdit,
    body: () => _bulkAddTagsInner(diveIds, tagIds, notify: notify),
  );

  Future<void> _bulkAddTagsInner(
    List<String> diveIds,
    List<String> tagIds, {
    bool notify = true,
  }) async {
    if (diveIds.isEmpty || tagIds.isEmpty) return;

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      // Pairs these dives already carry. `dive_tags` is uniquely indexed on
      // (dive_id, tag_id) since v149, and the fresh uuid per row means an
      // upsert would never have matched the existing row anyway -- it just
      // added a second one (#1032).
      final existing =
          (await (_db.select(
                _db.diveTags,
              )..where((t) => t.diveId.isIn(diveIds))).get())
              .map((r) => '${r.diveId}|${r.tagId}')
              .toSet();
      // Hoisted: the selection is the same for every dive, and a bulk edit
      // multiplies this by the number of dives (PR #1033 review).
      final uniqueTagIds = tagIds.toSet();
      for (final diveId in diveIds) {
        for (final tagId in uniqueTagIds) {
          if (!existing.add('$diveId|$tagId')) continue;
          final diveTagId = _uuid.v4();
          await _db
              .into(_db.diveTags)
              .insert(
                DiveTagsCompanion(
                  id: Value(diveTagId),
                  diveId: Value(diveId),
                  tagId: Value(tagId),
                  createdAt: Value(now),
                ),
              );
          await _syncRepository.markRecordPending(
            entityType: 'diveTags',
            recordId: diveTagId,
            localUpdatedAt: now,
          );
        }
      }
      // The links travel on their own clocks; the dives are not restamped
      // (issue #4651).
      _tickDives();
      if (notify) SyncEventBus.notifyLocalChange();
      _log.info('Bulk added ${tagIds.length} tags to ${diveIds.length} dives');
    } catch (e, stackTrace) {
      _log.error('Failed to bulk add tags', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// Bulk remove tags from multiple dives
  /// [notify] as for [bulkAddTags].
  Future<void> bulkRemoveTags(
    List<String> diveIds,
    List<String> tagIds, {
    bool notify = true,
  }) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.bulkEdit,
    body: () => _bulkRemoveTagsInner(diveIds, tagIds, notify: notify),
  );

  Future<void> _bulkRemoveTagsInner(
    List<String> diveIds,
    List<String> tagIds, {
    bool notify = true,
  }) async {
    if (diveIds.isEmpty || tagIds.isEmpty) return;

    try {
      final existing = await (_db.select(
        _db.diveTags,
      )..where((t) => t.diveId.isIn(diveIds) & t.tagId.isIn(tagIds))).get();
      await (_db.delete(
        _db.diveTags,
      )..where((t) => t.diveId.isIn(diveIds) & t.tagId.isIn(tagIds))).go();
      for (final row in existing) {
        await _syncRepository.logDeletion(
          entityType: 'diveTags',
          recordId: row.id,
        );
      }
      // The tombstones travel on their own; the dives are not restamped
      // (issue #4651).
      _tickDives();
      if (notify) SyncEventBus.notifyLocalChange();
      _log.info(
        'Bulk removed ${tagIds.length} tags from ${diveIds.length} dives',
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to bulk remove tags',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Dive Data Sources (multi-source reading snapshots)
  // ============================================================================

  /// Get all data source snapshots for a dive.
  Future<List<DiveDataSource>> getDataSources(String diveId) async {
    try {
      final rows = _canonicalDataSourceRows(
        await _sourceRowsInShownOrder(diveId),
      );
      final computerNames = await _friendlyNamesFor(rows);
      return rows
          .map((row) => _mapRowToDataSource(row, computerNames))
          .toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get computer readings for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Every `dive_data_sources` row for [diveIds], for UDDF export.
  ///
  /// Deliberately NOT built on [getDataSources]: that one runs rows through
  /// `_canonicalDataSourceRows`, which collapses rows sharing a merge slot
  /// into one display source. Each collapsed row is the sole surviving copy
  /// of its half's `rawData`, so exporting through it would silently drop
  /// half of a combined dive's bytes.
  ///
  /// Rows with no `rawData` are included too. The provenance record has to
  /// cover them, or a dive with one plain source beside one carrying bytes
  /// would restore with fewer sources than it had.
  ///
  /// On a dive with two or more rows this also reads the depth series each
  /// row carries as [DiveSourceExport.profileSeries] (issue #3965), undecoded.
  ///
  /// This MUST stay a Drift typed select. Issue #227 puts a `TypeConverter`
  /// on `raw_data`; typed selects run converters and `customSelect` does not,
  /// so a raw SQL version would return `SRD1` framed zlib and the export
  /// would write compressed bytes into `<dcdump>` with nothing to catch it.
  /// `sources_for_export_test.dart` pins this with a byte-identity check.
  ///
  /// The ordering is part of the contract: it defines the ordinals that pair
  /// a `<source>` entry with its `<divecomputerdump>`.
  ///
  /// With [includeRawData] false the rows come back without their bytes, and
  /// the `raw_data` column is never read, so an export with the raw data box
  /// unticked does not load every dump only to drop it (issue #4180). That
  /// query is a typed `selectOnly`, and the table's own `map` builds each
  /// row, so the converter rule above still holds for every other column.
  Future<List<DiveSourceExport>> getSourcesForExport(
    List<String> diveIds, {
    bool includeRawData = true,
  }) async {
    if (diveIds.isEmpty) return const [];
    try {
      // Chunked because this binds one SQL variable per id and the full
      // logbook export always passes every dive in the library, which is the
      // case seriesIdChunks exists for.
      //
      // Chunking splits the dive ids, so every row of a given dive lands in
      // exactly one chunk and its rows stay contiguous and correctly ordered.
      // Only the order BETWEEN dives follows chunk order rather than dive id,
      // which nothing depends on: the ordinals below are per dive, and
      // consumers group by diveId.
      //
      // Deduplicated first. A single `IN` clause ignores a repeated id, but
      // once the list is chunked the same id in two chunks fetches its rows
      // twice, and the ordinals below would then count the duplicates,
      // exporting a dive's sources more than once. LinkedHashSet keeps the
      // caller's order.
      final uniqueIds = diveIds.toSet().toList(growable: false);

      final table = _db.diveDataSources;
      final order = [
        OrderingTerm.asc(table.diveId),
        OrderingTerm.desc(table.isPrimary),
        OrderingTerm.asc(table.createdAt),
        OrderingTerm.asc(table.id),
      ];
      final rows = <DiveDataSourcesData>[];
      for (final chunk in seriesIdChunks(uniqueIds)) {
        if (includeRawData) {
          final query = _db.select(table)
            ..where((t) => t.diveId.isIn(chunk))
            ..orderBy([for (final term in order) (_) => term]);
          rows.addAll(await query.get());
          continue;
        }
        final query = _db.selectOnly(table)
          ..addColumns([
            for (final column in table.$columns)
              if (column != table.rawData) column,
          ])
          ..where(table.diveId.isIn(chunk))
          ..orderBy(order);
        for (final result in await query.get()) {
          rows.add(
            table.map(result.rawData.data, tablePrefix: table.actualTableName),
          );
        }
      }

      final seriesByRow = await _liveSeriesOfMultiSourceDives(rows);
      final ordinalByDive = <String, int>{};
      return rows
          .map((row) {
            final ordinal = ordinalByDive.update(
              row.diveId,
              (value) => value + 1,
              ifAbsent: () => 0,
            );
            return DiveSourceExport(
              id: row.id,
              diveId: row.diveId,
              ordinal: ordinal,
              isPrimary: row.isPrimary,
              importedAt: row.importedAt,
              createdAt: row.createdAt,
              rawData: row.rawData,
              rawFingerprint: row.rawFingerprint,
              computerId: row.computerId,
              computerModel: row.computerModel,
              computerSerial: row.computerSerial,
              sourceFormat: row.sourceFormat,
              sourceFileName: row.sourceFileName,
              sourceFileFormat: row.sourceFileFormat,
              sourceUuid: row.sourceUuid,
              descriptorVendor: row.descriptorVendor,
              descriptorProduct: row.descriptorProduct,
              descriptorModel: row.descriptorModel,
              libdivecomputerVersion: row.libdivecomputerVersion,
              mergeSourceSlot: row.mergeSourceSlot,
              timeOffsetSeconds: row.timeOffsetSeconds,
              maxDepth: row.maxDepth,
              avgDepth: row.avgDepth,
              duration: row.duration,
              waterTemp: row.waterTemp,
              entryLatitude: row.entryLatitude,
              entryLongitude: row.entryLongitude,
              exitLatitude: row.exitLatitude,
              exitLongitude: row.exitLongitude,
              // See _mapRowToDataSource.
              entryTime: row.entryTime?.toUtc(),
              exitTime: row.exitTime?.toUtc(),
              maxAscentRate: row.maxAscentRate,
              maxDescentRate: row.maxDescentRate,
              surfaceInterval: row.surfaceInterval,
              cns: row.cns,
              otu: row.otu,
              decoAlgorithm: row.decoAlgorithm,
              gradientFactorLow: row.gradientFactorLow,
              gradientFactorHigh: row.gradientFactorHigh,
              lastParsedAt: row.lastParsedAt,
              profileSeries: seriesByRow[row.id] ?? const [],
            );
          })
          .toList(growable: false);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to load data sources for export',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The live depth series of every dive in [rows] that has two or more
  /// source rows, keyed by the row that owns each (issue #3965). [rows] are
  /// in shown order within a dive, as [getSourcesForExport] selects them.
  ///
  /// A lone row is skipped: it owns the whole of `Dive.profile`, so reading
  /// its samples a second time would buy nothing.
  ///
  /// No blob is decoded. The choice needs only each row's columns, so this
  /// costs a backup no time on the UI isolate, and a blob this build cannot
  /// read still travels: a newer build can restore it, and this one falls
  /// back to the dive's merged samples.
  Future<Map<String, List<SourceSeriesExport>>> _liveSeriesOfMultiSourceDives(
    List<DiveDataSourcesData> rows,
  ) async {
    final rowsByDive = <String, List<DiveDataSourcesData>>{};
    for (final row in rows) {
      (rowsByDive[row.diveId] ??= []).add(row);
    }
    final diveIds = [
      for (final entry in rowsByDive.entries)
        if (entry.value.length >= 2) entry.key,
    ];
    final byRow = <String, List<SourceSeriesExport>>{};
    for (final chunk in seriesIdChunks(diveIds)) {
      final seriesRowsByDive = <String, List<DiveProfileSeriesRow>>{};
      for (final row in await _profileSeries.getRowsForDives(chunk)) {
        (seriesRowsByDive[row.diveId] ??= []).add(row);
      }
      for (final MapEntry(key: diveId, value: seriesRows)
          in seriesRowsByDive.entries) {
        final diveRows = rowsByDive[diveId]!;
        final shown = _shownSourcesOf(diveRows);
        final live = liveSeriesBySourceRow(
          series: seriesRows.map(undecodedProfileSeriesRow).toList(),
          shownSources: shown.shownSources,
          shownIdByRow: shown.shownIdByRow,
        );
        final blobById = {for (final row in seriesRows) row.id: row.samples};
        for (final MapEntry(key: rowId, value: series) in live.entries) {
          byRow[rowId] = [
            for (final s in series)
              SourceSeriesExport(
                blob: blobById[s.id]!,
                isPrimary: s.isPrimary,
                sourceId: s.sourceId,
                computerId: s.computerId,
                isEdit: s.isEdit == true,
              ),
          ];
        }
      }
    }
    return byRow;
  }

  /// Get every non-empty `source_uuid` and hex-encoded `raw_fingerprint`
  /// across ALL of a dive's `dive_data_sources` rows (not just the primary),
  /// as a `{ diveId -> { key, key, ... } }` map.
  ///
  /// Used by the import duplicate checker to detect exact re-downloads from
  /// ANY of a dive's consolidated sources — a re-download from a secondary
  /// (already-consolidated) computer must resolve as an exact duplicate of
  /// the target dive, not just re-downloads from the primary computer.
  ///
  /// Fingerprints are hex-encoded the same way SQLite's `hex()` function
  /// encodes them (uppercase, no separators) so callers can hex-encode a
  /// downloaded dive's raw fingerprint bytes the same way before comparing.
  /// Since fingerprint hex strings never contain a `-` and source UUIDs
  /// always do, the two kinds of key never collide within the set.
  ///
  /// When [diverId] is provided, the result is restricted to that diver's
  /// dives — callers that have already scoped `existingDives` to a single
  /// diver should pass it here so the key map shares the same scope.
  // stats-scope-exempt: import dedupe fingerprints, must see every dive or it re-imports
  Future<Map<String, Set<String>>> getSourceKeysByDiveId({
    String? diverId,
  }) async {
    try {
      final sql = StringBuffer(
        'SELECT s.dive_id, s.source_uuid, hex(s.raw_fingerprint) as fp ',
      )..write('FROM dive_data_sources s ');
      final variables = <Variable<Object>>[];
      if (diverId != null) {
        sql.write('INNER JOIN dives d ON d.id = s.dive_id ');
      }
      sql.write(
        'WHERE (s.source_uuid IS NOT NULL OR s.raw_fingerprint IS NOT NULL) ',
      );
      if (diverId != null) {
        sql.write('AND d.diver_id = ? ');
        variables.add(Variable<Object>(diverId));
      }
      // Deterministic row order: primary source first, then most recent.
      // getSourceKeysByDiveId itself unions ALL keys regardless of order,
      // but getSourceUuidByDiveId's reduction below relies on insertion
      // order into the per-dive LinkedHashSet to deterministically prefer
      // the primary source's UUID (falling back to the most recent
      // secondary) instead of an arbitrary one.
      sql.write('ORDER BY s.is_primary DESC, s.created_at DESC');

      final rows = await _db
          .customSelect(sql.toString(), variables: variables)
          .get();
      final result = <String, Set<String>>{};
      for (final row in rows) {
        final diveId = row.read<String>('dive_id');
        final uuid = row.read<String?>('source_uuid');
        final fingerprint = row.read<String?>('fp');
        final keys = result.putIfAbsent(diveId, () => <String>{});
        if (uuid != null && uuid.isNotEmpty) keys.add(uuid);
        if (fingerprint != null && fingerprint.isNotEmpty) {
          keys.add(fingerprint);
        }
      }
      return result;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to load source keys for dives',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// A source-uuid-shaped key always contains a hyphen; a hex-encoded
  /// fingerprint from SQLite's `hex()` never does. Used to filter
  /// [getSourceKeysByDiveId]'s combined set back down to UUIDs only.
  static bool _looksLikeSourceUuid(String key) => key.contains('-');

  /// Get `source_uuid` for every dive that has a non-null one, as a
  /// `{ diveId -> sourceUuid }` map.
  ///
  /// Used by the import duplicate checker to short-circuit content fuzzy
  /// matching for dives that already have a known source UUID. Thin wrapper
  /// over [getSourceKeysByDiveId] so the two queries cannot drift apart:
  /// when a dive has multiple data sources (multi-computer), the primary
  /// row's UUID wins; otherwise the most recently created row's UUID is
  /// used. This is deterministic (not "any" UUID) because
  /// [getSourceKeysByDiveId]'s underlying query orders rows by
  /// `is_primary DESC, created_at DESC` and per-dive keys are collected into
  /// a `LinkedHashSet`, which preserves that insertion order -- the first
  /// UUID-shaped key encountered below is always the primary's (or, absent
  /// a primary UUID, the most recent secondary's). Dives with no
  /// source_uuid on any row are absent from the map.
  ///
  /// When [diverId] is provided, the result is restricted to that diver's
  /// dives — callers that have already scoped `existingDives` to a single
  /// diver should pass it here so the UUID map shares the same scope.
  Future<Map<String, String>> getSourceUuidByDiveId({String? diverId}) async {
    final keysByDiveId = await getSourceKeysByDiveId(diverId: diverId);
    final result = <String, String>{};
    for (final entry in keysByDiveId.entries) {
      for (final key in entry.value) {
        if (_looksLikeSourceUuid(key)) {
          result[entry.key] = key;
          break;
        }
      }
    }
    return result;
  }

  /// What duplicate matching reads of every dive [getAllDives] returns, in
  /// the same order, so that matching does not hydrate the whole logbook
  /// (issue #3855). Order matters: a tie on score goes to the first dive met.
  ///
  /// When [diverId] is provided, only that diver's dives are returned.
  // stats-scope-exempt: import dedupe, must see every dive or it re-imports
  Future<List<DiveMatchRecord>> getDiveMatchRecords({String? diverId}) async {
    try {
      return await PerfTimer.measure('getDiveMatchRecords', () async {
        final dives = _db.dives;
        final sites = _db.diveSites;
        final query = _db.selectOnly(dives)
          ..addColumns([
            dives.id,
            dives.diveDateTime,
            dives.maxDepth,
            dives.runtime,
            dives.entryTime,
            dives.exitTime,
            dives.bottomTime,
            sites.name,
          ])
          ..orderBy([
            OrderingTerm.desc(coalesce([dives.entryTime, dives.diveDateTime])),
            OrderingTerm.desc(dives.diveNumber),
          ]);
        query.join([leftOuterJoin(sites, sites.id.equalsExp(dives.siteId))]);
        if (diverId != null) query.where(dives.diverId.equals(diverId));

        final rows = await query.get();
        return [
          for (final row in rows)
            DiveMatchRecord(
              id: row.read(dives.id)!,
              dateTime: wallClockUtcFromMillis(row.read(dives.diveDateTime)!),
              maxDepth: row.read(dives.maxDepth),
              runtime: _durationFromSeconds(row.read(dives.runtime)),
              entryTime: _wallClockOrNull(row.read(dives.entryTime)),
              exitTime: _wallClockOrNull(row.read(dives.exitTime)),
              bottomTime: _durationFromSeconds(row.read(dives.bottomTime)),
              siteName: row.read(sites.name),
            ),
        ];
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to load dive match records',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  static Duration? _durationFromSeconds(int? seconds) =>
      seconds == null ? null : Duration(seconds: seconds);

  static DateTime? _wallClockOrNull(int? millis) =>
      millis == null ? null : wallClockUtcFromMillis(millis);

  /// One-column lookup of a dive's `computer_id`.
  ///
  /// Used by the import wizard's duplicate matcher to populate
  /// `DiveMatchResult.matchedComputerId`, since the domain [Dive] entity does
  /// not carry `computerId`.
  Future<String?> getComputerIdForDive(String diveId) async {
    try {
      final row =
          await (_db.selectOnly(_db.dives)
                ..addColumns([_db.dives.computerId])
                ..where(_db.dives.id.equals(diveId)))
              .getSingleOrNull();
      return row?.read(_db.dives.computerId);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to load computer id for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Return true if a dive has readings from 2 or more sources.
  ///
  /// Counts distinct canonical strands rather than raw rows, per
  /// [dataSourceStrandKeysById]: computer_id when there is one, else
  /// merge_source_slot for a row a sequential Combine carried here, else the
  /// row's own id unless another such row is the same recording. The two
  /// rows a Combine leaves behind therefore count as one, whether or not the
  /// segments came from a computer download (issue #1451), and so do two
  /// imports of one download with no computer to tie them (issue #3654).
  /// Counted in Dart, not SQL, because that last rule compares rows.
  ///
  /// Deliberately the collapse rule alone, without the disjoint-span test the
  /// profile surfaces add on top of it (`usesPerSourceRendering`). That test
  /// exists because drawing one source on a 2D chart HIDES the others, which
  /// is wrong for consecutive halves. This count's only caller is the 3D
  /// page's dive/computers switcher, whose computers scene overlays every
  /// strand at once, so nothing is hidden and two strands still have
  /// something to compare -- two computers that each recorded half a dive
  /// included.
  Future<bool> hasMultipleDataSources(String diveId) async {
    try {
      // Only the columns the strand rule reads, so the raw dive bytes each
      // row carries are not loaded just to be counted.
      final t = _db.diveDataSources;
      final query = _db.selectOnly(t)
        ..addColumns([
          t.id,
          t.isPrimary,
          t.createdAt,
          t.importedAt,
          t.sourceFileName,
          t.computerId,
          t.mergeSourceSlot,
          t.computerModel,
          t.computerSerial,
          t.entryTime,
          t.duration,
          t.maxDepth,
        ])
        ..where(t.diveId.equals(diveId))
        ..orderBy([
          OrderingTerm.desc(t.isPrimary),
          OrderingTerm.asc(t.createdAt),
          OrderingTerm.asc(t.id),
        ]);
      final rows = [
        for (final r in await query.get())
          DiveDataSourcesData(
            id: r.read(t.id)!,
            diveId: diveId,
            isPrimary: r.read(t.isPrimary)!,
            importedAt: r.read(t.importedAt)!,
            createdAt: r.read(t.createdAt)!,
            sourceFileName: r.read(t.sourceFileName),
            computerId: r.read(t.computerId),
            mergeSourceSlot: r.read(t.mergeSourceSlot),
            computerModel: r.read(t.computerModel),
            computerSerial: r.read(t.computerSerial),
            entryTime: r.read(t.entryTime),
            duration: r.read(t.duration),
            maxDepth: r.read(t.maxDepth),
          ),
      ];
      return dataSourceStrandKeysById(rows).values.toSet().length >= 2;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to count data source strands for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Apply a partial [DivesCompanion] update to a dive row.
  ///
  /// Used by the UDDF importer to persist fields that do not flow through
  /// the [domain.Dive] entity (e.g. MacDive boat/operator/weather metadata).
  /// Only columns set on [patch] are written; others are left untouched.
  /// Marks the row pending for sync.
  Future<void> applyImportedMetadata(
    String diveId,
    DivesCompanion patch,
  ) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
        patch.copyWith(updatedAt: Value(now)),
      );
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to apply imported metadata to dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Records [diveId]'s cylinders as accounted for against [sourceId], the
  /// source an import just wrote them all from (issue #5520).
  Future<void> recordCylindersAccounted(String diveId, String sourceId) =>
      recordSourceAccounted(
        _db,
        _syncRepository,
        diveId: diveId,
        sourceId: sourceId,
        now: DateTime.now().millisecondsSinceEpoch,
      );

  /// Insert a new computer reading snapshot.
  Future<void> saveComputerReading(DiveDataSourcesCompanion reading) async {
    try {
      await _db.into(_db.diveDataSources).insert(reading);
      await _adoptUnattributedProfiles(reading);
      await _attributeTanksTo(reading);
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to save computer reading',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Insert several `dive_data_sources` rows as one unit.
  ///
  /// Deliberately NOT a loop over [saveComputerReading]. That one adopts a
  /// dive's unattributed profile rows for the row it just inserted, and only
  /// when that row is the dive's sole source; the guard exists because with a
  /// second source present the rows could belong to either. Inserting one at a
  /// time would let the first row adopt everything before the second row
  /// exists, so a restored two-computer dive would attribute the whole profile
  /// to whichever source happened to go in first.
  ///
  /// Inserting the whole batch first and evaluating the rule once afterwards
  /// is what keeps that guard meaning what it says.
  Future<void> saveComputerReadings(
    List<DiveDataSourcesCompanion> readings,
  ) async {
    if (readings.isEmpty) return;
    try {
      await _db.transaction(() async {
        for (final reading in readings) {
          await _db.into(_db.diveDataSources).insert(reading);
        }
      });
      // Every row now exists, so the sole-source test below sees the batch's
      // real outcome rather than a half-written dive.
      for (final reading in readings) {
        await _adoptUnattributedProfiles(reading);
      }
      for (final diveId in {
        for (final r in readings)
          if (r.diveId.present) r.diveId.value,
      }) {
        await attributeTankSources(
          _db,
          _syncRepository,
          diveId,
          now: DateTime.now().millisecondsSinceEpoch,
        );
      }
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to save computer readings',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Writes the data source and computer a backup recorded for each tank in
  /// [byTank] (issues #2492, #2716), once the restored source rows exist.
  /// See [restoreTankLinks].
  Future<void> restoreTankAttribution(
    Map<String, ({String? sourceId, String? computerId})> byTank,
  ) async {
    if (byTank.isEmpty) return;
    try {
      await restoreTankLinks(
        _db,
        _syncRepository,
        byTank,
        now: DateTime.now().millisecondsSinceEpoch,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to restore tank attribution',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Writes a backup's depth series for [diveId] once its restored source rows
  /// exist (issue #3965), in place of the dive's merged samples. Each keeps
  /// the source, computer and primary flag it was exported with.
  ///
  /// One transaction, so a dive never ends up with half of its recordings.
  Future<void> restoreSourceProfiles(
    String diveId,
    List<
      ({
        String? sourceId,
        String? computerId,
        bool isPrimary,
        List<ProfileSample> samples,
      })
    >
    series,
  ) async {
    await restoreProfileSeries(diveId, [
      for (final s in series)
        (
          sourceId: s.sourceId,
          computerId: s.computerId,
          isPrimary: s.isPrimary,
          isEdit: null,
          samples: s.samples,
        ),
    ]);
  }

  /// [restoreSourceProfiles] with each series' edit mark, as the backup
  /// recorded it: a dive whose live profile was the diver's edit comes back
  /// with that edit marked, so a re-parse keeps it rather than replacing it
  /// as the computer's recording. A null mark leaves the series' kind to its
  /// shape, as for a series written before the mark existed (issue #4386).
  Future<void> restoreProfileSeries(
    String diveId,
    List<
      ({
        String? sourceId,
        String? computerId,
        bool isPrimary,
        bool? isEdit,
        List<ProfileSample> samples,
      })
    >
    series,
  ) async {
    if (series.isEmpty) return;
    try {
      await _db.transaction(() async {
        for (final s in series) {
          await _profileSeries.insertSeries(
            diveId: diveId,
            computerId: s.computerId,
            sourceId: s.sourceId,
            isPrimary: s.isPrimary,
            isEdit: s.isEdit,
            samples: s.samples,
          );
        }
      });
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to restore source profiles for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Insert a further computer's recording of a dive whose primary source
  /// already exists: the non-primary [reading], its [profile] as a series
  /// owned by that row, its [tankPressures] (keyed by tank id) and its
  /// [events] (issue #2672).
  ///
  /// All of it in one transaction. A source left without its pressures would
  /// read as present to the next resync, which would then never retry them.
  ///
  /// Unlike [saveComputerReading] this adopts nothing. The dive's
  /// unattributed series belong to its primary source; these samples arrive
  /// already attributed to [reading]. [profile] and [events] must be on the
  /// dive's timeline, and [events] carry the computer that logged them.
  Future<void> saveAdditionalComputerReading({
    required DiveDataSourcesCompanion reading,
    required List<domain.DiveProfilePoint> profile,
    Map<String, List<({int timestamp, double pressure})>> tankPressures =
        const {},
    List<ProfileEvent> events = const [],
  }) async {
    final computerId = reading.computerId.present
        ? reading.computerId.value
        : null;
    try {
      await _db.transaction(() async {
        await _db
            .into(_db.diveDataSources)
            .insert(reading.copyWith(isPrimary: const Value(false)));
        // Incremental export sends a source row only for a dive modified
        // since the last sync or as a pending record of its own. The dive may
        // already have gone out, so the row has to be pending itself.
        await _syncRepository.markRecordPending(
          entityType: 'diveDataSources',
          recordId: reading.id.value,
          localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
        );
        if (profile.isNotEmpty) {
          await _profileSeries.insertSeries(
            diveId: reading.diveId.value,
            computerId: computerId,
            sourceId: reading.id.value,
            isPrimary: false,
            isEdit: false,
            samples: [
              for (final point in profile) profileSampleFromPoint(point),
            ],
          );
        }
        for (final entry in tankPressures.entries) {
          if (entry.value.isEmpty) continue;
          await _tankSeries.insertSeries(
            diveId: reading.diveId.value,
            tankId: entry.key,
            computerId: computerId,
            sourceId: reading.id.value,
            samples: [
              for (final point in entry.value)
                TankPressureSample(
                  timestamp: point.timestamp,
                  pressure: point.pressure,
                ),
            ],
          );
        }
        await insertProfileEvents(events);
      });
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to save additional computer reading',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Claim a dive's unattributed profile rows for a just-inserted source.
  ///
  /// The file-import pipeline writes samples before it writes the source row
  /// describing them (createDive runs first, saveComputerReading second), so
  /// those rows would carry no sourceId and depend on the pre-v154 computerId
  /// convention forever. Adopting them the moment their owner first exists
  /// closes that gap for newly imported dives (issue #1149).
  ///
  /// Only when this is the dive's sole source row. With a second source
  /// present the unattributed rows could belong to either, and a guess would
  /// be worse than leaving the documented fallback to handle them.
  Future<void> _adoptUnattributedProfiles(
    DiveDataSourcesCompanion reading,
  ) async {
    if (!reading.id.present || !reading.diveId.present) return;
    final diveId = reading.diveId.value;

    final sources =
        await (_db.select(_db.diveDataSources)
              ..where((t) => t.diveId.equals(diveId))
              ..limit(2))
            .get();
    if (sources.length != 1) return;

    await _profileSeries.adoptUnattributed(diveId, reading.id.value);
  }

  /// Attribute the dive's unattributed tanks once [reading] exists (v251,
  /// issue #2716): an import writes its tanks before its source row, like
  /// its profile series. [attributeTankSources] only stamps a tank whose
  /// source is unambiguous, so a second source on the dive claims only the
  /// tanks of its own computer.
  Future<void> _attributeTanksTo(DiveDataSourcesCompanion reading) async {
    if (!reading.diveId.present) return;
    await attributeTankSources(
      _db,
      _syncRepository,
      reading.diveId.value,
      now: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Delete a computer reading snapshot by its ID.
  Future<void> deleteComputerReading(String id) async {
    try {
      // Clear the series first: dive_profile_series.source_id is ON DELETE
      // SET NULL, so the delete below would strip their attribution through
      // the cascade without a fresh updated_at, an hlc restamp or a pending
      // mark, and this device would resolve their owner differently from
      // every peer forever (see ProfileSeriesRepository.clearSource). The
      // computer_id twin of this is DiveComputerRepository.deleteComputer.
      // One transaction, so a failure between them cannot publish series
      // that gave up an attribution the source row still claims.
      await _db.transaction(() async {
        await _profileSeries.clearSource(id);
        // The tanks' twin of that (v251, issue #2716).
        await clearTankSourceLinks(
          _db,
          _syncRepository,
          (t) => t.sourceId.equals(id),
          now: DateTime.now().millisecondsSinceEpoch,
        );
        await (_db.delete(
          _db.diveDataSources,
        )..where((t) => t.id.equals(id))).go();
      });
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete computer reading: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Create a primary [DiveDataSource] by back-filling metadata from the
  /// existing [Dives] row.  No-ops if a primary reading already exists.
  Future<void> backfillPrimaryDataSource(String diveId) async {
    try {
      // Skip if a primary reading already exists.
      final existing =
          await (_db.select(_db.diveDataSources)
                ..where((t) => t.diveId.equals(diveId))
                ..where((t) => t.isPrimary.equals(true))
                ..limit(1))
              .getSingleOrNull();
      if (existing != null) return;

      // Load the raw DB row so we can access columns not exposed on the
      // domain Dive entity (e.g. computerId, surfaceIntervalSeconds, cnsEnd).
      final diveRow = await (_db.select(
        _db.dives,
      )..where((t) => t.id.equals(diveId))).getSingleOrNull();
      if (diveRow == null) return;

      final now = DateTime.now();
      final id = _uuid.v4();

      await saveComputerReading(
        DiveDataSourcesCompanion(
          id: Value(id),
          diveId: Value(diveId),
          computerId: Value(diveRow.computerId),
          isPrimary: const Value(true),
          computerModel: Value(diveRow.diveComputerModel),
          computerSerial: Value(diveRow.diveComputerSerial),
          maxDepth: Value(diveRow.maxDepth),
          avgDepth: Value(diveRow.avgDepth),
          // The runtime, never the derived bottom time (issue #2421).
          duration: Value(diveRow.runtime),
          waterTemp: Value(diveRow.waterTemp),
          entryTime: Value(
            diveRow.entryTime != null
                ? DateTime.fromMillisecondsSinceEpoch(
                    diveRow.entryTime!,
                    isUtc: true,
                  )
                : null,
          ),
          exitTime: Value(
            diveRow.exitTime != null
                ? DateTime.fromMillisecondsSinceEpoch(
                    diveRow.exitTime!,
                    isUtc: true,
                  )
                : null,
          ),
          surfaceInterval: Value(diveRow.surfaceIntervalSeconds),
          cns: Value(diveRow.cnsEnd),
          otu: Value(diveRow.otu),
          decoAlgorithm: Value(diveRow.decoAlgorithm),
          gradientFactorLow: Value(diveRow.gradientFactorLow),
          gradientFactorHigh: Value(diveRow.gradientFactorHigh),
          importedAt: Value(now),
          createdAt: Value(now),
        ),
      );

      _log.info('Backfilled primary computer reading for dive: $diveId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to backfill primary computer reading for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Consolidation and merge operations
  // ============================================================================

  /// Swaps which computer is primary for a dive.
  ///
  /// Updates both [DiveDataSources] `isPrimary` flags and the parent [Dives]
  /// record. Also swaps `isPrimary` on the associated profile series.
  Future<void> setPrimaryDataSource({
    required String diveId,
    required String computerReadingId,
  }) => _switchPrimaryDataSource(diveId, computerReadingId, keepHandSet: false);

  /// [setPrimaryDataSource] for a switch of many dives at once, where nobody
  /// looks at each one (issue #6318): the values the diver set by hand (issue
  /// #4909) stay as they are. Returns whether the dive was switched, false
  /// when it no longer has the source.
  Future<bool> setPrimaryDataSourceKeepingHandSet({
    required String diveId,
    required String computerReadingId,
  }) => _switchPrimaryDataSource(diveId, computerReadingId, keepHandSet: true);

  Future<bool> _switchPrimaryDataSource(
    String diveId,
    String computerReadingId, {
    required bool keepHandSet,
  }) async {
    try {
      final switched = await _db.transaction(() async {
        // Load the reading that is being promoted, without its raw download
        // (issue #4253): the switch reads only its scalars.
        final sources = await _sourceRowsInShownOrder(diveId);
        final newPrimary = sources
            .where((row) => row.id == computerReadingId)
            .firstOrNull;

        if (newPrimary == null) return false;

        final now = DateTime.now().millisecondsSinceEpoch;
        final series = await _profileSeries.getSeriesForDive(diveId);
        final keep = keepHandSet
            ? await _switchKeeperOf(diveId, sources, series)
            : null;
        // A combined dive has one row and one series per segment of the
        // computer, and shows all of them (issue #6318).
        final strand = dataSourceStrandOf(sources, newPrimary);
        await _makeDataSourcePrimary(
          diveId,
          newPrimary,
          now: now,
          sources: sources,
          series: series,
          recording: wholeRecording(strand, series: series),
          keep: keep,
        );

        // Swap isPrimary on the profile series.
        //
        // Resolve what to promote BEFORE demoting anything (issue #1149).
        // The old order (demote every series for the dive, then promote)
        // stranded the dive with zero primary series whenever the promote
        // matched nothing, which happened for every file-imported source
        // (null computerId on both the source row and its series) and for
        // any metadata-only source that owns no samples. The dive kept
        // rendering, because getDiveById and getMergedProfile do not filter
        // on the flag, while getDiveProfile, getAscentDescentRates and the
        // data-quality prefilters silently skipped it.
        final owners = [
          for (final row in strand)
            (sourceId: row.id, computerId: row.computerId),
        ];
        if (await _profileSeries.ownsAnyOf(diveId, owners)) {
          await _profileSeries.demoteAll(diveId, now: now);
          await _profileSeries.promoteWinnersOwnedByAny(
            diveId,
            owners,
            now: now,
          );
        }

        // The source row holds what its recording reports. An edit that is
        // live now describes the dive instead (issue #3931).
        final editDepths = await _profileSeries.liveEditDepthSummary(diveId);
        if (editDepths != null) {
          await _writeDepthSummary(diveId, editDepths, now: now, keep: keep);
        }
        return true;
      });
      if (switched) SyncEventBus.notifyLocalChange();
      return switched;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set primary computer $computerReadingId for dive $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Makes [newPrimary] the one primary data source of [diveId]: the source
  /// flags, the dive row's mirrored metadata, the sync marks for both, and
  /// the stored safety review, which graded the previous primary's samples.
  /// Leaves the profile series to the caller, which knows which of them go
  /// live. Run inside a transaction.
  ///
  /// [sources] is every source row of [diveId] in shown order, for a caller
  /// that has just read them; it is read here otherwise, as is [series],
  /// every profile series of the dive.
  ///
  /// [recording] is what every segment of [newPrimary]'s computer recorded,
  /// for a caller that makes all of them live; the dive takes [newPrimary]'s
  /// own figures otherwise.
  ///
  /// [keep] takes out of the write what the dive keeps ([_switchKeeperOf]).
  Future<void> _makeDataSourcePrimary(
    String diveId,
    DiveDataSourcesData newPrimary, {
    required int now,
    List<DiveDataSourcesData>? sources,
    List<ProfileSeries>? series,
    WholeRecording? recording,
    PrimarySwitchKeeper? keep,
  }) async {
    final combined = recording != null && recording.segmentCount > 1;
    final figures = recording?.source ?? newPrimary;
    sources ??= await _sourceRowsInShownOrder(diveId);
    final timing = dataSourceStrandTiming(sources, newPrimary);

    // Demote all readings for this dive to non-primary. Both writes
    // carry their own clock, beside the marks below (#2644).
    final primaryAt = await _syncRepository.issueRowClock();
    await (_db.update(
      _db.diveDataSources,
    )..where((t) => t.diveId.equals(diveId))).write(
      DiveDataSourcesCompanion(
        isPrimary: const Value(false),
        hlc: Value(primaryAt),
      ),
    );

    // Promote the selected reading.
    await (_db.update(
      _db.diveDataSources,
    )..where((t) => t.id.equals(newPrimary.id))).write(
      DiveDataSourcesCompanion(
        isPrimary: const Value(true),
        hlc: Value(primaryAt),
      ),
    );

    // The runtime follows the source like the entry and exit times do: left
    // alone, the previous source's figure outranks them in
    // Dive.effectiveRuntime (issue #3899). A source with no timing at all
    // clears it, which leaves the live profile to speak for the dive.
    final runtime = sourceRuntimeSeconds(
      durationSeconds: timing.durationSeconds,
      entryTimeMs: timing.entryMs,
      exitTimeMs: timing.exitMs,
    );

    // Bottom time is derived from the new primary's own profile, never
    // taken from its duration, which is the runtime it measured (issue
    // #2421). With no profile to derive from, the dive keeps its own.
    final allSeries = series ?? await _profileSeries.getSeriesForDive(diveId);
    final derivedBottomTime = combined
        ? recording.bottomTimeSeconds
        : sourceBottomTimeSeconds(
            allSeries,
            sourceId: newPrimary.id,
            computerId: newPrimary.computerId,
            runtimeSeconds: runtime,
          );

    // The summary follows the rules a promotion, split and uncombine share
    // (source_summary_carry.dart): a glitched temperature stays off the
    // dive, the deco settings and the CNS with its OTU each come as one
    // computer's set (#1798), an average the row lacks comes from its own
    // samples, and a value the row does not report stays the dive's. The
    // timeline is not re-zeroed, unlike a
    // promotion's: every strand stays on the dive and diveDateTime, the
    // zero they are measured from, is not moved.
    final diveRow = await (_db.select(
      _db.dives,
    )..where((t) => t.id.equals(diveId))).getSingle();
    final deco = carriedDecoSettings(figures, diveRow);
    final exposure = carriedExposure(figures, diveRow);

    // Update the dives record with the new primary's metadata.
    final companion = DivesCompanion(
      diveComputerModel: Value(newPrimary.computerModel),
      diveComputerSerial: Value(newPrimary.computerSerial),
      maxDepth: Value(figures.maxDepth ?? diveRow.maxDepth),
      avgDepth: Value(
        figures.avgDepth ??
            sourceAvgDepth(
              allSeries,
              sourceId: newPrimary.id,
              computerId: newPrimary.computerId,
            ) ??
            diveRow.avgDepth,
      ),
      bottomTime: derivedBottomTime != null
          ? Value(derivedBottomTime)
          : const Value.absent(),
      runtime: Value(runtime),
      waterTemp: Value(carriedWaterTemp(figures, diveRow)),
      entryTime: Value(timing.entryMs),
      exitTime: Value(timing.exitMs),
      surfaceIntervalSeconds: Value(
        figures.surfaceInterval ?? diveRow.surfaceIntervalSeconds,
      ),
      cnsEnd: exposure.cnsEnd,
      otu: exposure.otu,
      decoAlgorithm: deco.algorithm,
      gradientFactorLow: deco.gfLow,
      gradientFactorHigh: deco.gfHigh,
      decoConservatism: deco.conservatism,
      updatedAt: Value(now),
    );
    await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
      keep?.apply(companion) ?? companion,
    );
    // A value the switch replaced is no longer the one the diver set, so
    // its mark goes, as after a promotion (issue #4909). One it kept from
    // before marks existed gets its mark here.
    await carryHandSetMarks(_db, diveId, [keep?.marked ?? diveRow]);

    // Publish the change: nothing was marked here, so a primary chosen
    // on this device never reached another one (#2644). Every source of
    // the dive had its flag written, so each is marked, which also
    // restamps it; the dive row itself was edited above, so it is a
    // real dive edit and is marked too (#1769 forbids that only for a
    // child-only change).
    for (final source in sources) {
      await _syncRepository.markRecordPending(
        entityType: 'diveDataSources',
        recordId: source.id,
        localUpdatedAt: now,
      );
    }
    await _syncRepository.markRecordPending(
      entityType: 'dives',
      recordId: diveId,
      localUpdatedAt: now,
    );

    // The safety review grades the primary's own samples, so the stored
    // one graded the computer that was primary until now.
    await SafetyFindingsRepository.clearReviewForDive(
      _db,
      _syncRepository,
      diveId,
    );
  }

  /// The data sources of each of [diveIds], by dive, primary first and then
  /// oldest, as stored: rows [getDataSources] shows as one are not joined. A
  /// dive with no source is absent. For a bulk action, so a selection of any
  /// size takes a few statements.
  Future<Map<String, List<DiveDataSource>>> getDataSourcesForDives(
    List<String> diveIds,
  ) async {
    final byDive = await _sourceRowsInShownOrderForDives(diveIds);
    final names = await _friendlyNamesFor([
      for (final rows in byDive.values) ...rows,
    ]);
    return {
      for (final MapEntry(:key, :value) in byDive.entries)
        key: [for (final row in value) _mapRowToDataSource(row, names)],
    };
  }

  /// The computer each of [diveIds] shows although none of its sources is
  /// primary, as a Combine leaves it. A dive with a primary source is absent,
  /// and so is one whose halves came from different computers, or from none:
  /// it shows no one computer.
  Future<Map<String, String>> getShownComputersWithoutPrimary(
    List<String> diveIds,
  ) async {
    final rowsByDive = await _sourceRowsInShownOrderForDives(diveIds);
    final unmarked = {
      for (final MapEntry(:key, :value) in rowsByDive.entries)
        if (value.isNotEmpty && !value.any((row) => row.isPrimary)) key: value,
    };
    if (unmarked.isEmpty) return const {};
    final live = await _profileSeries.liveSourceIdsForDives(unmarked.keys);
    final out = <String, String>{};
    for (final MapEntry(key: diveId, value: rows) in unmarked.entries) {
      final computers = {
        for (final row in shownDataSourceRows(
          rows,
          liveSourceIds: live[diveId] ?? const {},
        ))
          row.computerId,
      };
      if (computers.length != 1) continue;
      final computerId = computers.single;
      if (computerId != null) out[diveId] = computerId;
    }
    return out;
  }

  /// Resolves a `{ computerId -> friendly name }` map for the given source
  /// rows by looking up each linked [DiveComputers] row's user-assigned
  /// `name`. Blank names are omitted so the display fallback (model, then
  /// serial/"Unknown") still applies. Rows with no `computerId` (manual
  /// entries, file imports, or a since-deleted computer) contribute nothing.
  Future<Map<String, String>> _friendlyNamesFor(
    List<DiveDataSourcesData> rows,
  ) async {
    final ids = {
      for (final row in rows)
        if (row.computerId != null) row.computerId!,
    };
    if (ids.isEmpty) return const {};
    final computers = await (_db.select(
      _db.diveComputers,
    )..where((c) => c.id.isIn(ids))).get();
    return {
      for (final computer in computers)
        if (computer.name.trim().isNotEmpty) computer.id: computer.name.trim(),
    };
  }

  /// Map a [DiveDataSourcesData] DB row to a [DiveDataSource] entity.
  ///
  /// [computerNames] carries the live `{ computerId -> friendly name }` lookup
  /// from [_friendlyNamesFor]; a source's `computerName` is filled from it when
  /// the row is linked to a registered computer.
  DiveDataSource _mapRowToDataSource(
    DiveDataSourcesData row, [
    Map<String, String> computerNames = const {},
  ]) {
    return DiveDataSource(
      id: row.id,
      diveId: row.diveId,
      computerId: row.computerId,
      isPrimary: row.isPrimary,
      computerModel: row.computerModel,
      computerName: row.computerId == null
          ? null
          : computerNames[row.computerId],
      computerSerial: row.computerSerial,
      sourceFormat: row.sourceFormat,
      sourceFileName: row.sourceFileName,
      sourceFileFormat: row.sourceFileFormat,
      importedFileId: row.importedFileId,
      maxDepth: row.maxDepth,
      avgDepth: row.avgDepth,
      duration: row.duration,
      waterTemp: row.waterTemp,
      entryLatitude: row.entryLatitude,
      entryLongitude: row.entryLongitude,
      exitLatitude: row.exitLatitude,
      exitLongitude: row.exitLongitude,
      // Written from a wall clock flagged UTC, as the dive's own times are, but
      // a Drift dateTime() column reads back flagged local. toUtc restores the
      // stored digits; passed on as is, they show shifted by the device's zone.
      entryTime: row.entryTime?.toUtc(),
      exitTime: row.exitTime?.toUtc(),
      maxAscentRate: row.maxAscentRate,
      maxDescentRate: row.maxDescentRate,
      surfaceInterval: row.surfaceInterval,
      cns: row.cns,
      otu: row.otu,
      decoAlgorithm: row.decoAlgorithm,
      gradientFactorLow: row.gradientFactorLow,
      gradientFactorHigh: row.gradientFactorHigh,
      importedAt: row.importedAt,
      createdAt: row.createdAt,
    );
  }

  /// Batch-loads equipment_attributes for the given equipment ids, grouped
  /// by equipment id (one query, list-safe).
  Future<Map<String, List<EquipmentAttribute>>> _equipmentAttributesFor(
    Iterable<String> equipmentIds,
  ) async {
    final ids = equipmentIds.toSet().toList();
    if (ids.isEmpty) return const {};
    // Order by sortOrder like the canonical equipment-repo loaders so custom
    // fields (and any ordered attributes) come back deterministically; without
    // it the UI/detail/export output can reshuffle between runs.
    final rows =
        await (_db.select(_db.equipmentAttributes)
              ..where((t) => t.equipmentId.isIn(ids))
              ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
            .get();
    final byEquipment = <String, List<EquipmentAttribute>>{};
    for (final row in rows) {
      byEquipment
          .putIfAbsent(row.equipmentId, () => [])
          .add(
            EquipmentAttribute(
              id: row.id,
              equipmentId: row.equipmentId,
              key: row.attrKey,
              isCustom: row.isCustom,
              valueText: row.valueText,
              valueNum: row.valueNum,
              valueUnit: row.valueUnit,
              sortOrder: row.sortOrder,
            ),
          );
    }
    return byEquipment;
  }
}

/// Statistics summary for dives
class DiveStatistics {
  final int totalDives;
  final int totalTimeSeconds;
  final double maxDepth;
  final double avgMaxDepth;
  final double? avgTemperature;
  final int totalSites;
  final DateTime? firstDiveDate;

  /// Dives dated in the current calendar year, so the lifetime per-year
  /// average is never the only per-year figure on screen (issue #2600).
  final int divesThisYear;
  final List<MonthlyDiveCount> divesByMonth;
  final List<DepthRangeStat> depthDistribution;
  final List<TopSiteStat> topSites;

  DiveStatistics({
    required this.totalDives,
    required this.totalTimeSeconds,
    required this.maxDepth,
    required this.avgMaxDepth,
    this.avgTemperature,
    required this.totalSites,
    this.firstDiveDate,
    this.divesThisYear = 0,
    this.divesByMonth = const [],
    this.depthDistribution = const [],
    this.topSites = const [],
  });

  Duration get totalTime => Duration(seconds: totalTimeSeconds);

  // Gregorian average days per month (365.25 / 12).
  static const double _daysPerMonth = 30.44;

  /// Lifetime tenure in months since the diver's first dive.
  /// Returns null if no dives, firstDiveDate is in the future, or tenure < 1 month.
  double? get monthsSinceFirstDive {
    final first = firstDiveDate;
    if (first == null) return null;
    // firstDiveDate is wall clock encoded as UTC, so "now" must be too, or
    // the tenure is off by the device's UTC offset.
    final now = asWallClockUtc(clock.now());
    if (first.isAfter(now)) return null;
    final months = now.difference(first).inDays / _daysPerMonth;
    return months < 1 ? null : months;
  }

  /// Lifetime average dives per month. Returns null when tenure is unavailable.
  double? get divesPerMonth {
    final months = monthsSinceFirstDive;
    return months == null ? null : totalDives / months;
  }

  /// Lifetime average dives per year. Returns null when tenure is unavailable.
  double? get divesPerYear {
    final months = monthsSinceFirstDive;
    return months == null ? null : totalDives / (months / 12);
  }
}

/// Monthly dive count for bar chart
class MonthlyDiveCount {
  final int year;
  final int month;
  final int count;

  MonthlyDiveCount({
    required this.year,
    required this.month,
    required this.count,
  });

  String get label {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return months[month - 1];
  }
}

/// Depth range statistics for distribution chart
class DepthRangeStat {
  final String label;
  final int minDepth;
  final int maxDepth;
  final int count;

  /// Whether this is the deepest, open-ended bucket (e.g. "130m+"), which
  /// has no real upper bound unlike every other bucket.
  final bool openEnded;

  /// Summed dive duration (seconds) across dives whose max depth landed in
  /// this bucket (issue #641), mirroring
  /// [DistributionSegment.totalDurationSeconds].
  final int totalDurationSeconds;

  DepthRangeStat({
    required this.label,
    required this.minDepth,
    required this.maxDepth,
    required this.count,
    this.openEnded = false,
    this.totalDurationSeconds = 0,
  });
}

/// Top dive site statistics
class TopSiteStat {
  final String siteId;
  final String siteName;
  final int diveCount;

  /// When the diver last dived the site, in the dives' stored wall-clock
  /// time. Null where a caller built the stat without it.
  final DateTime? lastDiveDate;

  TopSiteStat({
    required this.siteId,
    required this.siteName,
    required this.diveCount,
    this.lastDiveDate,
  });
}

/// Dive records (superlatives)
class DiveRecords {
  final DiveRecord? deepestDive;
  final DiveRecord? longestDive;
  final DiveRecord? coldestDive;
  final DiveRecord? warmestDive;
  final DiveRecord? firstDive;
  final DiveRecord? lastDive;
  final DiveRecord? shallowestDive;

  DiveRecords({
    this.deepestDive,
    this.longestDive,
    this.coldestDive,
    this.warmestDive,
    this.firstDive,
    this.lastDive,
    this.shallowestDive,
  });
}

/// A single dive record entry
class DiveRecord {
  final String diveId;
  final int? diveNumber;
  final String? siteName;
  final DateTime dateTime;
  final double? maxDepth;
  final Duration? bottomTime;
  final Duration? runtime;
  final double? waterTemp;

  DiveRecord({
    required this.diveId,
    this.diveNumber,
    this.siteName,
    required this.dateTime,
    this.maxDepth,
    this.bottomTime,
    this.runtime,
    this.waterTemp,
  });
}

/// Information about dive numbering, including gaps
class DiveNumberingInfo {
  final List<DiveNumberEntry> dives;
  final List<DiveNumberGap> gaps;
  final bool hasGaps;
  final bool hasUnnumbered;

  DiveNumberingInfo({
    required this.dives,
    required this.gaps,
    required this.hasGaps,
    required this.hasUnnumbered,
  });

  /// Total number of dives
  int get totalDives => dives.length;

  /// Number of numbered dives
  int get numberedDives => dives.where((d) => d.currentNumber != null).length;

  /// Number of unnumbered dives
  int get unnumberedDives => dives.where((d) => d.currentNumber == null).length;
}

/// Entry for dive number info
class DiveNumberEntry {
  final String diveId;
  final int? currentNumber;
  final DateTime entryTime;

  DiveNumberEntry({
    required this.diveId,
    this.currentNumber,
    required this.entryTime,
  });
}

/// A gap in dive numbers
class DiveNumberGap {
  final String? afterDiveId;
  final int missingStart;
  final int missingEnd;

  DiveNumberGap({
    this.afterDiveId,
    required this.missingStart,
    required this.missingEnd,
  });

  /// Number of missing dive numbers in this gap
  int get count => missingEnd - missingStart + 1;
}
