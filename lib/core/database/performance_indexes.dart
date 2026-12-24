/// Canonical performance-index set for the Submersion database.
///
/// Historically these indexes were created only inside onUpgrade migration
/// blocks, so a database created fresh at a recent schema version -- or
/// arriving via restore or sync-adopt -- never got them and every child-table
/// lookup degraded to a full table scan (issue: large-DB performance,
/// docs/design/specs/2026-07-10-large-db-performance-design.md).
///
/// This list is asserted idempotently on a full pass from
/// AppDatabase.beforeOpen. Keep it in sync: any migration that adds a
/// performance index must also add it here (the fresh-DB test in
/// test/core/database/performance_indexes_test.dart fails if the DDL
/// references a table missing from the current schema).
///
/// This file must stay Flutter-free: it is imported by tool/perf/db_bench.dart,
/// which runs on the plain Dart VM.
library;

import 'package:drift/drift.dart';

typedef PerformanceIndex = ({String name, String ddl});

const List<PerformanceIndex> kPerformanceIndexes = [
  // -- dives ------------------------------------------------------------
  (
    name: 'idx_dives_diver_datetime',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dives_diver_datetime '
        'ON dives(diver_id, dive_date_time DESC)',
  ),
  (
    name: 'idx_dives_diver_entrytime',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dives_diver_entrytime '
        'ON dives(diver_id, entry_time DESC)',
  ),
  (
    name: 'idx_dives_diver_exittime',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dives_diver_exittime '
        'ON dives(diver_id, exit_time DESC)',
  ),
  // Range seeks on entry_time across every diver, such as
  // earlierDivesRevisionSql. The previous-dive seeks of
  // diveSurfaceIntervalSecondsSql (#2984) are the same diver's, so they use
  // idx_dives_diver_entrytime and idx_dives_diver_datetime.
  (
    name: 'idx_dives_entry_date',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dives_entry_date '
        'ON dives(entry_time, dive_date_time)',
  ),
  // The sibling lookup of diveUndivedSql (#3924): whether a logged dive shares
  // a mirrored dive's outing. Partial, because most dives have no outing.
  (
    name: 'idx_dives_outing',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dives_outing '
        'ON dives(outing_id) WHERE outing_id IS NOT NULL',
  ),
  // NOTE: an expression index on (diver_id, COALESCE(entry_time,
  // dive_date_time) DESC) matching the paginated list's sort key was
  // evaluated in the WS0 baseline and DROPPED: the planner never selected
  // it (sorting a ~1k-row candidate set beats maintaining expression-index
  // order), so it would cost write amplification for nothing. Evidence in
  // docs/design/specs/2026-07-10-large-db-performance-findings.md.
  // The two below are not that index: they serve range filters on a dive's
  // start, which nothing else can seek, and query_plan_test pins their use.
  //
  // The neighbor window of a Data Quality scan, one lookup per dive in the
  // library plus the pair prefilters, and matching a download to a logged
  // dive, one lookup per downloaded dive (#3863). Same-diver lookups use the
  // first, cross-diver and unscoped lookups the second, because a "different
  // diver" filter cannot seek a diver-leading index. Without both a full scan
  // is quadratic.
  (
    name: 'idx_dives_diver_start',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dives_diver_start '
        'ON dives(diver_id, COALESCE(entry_time, dive_date_time))',
  ),
  (
    name: 'idx_dives_start',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dives_start '
        'ON dives(COALESCE(entry_time, dive_date_time))',
  ),
  (
    name: 'idx_dives_site_id',
    ddl: 'CREATE INDEX IF NOT EXISTS idx_dives_site_id ON dives(site_id)',
  ),
  (
    name: 'idx_dives_trip_id',
    ddl: 'CREATE INDEX IF NOT EXISTS idx_dives_trip_id ON dives(trip_id)',
  ),
  (
    name: 'idx_dives_dive_center_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dives_dive_center_id '
        'ON dives(dive_center_id)',
  ),
  (
    name: 'idx_dives_course_id',
    ddl: 'CREATE INDEX IF NOT EXISTS idx_dives_course_id ON dives(course_id)',
  ),
  // Attribution to a registered dive computer. Backs the "dives from this
  // computer" filter axis (issue #1064) and the beforeOpen self-heal that
  // adopts the column from dive_data_sources, which both drive off the null
  // side of this column.
  (
    name: 'idx_dives_computer_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dives_computer_id '
        'ON dives(computer_id)',
  ),
  (
    name: 'idx_dives_favorite',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dives_favorite '
        'ON dives(diver_id, is_favorite)',
  ),
  // -- per-dive child tables (the million-row scans) ---------------------
  (
    name: 'idx_dive_profile_series_dive_primary',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_profile_series_dive_primary '
        'ON dive_profile_series (dive_id, is_primary)',
  ),
  (
    name: 'idx_tank_pressure_series_dive_tank',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_tank_pressure_series_dive_tank '
        'ON tank_pressure_series (dive_id, tank_id)',
  ),
  // The sync watermark filter. Every publish tick asks whether the pending
  // series blobs exceed the changeset budget, and both export paths select
  // on the same predicate; unindexed that is a full scan of the two largest
  // tables in the database, on a steady-state device that has nothing to
  // publish at all.
  (
    name: 'idx_dive_profile_series_hlc',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_profile_series_hlc '
        'ON dive_profile_series (hlc)',
  ),
  (
    name: 'idx_tank_pressure_series_hlc',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_tank_pressure_series_hlc '
        'ON tank_pressure_series (hlc)',
  ),
  (
    name: 'idx_dive_tanks_dive_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_tanks_dive_id '
        'ON dive_tanks(dive_id)',
  ),
  // The per-dive switch read of the tank configuration SQL functions
  // (#3804), which would otherwise scan the table once per dive.
  (
    name: 'idx_gas_switches_dive_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_gas_switches_dive_id '
        'ON gas_switches(dive_id)',
  ),
  // v210: deleting a gear item, locally or from a peer's tombstone, finds
  // the cylinders linked to it; so does SQLite's own ON DELETE SET NULL.
  (
    name: 'idx_dive_tanks_equipment',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_tanks_equipment '
        'ON dive_tanks(equipment_id)',
  ),
  // v287: a passport's usage card finds the dives whose tanks came from one
  // tagged cylinder (issue #2650).
  (
    name: 'idx_dive_tanks_passport_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_tanks_passport_id '
        'ON dive_tanks(passport_id)',
  ),
  (
    name: 'idx_dive_equipment_dive_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_equipment_dive_id '
        'ON dive_equipment(dive_id)',
  ),
  (
    name: 'idx_dive_weights_dive_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_weights_dive_id '
        'ON dive_weights(dive_id)',
  ),
  (
    name: 'idx_dive_tags_dive_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_tags_dive_id '
        'ON dive_tags(dive_id)',
  ),
  (
    name: 'idx_dive_tags_tag_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_tags_tag_id '
        'ON dive_tags(tag_id)',
  ),
  (
    name: 'idx_dive_buddies_dive_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_buddies_dive_id '
        'ON dive_buddies(dive_id)',
  ),
  // The reverse direction: getDiveIdsForBuddy, getDiveCountForBuddy and
  // addBuddyToDive's existing-row check all filter on buddy_id, which had no
  // index and scanned the link table.
  (
    name: 'idx_dive_buddies_buddy_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_buddies_buddy_id '
        'ON dive_buddies(buddy_id, dive_id)',
  ),
  (
    name: 'idx_dive_custom_fields_dive_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_custom_fields_dive_id '
        'ON dive_custom_fields(dive_id)',
  ),
  (
    name: 'idx_dive_custom_fields_key',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_custom_fields_key '
        'ON dive_custom_fields(field_key)',
  ),
  (
    name: 'idx_equipment_attributes_equipment_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_equipment_attributes_equipment_id '
        'ON equipment_attributes(equipment_id)',
  ),
  (
    name: 'idx_equipment_attributes_key_num',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_equipment_attributes_key_num '
        'ON equipment_attributes(attr_key, value_num)',
  ),
  // Passport id lookup (issue #2334): a scanned tag resolves to the one
  // cylinder holding that value under attr_key = 'passport_id'.
  (
    name: 'idx_equipment_attributes_key_text',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_equipment_attributes_key_text '
        'ON equipment_attributes(attr_key, value_text)',
  ),
  (
    name: 'idx_equipment_components_parent',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_equipment_components_parent '
        'ON equipment_components(parent_equipment_id)',
  ),
  // Visibility subquery "items shared with this diver" (v234, issue #2046).
  (
    name: 'idx_equipment_shares_diver',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_equipment_shares_diver '
        'ON equipment_shares(diver_id)',
  ),
  // An item's history, oldest first (v234, issue #2046).
  (
    name: 'idx_equipment_ownership_events_equipment',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_equipment_ownership_events_equipment '
        'ON equipment_ownership_events(equipment_id, occurred_at)',
  ),
  // An item's location history, newest first, and its current location
  // (v268).
  (
    name: 'idx_equipment_location_moves_equipment',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_equipment_location_moves_equipment '
        'ON equipment_location_moves(equipment_id, moved_at)',
  ),
  // "Is this place used anywhere", for archive versus delete (v268).
  (
    name: 'idx_equipment_location_moves_location',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_equipment_location_moves_location '
        'ON equipment_location_moves(location_id)',
  ),
  // A computer's connections, for the detail page and merge (v279).
  (
    name: 'idx_dive_computer_connections_computer',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_computer_connections_computer '
        'ON dive_computer_connections(computer_id)',
  ),
  (
    name: 'idx_equipment_components_component',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_equipment_components_component '
        'ON equipment_components(component_equipment_id)',
  ),
  (
    name: 'idx_dive_data_sources_dive_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_data_sources_dive_id '
        'ON dive_data_sources(dive_id)',
  ),
  // A computer's "Dives imported" is counted from its sources, and the
  // computer list reloads on every dive and source change (issue #4846).
  // Covering, so the count reads the index alone.
  (
    name: 'idx_dive_data_sources_computer_dive',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_data_sources_computer_dive '
        'ON dive_data_sources(computer_id, dive_id)',
  ),
  (
    name: 'idx_tide_records_dive',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_tide_records_dive '
        'ON tide_records(dive_id)',
  ),
  (
    name: 'idx_dive_health_records_dive',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_health_records_dive '
        'ON dive_health_records(dive_id)',
  ),
  // -- sync ---------------------------------------------------------------
  (
    name: 'idx_sync_records_entity_record',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_sync_records_entity_record '
        'ON sync_records(entity_type, record_id)',
  ),
  // -- reference / feature tables ------------------------------------------
  (
    name: 'idx_site_species_site',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_site_species_site '
        'ON site_species(site_id)',
  ),
  (
    name: 'idx_site_features_site',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_site_features_site '
        'ON site_features(site_id)',
  ),
  (
    name: 'idx_courses_diver',
    ddl: 'CREATE INDEX IF NOT EXISTS idx_courses_diver ON courses(diver_id)',
  ),
  // A course's dives through the junction (v288, issue #2515).
  (
    name: 'idx_dive_courses_course_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_courses_course_id '
        'ON dive_courses(course_id)',
  ),
  (
    name: 'idx_media_platform_asset_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_platform_asset_id '
        'ON media(platform_asset_id)',
  ),
  (
    name: 'idx_media_site_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_site_id '
        'ON media(site_id)',
  ),
  (
    name: 'idx_media_enrichment_media',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_enrichment_media '
        'ON media_enrichment(media_id)',
  ),
  (
    name: 'idx_media_enrichment_dive',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_enrichment_dive '
        'ON media_enrichment(dive_id)',
  ),
  (
    name: 'idx_media_species_media',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_species_media '
        'ON media_species(media_id)',
  ),
  (
    name: 'idx_media_species_species',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_species_species '
        'ON media_species(species_id)',
  ),
  (
    name: 'idx_pending_photo_suggestions_dive',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_pending_photo_suggestions_dive '
        'ON pending_photo_suggestions(dive_id)',
  ),
  (
    name: 'idx_scheduled_notifications_equipment',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_scheduled_notifications_equipment '
        'ON scheduled_notifications(equipment_id)',
  ),
  (
    name: 'idx_view_configs_diver',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_view_configs_diver '
        'ON view_configs(diver_id, view_mode)',
  ),
  (
    name: 'idx_field_presets_diver',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_field_presets_diver '
        'ON field_presets(diver_id, view_mode)',
  ),
  (
    name: 'idx_media_source_type',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_source_type '
        'ON media(source_type)',
  ),
  (
    name: 'idx_media_connector_account',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_connector_account '
        'ON media(connector_account_id)',
  ),
  (
    name: 'idx_media_origin_device',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_origin_device '
        'ON media(origin_device_id)',
  ),
  (
    name: 'idx_media_local_path',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_local_path '
        'ON media(local_path)',
  ),
  // Library sort keys, one per MediaSortField. Expression indexes: COALESCE
  // is deterministic, so SQLite accepts it here. The date one also covers the
  // default library ordering, which had no index before.
  (
    name: 'idx_media_sort_date',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_sort_date '
        'ON media(COALESCE(taken_at, created_at) DESC, id DESC)',
  ),
  (
    name: 'idx_media_sort_name',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_sort_name '
        'ON media(COALESCE(original_filename, file_path), id)',
  ),
  (
    name: 'idx_media_sort_size',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_sort_size '
        'ON media(COALESCE(content_size_bytes, -1) DESC, id DESC)',
  ),
  (
    name: 'idx_media_file_path',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_file_path '
        'ON media(file_path)',
  ),
  (
    name: 'idx_media_is_orphaned',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_is_orphaned '
        'ON media(is_orphaned)',
  ),
  // Every per-dive and per-trip media read filters on dive_id and orders by
  // taken_at (issue #3832).
  (
    name: 'idx_media_dive_taken',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_dive_taken '
        'ON media(dive_id, taken_at)',
  ),
  (
    name: 'idx_checklist_template_items_template_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_checklist_template_items_template_id '
        'ON checklist_template_items(template_id)',
  ),
  // idx_trip_checklist_items_trip_id retired: trip_checklist_items.trip_id
  // was replaced by checklist_id (issue #3356). The replacement index is
  // created by TripChecklistMigrations._assertAndBackfillTripChecklists,
  // alongside the trip_id -> checklist_id column migration it also owns,
  // rather than here.
  (
    name: 'idx_dive_plan_tanks_plan_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_plan_tanks_plan_id '
        'ON dive_plan_tanks(plan_id)',
  ),
  (
    name: 'idx_dive_plan_segments_plan_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_plan_segments_plan_id '
        'ON dive_plan_segments(plan_id)',
  ),
  (
    name: 'idx_dive_plan_mission_legs_plan_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_plan_mission_legs_plan_id '
        'ON dive_plan_mission_legs(plan_id)',
  ),
  (
    name: 'idx_dive_plan_mission_members_plan_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_plan_mission_members_plan_id '
        'ON dive_plan_mission_members(plan_id)',
  ),
  (
    name: 'idx_dive_plans_series_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_plans_series_id '
        'ON dive_plans(series_id)',
  ),
  (
    name: 'idx_dive_scenarios_dive_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_scenarios_dive_id '
        'ON dive_scenarios(dive_id)',
  ),
  (
    name: 'idx_gps_track_points_local_track_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_gps_track_points_local_track_id '
        'ON gps_track_points_local(track_id)',
  ),
  // -- diver_weight_entries (v104) ---------------------------------------
  (
    name: 'idx_diver_weight_entries_diver_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_diver_weight_entries_diver_id '
        'ON diver_weight_entries(diver_id)',
  ),
  // -- dive_plan_equipment (v104) -----------------------------------------
  (
    name: 'idx_dive_plan_equipment_plan_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_plan_equipment_plan_id '
        'ON dive_plan_equipment(plan_id)',
  ),
  // Cylinder fill history (v228, issue #2334): newest fill per passport, and
  // the fills of one gear row.
  (
    name: 'idx_cylinder_fills_passport',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_cylinder_fills_passport '
        'ON cylinder_fills(passport_id, filled_at)',
  ),
  (
    name: 'idx_cylinder_fills_equipment',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_cylinder_fills_equipment '
        'ON cylinder_fills(equipment_id)',
  ),
  // Twin set pairings (v345, issue #4242): the pairings of one cylinder from
  // either side, the other fill of a twin fill, and the dives that used a
  // cylinder as the second of a twin set.
  (
    name: 'idx_cylinder_pairings_a',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_cylinder_pairings_a '
        'ON cylinder_pairings(cylinder_a_id)',
  ),
  (
    name: 'idx_cylinder_pairings_b',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_cylinder_pairings_b '
        'ON cylinder_pairings(cylinder_b_id)',
  ),
  (
    name: 'idx_cylinder_fills_together',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_cylinder_fills_together '
        'ON cylinder_fills(filled_together_id)',
  ),
  (
    name: 'idx_dive_tanks_twin_passport_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_dive_tanks_twin_passport_id '
        'ON dive_tanks(twin_passport_id)',
  ),
  // Saved Connections maps and the sightings dive join (v235, issue #2322).
  (
    name: 'idx_connection_maps_diver',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_connection_maps_diver '
        'ON connection_maps(diver_id, sort_order)',
  ),
  // Named dive profile chart presets, a diver's list in order (v560, issue
  // #5504).
  (
    name: 'idx_chart_presets_diver',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_chart_presets_diver '
        'ON chart_presets(diver_id, sort_order)',
  ),
  (
    name: 'idx_sightings_dive_id',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_sightings_dive_id '
        'ON sightings(dive_id)',
  ),
  // Saved queries (v238, issue #2365): one diver's queries for one subject,
  // in display order.
  (
    name: 'idx_saved_queries_diver',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_saved_queries_diver '
        'ON saved_queries(diver_id, subject, sort_order)',
  ),
  // Logbook rules (v301, issue #3513): a diver's rules in run order, the
  // history newest first, and a run's changes in order. The run index
  // carries rule_name so the history's rule names are read from it alone,
  // not from rows holding before and after JSON.
  (
    name: 'idx_rules_diver',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_rules_diver '
        'ON rules(diver_id, subject, sort_order)',
  ),
  (
    name: 'idx_rule_runs_diver',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_rule_runs_diver '
        'ON rule_runs(diver_id, ran_at)',
  ),
  (
    name: 'idx_rule_run_changes_run',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_rule_run_changes_run '
        'ON rule_run_changes(run_id, sort_order, rule_name)',
  ),
  // A passport's trips: packed links by item (v248, issue #2338).
  (
    name: 'idx_trip_equipment_equipment',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_trip_equipment_equipment '
        'ON trip_equipment(equipment_id)',
  ),
  // A passport's trips: trip gas slots by item (issue #2338).
  (
    name: 'idx_trip_cylinders_equipment',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_trip_cylinders_equipment '
        'ON trip_cylinders(equipment_id)',
  ),
  // -- library_site_notes --------------------------------------------
  // Each library sync that pulled anything copies every library site's
  // newest private note onto its row: one lookup per site.
  (
    name: 'idx_library_site_notes_site',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_library_site_notes_site '
        'ON library_site_notes(site_id, updated_at)',
  ),
  // -- media_identifications -------------------------------------------
  // The viewer reads a photo's identifications each time it is shown
  // (issue #4668).
  (
    name: 'idx_media_identifications_media',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_identifications_media '
        'ON media_identifications(media_id)',
  ),
  // The sync watermark filters on marine life results (issue #4876): the
  // export, the clock seed's MAX and the launch republish of unstamped
  // crops. Each clock sits after a blob (a crop's JPEG, a track's path),
  // so unindexed every read walks past each one.
  (
    name: 'idx_media_identifications_hlc',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_identifications_hlc '
        'ON media_identifications(hlc)',
  ),
  (
    name: 'idx_media_identifications_decision_hlc',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_identifications_decision_hlc '
        'ON media_identifications(decision_hlc)',
  ),
  (
    name: 'idx_media_identification_crops_hlc',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_media_identification_crops_hlc '
        'ON media_identification_crops(hlc)',
  ),
  (
    name: 'idx_species_covers_hlc',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_species_covers_hlc '
        'ON species_covers(hlc)',
  ),
  (
    name: 'idx_species_practice_hlc',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_species_practice_hlc '
        'ON species_practice(hlc)',
  ),
  (
    name: 'idx_species_practice_diver',
    ddl:
        'CREATE INDEX IF NOT EXISTS idx_species_practice_diver '
        'ON species_practice(diver_id)',
  ),
];

