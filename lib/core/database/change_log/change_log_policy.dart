/// What the change log records, table by table (issue #3922).
///
/// The triggers are generated from this file, so a table or column is added
/// to the log, or kept out of it, here and nowhere else.
library;

import 'package:submersion/core/services/change_log/record_edit_label.dart';
import 'package:submersion/core/services/sync/child_column_clears.dart';
import 'package:submersion/core/services/sync/device_local_fields.dart';
import 'package:submersion/core/services/sync/sync_fact_groups.dart';

enum ChangeLogClass {
  /// Inserts, updates and deletes are all recorded.
  tracked,

  /// Machine rows a restore needs: only a delete is recorded, with a copy of
  /// the row.
  deleteCopyOnly,

  /// No triggers.
  excluded,
}

/// Every table in `allTables`, plus the raw SQL tables in
/// `changeLogRawTableSpecs`. A test fails on a table missing from here, so a
/// new table cannot be left out by accident.
const Map<String, ChangeLogClass> changeLogTables = {
  'buddies': ChangeLogClass.tracked,
  'certification_currency_events': ChangeLogClass.tracked,
  'certification_currency_prefs': ChangeLogClass.tracked,
  'certification_currency_rules': ChangeLogClass.tracked,
  'certifications': ChangeLogClass.tracked,
  'checklist_template_items': ChangeLogClass.tracked,
  'checklist_template_sections': ChangeLogClass.tracked,
  'checklist_templates': ChangeLogClass.tracked,
  'chart_presets': ChangeLogClass.tracked,
  'connection_maps': ChangeLogClass.tracked,
  'course_requirement_dives': ChangeLogClass.tracked,
  'course_requirements': ChangeLogClass.tracked,
  'course_instructors': ChangeLogClass.tracked,
  'courses': ChangeLogClass.tracked,
  'csv_presets': ChangeLogClass.tracked,
  'custom_certification_agencies': ChangeLogClass.tracked,
  'custom_certification_levels': ChangeLogClass.tracked,
  'cylinder_config_items': ChangeLogClass.tracked,
  'cylinder_configs': ChangeLogClass.tracked,
  'cylinder_fills': ChangeLogClass.tracked,
  'cylinder_pairings': ChangeLogClass.tracked,
  'dive_buddies': ChangeLogClass.tracked,
  'dive_buddy_roles': ChangeLogClass.tracked,
  'dive_center_gear_notes': ChangeLogClass.tracked,
  'dive_center_prices': ChangeLogClass.tracked,
  'dive_center_tags': ChangeLogClass.tracked,
  'buddy_groups': ChangeLogClass.tracked,
  'buddy_group_members': ChangeLogClass.tracked,
  'buddy_tags': ChangeLogClass.tracked,
  'dive_centers': ChangeLogClass.tracked,
  'dive_computer_connections': ChangeLogClass.tracked,
  'dive_computers': ChangeLogClass.tracked,
  'dive_courses': ChangeLogClass.tracked,
  'dive_custom_fields': ChangeLogClass.tracked,
  'dive_data_sources': ChangeLogClass.tracked,
  'dive_dive_types': ChangeLogClass.tracked,
  'dive_diver_roles': ChangeLogClass.tracked,
  'dive_equipment': ChangeLogClass.tracked,
  'dive_plan_equipment': ChangeLogClass.tracked,
  'dive_plan_mission_legs': ChangeLogClass.tracked,
  'dive_plan_mission_members': ChangeLogClass.tracked,
  'dive_plan_missions': ChangeLogClass.tracked,
  'dive_plan_segments': ChangeLogClass.tracked,
  'dive_plan_series': ChangeLogClass.tracked,
  'dive_plan_tanks': ChangeLogClass.tracked,
  'dive_plans': ChangeLogClass.tracked,
  'dive_profile_events': ChangeLogClass.tracked,
  'dive_roles': ChangeLogClass.tracked,
  'dive_scenarios': ChangeLogClass.tracked,
  'dive_sites': ChangeLogClass.tracked,
  'dive_tags': ChangeLogClass.tracked,
  'dive_tanks': ChangeLogClass.tracked,
  'dive_types': ChangeLogClass.tracked,
  'dive_weights': ChangeLogClass.tracked,
  'diver_settings': ChangeLogClass.tracked,
  'diver_weight_entries': ChangeLogClass.tracked,
  'divers': ChangeLogClass.tracked,
  'dives': ChangeLogClass.tracked,
  'document_owner_links': ChangeLogClass.tracked,
  'document_pages': ChangeLogClass.tracked,
  'document_tags': ChangeLogClass.tracked,
  'documents': ChangeLogClass.tracked,
  'emergency_chambers': ChangeLogClass.tracked,
  'equipment': ChangeLogClass.tracked,
  'equipment_attributes': ChangeLogClass.tracked,
  'equipment_components': ChangeLogClass.tracked,
  'equipment_location_moves': ChangeLogClass.tracked,
  'equipment_locations': ChangeLogClass.tracked,
  'manual_pressure_observations': ChangeLogClass.tracked,
  'equipment_observations': ChangeLogClass.tracked,
  'equipment_ownership_events': ChangeLogClass.tracked,
  'equipment_set_cylinder_configs': ChangeLogClass.tracked,
  'equipment_set_geofences': ChangeLogClass.tracked,
  'equipment_set_includes': ChangeLogClass.tracked,
  'equipment_set_items': ChangeLogClass.tracked,
  'equipment_set_weight_presets': ChangeLogClass.tracked,
  'equipment_sets': ChangeLogClass.tracked,
  'equipment_shares': ChangeLogClass.tracked,
  'equipment_tags': ChangeLogClass.tracked,
  'field_presets': ChangeLogClass.tracked,
  'gas_switches': ChangeLogClass.tracked,
  'gps_tracks': ChangeLogClass.tracked,
  'imported_files': ChangeLogClass.tracked,
  'incidents': ChangeLogClass.tracked,
  'insight_observation_dismissals': ChangeLogClass.tracked,
  'species_covers': ChangeLogClass.tracked,
  'species_practice': ChangeLogClass.tracked,
  'library_site_notes': ChangeLogClass.tracked,
  'liveaboard_detail_records': ChangeLogClass.tracked,
  'media': ChangeLogClass.tracked,
  'media_equipment': ChangeLogClass.tracked,
  'media_owner_links': ChangeLogClass.tracked,
  'media_people': ChangeLogClass.tracked,
  'media_diver_dismissals': ChangeLogClass.tracked,
  'media_smart_albums': ChangeLogClass.tracked,
  'media_species': ChangeLogClass.tracked,
  'media_stores': ChangeLogClass.tracked,
  'media_subscriptions': ChangeLogClass.tracked,
  'media_tags': ChangeLogClass.tracked,
  'nav_tracks': ChangeLogClass.tracked,
  'pre_dive_checklist_template_items': ChangeLogClass.tracked,
  'pre_dive_checklist_template_sections': ChangeLogClass.tracked,
  'pre_dive_checklist_templates': ChangeLogClass.tracked,
  'pre_dive_session_items': ChangeLogClass.tracked,
  'pre_dive_session_sections': ChangeLogClass.tracked,
  'pre_dive_sessions': ChangeLogClass.tracked,
  'rules': ChangeLogClass.tracked,
  'saved_queries': ChangeLogClass.tracked,
  'service_kinds': ChangeLogClass.tracked,
  'service_records': ChangeLogClass.tracked,
  'service_schedules': ChangeLogClass.tracked,
  'settings': ChangeLogClass.tracked,
  'sightings': ChangeLogClass.tracked,
  'site_features': ChangeLogClass.tracked,
  'site_hides': ChangeLogClass.tracked,
  'site_shares': ChangeLogClass.tracked,
  'site_site_types': ChangeLogClass.tracked,
  'site_species': ChangeLogClass.tracked,
  'site_tags': ChangeLogClass.tracked,
  'site_types': ChangeLogClass.tracked,
  'site_type_dive_types': ChangeLogClass.tracked,
  'species': ChangeLogClass.tracked,
  'tags': ChangeLogClass.tracked,
  'tank_presets': ChangeLogClass.tracked,
  'transmitters': ChangeLogClass.tracked,
  'trip_checklist_items': ChangeLogClass.tracked,
  'trip_checklist_sections': ChangeLogClass.tracked,
  'trip_checklists': ChangeLogClass.tracked,
  'trip_courses': ChangeLogClass.tracked,
  'trip_cylinder_events': ChangeLogClass.tracked,
  'trip_cylinders': ChangeLogClass.tracked,
  'trip_equipment': ChangeLogClass.tracked,
  'trip_hides': ChangeLogClass.tracked,
  'trip_itinerary_days': ChangeLogClass.tracked,
  'trip_shares': ChangeLogClass.tracked,
  'trip_site_wishes': ChangeLogClass.tracked,
  'trip_costs': ChangeLogClass.tracked,
  'trip_cost_dives': ChangeLogClass.tracked,
  'trips': ChangeLogClass.tracked,
  'weight_preset_entries': ChangeLogClass.tracked,
  'weight_presets': ChangeLogClass.tracked,
  'dive_profile_series': ChangeLogClass.deleteCopyOnly,
  'dive_profile_series_history': ChangeLogClass.deleteCopyOnly,
  'dive_safety_findings': ChangeLogClass.deleteCopyOnly,
  'dive_safety_reviews': ChangeLogClass.deleteCopyOnly,
  'media_enrichment': ChangeLogClass.deleteCopyOnly,
  'tank_pressure_series': ChangeLogClass.deleteCopyOnly,
  'tide_records': ChangeLogClass.deleteCopyOnly,
  'dive_health_records': ChangeLogClass.deleteCopyOnly,
  'dive_energy_records': ChangeLogClass.deleteCopyOnly,
  'equipment_findings': ChangeLogClass.deleteCopyOnly,
  'cached_regions': ChangeLogClass.excluded,
  'change_log_context': ChangeLogClass.excluded,
  'change_log_events': ChangeLogClass.excluded,
  'change_log_fields': ChangeLogClass.excluded,
  'change_log_operations': ChangeLogClass.excluded,
  'connected_accounts': ChangeLogClass.excluded,
  'deletion_log': ChangeLogClass.excluded,
  'dive_deco_status': ChangeLogClass.excluded,
  'dive_derived_metrics': ChangeLogClass.excluded,
  'dive_energy_exports': ChangeLogClass.excluded,
  'dive_sensor_summaries': ChangeLogClass.excluded,
  'equipment_condition_reviews': ChangeLogClass.excluded,
  'equipment_service_status': ChangeLogClass.excluded,
  'gps_track_points_local': ChangeLogClass.excluded,
  'held_media': ChangeLogClass.excluded,
  'local_publish_states': ChangeLogClass.excluded,
  'media_fetch_diagnostics': ChangeLogClass.excluded,
  'media_identification_crops': ChangeLogClass.excluded,
  'media_identification_runs': ChangeLogClass.excluded,
  'media_identifications': ChangeLogClass.excluded,
  'media_repair_log': ChangeLogClass.excluded,
  'media_subscription_state': ChangeLogClass.excluded,
  'nearby_peers': ChangeLogClass.excluded,
  'network_credential_hosts': ChangeLogClass.excluded,
  'open_check': ChangeLogClass.excluded,
  'pending_photo_suggestions': ChangeLogClass.excluded,
  'quality_findings': ChangeLogClass.excluded,
  'rule_run_changes': ChangeLogClass.excluded,
  'rule_runs': ChangeLogClass.excluded,
  'scheduled_notifications': ChangeLogClass.excluded,
  'shared_libraries': ChangeLogClass.excluded,
  'shared_library_backups': ChangeLogClass.excluded,
  'shared_library_members': ChangeLogClass.excluded,
  'shared_library_memberships': ChangeLogClass.excluded,
  'shared_document_states': ChangeLogClass.excluded,
  'shared_site_states': ChangeLogClass.excluded,
  'shared_site_suggestions': ChangeLogClass.excluded,
  'sync_metadata': ChangeLogClass.excluded,
  'sync_peer_cursors': ChangeLogClass.excluded,
  'sync_records': ChangeLogClass.excluded,
  'trip_day_weather': ChangeLogClass.excluded,
  'view_configs': ChangeLogClass.excluded,
};

