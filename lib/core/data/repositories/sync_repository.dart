import 'dart:math' show min;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_mark_status.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/device_local_fields.dart';
import 'package:submersion/core/services/sync/sync_fact_groups.dart';
import 'package:submersion/core/services/sync/changeset_log/publish_state_store.dart';
import 'package:submersion/core/services/sync/event_scope_tombstone.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';

/// Sync status for individual records
enum SyncStatus { synced, pending, conflict }

/// Cloud provider types
enum CloudProviderType { icloud, googledrive, s3, dropbox, webdav, git }

/// Repository for managing sync metadata and tracking
class SyncRepository {
  SyncRepository({AppDatabase? database}) : _database = database;

  final AppDatabase? _database;
  AppDatabase get _db => _database ?? DatabaseService.instance.database;
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(SyncRepository);

  static const String _globalMetadataId = 'global';

  /// Conflict-capable syncable entities that carry an `hlc` column, mapped to
  /// their SQLite table name and primary-key column. markRecordPending stamps
  /// a fresh Hybrid Logical Clock onto these rows so cross-device merges can
  /// order edits correctly under wall-clock skew. Entities not listed here
  /// (append-only tables) fall back to updatedAt ordering.
  ///
  /// MUST cover every table declaring an `hlc` column: an omission is silent
  /// (`_stampHlc` no-ops on an unknown entity type), leaves the column NULL,
  /// and the incremental export's `hlc > watermark` filter then excludes the
  /// row from every changeset forever. `sync_hlc_target_registration_test`
  /// asserts this against the live schema.
  @visibleForTesting
  static const Map<String, ({String table, String pk})> hlcTargets = {
    'divers': (table: 'divers', pk: 'id'),
    'diverSettings': (table: 'diver_settings', pk: 'id'),
    'buddies': (table: 'buddies', pk: 'id'),
    'mediaStores': (table: 'media_stores', pk: 'id'),
    'connectedAccounts': (table: 'connected_accounts', pk: 'id'),
    'mediaSubscriptions': (table: 'media_subscriptions', pk: 'id'),
    'diveCenters': (table: 'dive_centers', pk: 'id'),
    'trips': (table: 'trips', pk: 'id'),
    'liveaboardDetails': (table: 'liveaboard_detail_records', pk: 'id'),
    'itineraryDays': (table: 'trip_itinerary_days', pk: 'id'),
    'tripDayWeather': (table: 'trip_day_weather', pk: 'id'),
    'tripSiteWishes': (table: 'trip_site_wishes', pk: 'id'),
    'tripCourses': (table: 'trip_courses', pk: 'id'),
    'siteTypeDiveTypes': (table: 'site_type_dive_types', pk: 'id'),
    'tripCosts': (table: 'trip_costs', pk: 'id'),
    'tripCylinders': (table: 'trip_cylinders', pk: 'id'),
    'tripCylinderEvents': (table: 'trip_cylinder_events', pk: 'id'),
    'importedFiles': (table: 'imported_files', pk: 'id'),
    'diveProfileSeries': (table: 'dive_profile_series', pk: 'id'),
    'tankPressureSeries': (table: 'tank_pressure_series', pk: 'id'),
    'checklistTemplates': (table: 'checklist_templates', pk: 'id'),
    'checklistTemplateItems': (table: 'checklist_template_items', pk: 'id'),
    'tripChecklistItems': (table: 'trip_checklist_items', pk: 'id'),
    // Multiple checklists per trip (v336, issue #3356), the parent of
    // tripChecklistSections/tripChecklistItems below.
    'tripChecklists': (table: 'trip_checklists', pk: 'id'),
    // Section tables for checklists/pre-dive (v297-300, issue #3360), fully
    // wired for sync (SyncData, mergeOrder, parentRefs, conflict_reference
    // labels) alongside their item tables.
    'tripChecklistSections': (table: 'trip_checklist_sections', pk: 'id'),
    'checklistTemplateSections': (
      table: 'checklist_template_sections',
      pk: 'id',
    ),
    'preDiveChecklistTemplateSections': (
      table: 'pre_dive_checklist_template_sections',
      pk: 'id',
    ),
    'preDiveSessionSections': (table: 'pre_dive_session_sections', pk: 'id'),
    'preDiveChecklistTemplates': (
      table: 'pre_dive_checklist_templates',
      pk: 'id',
    ),
    'preDiveChecklistTemplateItems': (
      table: 'pre_dive_checklist_template_items',
      pk: 'id',
    ),
    'preDiveSessions': (table: 'pre_dive_sessions', pk: 'id'),
    'preDiveSessionItems': (table: 'pre_dive_session_items', pk: 'id'),
    'gpsTracks': (table: 'gps_tracks', pk: 'id'),
    'navTracks': (table: 'nav_tracks', pk: 'id'),
    'siteFeatures': (table: 'site_features', pk: 'id'),
    'divePlanSeries': (table: 'dive_plan_series', pk: 'id'),
    'divePlans': (table: 'dive_plans', pk: 'id'),
    'diveScenarios': (table: 'dive_scenarios', pk: 'id'),
    'divePlanTanks': (table: 'dive_plan_tanks', pk: 'id'),
    'divePlanSegments': (table: 'dive_plan_segments', pk: 'id'),
    'divePlanMissions': (table: 'dive_plan_missions', pk: 'id'),
    'divePlanMissionLegs': (table: 'dive_plan_mission_legs', pk: 'id'),
    'divePlanMissionMembers': (table: 'dive_plan_mission_members', pk: 'id'),
    'equipment': (table: 'equipment', pk: 'id'),
    'equipmentSets': (table: 'equipment_sets', pk: 'id'),
    'buddyGroups': (table: 'buddy_groups', pk: 'id'),
    // The equipmentSetItems junction is deliberately absent: it has no hlc
    // column and rides the parent set's clock (see _exportEquipmentSetItems).
    // Geofences are first-class rows with their own id and hlc, so they carry
    // their own clock.
    'equipmentSetGeofences': (table: 'equipment_set_geofences', pk: 'id'),
    'equipmentAttributes': (table: 'equipment_attributes', pk: 'id'),
    'equipmentComponents': (table: 'equipment_components', pk: 'id'),
    'cylinderPairings': (table: 'cylinder_pairings', pk: 'id'),
    'cylinderConfigs': (table: 'cylinder_configs', pk: 'id'),
    'cylinderConfigItems': (table: 'cylinder_config_items', pk: 'id'),
    'diveTypes': (table: 'dive_types', pk: 'id'),
    'siteTypes': (table: 'site_types', pk: 'id'),
    'diveRoles': (table: 'dive_roles', pk: 'id'),
    'customCertificationAgencies': (
      table: 'custom_certification_agencies',
      pk: 'id',
    ),
    'customCertificationLevels': (
      table: 'custom_certification_levels',
      pk: 'id',
    ),
    'diverWeightEntries': (table: 'diver_weight_entries', pk: 'id'),
    'diverHealthMeasurements': (table: 'diver_health_measurements', pk: 'id'),
    'tankPresets': (table: 'tank_presets', pk: 'id'),
    'weightPresets': (table: 'weight_presets', pk: 'id'),
    // weightPresetEntries has no hlc column and rides the parent preset's
    // clock (see _exportWeightPresetEntries), like the equipmentSetItems
    // junction above.
    'diveComputers': (table: 'dive_computers', pk: 'id'),
    'transmitters': (table: 'transmitters', pk: 'id'),
    'cylinderFills': (table: 'cylinder_fills', pk: 'id'),
    'connectionMaps': (table: 'connection_maps', pk: 'id'),
    'chartPresets': (table: 'chart_presets', pk: 'id'),
    'savedQueries': (table: 'saved_queries', pk: 'id'),
    'rules': (table: 'rules', pk: 'id'),
    'ruleRuns': (table: 'rule_runs', pk: 'id'),
    'ruleRunChanges': (table: 'rule_run_changes', pk: 'id'),
    'insightObservationDismissals': (
      table: 'insight_observation_dismissals',
      pk: 'id',
    ),
    'speciesCovers': (table: 'species_covers', pk: 'id'),
    'speciesPractice': (table: 'species_practice', pk: 'id'),
    'tags': (table: 'tags', pk: 'id'),
    'courses': (table: 'courses', pk: 'id'),
    'courseInstructors': (table: 'course_instructors', pk: 'id'),
    // HLC merge-root only: the courseRequirementDives junction is clockless
    // and rides the parent requirement's hlc (equipment_set_items pattern).
    'courseRequirements': (table: 'course_requirements', pk: 'id'),
    'dives': (table: 'dives', pk: 'id'),
    'diveSites': (table: 'dive_sites', pk: 'id'),
    'certifications': (table: 'certifications', pk: 'id'),
    'documents': (table: 'documents', pk: 'id'),
    'documentPages': (table: 'document_pages', pk: 'id'),
    'serviceRecords': (table: 'service_records', pk: 'id'),
    'serviceKinds': (table: 'service_kinds', pk: 'id'),
    // Editing a schedule never touches the parent equipment row, so a
    // clockless child riding the parent's hlc would never replicate; the
    // schedule needs its own clock.
    'serviceSchedules': (table: 'service_schedules', pk: 'id'),
    // Certification currency (issue #2267). Each carries its own clock for
    // the serviceSchedules reason: editing a pref or logging an event never
    // touches the certification row.
    'certificationCurrencyRules': (
      table: 'certification_currency_rules',
      pk: 'id',
    ),
    'certificationCurrencyPrefs': (
      table: 'certification_currency_prefs',
      pk: 'id',
    ),
    'certificationCurrencyEvents': (
      table: 'certification_currency_events',
      pk: 'id',
    ),
    'settings': (table: 'settings', pk: 'key'),
    'csvPresets': (table: 'csv_presets', pk: 'id'),
    'viewConfigs': (table: 'view_configs', pk: 'id'),
    'media': (table: 'media', pk: 'id'),
    'mediaEnrichment': (table: 'media_enrichment', pk: 'id'),
    'mediaSpecies': (table: 'media_species', pk: 'id'),
    'mediaPeople': (table: 'media_people', pk: 'id'),
    'mediaDiverDismissals': (table: 'media_diver_dismissals', pk: 'id'),
    // Marine life results (v381, issue #4876). A run is one per media.
    'mediaIdentificationRuns': (
      table: 'media_identification_runs',
      pk: 'media_id',
    ),
    'mediaIdentifications': (table: 'media_identifications', pk: 'id'),
    'mediaIdentificationCrops': (table: 'media_identification_crops', pk: 'id'),
    'species': (table: 'species', pk: 'id'),
    'fieldPresets': (table: 'field_presets', pk: 'id'),
    'qualityFindings': (table: 'quality_findings', pk: 'id'),
    'emergencyChambers': (table: 'emergency_chambers', pk: 'id'),
    'incidents': (table: 'incidents', pk: 'id'),
    // v202: gear check-ins. The serializer wires them in the condition
    // findings phase; registering the clock target now keeps the hlc census
    // honest about the table carrying a clock column.
    'equipmentObservations': (table: 'equipment_observations', pk: 'id'),
    // equipment_findings has no hlc (it rides on the equipment row's clock)
    // and equipment_condition_reviews is device-local: neither belongs here.
    'mediaSmartAlbums': (table: 'media_smart_albums', pk: 'id'),
    // v210: the children exported through their parent
    // (SyncDataSerializer.parentGatedChildEntities). Their merge refuses a
    // remote copy strictly older than the local one. The three gear
    // junctions are keyed by two columns; see [compositeHlcKeys].
    'diveTanks': (table: 'dive_tanks', pk: 'id'),
    'diveEquipment': (table: 'dive_equipment', pk: 'dive_id'),
    'divePlanEquipment': (table: 'dive_plan_equipment', pk: 'plan_id'),
    'diveWeights': (table: 'dive_weights', pk: 'id'),
    'equipmentSetItems': (table: 'equipment_set_items', pk: 'set_id'),
    'diveBuddies': (table: 'dive_buddies', pk: 'id'),
    'courseRequirementDives': (table: 'course_requirement_dives', pk: 'id'),
    'tripCostDives': (table: 'trip_cost_dives', pk: 'id'),
    'diveTags': (table: 'dive_tags', pk: 'id'),
    'diveDiveTypes': (table: 'dive_dive_types', pk: 'id'),
    'diveCourses': (table: 'dive_courses', pk: 'id'),
    'weightPresetEntries': (table: 'weight_preset_entries', pk: 'id'),
    'equipmentSetIncludes': (table: 'equipment_set_includes', pk: 'id'),
    'equipmentSetWeightPresets': (
      table: 'equipment_set_weight_presets',
      pk: 'id',
    ),
    'equipmentSetCylinderConfigs': (
      table: 'equipment_set_cylinder_configs',
      pk: 'id',
    ),
    'diveCenterGearNotes': (table: 'dive_center_gear_notes', pk: 'id'),
    'diveCenterPrices': (table: 'dive_center_prices', pk: 'id'),
    'tideRecords': (table: 'tide_records', pk: 'id'),
    'diveHealthRecords': (table: 'dive_health_records', pk: 'id'),
    'sightings': (table: 'sightings', pk: 'id'),
    'diveCustomFields': (table: 'dive_custom_fields', pk: 'id'),
    'diveDataSources': (table: 'dive_data_sources', pk: 'id'),
    'siteSpecies': (table: 'site_species', pk: 'id'),
    'siteSiteTypes': (table: 'site_site_types', pk: 'id'),
    'diveDiverRoles': (table: 'dive_diver_roles', pk: 'id'),
    'diveBuddyRoles': (table: 'dive_buddy_roles', pk: 'id'),
    'siteTags': (table: 'site_tags', pk: 'id'),
    'equipmentTags': (table: 'equipment_tags', pk: 'id'),
    'mediaTags': (table: 'media_tags', pk: 'id'),
    'mediaEquipment': (table: 'media_equipment', pk: 'id'),
    'mediaOwnerLinks': (table: 'media_owner_links', pk: 'id'),
    'documentOwnerLinks': (table: 'document_owner_links', pk: 'id'),
    'documentTags': (table: 'document_tags', pk: 'id'),
    'diveCenterTags': (table: 'dive_center_tags', pk: 'id'),
    'buddyGroupMembers': (table: 'buddy_group_members', pk: 'id'),
    'buddyTags': (table: 'buddy_tags', pk: 'id'),
    'equipmentShares': (table: 'equipment_shares', pk: 'id'),
    'tripEquipment': (table: 'trip_equipment', pk: 'id'),
    'diveComputerConnections': (table: 'dive_computer_connections', pk: 'id'),
    'sharedLibraryMemberships': (table: 'shared_library_memberships', pk: 'id'),
    'librarySiteNotes': (table: 'library_site_notes', pk: 'id'),
    'tripHides': (table: 'trip_hides', pk: 'id'),
    'siteHides': (table: 'site_hides', pk: 'id'),
    'tripShares': (table: 'trip_shares', pk: 'id'),
    'siteShares': (table: 'site_shares', pk: 'id'),
    'equipmentOwnershipEvents': (table: 'equipment_ownership_events', pk: 'id'),
    'equipmentLocations': (table: 'equipment_locations', pk: 'id'),
    'equipmentLocationMoves': (table: 'equipment_location_moves', pk: 'id'),
    'diveProfileEvents': (table: 'dive_profile_events', pk: 'id'),
    'diveSafetyReviews': (table: 'dive_safety_reviews', pk: 'dive_id'),
    'diveSafetyFindings': (table: 'dive_safety_findings', pk: 'id'),
    'gasSwitches': (table: 'gas_switches', pk: 'id'),
  };

