/// The tables a view-only browser may always write (issue #4165): the ones
/// that never sync, so nothing in them is the diver's logbook. Bookkeeping
/// of sync, the change log, and results kept for speed.
///
/// A test compares this list with the schema. A new table is refused until
/// it is added here on purpose, and one that syncs does not belong here.
const viewOnlyOpenTables = <String>{
  'cached_regions',
  'change_log_context',
  'change_log_events',
  'change_log_fields',
  'change_log_operations',
  'deletion_log',
  'dive_deco_status',
  'dive_derived_metrics',
  'dive_energy_exports',
  'dive_energy_records',
  'dive_profile_series_history',
  'dive_sensor_summaries',
  'equipment_condition_reviews',
  'equipment_service_status',
  'gps_track_points_local',
  'held_media',
  'local_publish_states',
  'media_fetch_diagnostics',
  'media_repair_log',
  'media_subscription_state',
  'nearby_peers',
  'network_credential_hosts',
  'open_check',
  'pending_photo_suggestions',
  'scheduled_notifications',
  'shared_document_states',
  'shared_libraries',
  'shared_library_backups',
  'shared_library_members',
  'shared_site_states',
  'shared_site_suggestions',
  'sync_metadata',
  'sync_peer_cursors',
  'sync_records',
};