/// The record a child row belongs to in the feed.
class ChangeLogParent {
  const ChangeLogParent({required this.rootTable, required this.column});

  final String rootTable;

  /// The column on the child that holds the parent's id. A row where it is
  /// null is its own root.
  final String column;
}

/// Child tables and their parents. Walk until a table has no entry to reach
/// the root. A table with a `diver_id` of its own and no entry here is a root.
const Map<String, ChangeLogParent> changeLogParents = {
  'certification_currency_events': ChangeLogParent(
    rootTable: 'certifications',
    column: 'certification_id',
  ),
  'certification_currency_prefs': ChangeLogParent(
    rootTable: 'certifications',
    column: 'certification_id',
  ),
  'checklist_template_items': ChangeLogParent(
    rootTable: 'checklist_templates',
    column: 'template_id',
  ),
  'checklist_template_sections': ChangeLogParent(
    rootTable: 'checklist_templates',
    column: 'template_id',
  ),
  'course_requirement_dives': ChangeLogParent(
    rootTable: 'course_requirements',
    column: 'requirement_id',
  ),
  'course_requirements': ChangeLogParent(
    rootTable: 'courses',
    column: 'course_id',
  ),
  'custom_certification_levels': ChangeLogParent(
    rootTable: 'custom_certification_agencies',
    column: 'agency_id',
  ),
  'cylinder_config_items': ChangeLogParent(
    rootTable: 'cylinder_configs',
    column: 'config_id',
  ),
  'cylinder_fills': ChangeLogParent(
    rootTable: 'equipment',
    column: 'equipment_id',
  ),
  // A twin set pairing (issue #4242) is a change to its first cylinder.
  'cylinder_pairings': ChangeLogParent(
    rootTable: 'equipment',
    column: 'cylinder_a_id',
  ),
  'dive_buddies': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'course_instructors': ChangeLogParent(
    rootTable: 'courses',
    column: 'course_id',
  ),
  'dive_buddy_roles': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_center_gear_notes': ChangeLogParent(
    rootTable: 'dive_centers',
    column: 'dive_center_id',
  ),
  'dive_center_prices': ChangeLogParent(
    rootTable: 'dive_centers',
    column: 'dive_center_id',
  ),
  'dive_center_tags': ChangeLogParent(
    rootTable: 'dive_centers',
    column: 'dive_center_id',
  ),
  'buddy_group_members': ChangeLogParent(
    rootTable: 'buddy_groups',
    column: 'group_id',
  ),
  'buddy_tags': ChangeLogParent(rootTable: 'buddies', column: 'buddy_id'),
  'dive_computer_connections': ChangeLogParent(
    rootTable: 'dive_computers',
    column: 'computer_id',
  ),
  'dive_courses': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_custom_fields': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_data_sources': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_dive_types': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_diver_roles': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_equipment': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_plan_equipment': ChangeLogParent(
    rootTable: 'dive_plans',
    column: 'plan_id',
  ),
  'dive_plan_mission_legs': ChangeLogParent(
    rootTable: 'dive_plans',
    column: 'plan_id',
  ),
  'dive_plan_mission_members': ChangeLogParent(
    rootTable: 'dive_plans',
    column: 'plan_id',
  ),
  'dive_plan_missions': ChangeLogParent(
    rootTable: 'dive_plans',
    column: 'plan_id',
  ),
  'dive_plan_segments': ChangeLogParent(
    rootTable: 'dive_plans',
    column: 'plan_id',
  ),
  'dive_plan_tanks': ChangeLogParent(
    rootTable: 'dive_plans',
    column: 'plan_id',
  ),
  'dive_profile_events': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_profile_series': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_profile_series_history': ChangeLogParent(
    rootTable: 'dives',
    column: 'dive_id',
  ),
  'dive_safety_findings': ChangeLogParent(
    rootTable: 'dives',
    column: 'dive_id',
  ),
  'dive_safety_reviews': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_scenarios': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_tags': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_tanks': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_weights': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'document_owner_links': ChangeLogParent(
    rootTable: 'documents',
    column: 'document_id',
  ),
  'document_pages': ChangeLogParent(
    rootTable: 'documents',
    column: 'document_id',
  ),
  'document_tags': ChangeLogParent(
    rootTable: 'documents',
    column: 'document_id',
  ),
  'equipment_attributes': ChangeLogParent(
    rootTable: 'equipment',
    column: 'equipment_id',
  ),
  'equipment_components': ChangeLogParent(
    rootTable: 'equipment',
    column: 'parent_equipment_id',
  ),
  'equipment_findings': ChangeLogParent(
    rootTable: 'equipment',
    column: 'equipment_id',
  ),
  'equipment_location_moves': ChangeLogParent(
    rootTable: 'equipment',
    column: 'equipment_id',
  ),
  'equipment_observations': ChangeLogParent(
    rootTable: 'equipment',
    column: 'equipment_id',
  ),
  'equipment_ownership_events': ChangeLogParent(
    rootTable: 'equipment',
    column: 'equipment_id',
  ),
  'equipment_set_cylinder_configs': ChangeLogParent(
    rootTable: 'equipment_sets',
    column: 'set_id',
  ),
  'equipment_set_geofences': ChangeLogParent(
    rootTable: 'equipment_sets',
    column: 'set_id',
  ),
  'equipment_set_includes': ChangeLogParent(
    rootTable: 'equipment_sets',
    column: 'set_id',
  ),
  'equipment_set_items': ChangeLogParent(
    rootTable: 'equipment_sets',
    column: 'set_id',
  ),
  'equipment_set_weight_presets': ChangeLogParent(
    rootTable: 'equipment_sets',
    column: 'set_id',
  ),
  'equipment_shares': ChangeLogParent(
    rootTable: 'equipment',
    column: 'equipment_id',
  ),
  'equipment_tags': ChangeLogParent(
    rootTable: 'equipment',
    column: 'equipment_id',
  ),
  'gas_switches': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'library_site_notes': ChangeLogParent(
    rootTable: 'dive_sites',
    column: 'site_id',
  ),
  'liveaboard_detail_records': ChangeLogParent(
    rootTable: 'trips',
    column: 'trip_id',
  ),
  'media_enrichment': ChangeLogParent(rootTable: 'media', column: 'media_id'),
  'media_equipment': ChangeLogParent(rootTable: 'media', column: 'media_id'),
  'media_owner_links': ChangeLogParent(rootTable: 'media', column: 'media_id'),
  'media_people': ChangeLogParent(rootTable: 'media', column: 'media_id'),
  'media_diver_dismissals': ChangeLogParent(
    rootTable: 'media',
    column: 'media_id',
  ),
  'media_species': ChangeLogParent(rootTable: 'media', column: 'media_id'),
  'media_tags': ChangeLogParent(rootTable: 'media', column: 'media_id'),
  'pre_dive_checklist_template_items': ChangeLogParent(
    rootTable: 'pre_dive_checklist_templates',
    column: 'template_id',
  ),
  'pre_dive_checklist_template_sections': ChangeLogParent(
    rootTable: 'pre_dive_checklist_templates',
    column: 'template_id',
  ),
  'pre_dive_session_items': ChangeLogParent(
    rootTable: 'pre_dive_sessions',
    column: 'session_id',
  ),
  'pre_dive_session_sections': ChangeLogParent(
    rootTable: 'pre_dive_sessions',
    column: 'session_id',
  ),
  'service_records': ChangeLogParent(
    rootTable: 'equipment',
    column: 'equipment_id',
  ),
  'service_schedules': ChangeLogParent(
    rootTable: 'equipment',
    column: 'equipment_id',
  ),
  'sightings': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'site_features': ChangeLogParent(rootTable: 'dive_sites', column: 'site_id'),
  'site_hides': ChangeLogParent(rootTable: 'dive_sites', column: 'site_id'),
  'site_shares': ChangeLogParent(rootTable: 'dive_sites', column: 'site_id'),
  'site_site_types': ChangeLogParent(
    rootTable: 'dive_sites',
    column: 'site_id',
  ),
  'site_species': ChangeLogParent(rootTable: 'dive_sites', column: 'site_id'),
  'site_tags': ChangeLogParent(rootTable: 'dive_sites', column: 'site_id'),
  'tank_pressure_series': ChangeLogParent(
    rootTable: 'dives',
    column: 'dive_id',
  ),
  'tide_records': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_health_records': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'dive_energy_records': ChangeLogParent(rootTable: 'dives', column: 'dive_id'),
  'trip_checklist_items': ChangeLogParent(
    rootTable: 'trip_checklists',
    column: 'checklist_id',
  ),
  'trip_checklist_sections': ChangeLogParent(
    rootTable: 'trip_checklists',
    column: 'checklist_id',
  ),
  'trip_checklists': ChangeLogParent(rootTable: 'trips', column: 'trip_id'),
  'trip_courses': ChangeLogParent(rootTable: 'trips', column: 'trip_id'),
  'trip_cylinder_events': ChangeLogParent(
    rootTable: 'trip_cylinders',
    column: 'trip_cylinder_id',
  ),
  'trip_cylinders': ChangeLogParent(rootTable: 'trips', column: 'trip_id'),
  'trip_equipment': ChangeLogParent(rootTable: 'trips', column: 'trip_id'),
  'trip_hides': ChangeLogParent(rootTable: 'trips', column: 'trip_id'),
  'trip_itinerary_days': ChangeLogParent(rootTable: 'trips', column: 'trip_id'),
  'trip_shares': ChangeLogParent(rootTable: 'trips', column: 'trip_id'),
  'trip_site_wishes': ChangeLogParent(rootTable: 'trips', column: 'trip_id'),
  'trip_costs': ChangeLogParent(rootTable: 'trips', column: 'trip_id'),
  'trip_cost_dives': ChangeLogParent(
    rootTable: 'trip_costs',
    column: 'trip_cost_id',
  ),
  'weight_preset_entries': ChangeLogParent(
    rootTable: 'weight_presets',
    column: 'preset_id',
  ),
};