  // ============================================================================
  // Sync Metadata Operations
  // ============================================================================

  /// Get the global sync metadata (creates if not exists)
  Future<SyncMetadataData> getOrCreateMetadata() async {
    try {
      final query = _db.select(_db.syncMetadata)
        ..where((t) => t.id.equals(_globalMetadataId));

      SyncMetadataData? existing;
      try {
        existing = await query.getSingleOrNull();
      } catch (e, stackTrace) {
        _log.warning(
          'Sync metadata read failed, attempting repair',
          error: e,
          stackTrace: stackTrace,
        );
        await _repairSyncMetadataRow();
        existing = await query.getSingleOrNull();
      }
      if (existing != null) return existing;

      // Create new metadata with a unique device ID. The seed uses
      // insertOrIgnore because getSingleOrNull above and this insert are not
      // atomic: on a fresh database two callers race to seed the 'global' row
      // (the launch reconcile via getDeviceId and the Cloud Sync page via
      // getLastSyncTime). Without insertOrIgnore the loser throws
      // SqliteException(1555) UNIQUE constraint failed, which the page surfaces
      // as "Failed to load sync state". First writer wins; the loser is a
      // no-op and re-reads the winning row below.
      final now = DateTime.now().millisecondsSinceEpoch;
      final deviceId = _uuid.v4();

      await _db
          .into(_db.syncMetadata)
          .insert(
            SyncMetadataCompanion(
              id: const Value(_globalMetadataId),
              deviceId: Value(deviceId),
              syncVersion: const Value(1),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
            mode: InsertMode.insertOrIgnore,
          );

      _log.info('Created sync metadata with deviceId: $deviceId');

      return (await query.getSingle());
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get or create sync metadata',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> _repairSyncMetadataRow() async {
    final rows = await _db
        .customSelect(
          '''
      SELECT id, device_id, sync_version, created_at, updated_at
      FROM sync_metadata
      WHERE id = ?
      ''',
          variables: [Variable.withString(_globalMetadataId)],
        )
        .get();

    if (rows.isEmpty) return;

    final row = rows.first.data;
    final now = DateTime.now().millisecondsSinceEpoch;
    final rawDeviceId = row['device_id'];
    final rawSyncVersion = row['sync_version'];
    final rawCreatedAt = row['created_at'];
    final rawUpdatedAt = row['updated_at'];

    final needsRepair =
        rawDeviceId == null ||
        rawDeviceId is! String ||
        rawDeviceId.isEmpty ||
        rawSyncVersion == null ||
        rawSyncVersion is! int ||
        rawCreatedAt == null ||
        rawCreatedAt is! int ||
        rawUpdatedAt == null ||
        rawUpdatedAt is! int;

    if (!needsRepair) return;

    final deviceId = rawDeviceId is String && rawDeviceId.isNotEmpty
        ? rawDeviceId
        : _uuid.v4();
    final syncVersion = rawSyncVersion is int ? rawSyncVersion : 1;
    final createdAt = rawCreatedAt is int ? rawCreatedAt : now;
    final updatedAt = rawUpdatedAt is int ? rawUpdatedAt : now;

    await _db.customStatement(
      '''
      UPDATE sync_metadata
      SET device_id = ?, sync_version = ?, created_at = ?, updated_at = ?
      WHERE id = ?
      ''',
      [deviceId, syncVersion, createdAt, updatedAt, _globalMetadataId],
    );
  }

  /// Get the device ID for this installation
  Future<String> getDeviceId() async {
    final metadata = await getOrCreateMetadata();
    return metadata.deviceId;
  }

  /// Whether this database has ever taken part in a sync.
  ///
  /// True as soon as anything sync-related has been recorded: a baseline
  /// timestamp, an accepted library epoch, a remote file reference, a sync
  /// record, a tombstone, a peer cursor or a publish state.
  ///
  /// False only for a database that has never synced. On a launch whose
  /// out-of-database anchors name some other install, that is the signature of
  /// a fresh install rather than a restore; see
  /// [SyncInitializer.reconcileDeviceIdentity].
  ///
  /// Deliberately does NOT count [SyncMetadataData.syncProvider], which merely
  /// names a chosen backend and is set before any sync has run.
  Future<bool> hasSyncHistory() async {
    final metadata = await getOrCreateMetadata();
    if (metadata.lastSyncTimestamp != null) return true;
    // Accepting a library epoch, or holding a remote file reference, both mean
    // this database has taken part in a sync even when no baseline survives.
    if (metadata.lastAcceptedEpochId != null) return true;
    if (metadata.remoteFileId != null) return true;
    if (await _hasAnyRow(_db.syncRecords)) return true;
    if (await _hasAnyRow(_db.deletionLog)) return true;
    if (await _hasAnyRow(_db.syncPeerCursors)) return true;
    if (await _hasAnyRow(_db.localPublishStates)) return true;
    return false;
  }

  /// True if [table] holds at least one row. Uses a LIMIT 1 select rather than
  /// a COUNT so the check stops at the first row on a large table.
  Future<bool> _hasAnyRow<T extends HasResultSet, R>(
    ResultSetImplementation<T, R> table,
  ) async {
    final row = await (_db.select(table)..limit(1)).getSingleOrNull();
    return row != null;
  }

  /// Get this database's instance token, or null if none has been set yet
  /// (rows predating the column, or a freshly created/restored database).
  Future<String?> getInstanceToken() async {
    final metadata = await getOrCreateMetadata();
    return metadata.instanceToken;
  }

  /// Generate and persist a fresh instance token, returning it.
  ///
  /// Rotating the token on each launch is what lets a later restore of an older
  /// backup be detected even when the device id is unchanged: the backup
  /// carries a superseded token that no longer matches the copy mirrored
  /// outside the database. See [SyncInitializer.reconcileDeviceIdentity].
  Future<String> rotateInstanceToken() async {
    await getOrCreateMetadata();
    final token = _uuid.v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    await (_db.update(
      _db.syncMetadata,
    )..where((t) => t.id.equals(_globalMetadataId))).write(
      SyncMetadataCompanion(instanceToken: Value(token), updatedAt: Value(now)),
    );
    return token;
  }

  /// Get the last sync timestamp.
  ///
  /// With [forProvider], the cursor is returned only if it was minted against
  /// that provider (or is a legacy unstamped cursor). A cursor belonging to a
  /// different backend reads as null -- "never synced here" -- so first
  /// contact with a switched backend stays detectable. Pass null only for
  /// display contexts that want the raw timestamp regardless of backend.
  Future<DateTime?> getLastSyncTime({String? forProvider}) async {
    final metadata = await getOrCreateMetadata();
    if (metadata.lastSyncTimestamp == null) return null;
    if (forProvider != null &&
        metadata.lastSyncProvider != null &&
        metadata.lastSyncProvider != forProvider) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(metadata.lastSyncTimestamp!);
  }

  /// Update the last sync timestamp, stamping the provider it was minted
  /// against. [providerId] should only be omitted by legacy-path tests; every
  /// production writer knows its provider.
  Future<void> updateLastSyncTime(
    DateTime syncTime, {
    String? providerId,
  }) async {
    try {
      await getOrCreateMetadata();
      final now = DateTime.now().millisecondsSinceEpoch;

      await (_db.update(
        _db.syncMetadata,
      )..where((t) => t.id.equals(_globalMetadataId))).write(
        SyncMetadataCompanion(
          lastSyncTimestamp: Value(syncTime.millisecondsSinceEpoch),
          lastSyncProvider: Value(providerId),
          updatedAt: Value(now),
        ),
      );

      _log.info('Updated last sync time to: $syncTime');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update last sync time',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Claim a legacy (unstamped) cursor for [providerId]. Used at backend
  /// switch time: an unstamped cursor is valid for any provider, so without
  /// claiming it for the backend it was actually minted against, switching
  /// right after upgrading would carry it to the new backend.
  /// No-op when the cursor is absent or already stamped.
  Future<void> stampLegacyCursorProvider(String providerId) async {
    final metadata = await getOrCreateMetadata();
    if (metadata.lastSyncTimestamp == null) return;
    if (metadata.lastSyncProvider != null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await (_db.update(
      _db.syncMetadata,
    )..where((t) => t.id.equals(_globalMetadataId))).write(
      SyncMetadataCompanion(
        lastSyncProvider: Value(providerId),
        updatedAt: Value(now),
      ),
    );
  }

  /// Retires the cursor minted against [providerId], for a switch to another
  /// account of the same kind: its time still reads as the last sync, but
  /// `getLastSyncTime(forProvider: providerId)` reads null, so the new
  /// account's first sync is first contact (the Combine check runs, and no
  /// cursor from the old account is reused). Where the old account's log
  /// stood goes too: this device publishes its library in full to the new
  /// one, even a library it took over and so never published as its own.
  Future<void> retireCursor(String providerId) async {
    await (_db.delete(
      _db.syncPeerCursors,
    )..where((t) => t.provider.equals(providerId))).go();
    await (_db.delete(
      _db.localPublishStates,
    )..where((t) => t.provider.equals(providerId))).go();
    final metadata = await getOrCreateMetadata();
    if (metadata.lastSyncTimestamp == null) return;
    final stamped = metadata.lastSyncProvider;
    if (stamped != null && stamped != providerId) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await (_db.update(
      _db.syncMetadata,
    )..where((t) => t.id.equals(_globalMetadataId))).write(
      SyncMetadataCompanion(
        lastSyncProvider: Value('$providerId:retired'),
        updatedAt: Value(now),
      ),
    );
  }

  /// Set the cloud provider. Clearing it (null) also clears the sync
  /// account selection; setting a bare type leaves any account id in place
  /// (the account-aware writer is [setSyncAccount]).
  Future<void> setCloudProvider(CloudProviderType? provider) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;

      await (_db.update(
        _db.syncMetadata,
      )..where((t) => t.id.equals(_globalMetadataId))).write(
        SyncMetadataCompanion(
          syncProvider: Value(provider?.name),
          syncAccountId: provider == null
              ? const Value(null)
              : const Value.absent(),
          updatedAt: Value(now),
        ),
      );

      _log.info('Set cloud provider to: ${provider?.name}');
      // Selection changed: let account-derived UI (pending-setup routes)
      // recompute while Settings stays mounted.
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set cloud provider',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Selects the connected account driving sync. Writes the provider name
  /// too so pre-account readers (and a rollback build) keep working.
  Future<void> setSyncAccount({
    required String accountId,
    required CloudProviderType providerType,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await (_db.update(
      _db.syncMetadata,
    )..where((t) => t.id.equals(_globalMetadataId))).write(
      SyncMetadataCompanion(
        syncProvider: Value(providerType.name),
        syncAccountId: Value(accountId),
        updatedAt: Value(now),
      ),
    );
    SyncEventBus.notifyLocalChange();
  }

  /// The connected account driving sync, or null pre-account-migration or
  /// when no provider is selected.
  Future<String?> getSyncAccountId() async {
    final metadata = await getOrCreateMetadata();
    return metadata.syncAccountId;
  }

  /// Get the current cloud provider
  Future<CloudProviderType?> getCloudProvider() async {
    final metadata = await getOrCreateMetadata();
    if (metadata.syncProvider == null) return null;

    // A name this build does not know (a newer build's backend) reads as no
    // provider, never as a different one.
    return CloudProviderType.values
        .where((e) => e.name == metadata.syncProvider)
        .firstOrNull;
  }

  /// Set the remote file ID for the sync file
  Future<void> setRemoteFileId(String? fileId) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;

      await (_db.update(
        _db.syncMetadata,
      )..where((t) => t.id.equals(_globalMetadataId))).write(
        SyncMetadataCompanion(
          remoteFileId: Value(fileId),
          updatedAt: Value(now),
        ),
      );

      _log.info('Set remote file ID');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set remote file ID',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get the remote file ID
  Future<String?> getRemoteFileId() async {
    final metadata = await getOrCreateMetadata();
    return metadata.remoteFileId;
  }

  /// The library epoch this device last accepted, or null in the pre-epoch
  /// world. Dual-anchored with LibraryEpochStore's SharedPreferences mirror.
  Future<String?> getLastAcceptedEpochId() async {
    final metadata = await getOrCreateMetadata();
    return metadata.lastAcceptedEpochId;
  }

  Future<void> setLastAcceptedEpochId(String? epochId) async {
    try {
      await getOrCreateMetadata();
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(
        _db.syncMetadata,
      )..where((t) => t.id.equals(_globalMetadataId))).write(
        SyncMetadataCompanion(
          lastAcceptedEpochId: Value(epochId),
          updatedAt: Value(now),
        ),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set last accepted epoch id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Sync Records Operations
  // ============================================================================

  /// Mark a record as pending sync
  /// Set [stampClock] false to open the pending gate without touching any
  /// clock, for a caller that has already written the clocks it wants. The
  /// retirement replay does this: it chose per-row whether the row clock
  /// moves, and a stamp here would undo that choice and republish a stale
  /// user field over a peer's newer edit (media sync program spec 5.1).
  Future<void> markRecordPending({
    required String entityType,
    required String recordId,
    required int localUpdatedAt,
    List<SyncFactGroup> alsoStamp = const [],
    bool stampClock = true,
  }) async {
    try {
      // Mark-pending and the HLC stamp on the entity row are one logical write;
      // run them in a transaction so a crash can't leave the row pending with a
      // stale/absent HLC, and concurrent calls can't interleave the two steps.
      await _db.transaction(() async {
        await _upsertPendingRecord(entityType, recordId, localUpdatedAt);

        await _stampHlc(
          entityType,
          recordId,
          columns: [
            if (stampClock) 'hlc',
            for (final g in alsoStamp) g.clockColumn,
          ],
        );
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to mark record pending: $entityType/$recordId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The sync_records half of a pending mark. Callers run it inside the
  /// transaction that also stamps the clock.
  Future<void> _upsertPendingRecord(
    String entityType,
    String recordId,
    int localUpdatedAt,
  ) async {
    if (ViewOnlyMode.instance.isActive) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = '${entityType}_$recordId';
    await _db
        .into(_db.syncRecords)
        .insertOnConflictUpdate(
          SyncRecordsCompanion(
            id: Value(id),
            entityType: Value(entityType),
            recordId: Value(recordId),
            localUpdatedAt: Value(localUpdatedAt),
            syncStatus: const Value('pending'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  /// Marks a row pending for a FACT write: stamps [group]'s clock and never
  /// the row clock, so the write orders only against other writes of the
  /// same facts (media sync program spec 5.1). Same transaction shape as
  /// [markRecordPending].
  Future<void> markFactsPending({
    required String entityType,
    required String recordId,
    required int localUpdatedAt,
    required SyncFactGroup group,
  }) async {
    try {
      await _db.transaction(() async {
        await _upsertPendingRecord(entityType, recordId, localUpdatedAt);
        await _stampHlc(entityType, recordId, columns: [group.clockColumn]);
      });
    } catch (e, stackTrace) {
      _log.error(
        'Failed to mark facts pending: $entityType/$recordId (${group.name})',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// [markFactsPending] for many rows written together: one clock reading
  /// stamps every row's [group] clock, and the writes are set-based, so a
  /// library-wide fact write costs a handful of statements rather than four
  /// round trips per row. Callers run it inside the transaction that wrote
  /// the facts.
  Future<void> markFactsPendingForAll({
    required String entityType,
    required List<String> recordIds,
    required int localUpdatedAt,
    required SyncFactGroup group,
  }) async {
    if (recordIds.isEmpty) return;
    if (!_hasSingleKeyClock(entityType)) {
      for (final recordId in recordIds) {
        await markFactsPending(
          entityType: entityType,
          recordId: recordId,
          localUpdatedAt: localUpdatedAt,
          group: group,
        );
      }
      return;
    }
    try {
      await _markAllPending(
        entityType,
        recordIds,
        localUpdatedAt,
        group.clockColumn,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to mark facts pending: $entityType x${recordIds.length} '
        '(${group.name})',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// [markRecordPending] for many rows written together, set-based as
  /// [markFactsPendingForAll] is. They share one clock: clocks only ever
  /// order writes of one row, and these commit as one write. Callers run it
  /// inside the transaction that wrote the rows.
  Future<void> markRecordsPending({
    required String entityType,
    required List<String> recordIds,
    required int localUpdatedAt,
  }) async {
    if (recordIds.isEmpty) return;
    if (!_hasSingleKeyClock(entityType) ||
        SyncFactGroups.of(entityType).isNotEmpty) {
      for (final recordId in recordIds) {
        await markRecordPending(
          entityType: entityType,
          recordId: recordId,
          localUpdatedAt: localUpdatedAt,
        );
      }
      return;
    }
    try {
      await _markAllPending(entityType, recordIds, localUpdatedAt, 'hlc');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to mark records pending: $entityType x${recordIds.length}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Whether [_markAllPending] can address [entityType]'s rows by one key.
  bool _hasSingleKeyClock(String entityType) =>
      hlcTargets.containsKey(entityType) &&
      !compositeHlcKeys.containsKey(entityType);

  /// The set-based write behind [markFactsPendingForAll] and
  /// [markRecordsPending]: every row pending, one clock reading in
  /// [clockColumn]. [entityType] passes [_hasSingleKeyClock].
  Future<void> _markAllPending(
    String entityType,
    List<String> recordIds,
    int localUpdatedAt,
    String clockColumn,
  ) async {
    final target = hlcTargets[entityType]!;
    final viewOnly = ViewOnlyMode.instance.isActive;
    await _db.transaction(() async {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (!viewOnly) {
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(_db.syncRecords, [
            for (final recordId in recordIds)
              SyncRecordsCompanion(
                id: Value('${entityType}_$recordId'),
                entityType: Value(entityType),
                recordId: Value(recordId),
                localUpdatedAt: Value(localUpdatedAt),
                syncStatus: const Value('pending'),
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
          ]),
        );
      }
      await ensureSyncClockConfigured();
      final hlc = _issueClock();
      if (hlc == null) return;
      // Chunked: one statement may bind only so many variables.
      for (var i = 0; i < recordIds.length; i += _clockChunk) {
        final chunk = recordIds.sublist(
          i,
          min(i + _clockChunk, recordIds.length),
        );
        final marks = List.filled(chunk.length, '?').join(', ');
        await _db.customStatement(
          'UPDATE "${target.table}" SET '
          '"$clockColumn" = ${viewOnly ? 'COALESCE("$clockColumn", ?)' : '?'} '
          'WHERE "${target.pk}" IN ($marks)',
          [hlc, ...chunk],
        );
      }
    });
  }

  static const _clockChunk = 500;

  /// The clock for a row written on this device.
  ///
  /// A view-only browser (issue #4165) saves only what it works out, and the
  /// store's copy must win over it. It issues the oldest clock there is, and
  /// the stamps here give it only to a row that has none: a row from the
  /// store keeps the clock it came with, so the next copy of it still
  /// arrives and an older one from another device still does not.
  String? _issueClock() {
    final current = SyncClock.instance.current;
    if (!ViewOnlyMode.instance.isActive || current == null) {
      return SyncClock.instance.issue();
    }
    return Hlc(0, 0, current.nodeId).toString();
  }

  /// This device's node id as its clock writes it into every HLC it issues.
  /// A row whose clock ends in it was last written on this device. Null when
  /// the clock cannot be configured.
  Future<String?> localNodeId() async {
    await ensureSyncClockConfigured();
    return SyncClock.instance.current?.nodeId;
  }

  /// Backfill filters keeping only the rows of one entity type that this
  /// device has marked pending in sync_records (v445, issue #5754).
  static const _pendingDives =
      'id IN (SELECT record_id FROM sync_records '
      "WHERE entity_type = 'dives' AND sync_status = 'pending')";
  static const _pendingDiveSites =
      'id IN (SELECT record_id FROM sync_records '
      "WHERE entity_type = 'diveSites' AND sync_status = 'pending')";
  static const _pendingBuddies =
      'id IN (SELECT record_id FROM sync_records '
      "WHERE entity_type = 'buddies' AND sync_status = 'pending')";
  static const _pendingTrips =
      'id IN (SELECT record_id FROM sync_records '
      "WHERE entity_type = 'trips' AND sync_status = 'pending')";
  static const _pendingDiveCenters =
      'id IN (SELECT record_id FROM sync_records '
      "WHERE entity_type = 'diveCenters' AND sync_status = 'pending')";

  /// Tables that can still hold rows written while their entity type did not
  /// stamp an HLC.
  ///
  /// Each entry names three things: the SQL table to scan, the `timestamp`
  /// column [backfillMissingHlc] reads as the row's local update time, and an
  /// optional `filter` restricting which rows are eligible.
  ///
  /// Two ways a table lands here: it gained the `hlc` column late
  /// (media_enrichment, schema v130), or it declared the column from the start
  /// but its entity type was missing from [hlcTargets], so `_stampHlc` silently
  /// no-opped on every write (issue #1144).
  static const List<
    ({String entityType, String table, String timestamp, String? filter})
  >
  _hlcBackfillTargets = [
    // The device gear heal and the v316 upgrade (issue #3676) write these
    // with a NULL hlc so the next sync publishes what they adopted, linked
    // or minted; the v175 and #1288 seeds left some unstamped too.
    (
      entityType: 'equipment',
      table: 'equipment',
      timestamp: 'updated_at',
      filter: null,
    ),
    (
      entityType: 'diveComputers',
      table: 'dive_computers',
      timestamp: 'updated_at',
      filter: null,
    ),
    // v429 clears the stamp of each saved search it rewrites from the old
    // gas chips' O2 range to the dive's gas class (issue #5510), so the next
    // sync publishes the rewrite.
    (
      entityType: 'savedQueries',
      table: 'saved_queries',
      timestamp: 'updated_at',
      filter: null,
    ),
    // v445 clears the stamp of each note it rewrites from a Diving Log
    // comment's RTF source to its plain text (issue #5754), so the next sync
    // publishes the rewrite. Equipment, the sixth table, is listed above.
    // These tables also hold rows with no stamp since before the HLC
    // rollout, which the merge orders by updated_at: stamping one would make
    // it a fresh local edit that beats a peer's newer one. So only a row the
    // rung marked pending is stamped here.
    (
      entityType: 'dives',
      table: 'dives',
      timestamp: 'updated_at',
      filter: _pendingDives,
    ),
    (
      entityType: 'diveSites',
      table: 'dive_sites',
      timestamp: 'updated_at',
      // A library site is the library's to publish, not this diver's.
      filter: 'shared_library_id IS NULL AND $_pendingDiveSites',
    ),
    (
      entityType: 'buddies',
      table: 'buddies',
      timestamp: 'updated_at',
      filter: _pendingBuddies,
    ),
    (
      entityType: 'trips',
      table: 'trips',
      timestamp: 'updated_at',
      filter: _pendingTrips,
    ),
    (
      entityType: 'diveCenters',
      table: 'dive_centers',
      timestamp: 'updated_at',
      filter: _pendingDiveCenters,
    ),
    (
      entityType: 'transmitters',
      table: 'transmitters',
      timestamp: 'updated_at',
      filter: null,
    ),
    (
      entityType: 'mediaEnrichment',
      table: 'media_enrichment',
      timestamp: 'created_at',
      filter: null,
    ),
    // The v433 fold, and the same fold after an older peer's payload,
    // writes owner links with a NULL hlc so the next sync publishes them
    // (issue #5272).
    (
      entityType: 'mediaOwnerLinks',
      table: 'media_owner_links',
      timestamp: 'created_at',
      filter: null,
    ),
    (
      entityType: 'documentOwnerLinks',
      table: 'document_owner_links',
      timestamp: 'created_at',
      filter: null,
    ),
    (
      entityType: 'serviceKinds',
      table: 'service_kinds',
      timestamp: 'updated_at',
      // Built-ins are reference data seeded on every device and skipped by the
      // export, so stamping one only queues a sync record that publishes
      // nothing.
      filter: 'is_built_in = 0',
    ),
    (
      entityType: 'serviceSchedules',
      table: 'service_schedules',
      timestamp: 'updated_at',
      filter: null,
    ),
    (
      entityType: 'cylinderConfigs',
      table: 'cylinder_configs',
      timestamp: 'updated_at',
      filter: null,
    ),
    (
      entityType: 'cylinderConfigItems',
      table: 'cylinder_config_items',
      timestamp: 'updated_at',
      filter: null,
    ),
    (
      entityType: 'equipmentSetGeofences',
      table: 'equipment_set_geofences',
      timestamp: 'updated_at',
      filter: null,
    ),
    // Species tags on photos, which gained the column in v195 (issue
    // #1638). Every tag written before then is NULL here, so without this
    // entry a diver's existing tags would stay invisible to the incremental
    // export until the tag happened to be removed and re-added. The table
    // has no updated_at; a tag is write-once, so created_at is the row's
    // local update time.
    (
      entityType: 'mediaSpecies',
      table: 'media_species',
      timestamp: 'created_at',
      filter: null,
    ),
    // Marine life results, which gained the column in v381 (issue #4876):
    // every run and identification from before then publishes here. A run
    // is first stamped with this device as its maker (_stampRunMakers).
    // Crops have no timestamp; each is written, and marked, after v381.
    (
      entityType: 'mediaIdentificationRuns',
      table: 'media_identification_runs',
      timestamp: 'analysed_at',
      filter: null,
    ),
    (
      entityType: 'mediaIdentifications',
      table: 'media_identifications',
      timestamp: 'created_at',
      filter: null,
    ),
    // The packed sample series (schema v182) and the stored logbook files
    // (v208, issue #478). A row can reach these tables unstamped two ways:
    // the v182 pack runs on a device that had no clock to advance yet, and
    // any write whose sync bookkeeping did not land. Without an entry here
    // such a row is invisible to the incremental export forever, because NULL
    // never passes the strict watermark comparison.
    (
      entityType: 'importedFiles',
      table: 'imported_files',
      timestamp: 'updated_at',
      filter: null,
    ),
    (
      entityType: 'diveProfileSeries',
      table: 'dive_profile_series',
      timestamp: 'updated_at',
      filter: null,
    ),
    (
      entityType: 'tankPressureSeries',
      table: 'tank_pressure_series',
      timestamp: 'updated_at',
      filter: null,
    ),
    // The trip_id->checklist_id migration (v336, issue #3356) clears hlc on
    // the sections and items it re-points, listed below, and leaves each new
    // default checklist unstamped, as the legacy sync apply does.
    (
      entityType: 'tripChecklists',
      table: 'trip_checklists',
      timestamp: 'updated_at',
      filter: null,
    ),
    // The category/section->section_id migration (issue #3360) clears hlc
    // on every section it backfills (brand new rows, never stamped) and on
    // every item it re-points at one (an already-synced row whose link just
    // changed under it). Without these eight entries, a diver who had
    // already synced before updating would see the migration's new
    // sections and item links apply locally but never reach any peer.
    (
      entityType: 'tripChecklistSections',
      table: 'trip_checklist_sections',
      timestamp: 'updated_at',
      filter: null,
    ),
    (
      entityType: 'tripChecklistItems',
      table: 'trip_checklist_items',
      timestamp: 'updated_at',
      filter: null,
    ),
    (
      entityType: 'checklistTemplateSections',
      table: 'checklist_template_sections',
      timestamp: 'updated_at',
      filter: null,
    ),
    (
      entityType: 'checklistTemplateItems',
      table: 'checklist_template_items',
      timestamp: 'updated_at',
      filter: null,
    ),
    (
      entityType: 'preDiveChecklistTemplateSections',
      table: 'pre_dive_checklist_template_sections',
      timestamp: 'updated_at',
      // Built-in templates' sections are reference data re-seeded on every
      // device and skipped by the export (same reasoning as serviceKinds
      // above), so stamping one would only queue a sync record that
      // publishes nothing.
      filter:
          'template_id NOT IN '
          '(SELECT id FROM pre_dive_checklist_templates WHERE is_built_in = 1)',
    ),
    (
      entityType: 'preDiveChecklistTemplateItems',
      table: 'pre_dive_checklist_template_items',
      timestamp: 'updated_at',
      filter:
          'template_id NOT IN '
          '(SELECT id FROM pre_dive_checklist_templates WHERE is_built_in = 1)',
    ),
    (
      entityType: 'preDiveSessionSections',
      table: 'pre_dive_session_sections',
      timestamp: 'updated_at',
      filter: null,
    ),
    (
      entityType: 'preDiveSessionItems',
      table: 'pre_dive_session_items',
      timestamp: 'updated_at',
      filter: null,
    ),
  ];

  /// One-time self-heal for rows that carry `hlc IS NULL`. Such rows are
  /// invisible to the incremental export (which filters `hlc > watermark`;
  /// SQL `NULL > x` is false), so a local edit reaches peers only on a full
  /// base republish. markRecordPending stamps a fresh HLC (above every peer
  /// watermark) so they replicate on the next sync and heal peers that never
  /// received them.
  ///
  /// Self-limiting: every write path for these tables now stamps an HLC, so
  /// once the legacy rows are done this finds nothing.
  /// Per table, and never fatal: a database can carry a table this scan
  /// cannot read (a v183 pack that failed leaves a differently shaped
  /// series table behind, which is the state the drop guard deliberately
  /// preserves for a later retry). This runs at the start of every sync, so
  /// one unreadable table must not stop the other tables from healing, let
  /// alone fail the sync.
  Future<void> backfillMissingHlc() async {
    for (final target in _hlcBackfillTargets) {
      try {
        await _backfillTable(target);
      } catch (e, stackTrace) {
        _log.warning(
          'HLC backfill skipped for ${target.table}',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }
  }

  Future<void> _backfillTable(
    ({String entityType, String table, String timestamp, String? filter})
    target,
  ) async {
    final filter = target.filter == null ? '' : ' AND ${target.filter}';
    // The record id is the table's key: `id` for most, `media_id` for a
    // marine life run (issue #4876).
    final pk = hlcTargets[target.entityType]?.pk ?? 'id';
    if (target.table == 'media_identification_runs') await _stampRunMakers();
    final rows = await _db
        .customSelect(
          'SELECT "$pk" AS record_id, "${target.timestamp}" AS ts '
          'FROM "${target.table}" WHERE hlc IS NULL$filter',
        )
        .get();
    if (rows.isEmpty) return;
    // One transaction per table: markRecordPending's own per-row transaction
    // nests as a savepoint, so a library with many affected rows commits once
    // instead of once per row (the per-row fsync was the sync-start cost
    // flagged in review).
    await _db.transaction(() async {
      for (final row in rows) {
        await markRecordPending(
          entityType: target.entityType,
          recordId: row.read<String>('record_id'),
          localUpdatedAt: row.read<int>('ts'),
        );
      }
    });
  }

  /// A marine life run from before v381 was made on the device that holds
  /// it, since nothing synced then. It is given this device's id before it
  /// first publishes, so no device ever receives a run without its maker
  /// and mistakes another device's work for its own (issue #4876).
  Future<void> _stampRunMakers() async {
    await _db.customUpdate(
      'UPDATE media_identification_runs SET analysed_by = ? '
      'WHERE analysed_by IS NULL',
      variables: [Variable.withString(await getDeviceId())],
      updates: {_db.mediaIdentificationRuns},
      updateKind: UpdateKind.update,
    );
  }

  /// Stamp a fresh Hybrid Logical Clock onto the just-written entity row, if
  /// the entity is conflict-capable and the clock is configured. Centralised
  /// here (the write choke point) rather than in every repository companion.
  /// The row is expected to already exist (repositories mark pending after the
  /// insert/update); if it does not, the UPDATE is a harmless no-op.
  /// The second key column of the [hlcTargets] keyed by two columns (the
  /// gear junctions, whose record id is `first|second`); [hlcTargets] names
  /// the first.
  @visibleForTesting
  static const Map<String, String> compositeHlcKeys = {
    'diveEquipment': 'equipment_id',
    'divePlanEquipment': 'equipment_id',
    'equipmentSetItems': 'equipment_id',
  };

  Future<void> _stampHlc(
    String entityType,
    String recordId, {
    List<String> columns = const ['hlc'],
  }) async {
    final target = hlcTargets[entityType];
    if (target == null || columns.isEmpty) return;
    await ensureSyncClockConfigured();
    final hlc = _issueClock();
    if (hlc == null) return;
    // Every fact group starts life with a clock, whichever path inserted the
    // row (createMedia, the network fetch pipeline, a signature insert).
    // Without this a row keeps null fact clocks until its first fact write,
    // and the merge's fallback would then read a later caption edit's row
    // clock as a fresh write to every group and beat a peer's real facts
    // (media sync program spec 5.1). COALESCE, so an existing clock stands.
    //
    // Only on a row-clock write, which is what that fallback is about. A
    // fact-only write must leave the other groups' null clocks alone: the
    // v224 beforeOpen backstop adds the columns without backfilling them,
    // so on such a row an upload stamp would hand this device's untouched
    // verification facts a brand-new clock and beat a peer's newer
    // observation. Left null they keep falling back to the row clock, which
    // is the honest answer for facts nobody has written yet.
    final factColumns = !columns.contains('hlc')
        ? const <String>[]
        : [
            for (final g in SyncFactGroups.of(entityType))
              if (!columns.contains(g.clockColumn) && !g.nullClockIsUnset)
                g.clockColumn,
          ];
    final set = [
      ...columns.map(
        (c) => ViewOnlyMode.instance.isActive
            ? '"$c" = COALESCE("$c", ?)'
            : '"$c" = ?',
      ),
      ...factColumns.map((c) => '"$c" = COALESCE("$c", ?)'),
    ].join(', ');
    final values = [
      for (final _ in columns) hlc,
      for (final _ in factColumns) hlc,
    ];
    final second = compositeHlcKeys[entityType];
    if (second != null) {
      final parts = recordId.split('|');
      if (parts.length != 2) return;
      await _db.customStatement(
        'UPDATE "${target.table}" SET $set '
        'WHERE "${target.pk}" = ? AND "$second" = ?',
        [...values, parts[0], parts[1]],
      );
      return;
    }
    await _db.customStatement(
      'UPDATE "${target.table}" SET $set WHERE "${target.pk}" = ?',
      [...values, recordId],
    );
  }

  /// Configure the process-wide [SyncClock] from this device's id and its
  /// persisted clock value, once per process. Lazy so the first local write
  /// stamps an HLC even before the first sync runs.
  Future<void> ensureSyncClockConfigured() async {
    if (SyncClock.instance.isConfigured) return;
    final metadata = await getOrCreateMetadata();
    // Seed from the greater of the persisted clock and the highest HLC already
    // stamped on any entity row, then force our own node id. The persisted
    // clock can lag the rows if the app was killed between syncs (it is only
    // persisted at sync time but advanced in memory per write); seeding from
    // the on-disk rows guarantees the next local write is never ordered behind
    // data this device already wrote -- which would otherwise let a remote win
    // a record the local device edited more recently.
    final seed = _seedHlc(
      metadata.deviceId,
      _parseHlc(metadata.hlc),
      _parseHlc(await _maxRowHlc()),
    );
    SyncClock.instance.configure(nodeId: metadata.deviceId, persisted: seed);
  }

  /// The highest `hlc` value across every conflict-capable table, or null if
  /// none has one yet. Lexically comparable because the packed format zero-pads
  /// physical time and counter.
  Future<String?> _maxRowHlc() async {
    // Only the tables that exist. The series tables are created by
    // _assertProfileSeriesSchema, which deliberately waits for their foreign
    // key parents, so a partially built database (a migration fixture, or
    // one caught mid-ladder) can reach here without them and a UNION naming
    // a missing table takes the whole clock seed down. backfillMissingHlc
    // already guards per table for exactly this.
    final present = {
      for (final r
          in await _db
              .customSelect(
                "SELECT name FROM sqlite_master WHERE type = 'table'",
              )
              .get())
        r.read<String>('name'),
    };
    // Row clocks, plus every fact clock (spec 5.1): a fact write stamps its
    // group clock, so the seed must see those too or the clock could issue
    // below a value already on disk.
    final selects = [
      for (final t in hlcTargets.values)
        if (present.contains(t.table)) 'SELECT MAX(hlc) AS h FROM "${t.table}"',
      for (final e in SyncFactGroups.byEntity.entries)
        if (present.contains(hlcTargets[e.key]?.table))
          for (final g in e.value)
            'SELECT MAX("${g.clockColumn}") AS h '
                'FROM "${hlcTargets[e.key]!.table}"',
    ];
    if (selects.isEmpty) return null;
    final union = selects.join(' UNION ALL ');
    final row = await _db
        .customSelect('SELECT MAX(h) AS m FROM ($union)')
        .getSingleOrNull();
    return row?.read<String?>('m');
  }

  /// Public accessor for [_maxRowHlc] -- the highest hlc across conflict-capable
  /// tables.
  Future<String?> maxRowHlc() => _maxRowHlc();

  /// The oldest clock this library holds from [writer] across the same
  /// clocks as [maxRowHlcByWriter], or null when it holds none. Nearby sync
  /// relays a writer new to this device from here (issue #3731).
  Future<String?> minRowHlcForWriter(String writer) async {
    final clocks = _writerClockSelects(await _presentTables());
    if (clocks.isEmpty) return null;
    final row = await _db
        .customSelect(
          'SELECT MIN(c) AS m FROM (${clocks.join(' UNION ALL ')}) '
          'WHERE c IS NOT NULL AND substr(c, 24) = ?',
          variables: [Variable.withString(writer)],
        )
        .getSingleOrNull();
    return row?.read<String?>('m');
  }

  static const _librarySiteChildTables = {
    'site_features',
    'site_species',
    'site_site_types',
    'site_tags',
  };

  static String _personalOnly(String table) {
    if (table == 'dive_sites') return ' WHERE shared_library_id IS NULL';
    if (_librarySiteChildTables.contains(table)) {
      return ' WHERE site_id NOT IN (SELECT id FROM dive_sites '
          'WHERE shared_library_id IS NOT NULL)';
    }
    // Library documents and their children (issue #4713).
    if (table == 'documents') return ' WHERE shared_library_id IS NULL';
    if (table == 'document_pages' || table == 'document_tags') {
      return ' WHERE document_id NOT IN (SELECT id FROM documents '
          'WHERE shared_library_id IS NOT NULL)';
    }
    return '';
  }

  Future<Set<String>> _presentTables() async => {
    for (final r
        in await _db
            .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
            .get())
      r.read<String>('name'),
  };

  /// One `SELECT <clock> AS c` per clock that personal sync carries: row
  /// clocks, fact clocks, and tombstones under the device that deleted.
  ///
  /// A shared site library's rows (issue #2567) never enter personal sync, so
  /// their writers (other club members) are left out: counting them would
  /// make every nearby session a full copy for a writer that never arrives.
  List<String> _writerClockSelects(Set<String> present) => [
    for (final t in hlcTargets.values)
      if (present.contains(t.table))
        'SELECT hlc AS c FROM "${t.table}"${_personalOnly(t.table)}',
    for (final e in SyncFactGroups.byEntity.entries)
      if (present.contains(hlcTargets[e.key]?.table))
        for (final g in e.value)
          'SELECT "${g.clockColumn}" AS c '
              'FROM "${hlcTargets[e.key]!.table}"',
    if (present.contains('deletion_log'))
      'SELECT COALESCE(origin_hlc, hlc) AS c FROM deletion_log',
  ];

  /// For every device whose clock appears in this library, the highest clock
  /// held from it: row clocks, fact clocks, and tombstones under the device
  /// that deleted the row (origin clock, else the local one). Nearby sync
  /// exchanges this to send each peer only what it lacks (issue #3731).
  ///
  /// The writer is the node id after the packed clock's two fixed-width
  /// fields (15 + 1 + 6 + 1 characters).
  Future<Map<String, String>> maxRowHlcByWriter() async {
    final clocks = _writerClockSelects(await _presentTables());
    if (clocks.isEmpty) return const {};
    final rows = await _db
        .customSelect(
          'SELECT substr(c, 24) AS w, MAX(c) AS h '
          'FROM (${clocks.join(' UNION ALL ')}) '
          'WHERE c IS NOT NULL AND length(c) > 23 GROUP BY w',
        )
        .get();
    return {for (final r in rows) r.read<String>('w'): r.read<String>('h')};
  }

  /// The highest hlc this device still ACCOUNTS FOR: live rows or tombstones.
  ///
  /// [maxRowHlc] alone answers "what do I still have", which is the wrong
  /// question for stale-restore detection. Deleting the newest record drops the
  /// live-row maximum below the published watermark even though nothing was
  /// rewound -- the tombstone stamped at deletion time (always ABOVE anything
  /// previously published, since it comes from `SyncClock.issue()`) is the
  /// device's record of that decision. Counting it distinguishes "the user
  /// removed data" from "a restore rewound this device", which loses the
  /// tombstones along with the rows.
  Future<String?> maxAccountedHlc() async {
    final rowHigh = await _maxRowHlc();
    final maxDeletionHlc = _db.deletionLog.hlc.max();
    final row = await (_db.selectOnly(
      _db.deletionLog,
    )..addColumns([maxDeletionHlc])).getSingleOrNull();
    final tombstoneHigh = row?.read(maxDeletionHlc);
    if (rowHigh == null) return tombstoneHigh;
    if (tombstoneHigh == null) return rowHigh;
    return rowHigh.compareTo(tombstoneHigh) >= 0 ? rowHigh : tombstoneHigh;
  }

  /// Pick the greater of [a]/[b] by (physicalTime, counter) and rebuild it with
  /// [nodeId] so the clock always issues under THIS device's identity.
  Hlc? _seedHlc(String nodeId, Hlc? a, Hlc? b) {
    Hlc? best;
    for (final h in [a, b]) {
      if (h == null) continue;
      if (best == null ||
          h.physicalTime > best.physicalTime ||
          (h.physicalTime == best.physicalTime && h.counter > best.counter)) {
        best = h;
      }
    }
    if (best == null) return null;
    return Hlc(best.physicalTime, best.counter, nodeId);
  }

  /// Persist the current [SyncClock] value so the logical counter survives an
  /// app restart. Called by the sync flow after a sync completes.
  Future<void> persistSyncClock() async {
    final current = SyncClock.instance.current;
    if (current == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await (_db.update(
      _db.syncMetadata,
    )..where((t) => t.id.equals(_globalMetadataId))).write(
      SyncMetadataCompanion(
        hlc: Value(current.toString()),
        updatedAt: Value(now),
      ),
    );
  }

  Hlc? _parseHlc(String? value) {
    if (value == null || value.isEmpty) return null;
    try {
      return Hlc.parse(value);
    } catch (_) {
      return null;
    }
  }

  /// Mark a record as synced
  Future<void> markRecordSynced({
    required String entityType,
    required String recordId,
  }) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final id = '${entityType}_$recordId';

      await _db
          .into(_db.syncRecords)
          .insertOnConflictUpdate(
            SyncRecordsCompanion(
              id: Value(id),
              entityType: Value(entityType),
              recordId: Value(recordId),
              localUpdatedAt: Value(now),
              syncStatus: const Value('synced'),
              syncedAt: Value(now),
              conflictData: const Value(null),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to mark record synced: $entityType/$recordId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Mark a record as having a conflict
  Future<void> markRecordConflict({
    required String entityType,
    required String recordId,
    required String conflictDataJson,
    required int localUpdatedAt,
  }) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final id = '${entityType}_$recordId';

      await _db
          .into(_db.syncRecords)
          .insertOnConflictUpdate(
            SyncRecordsCompanion(
              id: Value(id),
              entityType: Value(entityType),
              recordId: Value(recordId),
              localUpdatedAt: Value(localUpdatedAt),
              syncStatus: const Value('conflict'),
              conflictData: Value(conflictDataJson),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );

      _log.warning('Marked conflict for: $entityType/$recordId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to mark record conflict: $entityType/$recordId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get all pending sync records
  Future<List<SyncRecord>> getPendingRecords() async {
    try {
      final query = _db.select(_db.syncRecords)
        ..where((t) => t.syncStatus.equals('pending'));
      return await query.get();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get pending records',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get all conflict records.
  ///
  /// A conflict an older build stored for a settings key that is now
  /// device-local ([deviceLocalSettingsKeys], issue #2947) is left out: the
  /// key no longer syncs, so the card could not be resolved and the count
  /// would show a conflict nobody can see.
  Future<List<SyncRecord>> getConflictRecords() async {
    try {
      final query = _db.select(_db.syncRecords)
        ..where(
          (t) =>
              t.syncStatus.equals('conflict') &
              (t.entityType.equals('settings') &
                      t.recordId.isIn(deviceLocalSettingsKeys))
                  .not(),
        );
      return await query.get();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get conflict records',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get count of pending changes.
  ///
  /// Counts in SQL rather than materializing every pending row: this runs on
  /// every local write now that the sync chip reflects it live.
  Future<int> getPendingCount() async {
    try {
      final count = _db.syncRecords.id.count();
      final row =
          await (_db.selectOnly(_db.syncRecords)
                ..addColumns([count])
                ..where(_db.syncRecords.syncStatus.equals('pending')))
              .getSingle();
      // Hoisted to a local on purpose: TypedResult.read is synchronous, but
      // Dart 3.13's unawaited_return_in_try_block false-positives on returning
      // it directly from a try. Do not inline this back.
      final pending = row.read(count) ?? 0;
      return pending;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get pending count',
        error: e,
        stackTrace: stackTrace,
      );
      return 0;
    }
  }

  /// Deletions this device has made that have NOT yet been published.
  ///
  /// Deletions never touch `sync_records`, so [getPendingCount] alone reports
  /// a delete-only change set as zero -- the UI then claims "Synced" while
  /// tombstones sit unsent. The whole deletion log is the wrong number too:
  /// tombstones survive publication (only [clearAcknowledgedDeletions] removes
  /// them, once the fleet has acked), so counting all of them would pin the UI
  /// to "unsynced" forever.
  ///
  /// [upToHlc] is the active provider's `publishedHlcHigh`; this mirrors the
  /// filter the changeset writer applies, so the count matches what a sync
  /// would actually send. A null [upToHlc] means nothing has been published
  /// yet, so every tombstone counts. A null row hlc is always counted: it
  /// cannot be compared, so it rides every base and is unpublished until one
  /// goes out.
  Future<int> getUnpublishedDeletionCount({required String? upToHlc}) async {
    try {
      final count = _db.deletionLog.id.count();
      final query = _db.selectOnly(_db.deletionLog)..addColumns([count]);
      if (upToHlc != null) {
        query.where(
          _db.deletionLog.hlc.isNull() |
              _db.deletionLog.hlc.isBiggerThanValue(upToHlc),
        );
      }
      final row = await query.getSingle();
      // Hoisted to a local on purpose: TypedResult.read is synchronous, but
      // Dart 3.13's unawaited_return_in_try_block false-positives on returning
      // it directly from a try. Do not inline this back.
      final deletions = row.read(count) ?? 0;
      return deletions;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get unpublished deletion count',
        error: e,
        stackTrace: stackTrace,
      );
      return 0;
    }
  }

  /// Every local change a sync would send: pending record edits plus the
  /// tombstones above [providerId]'s publish watermark. This is the number the
  /// UI means by "unsynced"; [getPendingCount] alone misses deletions.
  ///
  /// A null [providerId] means no cloud provider is configured, so nothing has
  /// ever been published and every tombstone counts.
  ///
  /// Nothing waits in a view-only browser (issue #4165): the deletions it has
  /// on record came from the store.
  Future<int> getUnsyncedChangeCount({required String? providerId}) async {
    if (ViewOnlyMode.instance.isActive) return 0;
    final pending = await getPendingCount();
    if (providerId == null) {
      return pending + await getUnpublishedDeletionCount(upToHlc: null);
    }
    final String? watermark;
    try {
      watermark = (await PublishStateStore(
        _db,
      ).get(providerId))?.publishedHlcHigh;
    } catch (e, stackTrace) {
      // This count is advisory and its callers treat it as non-failing (the
      // notifier would otherwise turn a status query into a page-wide error).
      // Without a watermark, report the pending records alone rather than
      // counting the entire deletion log as unsent.
      _log.error(
        'Failed to read publish watermark for $providerId',
        error: e,
        stackTrace: stackTrace,
      );
      return pending;
    }
    return pending + await getUnpublishedDeletionCount(upToHlc: watermark);
  }

  /// Clear pending sync records, and the marks to send a row once more
  /// ([SyncMarkStatus.doneWhenPublished]); with [markedBefore], only those
  /// marked before it.
  ///
  /// A publish passes the time its export snapshot was read. Pending marks
  /// are an export source for clockless children (they travel on their own,
  /// not through a parent's HLC), so a mark made after the snapshot is not in
  /// what was sent, and clearing it would drop that edit.
  Future<void> clearPendingRecords({int? markedBefore}) async {
    try {
      await (_db.delete(_db.syncRecords)..where(
            (t) =>
                t.syncStatus.isIn(SyncMarkStatus.doneWhenPublished) &
                (markedBefore == null
                    ? const Constant(true)
                    : t.updatedAt.isSmallerThanValue(markedBefore)),
          ))
          .go();
      _log.info('Cleared pending sync records');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to clear pending sync records',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get count of conflicts
  Future<int> getConflictCount() async {
    try {
      final records = await getConflictRecords();
      return records.length;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get conflict count',
        error: e,
        stackTrace: stackTrace,
      );
      return 0;
    }
  }

  /// Clear a conflict record after resolution
  Future<void> clearConflict({
    required String entityType,
    required String recordId,
  }) async {
    try {
      final id = '${entityType}_$recordId';
      await (_db.delete(_db.syncRecords)..where((t) => t.id.equals(id))).go();
      _log.info('Cleared conflict for: $entityType/$recordId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to clear conflict: $entityType/$recordId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Clear all sync records (useful after full sync); with [markedBefore],
  /// only those marked before it (see [clearPendingRecords]).
  ///
  /// [keepConflicts] spares unresolved conflicts, whatever their age: they
  /// are rows here until the diver resolves them, and the clear after a
  /// sync that found none of its own used to take them with it.
  Future<void> clearAllSyncRecords({
    int? markedBefore,
    bool keepConflicts = false,
  }) async {
    try {
      final delete = _db.delete(_db.syncRecords);
      delete.where((t) {
        Expression<bool> keep = const Constant(true);
        if (markedBefore != null) {
          keep = keep & t.updatedAt.isSmallerThanValue(markedBefore);
        }
        if (keepConflicts) {
          keep = keep & t.syncStatus.equals('conflict').not();
        }
        return keep;
      });
      await delete.go();
      _log.info('Cleared all sync records');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to clear all sync records',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Deletion Log Operations
  // ============================================================================

  /// Log a record deletion for sync. A local delete's own clock is the
  /// stamp issued here. A [relayed] peer tombstone keeps the clock the peer
  /// sent as [originHlc], or none: this device's stamp says only when it
  /// heard of the delete, not when the delete happened.
  /// The ids among [recordIds] of [entityType] this device holds a
  /// tombstone for: deleted here, or by a peer whose deletion synced in.
  Future<Set<String>> deletedIds(
    String entityType,
    Iterable<String> recordIds,
  ) async {
    final ids = recordIds.toSet();
    if (ids.isEmpty) return const {};
    final rows =
        await (_db.select(_db.deletionLog)..where(
              (t) => t.entityType.equals(entityType) & t.recordId.isIn(ids),
            ))
            .get();
    return {for (final r in rows) r.recordId};
  }

  Future<void> logDeletion({
    required String entityType,
    required String recordId,
    int? deletedAt,
    bool relayed = false,
    String? originHlc,
  }) async {
    // A view-only browser deletes only results it worked out, which the
    // store may still hold and hand back (issue #4165).
    if (!relayed && ViewOnlyMode.instance.isActive) return;
    try {
      final id = _uuid.v4();
      final now = deletedAt ?? DateTime.now().millisecondsSinceEpoch;

      // Stamp a monotonic HLC so the changeset writer can publish only NEW
      // tombstones (filtered by hlc > publishedHlcHigh) instead of re-sending
      // the whole deletion log every sync. Deliberately NOT gated on
      // hlcTargets: write-once child deletions (diveTanks, diveProfileEvents,
      // ...) have no row hlc but their tombstones still need one. Configure the
      // clock first -- deletes routinely fire outside a sync. A null hlc (clock
      // unconfigurable) still rides every full base, so no tombstone is lost.
      await ensureSyncClockConfigured();
      final hlc = SyncClock.instance.issue();

      await _db.transaction(() async {
        // One tombstone per record: replace any prior tombstone for this key
        // so its deletedAt/hlc advance (re-delete refreshes the stamp) and the
        // v114 unique index is never violated.
        await (_db.delete(_db.deletionLog)..where(
              (t) =>
                  t.entityType.equals(entityType) & t.recordId.equals(recordId),
            ))
            .go();
        await _db
            .into(_db.deletionLog)
            .insert(
              DeletionLogCompanion(
                id: Value(id),
                entityType: Value(entityType),
                recordId: Value(recordId),
                deletedAt: Value(now),
                hlc: Value(hlc),
                originHlc: Value(relayed ? originHlc : hlc),
              ),
            );
      });

      _log.info('Logged deletion: $entityType/$recordId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to log deletion: $entityType/$recordId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Ids per statement in [logDeletions], well under SQLite's bound-variable
  /// limit.
  static const _deletionChunkSize = 500;

  /// [logDeletion] for many local deletes of one [entityType], in a single
  /// transaction: for deletes that remove rows in bulk, where one
  /// transaction per tombstone is thousands of round trips. Each record gets
  /// its own clock, as [logDeletion] would give it.
  Future<void> logDeletions({
    required String entityType,
    required Iterable<String> recordIds,
  }) async {
    final ids = recordIds.toSet().toList();
    if (ids.isEmpty || ViewOnlyMode.instance.isActive) return;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await ensureSyncClockConfigured();
      await _db.transaction(() async {
        for (var i = 0; i < ids.length; i += _deletionChunkSize) {
          final chunk = ids.sublist(
            i,
            (i + _deletionChunkSize).clamp(0, ids.length),
          );
          await (_db.delete(_db.deletionLog)..where(
                (t) => t.entityType.equals(entityType) & t.recordId.isIn(chunk),
              ))
              .go();
          await _db.batch((batch) {
            batch.insertAll(_db.deletionLog, [
              for (final recordId in chunk)
                _localTombstone(entityType, recordId, now),
            ]);
          });
        }
      });
      _log.info('Logged ${ids.length} deletions: $entityType');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to log ${ids.length} deletions: $entityType',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// A fresh clock for a row written outside [markRecordPending]: a batch
  /// insert, or an UPDATE that moves many rows at once. Newer than every
  /// clock this device has issued, a scope tombstone's included, so a row
  /// stamped with it is never covered by a scope logged before it.
  Future<String> issueRowClock() async {
    await ensureSyncClockConfigured();
    // Configured just above, and issue() is null only on an unconfigured
    // clock.
    return _issueClock()!;
  }

  /// One tombstone for a whole set of events (see [EventScopeTombstone]),
  /// in place of one per row.
  Future<void> logScopedDeletion(EventScopeTombstone scope) => logDeletion(
    entityType: EventScopeTombstone.entityType,
    recordId: scope.encode(),
  );

  /// Stores a peer's scope tombstone for relay, the newest copy of it
  /// ([relayNewestDeletion]): a later delete of the same scope covers every
  /// row the earlier one did and more, so keeping the first copy would relay
  /// the narrower one.
  Future<void> relayScopedDeletion({
    required String recordId,
    required int deletedAt,
    String? originHlc,
  }) => relayNewestDeletion(
    entityType: EventScopeTombstone.entityType,
    recordId: recordId,
    deletedAt: deletedAt,
    originHlc: originHlc,
  );

  /// Stores a peer's tombstone for relay. Unlike [logDeletionIfMissing], a
  /// stored copy is replaced when the incoming delete is newer, for an id
  /// that can be deleted more than once.
  Future<void> relayNewestDeletion({
    required String entityType,
    required String recordId,
    required int deletedAt,
    String? originHlc,
  }) async {
    final existing =
        await (_db.select(_db.deletionLog)..where(
              (t) =>
                  t.entityType.equals(entityType) & t.recordId.equals(recordId),
            ))
            .get();
    if (existing.isNotEmpty) {
      final incoming = tryParseHlc(originHlc);
      final stored = tryParseHlc(existing.first.originHlc);
      if (incoming == null) return;
      if (stored != null && incoming.compareTo(stored) <= 0) return;
    }
    await logDeletion(
      entityType: entityType,
      recordId: recordId,
      deletedAt: deletedAt,
      relayed: true,
      originHlc: originHlc,
    );
  }

  DeletionLogCompanion _localTombstone(
    String entityType,
    String recordId,
    int deletedAt,
  ) {
    final hlc = SyncClock.instance.issue();
    return DeletionLogCompanion(
      id: Value(_uuid.v4()),
      entityType: Value(entityType),
      recordId: Value(recordId),
      deletedAt: Value(deletedAt),
      hlc: Value(hlc),
      originHlc: Value(hlc),
    );
  }

  /// Get deletions since a given timestamp
  Future<List<DeletionLogData>> getDeletionsSince(DateTime since) async {
    try {
      final query = _db.select(_db.deletionLog)
        ..where(
          (t) => t.deletedAt.isBiggerOrEqualValue(since.millisecondsSinceEpoch),
        );
      return await query.get();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get deletions since: $since',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The tombstones of [entityTypes] this device logged after [since], or all
  /// of them, whenever the rows were deleted.
  Future<List<DeletionLogData>> deletionsLoggedSince(
    DateTime? since, {
    required Iterable<String> entityTypes,
  }) {
    final query = _db.select(_db.deletionLog)
      ..where((t) => t.entityType.isIn(entityTypes));
    if (since != null) {
      final from = Hlc(since.millisecondsSinceEpoch, 0, '').toString();
      query.where((t) => t.hlc.isBiggerThanValue(from));
    }
    return query.get();
  }

  /// Get all deletions
  Future<List<DeletionLogData>> getAllDeletions() async {
    try {
      return await _db.select(_db.deletionLog).get();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get all deletions',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Log a deletion if one doesn't already exist for the same record
  Future<void> logDeletionIfMissing({
    required String entityType,
    required String recordId,
    required int deletedAt,
    String? originHlc,
  }) async {
    // Use .get() instead of .getSingleOrNull() to handle cases where
    // duplicate deletion entries exist (the schema allows this since
    // the primary key is a UUID, not the entityType+recordId combo).
    final existing =
        await (_db.select(_db.deletionLog)
              ..where((t) => t.entityType.equals(entityType))
              ..where((t) => t.recordId.equals(recordId)))
            .get();
    if (existing.isNotEmpty) return;
    await logDeletion(
      entityType: entityType,
      recordId: recordId,
      deletedAt: deletedAt,
      relayed: true,
      originHlc: originHlc,
    );
  }

  /// Remove the tombstone(s) for one record of [entityType]. The deletion log
  /// is a single table shared across entity types and recordIds are only unique
  /// within an entity type, so the delete matches BOTH [entityType] and
  /// [recordId]. Called when a remote edit newer than the deletion revives the
  /// record, so the obsolete tombstone stops re-deleting it on later syncs.
  Future<void> removeDeletion({
    required String entityType,
    required String recordId,
  }) async {
    try {
      await (_db.delete(_db.deletionLog)..where(
            (t) =>
                t.entityType.equals(entityType) & t.recordId.equals(recordId),
          ))
          .go();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to remove deletion: $entityType/$recordId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Fleet-acked tombstone GC: delete tombstones that (a) are older than the
  /// safety floor, (b) carry an HLC (a null-hlc tombstone cannot be compared
  /// so it is kept and rides every base -- rare and harmless), and (c) sort at
  /// or below [upToHlc], the minimum HLC every live peer's manifest
  /// acknowledges having applied from us. A null [upToHlc] means no live peer
  /// constrains GC (single-device library): the floor alone applies.
  /// Replaces the old unconditional 90-day purge, which silently resurrected
  /// records on devices offline longer than the window.
  Future<void> clearAcknowledgedDeletions({
    required String? upToHlc,
    required int floorCutoffMillis,
  }) async {
    try {
      await (_db.delete(_db.deletionLog)..where((t) {
            final base =
                t.deletedAt.isSmallerThanValue(floorCutoffMillis) &
                t.hlc.isNotNull();
            if (upToHlc == null) return base;
            return base & t.hlc.isSmallerOrEqualValue(upToHlc);
          }))
          .go();
      _log.info('Cleared acknowledged deletions (upTo: $upToHlc)');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to clear acknowledged deletions',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Clear all deletions (after successful sync)
  Future<void> clearAllDeletions() async {
    try {
      await _db.delete(_db.deletionLog).go();
      _log.info('Cleared all deletions');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to clear all deletions',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Utility Methods
  // ============================================================================

  /// Check if sync is enabled (has a provider set)
  Future<bool> isSyncEnabled() async {
    final provider = await getCloudProvider();
    return provider != null;
  }

  /// Check if there are any pending changes or conflicts
  Future<bool> hasUnsyncedChanges() async {
    final pendingCount = await getPendingCount();
    final conflictCount = await getConflictCount();
    final deletions = await getAllDeletions();
    return pendingCount > 0 || conflictCount > 0 || deletions.isNotEmpty;
  }

  /// Reset sync state (useful for testing or switching accounts).
  ///
  /// [clearDeletionLog] defaults to the historical full wipe (used by
  /// [rebaselineAfterRestore], where the restored log is the backup's stale
  /// snapshot). The user-facing Reset Sync State passes false: tombstones are
  /// data history, and wiping them lets any stale peer file re-insert every
  /// record deleted since that file was written.
  Future<void> resetSyncState({bool clearDeletionLog = true}) async {
    try {
      await clearAllSyncRecords();
      if (clearDeletionLog) {
        await clearAllDeletions();
      }

      // Changeset transport position is not data history: a reset must
      // cold-start the transport so the next sync re-pulls every peer from
      // scratch and republishes a fresh base. Leaving a provider-keyed publish
      // row behind would make the next publish append a changeset against a
      // base whose own manifest no longer exists.
      await _db.delete(_db.syncPeerCursors).go();
      await _db.delete(_db.localPublishStates).go();

      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(
        _db.syncMetadata,
      )..where((t) => t.id.equals(_globalMetadataId))).write(
        SyncMetadataCompanion(
          lastSyncTimestamp: const Value(null),
          lastSyncProvider: const Value(null),
          remoteFileId: const Value(null),
          updatedAt: Value(now),
        ),
      );

      _log.info('Reset sync state');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to reset sync state',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Overwrite the stored device id. Used to preserve this installation's sync
  /// identity across a database restore, which would otherwise replace it with
  /// the (possibly stale, possibly foreign) device id captured in the backup.
  Future<void> setDeviceId(String deviceId) async {
    if (deviceId.trim().isEmpty) {
      // A blank device id would corrupt sync identity (per-device file name and
      // HLC node id), so reject it rather than persist it.
      throw ArgumentError.value(
        deviceId,
        'deviceId',
        'device id must not be empty',
      );
    }
    try {
      await getOrCreateMetadata();
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(
        _db.syncMetadata,
      )..where((t) => t.id.equals(_globalMetadataId))).write(
        SyncMetadataCompanion(deviceId: Value(deviceId), updatedAt: Value(now)),
      );
    } catch (e, stackTrace) {
      _log.error('Failed to set device id', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// Re-baseline sync after a database restore.
  ///
  /// A restore replaces the entire database, so `sync_metadata` (device id,
  /// HLC clock, last-sync timestamp, cursors) and the deletion log all revert
  /// to the backup's stale snapshot. The merge gates on the persisted
  /// `lastSync` (`localUpdatedAt > lastSyncMs` reads almost every restored row
  /// as a conflict), so a rewound baseline stalls sync and lets a peer's
  /// still-live copy keep resurrecting deletes.
  ///
  /// Preserve the live device identity (captured by the caller *before* the
  /// restore) and clear the sync baseline so the next sync performs a clean
  /// full reconcile of the restored data instead of replaying a stale position.
  Future<void> rebaselineAfterRestore({
    String? preserveDeviceId,
    String? preserveEpochId,
  }) async {
    if (preserveDeviceId != null && preserveDeviceId.isNotEmpty) {
      await setDeviceId(preserveDeviceId);
    }
    await resetSyncState();
    // The restored database carries the backup's stale epoch; overwrite it
    // with the live value captured by the caller before the swap (or null
    // when this install has never accepted an epoch).
    await setLastAcceptedEpochId(preserveEpochId);
    // Drop the in-memory clock so it re-seeds from the restored rows under this
    // device's id on the next write. (issue() advances physical time to now()
    // regardless, so local writes are never ordered behind the restored data.)
    SyncClock.instance.reset();
  }
}