/// Creates any canonical index missing from [db], returning the names of
/// indexes actually created (empty when the database was already healed).
///
/// A statement whose table or column does not exist is skipped: migration
/// tests open minimal old-schema fixtures where most tables (or late-added
/// columns) are absent, and beforeOpen must tolerate them. On any real
/// database the full ladder has run before beforeOpen, so the whole set
/// applies; the fresh-DB test fails loudly if a canonical entry stops
/// matching the current schema, so skips cannot mask a stale list.
///
/// Runs ANALYZE (bounded by analysis_limit) only when something was created,
/// so the query planner picks up the new indexes; every later open is a
/// single sqlite_master read.
Future<List<String>> ensurePerformanceIndexes(GeneratedDatabase db) async {
  final rows = await db
      .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
      .get();
  final existing = rows.map((r) => r.read<String>('name')).toSet();

  final created = <String>[];
  for (final index in kPerformanceIndexes) {
    if (existing.contains(index.name)) continue;
    try {
      await db.customStatement(index.ddl);
      created.add(index.name);
    } catch (e) {
      final message = e.toString();
      final schemaTooOld =
          message.contains('no such table') ||
          message.contains('no such column');
      if (!schemaTooOld) rethrow;
    }
  }
  if (created.isNotEmpty) {
    await db.customStatement('PRAGMA analysis_limit = 400');
    await db.customStatement('ANALYZE');
    // A heal on a large database writes hundreds of MB of index pages into
    // the WAL. Checkpoint it now, inside the startup splash, so the NEXT
    // launch does not stall on WAL recovery (observed as a ~20 s zero-CPU
    // freeze on a 335 MB database). No-op outside WAL mode.
    //
    // wal_checkpoint returns a row (busy, log, checkpointed), so use
    // customSelect (matching DatabaseMigrationService) rather than
    // customStatement, which is for non-row-returning statements.
    await db.customSelect('PRAGMA wal_checkpoint(TRUNCATE)').get();
  }
  return created;
}