/// Sync bookkeeping, as SQL names. A test pins this to the conflict
/// catalogue's list, less `id`, which lives in a presentation file this
/// library may not import.
const Set<String> changeLogBookkeepingColumns = {
  'hlc',
  'device_id',
  'origin_device_id',
  'synced_at',
  'created_at',
  'updated_at',
};

/// Never written to the log, not even in a delete copy.
const Set<String> changeLogCredentialColumns = {
  'signing_private_key',
  'library_key',
  'spare_key',
  'credentials_ref',
  'credentials_host_id',
  'instance_token',
};

/// Device stamps that move without the diver doing anything, beyond the
/// groups [changeLogIgnoredColumns] already covers.
const Map<String, Set<String>> _ignoredStamps = {
  'dive_computers': {'last_dive_fingerprint', 'last_download_timestamp'},
  'dive_computer_connections': {'last_used_at'},
  'dive_data_sources': {'last_parsed_at'},
  'media_stores': {'last_sweep_at'},
  // The pre-v433 owner columns (issue #5272): a trigger folds anything
  // written to them into an owner link and clears them, so neither the
  // write nor the clearing is the diver's edit.
  'media': {'dive_id', 'site_id', 'trip_id', 'equipment_id', 'dive_center_id'},
  'documents': {
    'dive_id',
    'site_id',
    'trip_id',
    'equipment_id',
    'course_id',
    'certification_id',
    'buddy_id',
    'dive_center_id',
  },
};

/// Bookkeeping columns that also hold something the diver chose, so an
/// update to them is recorded and a revert writes them back. A dive's types
/// read back in `created_at` order, the first being its representative type,
/// so reordering them rewrites it in place (issue #4477).
const Map<String, Set<String>> _recordedBookkeeping = {
  'dive_dive_types': {'created_at'},
};

/// The columns an update does not record: bookkeeping, credentials, the fact
/// groups' columns and clocks, device-local columns and device stamps. A
/// diver's list arrangement is a fact group too: sorting is one of the most
/// frequent taps in the app, and an entry per sort would bury real edits.
Set<String> changeLogIgnoredColumns(String table) {
  final entity = columnJsonKey(table);
  final recorded = _recordedBookkeeping[table] ?? const <String>{};
  return {
    ...changeLogBookkeepingColumns.difference(recorded),
    ...changeLogCredentialColumns,
    ...?_ignoredStamps[table],
    for (final group in SyncFactGroups.of(entity)) ...{
      group.clockColumn,
      ...group.columns.values,
    },
    for (final key in deviceLocalSyncColumns[entity] ?? const <String>{})
      changeLogSqlName(key),
  };
}

/// Whether a delete copy leaves [column] out. A clock is never restored, and
/// a credential is never logged.
bool changeLogDeleteCopySkips(String column) =>
    column == 'hlc' ||
    column.endsWith('_hlc') ||
    changeLogCredentialColumns.contains(column);

/// Keys of the `settings` table that record how a list was left, for the
/// same reason [changeLogIgnoredColumns] leaves out a diver's list
/// arrangement, and `dive_incidents_shown_divers`, a copy of a choice the
/// logged `diver_settings.dive_detail_sections` column already records.
const Set<String> _displaySettingsKeys = {
  'media_library_view_mode',
  'media_library_sort',
  'equipment_arrangement',
  'dive_incidents_shown_divers',
};

/// Logged tables that never sync, so a restored row has no tombstone to clear
/// and no pending mark to take.
const Set<String> changeLogDeviceLocalTables = {
  'dive_energy_records',
  'dive_profile_series_history',
};

/// Machine tables whose updates are recorded, but only inside an operation
/// labelled with one of [changeLogSeriesUpdateLabels] (issue #4393), or one
/// from one of [changeLogSeriesUpdateSources].
///
/// Removing a source or a duplicate cylinder re-zeroes, promotes or moves
/// series rows in place. Without their old values a revert would bring back
/// the deleted rows beside series still shifted, which is a broken dive.
/// Downloads and analysis sweeps rewrite these large rows all the time and
/// nothing the diver did, so they stay out of the log. A promotion
/// also shifts photo placements along the re-zeroed timeline, so
/// media_enrichment is here too.
///
/// An editing sitting opts in as well (issue #4527): it moves readings
/// between cylinders, and dismisses safety findings, which are machine rows
/// the diver changes. Its History entry must revert every one, so
/// dive_safety_findings is here, limited by [changeLogOptInUpdateColumns].
/// A gear item's sitting dismisses its condition findings the same way, so
/// equipment_findings is here too (issue #4527, phase 3).
///
/// A series' lineage row goes when its series goes, so a revert that puts a
/// replaced series back needs the row back as well, or the series returns
/// with no place in the profile's history (issue #4848).
///
/// A combine moves a folded dive's Apple Health, active energy and tide
/// records onto the dive it keeps by rewriting their dive in place, so a revert that brings
/// the folded dive back must move them back too; only that column is
/// recorded ([changeLogOptInUpdateColumns]).
const Set<String> changeLogOptInUpdateTables = {
  'dive_energy_records',
  'dive_health_records',
  'dive_profile_series',
  'dive_profile_series_history',
  'dive_safety_findings',
  'equipment_findings',
  'media_enrichment',
  'tank_pressure_series',
  'tide_records',
};

/// Opt-in tables whose update records only these columns. A finding is
/// written once by the safety review, except dismissed_at, which the diver
/// toggles; a review recomputed while a sitting is being saved must not log
/// its other columns. A health, energy or tide record is machine data and
/// only changes dive when a combine moves it.
const Map<String, Set<String>> changeLogOptInUpdateColumns = {
  'dive_energy_records': {'dive_id'},
  'dive_health_records': {'dive_id'},
  'dive_safety_findings': {'dismissed_at'},
  'equipment_findings': {'dismissed_at'},
  'tide_records': {'dive_id'},
};

/// Whether an opted-in operation keeps the delete copies of [table]'s rows
/// while their record lives, as well as its updates. A table whose opt-in
/// is limited to some columns ([changeLogOptInUpdateColumns]) keeps its
/// updates only: a review deleting a finding that stopped firing is a
/// sweep, not the diver's change. Active energy is the exception: removing a
/// watch's recording or separating a combined dive deletes values nothing
/// can make again.
bool changeLogOptInKeepsDeletes(String table) =>
    changeLogOptInUpdateTables.contains(table) &&
    (!changeLogOptInUpdateColumns.containsKey(table) ||
        table == 'dive_energy_records');

/// Whether an opted-in operation notes the rows it adds to [table], so its
/// revert takes them away: a re-parse replaces a series with a new one
/// rather than rewriting it (issue #4848). A device-local table's row is a
/// series' lineage, keyed by its series, and goes when the series goes, so
/// only the delete copies and updates of such a table are kept.
bool changeLogOptInLogsInserts(String table) =>
    changeLogOptInKeepsDeletes(table) &&
    !changeLogDeviceLocalTables.contains(table);

/// The columns that name one reading of a machine table whose rows an
/// opted-in operation replaces: a source's strand on a dive, or its
/// pressure curve on a tank. A row with no source is named by its
/// `computer_id` as well; a computer delete clears that column on a row that
/// keeps its source, so it is not part of the name otherwise. A manual edit
/// is never a reading.
///
/// A replaced row does not return while a newer reading stays, which a later
/// re-parse of the same source wrote, or the dive would show two strands of
/// one computer. A new row stays while the row it replaced cannot return, or
/// the source would have none (issue #4848). Each table also has
/// `computer_id` and `created_at`, and the dive comes first so the lookup
/// uses the table's dive index.
const Map<String, List<String>> changeLogReadingColumns = {
  'dive_profile_series': ['dive_id', 'source_id'],
  'tank_pressure_series': ['dive_id', 'tank_id', 'source_id'],
};

/// Machine columns an entry lists, for any operation: what a diver changes
/// on a machine row (issue #4527). Every other machine row and column stays
/// out of the entry and is kept only for a revert or a restore.
const Map<String, Set<String>> changeLogShownMachineColumns = {
  'dive_safety_findings': {'dismissed_at'},
  'equipment_findings': {'dismissed_at'},
  'tank_pressure_series': {'tank_id'},
};

/// Tables of [changeLogShownMachineColumns] whose rows go back only with
/// the whole entry, never one field at a time: readings move between
/// cylinders in pairs, so reverting one series alone would leave both on
/// one cylinder and none on the other.
const Set<String> changeLogRevertsWithEntryOnly = {'tank_pressure_series'};

/// Columns of one table that one save writes together and that only make
/// sense together, so undoing either field of an entry undoes both. The
/// Dive Details order and its customised mark (issue #5940): taking back a
/// drag must also hand the order back to the default.
const Map<String, List<Set<String>>> _revertedTogether = {
  'diver_settings': [
    {'dive_detail_sections', 'dive_detail_order_customised'},
  ],
};

/// The columns undoing [column] of a [table] record takes back: [column]
/// itself, with any column it pairs with.
Set<String> changeLogColumnsRevertedWith(String table, String column) {
  for (final group in _revertedTogether[table] ?? const <Set<String>>[]) {
    if (group.contains(column)) return group;
  }
  return {column};
}

/// The start of an editing sitting's label, `RecordEditLabel.prefix` and its
/// separator.
const String changeLogRecordEditLabelStart = '${RecordEditLabel.prefix}:';

/// Whether an operation with [label] from [source] records updates to
/// [changeLogOptInUpdateTables]: one of [changeLogSeriesUpdateLabels], one
/// of [changeLogSeriesUpdateSources], or an editing sitting.
bool changeLogOptsInMachineRows({
  required String? label,
  required String source,
}) =>
    changeLogSeriesUpdateLabels.contains(label) ||
    changeLogSeriesUpdateSources.contains(source) ||
    (label?.startsWith(changeLogRecordEditLabelStart) ?? false);

/// The operation labels that record updates to [changeLogOptInUpdateTables].
/// Kept equal to `ChangeLogLabels.removeSource`,
/// `ChangeLogLabels.removeDuplicateCylinders`,
/// `ChangeLogLabels.updatePlannedDives`, `ChangeLogLabels.reparse` and
/// `ChangeLogLabels.resync`, which this file cannot import. The planner's
/// Update planned dives rewrites a planned entry's profile in place, so its
/// revert needs the old samples too (issue #4203). A re-parse the diver asked
/// for replaces a source's profile and pressure series, so its revert needs
/// the old ones back and the new ones gone (issue #4848), and a resync from
/// the original file does the same from the file (issue #5518).
///
/// Also `ChangeLogLabels.splitDive`, `ChangeLogLabels.merge` and
/// `ChangeLogLabels.undoMerge`. A split promotes and re-zeroes the series
/// that stay when the primary leaves, and an uncombine trims the series the
/// dive keeps by replacing them, so without their old rows a revert leaves
/// two primary profiles on shifted samples, or the trimmed series in place
/// of the whole one. A combine copies the folded dive's series onto the
/// dive it keeps and stamps that dive's own with its computer, which a
/// revert must take away and clear. Its undo writes the same rows back, so
/// reverting the undo needs them as well. Other merges (tags, sites,
/// divers, gear, computers) share the label; a computer merge rewrites the
/// computer of series rows, which its revert then puts back too.
///
/// And `ChangeLogLabels.databaseRepair`: a repair demotes a profile that
/// repeats another and links series to the source it adds, and undoing it
/// must show the profile again (issue #6053).
///
/// And `ChangeLogLabels.setPrimarySource`: the switch demotes one profile and
/// promotes another, and its undo must swap them back (issue #6318).
const Set<String> changeLogSeriesUpdateLabels = {
  'remove_source',
  'remove_duplicate_cylinders',
  'update_planned_dives',
  'reparse',
  'resync',
  'split_dive',
  'merge',
  'undo_merge',
  'database_repair',
  'set_primary_source',
};

/// The operation sources that record updates to [changeLogOptInUpdateTables]
/// whatever their label. An agent's change set is labelled with its own free
/// text, so no label could opt it in, and rewriting a planned entry's
/// profile in place must revert with the rest of the set (issue #4203).
///
/// A revert too (issue #4527): it writes back only what was logged, so the
/// machine rows it puts back are exactly those an opted-in operation
/// recorded, and its own entry must hold them to be reverted in turn. A
/// sitting that only dismissed a finding would otherwise leave a revert
/// with no events, which the settler deletes.
///
/// Kept equal to `ChangeLogSource.agent.name` and `ChangeLogSource.revert
/// .name`, which this file cannot import.
const Set<String> changeLogSeriesUpdateSources = {'agent', 'revert'};

/// Machine tables whose row belongs to another row besides its root, by
/// column and that row's table. Such a row's delete copy is kept when that
/// row has gone, even with the root alive: reverting a deleted tank must
/// bring its pressure curve back.
const Map<String, Map<String, String>> changeLogMachineOwners = {
  'tank_pressure_series': {
    'tank_id': 'dive_tanks',
    'source_id': 'dive_data_sources',
  },
  'dive_profile_series': {'source_id': 'dive_data_sources'},
  'media_enrichment': {'media_id': 'media'},
};

/// An extra trigger guard for tables where some rows are not user data, or
/// null. [prefix] is `OLD` or `NEW`.
String? changeLogRowGuard(String table, String prefix) {
  if (table != 'settings') return null;
  final keys = ({
    ...deviceLocalSettingsKeys,
    ..._displaySettingsKeys,
  }.toList()..sort()).map((key) => "'$key'").join(', ');
  return '$prefix."key" NOT IN ($keys)';
}

/// The SQL name of a JSON key, the inverse of [columnJsonKey].
String changeLogSqlName(String jsonKey) => jsonKey.replaceAllMapped(
  RegExp('[A-Z]'),
  (match) => '_${match[0]!.toLowerCase()}',
);
