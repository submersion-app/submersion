import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:collection/collection.dart' show IterableExtension;
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:uuid/uuid.dart';

import 'package:submersion/core/platform/compute/compute_jobs.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/data/repositories/sync_mark_status.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/trip_site_wish_identity.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_course_links_schema.dart';
import 'package:submersion/core/database/legacy_owner_columns.dart';
import 'package:submersion/core/database/legacy_sample_staging.dart';
import 'package:submersion/core/database/profile_series_pack.dart';
import 'package:submersion/core/database/site_type_seed.dart';
import 'package:submersion/core/database/snapshot_serial_heal.dart';
import 'package:submersion/core/database/source_computer_relink.dart';
import 'package:submersion/core/services/sync/referenced_computer_export.dart';
import 'package:submersion/core/services/sync/replaced_wish_ids.dart';
import 'package:submersion/core/database/tag_scope_tables.dart';
import 'package:submersion/core/database/trip_checklist_default.dart';
import 'package:submersion/core/services/sync/child_column_clears.dart';
import 'package:submersion/core/services/sync/device_local_fields.dart';
import 'package:submersion/core/services/sync/diver_settings_flag_switches.dart';
import 'package:submersion/core/services/sync/library_document_guards.dart';
import 'package:submersion/core/services/sync/held_reference_schema.dart';
import 'package:submersion/core/services/sync/held_reference_store.dart';
import 'package:submersion/core/services/sync/held_media_export.dart';
import 'package:submersion/core/services/sync/held_media_store.dart';
import 'package:submersion/core/services/sync/held_references.dart';
import 'package:submersion/core/services/sync/legacy_wire_keys.dart';
import 'package:submersion/core/services/sync/resend_marks.dart';
import 'package:submersion/core/services/sync/settled_links.dart';
import 'package:submersion/core/services/sync/settled_rows.dart';
import 'package:submersion/core/services/sync/sync_fact_groups.dart';
import 'package:submersion/core/services/sync/sync_json_weight.dart';
import 'package:submersion/core/services/sync/sync_record_overlay.dart';
import 'package:submersion/core/services/sync/view_config_merge.dart';
import 'package:submersion/core/services/sync/changeset_log/sync_temp_dir.dart';
import 'package:submersion/core/services/sync/changeset_log/gzip_temp_sink.dart';
import 'package:submersion/core/services/sync/changeset_log/sync_temp_files.dart';
import 'package:submersion/core/services/sync/sync_dive_rating.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/off_isolate.dart';
import 'package:submersion/features/media/data/repositories/smart_album_tag_repoint.dart';
import 'package:submersion/features/dive_import/data/services/imported_file_reclaimer.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_series_codec.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_series_codec_exception.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_series_summary.dart';
import 'package:submersion/features/dive_log/domain/codecs/tank_pressure_series_codec.dart';
import 'package:submersion/features/gps_log/data/repositories/track_geometry_cache_repository.dart';
import 'package:submersion/features/marine_life/data/services/species_seed_service.dart';
import 'package:submersion/features/tags/data/mappers/tag_row_mapper.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart'
    as tag_domain;

/// Sync data format version for compatibility checking
const int syncFormatVersion = 2;

/// Unique-ish suffix for base temp files (deviceId + seq already scope them).
const _baseTempUuid = Uuid();

/// Result of streaming a base snapshot to a temp file. The caller owns [path]
/// and must delete it. [byteLength] is the on-disk base size (== manifest
/// `baseBytes`); [rowCount] is the total rows written (0 => an empty library).
typedef StreamedBase = ({
  String path,
  int byteLength,
  int exportedAt,
  String? toHlc,
  int rowCount,
});

/// A foreign-key reference from a synced child record to a parent whose
/// deletion is tracked in the deletion log. [nullable] distinguishes a cascade
/// child (NOT NULL -> the row cannot exist without the parent) from a set-null
/// reference (nullable -> the row survives with the reference cleared).
typedef ParentRef = ({String field, String parent, bool nullable});

/// One incoming surrogate-keyed junction row, reduced to the pair it means
/// and the id the sender holds it under. See [SyncDataSerializer] and
/// issue #2003.
typedef JunctionPair = ({String parent, String child, String id});

/// Value serializer used only for sync export/import of BLOB-bearing entities.
///
/// Drift's default serializer encodes a `Uint8List` as a JSON array of byte
/// ints (`[1,2,3,...]`), which is ~3x the size of the raw bytes once rendered
/// as text. Dive-computer fingerprints and embedded photos make that the
/// dominant cost of the sync file. This serializer encodes BLOBs as base64
/// strings instead (~1.33x), delegating every other type to the default.
///
/// `fromJson` accepts BOTH formats so this is a non-breaking change: a payload
/// already in iCloud that used the old array encoding still decodes, while new
/// payloads are written as base64.
class _SyncBlobValueSerializer extends ValueSerializer {
  const _SyncBlobValueSerializer();

  static const _default = ValueSerializer.defaults();

  @override
  T fromJson<T>(dynamic json) {
    // Special-case BLOB columns: accept both base64 strings (the current
    // sync format) and JSON byte arrays (the legacy format). The check is
    // true for both `Uint8List` and `Uint8List?` (since `List<Uint8List>` is
    // a subtype of `List<Uint8List?>`), so a future non-nullable BLOB column
    // would still hit this branch instead of leaking back to the default
    // serializer's array-of-bytes path.
    final typeList = <T>[];
    if (typeList is List<Uint8List?>) {
      if (json == null) return null as T;
      if (json is String) {
        return base64Decode(json) as T;
      }
      if (json is List) {
        return Uint8List.fromList(json.cast<int>()) as T;
      }
    }
    return _default.fromJson<T>(json);
  }

  @override
  dynamic toJson<T>(T value) {
    if (value is Uint8List) {
      return base64Encode(value);
    }
    return _default.toJson<T>(value);
  }
}

const _syncBlobSerializer = _SyncBlobValueSerializer();

/// Represents a record deletion to sync across devices.
class SyncDeletion {
  final String id;
  final int deletedAt;

  /// The clock of the delete itself, as the deleting device stamped it
  /// (DeletionLog.originHlc). The merge compares it with the local row's own
  /// HLC, for every entity (#2943). Null from a peer that predates it;
  /// omitted from the JSON then, so such a tombstone reads exactly as before.
  final String? hlc;

  const SyncDeletion({required this.id, required this.deletedAt, this.hlc});

  Map<String, dynamic> toJson() => {
    'id': id,
    'deletedAt': deletedAt,
    'hlc': ?hlc,
  };

  factory SyncDeletion.fromJson(Map<String, dynamic> json) {
    final hlc = json['hlc'];
    return SyncDeletion(
      id: json['id'] as String,
      deletedAt: json['deletedAt'] as int? ?? 0,
      hlc: hlc is String && hlc.isNotEmpty ? hlc : null,
    );
  }
}

/// Represents the complete sync payload
class SyncPayload {
  final int version;
  final int exportedAt;
  final String deviceId;
  final int? lastSyncTimestamp;
  final String checksum;
  final SyncData data;
  final Map<String, List<SyncDeletion>> deletions;

  /// The `data` section exactly as it appeared in the received document,
  /// re-encoded from the decoded map (Dart maps preserve key order, and the
  /// writer used compact jsonEncode, so this reproduces the writer's bytes).
  /// Checksums must be verified against the WRITER's encoding: re-serializing
  /// through this build's [SyncData.toJson] adds entity keys older builds
  /// never wrote, which made every released build's payload "invalid".
  /// Null for locally constructed payloads (export path).
  final String? rawDataJson;

  /// Random nonce minted for each upload. An install records its own recent
  /// nonces (SharedPreferences); finding a nonce it never minted in its OWN
  /// per-device cloud file means another install is syncing with this
  /// device's identity (a "twin", typically created by whole-container OS
  /// migration). Null in payloads written by older builds.
  final String? uploadNonce;

  /// Library epoch this payload was written under (see library_epoch.dart).
  /// Null on legacy files, which become stale the moment any epoch exists.
  final String? epochId;

  /// Changeset sequence number (null for a base/full payload).
  final int? seq;

  /// The base seq this changeset layers on (optional bookkeeping).
  final int? baseSeq;

  /// HLC watermark this delta starts after (null = full export).
  final String? sinceHlc;

  /// HLC watermark this delta advances to (== publishedHlcHigh after apply).
  final String? toHlc;

  const SyncPayload({
    required this.version,
    required this.exportedAt,
    required this.deviceId,
    this.lastSyncTimestamp,
    required this.checksum,
    required this.data,
    required this.deletions,
    this.rawDataJson,
    this.uploadNonce,
    this.epochId,
    this.seq,
    this.baseSeq,
    this.sinceHlc,
    this.toHlc,
  });

  Map<String, dynamic> toJson() => {
    'version': version,
    'exportedAt': exportedAt,
    'deviceId': deviceId,
    'lastSyncTimestamp': lastSyncTimestamp,
    'checksum': checksum,
    'data': data.toJson(),
    'deletions': deletions.map(
      (key, value) => MapEntry(key, value.map((d) => d.toJson()).toList()),
    ),
    'uploadNonce': uploadNonce,
    'epochId': epochId,
    'seq': seq,
    'baseSeq': baseSeq,
    'sinceHlc': sinceHlc,
    'toHlc': toHlc,
  };

  factory SyncPayload.fromJson(Map<String, dynamic> json) {
    final rawDeletions =
        (json['deletions'] as Map<String, dynamic>? ?? <String, dynamic>{});
    return SyncPayload(
      version: json['version'] as int,
      exportedAt: json['exportedAt'] as int,
      deviceId: json['deviceId'] as String,
      lastSyncTimestamp: json['lastSyncTimestamp'] as int?,
      checksum: json['checksum'] as String,
      data: SyncData.fromJson(json['data'] as Map<String, dynamic>),
      rawDataJson: jsonEncode(json['data']),
      uploadNonce: json['uploadNonce'] as String?,
      epochId: json['epochId'] as String?,
      seq: json['seq'] as int?,
      baseSeq: json['baseSeq'] as int?,
      sinceHlc: json['sinceHlc'] as String?,
      toHlc: json['toHlc'] as String?,
      deletions: rawDeletions.map((key, value) {
        final list = value as List? ?? [];
        final deletions = list
            .map((entry) {
              if (entry is String) {
                return SyncDeletion(id: entry, deletedAt: 0);
              }
              if (entry is Map<String, dynamic>) {
                return SyncDeletion.fromJson(entry);
              }
              if (entry is Map) {
                return SyncDeletion.fromJson(entry.cast<String, dynamic>());
              }
              return null;
            })
            .whereType<SyncDeletion>()
            .toList();
        return MapEntry(key, deletions);
      }),
    );
  }
}

/// Container for all syncable data
class SyncData {
  final List<Map<String, dynamic>> divers;
  final List<Map<String, dynamic>> diverSettings;
  final List<Map<String, dynamic>> dives;

  /// Inbound only since v182: older peers still send row-per-sample arrays;
  /// they apply into the legacy tables and are packed into series by
  /// [SyncDataSerializer.packLegacySamples]. Never exported, absent from
  /// [toJson].
  final List<Map<String, dynamic>> diveProfiles;
  final List<Map<String, dynamic>> diveTanks;
  final List<Map<String, dynamic>> diveEquipment;
  final List<Map<String, dynamic>> diveWeights;
  final List<Map<String, dynamic>> diveSites;
  final List<Map<String, dynamic>> equipment;
  final List<Map<String, dynamic>> equipmentSets;
  final List<Map<String, dynamic>> equipmentSetItems;
  final List<Map<String, dynamic>> equipmentSetGeofences;
  final List<Map<String, dynamic>> cylinderConfigs;
  final List<Map<String, dynamic>> cylinderConfigItems;
  final List<Map<String, dynamic>> qualityFindings;
  final List<Map<String, dynamic>> equipmentAttributes;
  final List<Map<String, dynamic>> equipmentComponents;
  final List<Map<String, dynamic>> cylinderPairings;
  final List<Map<String, dynamic>> mediaSmartAlbums;
  final List<Map<String, dynamic>> media;
  final List<Map<String, dynamic>> mediaEnrichment;
  final List<Map<String, dynamic>> buddies;
  final List<Map<String, dynamic>> mediaStores;
  final List<Map<String, dynamic>> connectedAccounts;
  final List<Map<String, dynamic>> mediaSubscriptions;
  final List<Map<String, dynamic>> diveBuddies;

  /// Everyone who taught a course (issue #5728), each on its own clock.
  final List<Map<String, dynamic>> courseInstructors;
  final List<Map<String, dynamic>> certifications;
  final List<Map<String, dynamic>> documents;
  final List<Map<String, dynamic>> documentPages;
  final List<Map<String, dynamic>> courses;
  final List<Map<String, dynamic>> courseRequirements;
  final List<Map<String, dynamic>> courseRequirementDives;
  final List<Map<String, dynamic>> serviceRecords;
  final List<Map<String, dynamic>> serviceKinds;
  final List<Map<String, dynamic>> serviceSchedules;
  final List<Map<String, dynamic>> certificationCurrencyRules;
  final List<Map<String, dynamic>> certificationCurrencyPrefs;
  final List<Map<String, dynamic>> certificationCurrencyEvents;
  final List<Map<String, dynamic>> diveCenters;
  final List<Map<String, dynamic>> diveCenterGearNotes;
  final List<Map<String, dynamic>> diveCenterPrices;
  final List<Map<String, dynamic>> diveCenterTags;
  final List<Map<String, dynamic>> buddyGroups;
  final List<Map<String, dynamic>> buddyGroupMembers;
  final List<Map<String, dynamic>> buddyTags;
  final List<Map<String, dynamic>> trips;
  final List<Map<String, dynamic>> liveaboardDetails;
  final List<Map<String, dynamic>> itineraryDays;
  final List<Map<String, dynamic>> tripDayWeather;
  final List<Map<String, dynamic>> tripSiteWishes;
  final List<Map<String, dynamic>> tripCourses;
  final List<Map<String, dynamic>> siteTypeDiveTypes;
  final List<Map<String, dynamic>> tripCosts;
  final List<Map<String, dynamic>> tripCostDives;
  final List<Map<String, dynamic>> tripCylinders;
  final List<Map<String, dynamic>> tripCylinderEvents;
  final List<Map<String, dynamic>> checklistTemplates;
  final List<Map<String, dynamic>> checklistTemplateSections;
  final List<Map<String, dynamic>> checklistTemplateItems;
  final List<Map<String, dynamic>> tripChecklists;
  final List<Map<String, dynamic>> tripChecklistSections;
  final List<Map<String, dynamic>> tripChecklistItems;
  final List<Map<String, dynamic>> preDiveChecklistTemplates;
  final List<Map<String, dynamic>> preDiveChecklistTemplateSections;
  final List<Map<String, dynamic>> preDiveChecklistTemplateItems;
  final List<Map<String, dynamic>> preDiveSessions;
  final List<Map<String, dynamic>> preDiveSessionSections;
  final List<Map<String, dynamic>> preDiveSessionItems;
  final List<Map<String, dynamic>> gpsTracks;
  final List<Map<String, dynamic>> navTracks;
  final List<Map<String, dynamic>> divePlans;
  final List<Map<String, dynamic>> divePlanTanks;
  final List<Map<String, dynamic>> divePlanSegments;
  final List<Map<String, dynamic>> divePlanMissions;
  final List<Map<String, dynamic>> divePlanMissionLegs;
  final List<Map<String, dynamic>> divePlanMissionMembers;
  final List<Map<String, dynamic>> divePlanEquipment;
  final List<Map<String, dynamic>> divePlanSeries;
  final List<Map<String, dynamic>> diveScenarios;
  final List<Map<String, dynamic>> diverWeightEntries;
  final List<Map<String, dynamic>> tags;
  final List<Map<String, dynamic>> diveTags;
  final List<Map<String, dynamic>> diveDiveTypes;
  final List<Map<String, dynamic>> diveCourses;
  final List<Map<String, dynamic>> diveTypes;
  final List<Map<String, dynamic>> diveRoles;
  final List<Map<String, dynamic>> customCertificationAgencies;
  final List<Map<String, dynamic>> customCertificationLevels;
  final List<Map<String, dynamic>> tankPresets;
  final List<Map<String, dynamic>> weightPresets;
  final List<Map<String, dynamic>> weightPresetEntries;
  final List<Map<String, dynamic>> equipmentSetIncludes;
  final List<Map<String, dynamic>> equipmentSetWeightPresets;
  final List<Map<String, dynamic>> equipmentSetCylinderConfigs;
  final List<Map<String, dynamic>> diveComputers;
  final List<Map<String, dynamic>> transmitters;
  final List<Map<String, dynamic>> cylinderFills;
  final List<Map<String, dynamic>> connectionMaps;

  /// Named dive profile chart presets (v620, issue #5504).
  final List<Map<String, dynamic>> chartPresets;
  final List<Map<String, dynamic>> savedQueries;
  final List<Map<String, dynamic>> rules;
  final List<Map<String, dynamic>> ruleRuns;
  final List<Map<String, dynamic>> ruleRunChanges;
  final List<Map<String, dynamic>> insightObservationDismissals;
  final List<Map<String, dynamic>> speciesCovers;
  final List<Map<String, dynamic>> speciesPractice;

  /// Inbound only since v182: older peers still send row-per-sample arrays;
  /// they apply into the legacy tables and are packed into series by
  /// [SyncDataSerializer.packLegacySamples]. Never exported, absent from
  /// [toJson].
  final List<Map<String, dynamic>> tankPressureProfiles;
  final List<Map<String, dynamic>> tideRecords;
  final List<Map<String, dynamic>> diveHealthRecords;
  final List<Map<String, dynamic>> settings;
  final List<Map<String, dynamic>> species;
  final List<Map<String, dynamic>> sightings;
  final List<Map<String, dynamic>> diveProfileEvents;
  final List<Map<String, dynamic>> diveSafetyReviews;
  final List<Map<String, dynamic>> diveSafetyFindings;
  final List<Map<String, dynamic>> emergencyChambers;
  final List<Map<String, dynamic>> incidents;
  final List<Map<String, dynamic>> manualPressureObservations;
  final List<Map<String, dynamic>> equipmentObservations;
  final List<Map<String, dynamic>> equipmentFindings;
  final List<Map<String, dynamic>> gasSwitches;
  final List<Map<String, dynamic>> diveCustomFields;
  final List<Map<String, dynamic>> importedFiles;
  final List<Map<String, dynamic>> diveDataSources;
  final List<Map<String, dynamic>> siteSpecies;
  final List<Map<String, dynamic>> siteTypes;
  final List<Map<String, dynamic>> siteSiteTypes;
  final List<Map<String, dynamic>> diveDiverRoles;
  final List<Map<String, dynamic>> diveBuddyRoles;
  final List<Map<String, dynamic>> siteTags;
  final List<Map<String, dynamic>> equipmentTags;
  final List<Map<String, dynamic>> mediaTags;

  /// Gear linked to photos and videos (v395, issue #5046).
  final List<Map<String, dynamic>> mediaEquipment;

  /// The records a photo, video or document belongs to (v433, issue #5272).
  final List<Map<String, dynamic>> mediaOwnerLinks;
  final List<Map<String, dynamic>> documentOwnerLinks;
  final List<Map<String, dynamic>> documentTags;
  final List<Map<String, dynamic>> equipmentShares;
  final List<Map<String, dynamic>> tripEquipment;
  final List<Map<String, dynamic>> tripHides;
  final List<Map<String, dynamic>> siteHides;
  final List<Map<String, dynamic>> tripShares;
  final List<Map<String, dynamic>> siteShares;
  final List<Map<String, dynamic>> equipmentOwnershipEvents;
  final List<Map<String, dynamic>> equipmentLocations;
  final List<Map<String, dynamic>> equipmentLocationMoves;
  final List<Map<String, dynamic>> diveComputerConnections;

  /// Shared site library memberships per profile (v289, issue #2567).
  final List<Map<String, dynamic>> sharedLibraryMemberships;

  /// A profile's private notes on shared site library sites (v289, issue
  /// #2567).
  final List<Map<String, dynamic>> librarySiteNotes;
  final List<Map<String, dynamic>> mediaSpecies;

  /// People tagged on photos and videos (v326, issue #1745).
  final List<Map<String, dynamic>> mediaPeople;

  /// Found divers not to be asked about (v462, issue #5887).
  final List<Map<String, dynamic>> mediaDiverDismissals;

  /// Marine life results (v381, issue #4876): a run per analysed media, the
  /// animals it found with the diver's decisions, and the crops of named
  /// ones.
  final List<Map<String, dynamic>> mediaIdentificationRuns;
  final List<Map<String, dynamic>> mediaIdentifications;
  final List<Map<String, dynamic>> mediaIdentificationCrops;
  final List<Map<String, dynamic>> siteFeatures;
  final List<Map<String, dynamic>> csvPresets;
  final List<Map<String, dynamic>> viewConfigs;
  final List<Map<String, dynamic>> fieldPresets;
  final List<Map<String, dynamic>> diveProfileSeries;
  final List<Map<String, dynamic>> tankPressureSeries;

  const SyncData({
    this.divers = const [],
    this.diverSettings = const [],
    this.dives = const [],
    this.diveProfiles = const [],
    this.diveTanks = const [],
    this.diveEquipment = const [],
    this.diveWeights = const [],
    this.diveSites = const [],
    this.equipment = const [],
    this.equipmentSets = const [],
    this.equipmentSetItems = const [],
    this.equipmentSetGeofences = const [],
    this.cylinderConfigs = const [],
    this.cylinderConfigItems = const [],
    this.qualityFindings = const [],
    this.equipmentAttributes = const [],
    this.equipmentComponents = const [],
    this.cylinderPairings = const [],
    this.mediaSmartAlbums = const [],
    this.media = const [],
    this.mediaEnrichment = const [],
    this.buddies = const [],
    this.mediaStores = const [],
    this.connectedAccounts = const [],
    this.mediaSubscriptions = const [],
    this.diveBuddies = const [],
    this.courseInstructors = const [],
    this.certifications = const [],
    this.documents = const [],
    this.documentPages = const [],
    this.courses = const [],
    this.courseRequirements = const [],
    this.courseRequirementDives = const [],
    this.serviceRecords = const [],
    this.serviceKinds = const [],
    this.serviceSchedules = const [],
    this.certificationCurrencyRules = const [],
    this.certificationCurrencyPrefs = const [],
    this.certificationCurrencyEvents = const [],
    this.diveCenters = const [],
    this.diveCenterGearNotes = const [],
    this.diveCenterPrices = const [],
    this.diveCenterTags = const [],
    this.buddyGroups = const [],
    this.buddyGroupMembers = const [],
    this.buddyTags = const [],
    this.trips = const [],
    this.liveaboardDetails = const [],
    this.itineraryDays = const [],
    this.tripDayWeather = const [],
    this.tripSiteWishes = const [],
    this.tripCourses = const [],
    this.siteTypeDiveTypes = const [],
    this.tripCosts = const [],
    this.tripCostDives = const [],
    this.tripCylinders = const [],
    this.tripCylinderEvents = const [],
    this.checklistTemplates = const [],
    this.checklistTemplateSections = const [],
    this.checklistTemplateItems = const [],
    this.tripChecklists = const [],
    this.tripChecklistSections = const [],
    this.tripChecklistItems = const [],
    this.preDiveChecklistTemplates = const [],
    this.preDiveChecklistTemplateSections = const [],
    this.preDiveChecklistTemplateItems = const [],
    this.preDiveSessions = const [],
    this.preDiveSessionSections = const [],
    this.preDiveSessionItems = const [],
    this.gpsTracks = const [],
    this.navTracks = const [],
    this.divePlans = const [],
    this.divePlanTanks = const [],
    this.divePlanSegments = const [],
    this.divePlanMissions = const [],
    this.divePlanMissionLegs = const [],
    this.divePlanMissionMembers = const [],
    this.divePlanEquipment = const [],
    this.divePlanSeries = const [],
    this.diveScenarios = const [],
    this.diverWeightEntries = const [],
    this.tags = const [],
    this.diveTags = const [],
    this.diveDiveTypes = const [],
    this.diveCourses = const [],
    this.diveTypes = const [],
    this.diveRoles = const [],
    this.customCertificationAgencies = const [],
    this.customCertificationLevels = const [],
    this.tankPresets = const [],
    this.weightPresets = const [],
    this.weightPresetEntries = const [],
    this.equipmentSetIncludes = const [],
    this.equipmentSetWeightPresets = const [],
    this.equipmentSetCylinderConfigs = const [],
    this.diveComputers = const [],
    this.transmitters = const [],
    this.cylinderFills = const [],
    this.connectionMaps = const [],
    this.chartPresets = const [],
    this.savedQueries = const [],
    this.rules = const [],
    this.ruleRuns = const [],
    this.ruleRunChanges = const [],
    this.insightObservationDismissals = const [],
    this.speciesCovers = const [],
    this.speciesPractice = const [],
    this.tankPressureProfiles = const [],
    this.tideRecords = const [],
    this.diveHealthRecords = const [],
    this.settings = const [],
    this.species = const [],
    this.sightings = const [],
    this.diveProfileEvents = const [],
    this.diveSafetyReviews = const [],
    this.diveSafetyFindings = const [],
    this.emergencyChambers = const [],
    this.incidents = const [],
    this.manualPressureObservations = const [],
    this.equipmentObservations = const [],
    this.equipmentFindings = const [],
    this.gasSwitches = const [],
    this.diveCustomFields = const [],
    this.importedFiles = const [],
    this.diveDataSources = const [],
    this.siteSpecies = const [],
    this.siteTypes = const [],
    this.siteSiteTypes = const [],
    this.diveDiverRoles = const [],
    this.diveBuddyRoles = const [],
    this.siteTags = const [],
    this.equipmentTags = const [],
    this.mediaTags = const [],
    this.mediaEquipment = const [],
    this.mediaOwnerLinks = const [],
    this.documentOwnerLinks = const [],
    this.documentTags = const [],
    this.equipmentShares = const [],
    this.tripEquipment = const [],
    this.tripHides = const [],
    this.siteHides = const [],
    this.tripShares = const [],
    this.siteShares = const [],
    this.equipmentOwnershipEvents = const [],
    this.equipmentLocations = const [],
    this.equipmentLocationMoves = const [],
    this.diveComputerConnections = const [],
    this.sharedLibraryMemberships = const [],
    this.librarySiteNotes = const [],
    this.mediaSpecies = const [],
    this.mediaPeople = const [],
    this.mediaDiverDismissals = const [],
    this.mediaIdentificationRuns = const [],
    this.mediaIdentifications = const [],
    this.mediaIdentificationCrops = const [],
    this.siteFeatures = const [],
    this.csvPresets = const [],
    this.viewConfigs = const [],
    this.fieldPresets = const [],
    this.diveProfileSeries = const [],
    this.tankPressureSeries = const [],
  });

  Map<String, dynamic> toJson() => {
    'divers': divers,
    'diverSettings': diverSettings,
    'dives': dives,
    'diveTanks': diveTanks,
    'diveEquipment': diveEquipment,
    'diveWeights': diveWeights,
    'diveSites': diveSites,
    'equipment': equipment,
    'equipmentSets': equipmentSets,
    'equipmentSetItems': equipmentSetItems,
    'equipmentSetGeofences': equipmentSetGeofences,
    'cylinderConfigs': cylinderConfigs,
    'cylinderConfigItems': cylinderConfigItems,
    'qualityFindings': qualityFindings,
    'equipmentAttributes': equipmentAttributes,
    'equipmentComponents': equipmentComponents,
    'cylinderPairings': cylinderPairings,
    'mediaSmartAlbums': mediaSmartAlbums,
    'media': media,
    'mediaEnrichment': mediaEnrichment,
    'buddies': buddies,
    'mediaStores': mediaStores,
    'connectedAccounts': connectedAccounts,
    'mediaSubscriptions': mediaSubscriptions,
    'diveBuddies': diveBuddies,
    'certifications': certifications,
    'documents': documents,
    'documentPages': documentPages,
    'courses': courses,
    'courseInstructors': courseInstructors,
    'courseRequirements': courseRequirements,
    'courseRequirementDives': courseRequirementDives,
    'serviceRecords': serviceRecords,
    'serviceKinds': serviceKinds,
    'serviceSchedules': serviceSchedules,
    'certificationCurrencyRules': certificationCurrencyRules,
    'certificationCurrencyPrefs': certificationCurrencyPrefs,
    'certificationCurrencyEvents': certificationCurrencyEvents,
    'diveCenters': diveCenters,
    'diveCenterGearNotes': diveCenterGearNotes,
    'diveCenterPrices': diveCenterPrices,
    'diveCenterTags': diveCenterTags,
    'buddyGroups': buddyGroups,
    'buddyGroupMembers': buddyGroupMembers,
    'buddyTags': buddyTags,
    'trips': trips,
    'liveaboardDetails': liveaboardDetails,
    'itineraryDays': itineraryDays,
    'tripDayWeather': tripDayWeather,
    'tripSiteWishes': tripSiteWishes,
    'tripCourses': tripCourses,
    'siteTypeDiveTypes': siteTypeDiveTypes,
    'tripCosts': tripCosts,
    'tripCostDives': tripCostDives,
    'tripCylinders': tripCylinders,
    'tripCylinderEvents': tripCylinderEvents,
    'checklistTemplates': checklistTemplates,
    'checklistTemplateSections': checklistTemplateSections,
    'checklistTemplateItems': checklistTemplateItems,
    'tripChecklists': tripChecklists,
    'tripChecklistSections': tripChecklistSections,
    'tripChecklistItems': tripChecklistItems,
    'preDiveChecklistTemplates': preDiveChecklistTemplates,
    'preDiveChecklistTemplateSections': preDiveChecklistTemplateSections,
    'preDiveChecklistTemplateItems': preDiveChecklistTemplateItems,
    'preDiveSessions': preDiveSessions,
    'preDiveSessionSections': preDiveSessionSections,
    'preDiveSessionItems': preDiveSessionItems,
    'gpsTracks': gpsTracks,
    'navTracks': navTracks,
    'divePlans': divePlans,
    'divePlanTanks': divePlanTanks,
    'divePlanSegments': divePlanSegments,
    'divePlanMissions': divePlanMissions,
    'divePlanMissionLegs': divePlanMissionLegs,
    'divePlanMissionMembers': divePlanMissionMembers,
    'divePlanEquipment': divePlanEquipment,
    'divePlanSeries': divePlanSeries,
    'diveScenarios': diveScenarios,
    'diverWeightEntries': diverWeightEntries,
    'tags': tags,
    'diveTags': diveTags,
    'diveDiveTypes': diveDiveTypes,
    'diveCourses': diveCourses,
    'diveTypes': diveTypes,
    'diveRoles': diveRoles,
    'customCertificationAgencies': customCertificationAgencies,
    'customCertificationLevels': customCertificationLevels,
    'tankPresets': tankPresets,
    'weightPresets': weightPresets,
    'weightPresetEntries': weightPresetEntries,
    'equipmentSetIncludes': equipmentSetIncludes,
    'equipmentSetWeightPresets': equipmentSetWeightPresets,
    'equipmentSetCylinderConfigs': equipmentSetCylinderConfigs,
    'diveComputers': diveComputers,
    'transmitters': transmitters,
    'cylinderFills': cylinderFills,
    'connectionMaps': connectionMaps,
    'chartPresets': chartPresets,
    'savedQueries': savedQueries,
    'rules': rules,
    'ruleRuns': ruleRuns,
    'ruleRunChanges': ruleRunChanges,
    'insightObservationDismissals': insightObservationDismissals,
    'speciesCovers': speciesCovers,
    'speciesPractice': speciesPractice,
    'tideRecords': tideRecords,
    'diveHealthRecords': diveHealthRecords,
    'settings': settings,
    'species': species,
    'sightings': sightings,
    'diveProfileEvents': diveProfileEvents,
    'diveSafetyReviews': diveSafetyReviews,
    'diveSafetyFindings': diveSafetyFindings,
    'emergencyChambers': emergencyChambers,
    'incidents': incidents,
    'manualPressureObservations': manualPressureObservations,
    'equipmentObservations': equipmentObservations,
    'equipmentFindings': equipmentFindings,
    'gasSwitches': gasSwitches,
    'diveCustomFields': diveCustomFields,
    'importedFiles': importedFiles,
    'diveDataSources': diveDataSources,
    'siteSpecies': siteSpecies,
    'siteTypes': siteTypes,
    'siteSiteTypes': siteSiteTypes,
    'diveDiverRoles': diveDiverRoles,
    'diveBuddyRoles': diveBuddyRoles,
    'siteTags': siteTags,
    'equipmentTags': equipmentTags,
    'mediaTags': mediaTags,
    'mediaEquipment': mediaEquipment,
    'mediaOwnerLinks': mediaOwnerLinks,
    'documentOwnerLinks': documentOwnerLinks,
    'documentTags': documentTags,
    'equipmentShares': equipmentShares,
    'tripEquipment': tripEquipment,
    'tripHides': tripHides,
    'siteHides': siteHides,
    'tripShares': tripShares,
    'siteShares': siteShares,
    'equipmentOwnershipEvents': equipmentOwnershipEvents,
    'equipmentLocations': equipmentLocations,
    'equipmentLocationMoves': equipmentLocationMoves,
    'diveComputerConnections': diveComputerConnections,
    'sharedLibraryMemberships': sharedLibraryMemberships,
    'librarySiteNotes': librarySiteNotes,
    'mediaSpecies': mediaSpecies,
    'mediaPeople': mediaPeople,
    'mediaDiverDismissals': mediaDiverDismissals,
    'mediaIdentificationRuns': mediaIdentificationRuns,
    'mediaIdentifications': mediaIdentifications,
    'mediaIdentificationCrops': mediaIdentificationCrops,
    'siteFeatures': siteFeatures,
    'csvPresets': csvPresets,
    'viewConfigs': viewConfigs,
    'fieldPresets': fieldPresets,
    'diveProfileSeries': diveProfileSeries,
    'tankPressureSeries': tankPressureSeries,
  };

  factory SyncData.fromJson(Map<String, dynamic> json) {
    return SyncData(
      divers: _parseList(json['divers']),
      diverSettings: _parseList(json['diverSettings']),
      dives: _parseList(json['dives']),
      diveProfiles: _parseList(json['diveProfiles']),
      diveTanks: _parseList(json['diveTanks']),
      diveEquipment: _parseList(json['diveEquipment']),
      diveWeights: _parseList(json['diveWeights']),
      diveSites: _parseList(json['diveSites']),
      equipment: _parseList(json['equipment']),
      equipmentSets: _parseList(json['equipmentSets']),
      equipmentSetItems: _parseList(json['equipmentSetItems']),
      equipmentSetGeofences: _parseList(json['equipmentSetGeofences']),
      cylinderConfigs: _parseList(json['cylinderConfigs']),
      cylinderConfigItems: _parseList(json['cylinderConfigItems']),
      qualityFindings: _parseList(json['qualityFindings']),
      equipmentAttributes: _parseList(json['equipmentAttributes']),
      equipmentComponents: _parseList(json['equipmentComponents']),
      cylinderPairings: _parseList(json['cylinderPairings']),
      mediaSmartAlbums: _parseList(json['mediaSmartAlbums']),
      media: _parseList(json['media']),
      mediaEnrichment: _parseList(json['mediaEnrichment']),
      buddies: _parseList(json['buddies']),
      mediaStores: _parseList(json['mediaStores']),
      connectedAccounts: _parseList(json['connectedAccounts']),
      mediaSubscriptions: _parseList(json['mediaSubscriptions']),
      diveBuddies: _parseList(json['diveBuddies']),
      courseInstructors: _parseList(json['courseInstructors']),
      certifications: _parseList(json['certifications']),
      documents: _parseList(json['documents']),
      documentPages: _parseList(json['documentPages']),
      courses: _parseList(json['courses']),
      courseRequirements: _parseList(json['courseRequirements']),
      courseRequirementDives: _parseList(json['courseRequirementDives']),
      serviceRecords: _parseList(json['serviceRecords']),
      serviceKinds: _parseList(json['serviceKinds']),
      serviceSchedules: _parseList(json['serviceSchedules']),
      certificationCurrencyRules: _parseList(
        json['certificationCurrencyRules'],
      ),
      certificationCurrencyPrefs: _parseList(
        json['certificationCurrencyPrefs'],
      ),
      certificationCurrencyEvents: _parseList(
        json['certificationCurrencyEvents'],
      ),
      diveCenters: _parseList(json['diveCenters']),
      diveCenterGearNotes: _parseList(json['diveCenterGearNotes']),
      diveCenterPrices: _parseList(json['diveCenterPrices']),
      diveCenterTags: _parseList(json['diveCenterTags']),
      buddyGroups: _parseList(json['buddyGroups']),
      buddyGroupMembers: _parseList(json['buddyGroupMembers']),
      buddyTags: _parseList(json['buddyTags']),
      trips: _parseList(json['trips']),
      liveaboardDetails: _parseList(json['liveaboardDetails']),
      itineraryDays: _parseList(json['itineraryDays']),
      tripDayWeather: _parseList(json['tripDayWeather']),
      tripSiteWishes: _parseList(json['tripSiteWishes']),
      tripCourses: _parseList(json['tripCourses']),
      siteTypeDiveTypes: _parseList(json['siteTypeDiveTypes']),
      tripCosts: _parseList(json['tripCosts']),
      tripCostDives: _parseList(json['tripCostDives']),
      tripCylinders: _parseList(json['tripCylinders']),
      tripCylinderEvents: _parseList(json['tripCylinderEvents']),
      checklistTemplates: _parseList(json['checklistTemplates']),
      checklistTemplateSections: _parseList(json['checklistTemplateSections']),
      checklistTemplateItems: _parseList(json['checklistTemplateItems']),
      tripChecklists: _parseList(json['tripChecklists']),
      tripChecklistSections: _parseList(json['tripChecklistSections']),
      tripChecklistItems: _parseList(json['tripChecklistItems']),
      preDiveChecklistTemplates: _parseList(json['preDiveChecklistTemplates']),
      preDiveChecklistTemplateSections: _parseList(
        json['preDiveChecklistTemplateSections'],
      ),
      preDiveChecklistTemplateItems: _parseList(
        json['preDiveChecklistTemplateItems'],
      ),
      preDiveSessions: _parseList(json['preDiveSessions']),
      preDiveSessionSections: _parseList(json['preDiveSessionSections']),
      preDiveSessionItems: _parseList(json['preDiveSessionItems']),
      gpsTracks: _parseList(json['gpsTracks']),
      navTracks: _parseList(json['navTracks']),
      divePlans: _parseList(json['divePlans']),
      divePlanTanks: _parseList(json['divePlanTanks']),
      divePlanSegments: _parseList(json['divePlanSegments']),
      divePlanMissions: _parseList(json['divePlanMissions']),
      divePlanMissionLegs: _parseList(json['divePlanMissionLegs']),
      divePlanMissionMembers: _parseList(json['divePlanMissionMembers']),
      divePlanEquipment: _parseList(json['divePlanEquipment']),
      divePlanSeries: _parseList(json['divePlanSeries']),
      diveScenarios: _parseList(json['diveScenarios']),
      diverWeightEntries: _parseList(json['diverWeightEntries']),
      tags: _parseList(json['tags']),
      diveTags: _parseList(json['diveTags']),
      diveDiveTypes: _parseList(json['diveDiveTypes']),
      diveCourses: _parseList(json['diveCourses']),
      diveTypes: _parseList(json['diveTypes']),
      diveRoles: _parseList(json['diveRoles']),
      customCertificationAgencies: _parseList(
        json['customCertificationAgencies'],
      ),
      customCertificationLevels: _parseList(json['customCertificationLevels']),
      tankPresets: _parseList(json['tankPresets']),
      weightPresets: _parseList(json['weightPresets']),
      weightPresetEntries: _parseList(json['weightPresetEntries']),
      equipmentSetIncludes: _parseList(json['equipmentSetIncludes']),
      equipmentSetWeightPresets: _parseList(json['equipmentSetWeightPresets']),
      equipmentSetCylinderConfigs: _parseList(
        json['equipmentSetCylinderConfigs'],
      ),
      diveComputers: _parseList(json['diveComputers']),
      transmitters: _parseList(json['transmitters']),
      cylinderFills: _parseList(json['cylinderFills']),
      connectionMaps: _parseList(json['connectionMaps']),
      chartPresets: _parseList(json['chartPresets']),
      savedQueries: _parseList(json['savedQueries']),
      rules: _parseList(json['rules']),
      ruleRuns: _parseList(json['ruleRuns']),
      ruleRunChanges: _parseList(json['ruleRunChanges']),
      insightObservationDismissals: _parseList(
        json['insightObservationDismissals'],
      ),
      speciesCovers: _parseList(json['speciesCovers']),
      speciesPractice: _parseList(json['speciesPractice']),
      tankPressureProfiles: _parseList(json['tankPressureProfiles']),
      tideRecords: _parseList(json['tideRecords']),
      diveHealthRecords: _parseList(json['diveHealthRecords']),
      settings: _parseList(json['settings']),
      species: _parseList(json['species']),
      sightings: _parseList(json['sightings']),
      diveProfileEvents: _parseList(json['diveProfileEvents']),
      diveSafetyReviews: _parseList(json['diveSafetyReviews']),
      diveSafetyFindings: _parseList(json['diveSafetyFindings']),
      emergencyChambers: _parseList(json['emergencyChambers']),
      incidents: _parseList(json['incidents']),
      manualPressureObservations: _parseList(
        json['manualPressureObservations'],
      ),
      equipmentObservations: _parseList(json['equipmentObservations']),
      equipmentFindings: _parseList(json['equipmentFindings']),
      gasSwitches: _parseList(json['gasSwitches']),
      diveCustomFields: _parseList(json['diveCustomFields']),
      importedFiles: _parseList(json['importedFiles']),
      diveDataSources: _parseList(json['diveDataSources']),
      siteSpecies: _parseList(json['siteSpecies']),
      siteTypes: _parseList(json['siteTypes']),
      siteSiteTypes: _parseList(json['siteSiteTypes']),
      diveDiverRoles: _parseList(json['diveDiverRoles']),
      diveBuddyRoles: _parseList(json['diveBuddyRoles']),
      siteTags: _parseList(json['siteTags']),
      equipmentTags: _parseList(json['equipmentTags']),
      mediaTags: _parseList(json['mediaTags']),
      mediaEquipment: _parseList(json['mediaEquipment']),
      mediaOwnerLinks: _parseList(json['mediaOwnerLinks']),
      documentOwnerLinks: _parseList(json['documentOwnerLinks']),
      documentTags: _parseList(json['documentTags']),
      equipmentShares: _parseList(json['equipmentShares']),
      tripEquipment: _parseList(json['tripEquipment']),
      tripHides: _parseList(json['tripHides']),
      siteHides: _parseList(json['siteHides']),
      tripShares: _parseList(json['tripShares']),
      siteShares: _parseList(json['siteShares']),
      equipmentOwnershipEvents: _parseList(json['equipmentOwnershipEvents']),
      equipmentLocations: _parseList(json['equipmentLocations']),
      equipmentLocationMoves: _parseList(json['equipmentLocationMoves']),
      diveComputerConnections: _parseList(json['diveComputerConnections']),
      sharedLibraryMemberships: _parseList(json['sharedLibraryMemberships']),
      librarySiteNotes: _parseList(json['librarySiteNotes']),
      mediaSpecies: _parseList(json['mediaSpecies']),
      mediaPeople: _parseList(json['mediaPeople']),
      mediaDiverDismissals: _parseList(json['mediaDiverDismissals']),
      mediaIdentificationRuns: _parseList(json['mediaIdentificationRuns']),
      mediaIdentifications: _parseList(json['mediaIdentifications']),
      mediaIdentificationCrops: _parseList(json['mediaIdentificationCrops']),
      siteFeatures: _parseList(json['siteFeatures']),
      csvPresets: _parseList(json['csvPresets']),
      viewConfigs: _parseList(json['viewConfigs']),
      fieldPresets: _parseList(json['fieldPresets']),
      diveProfileSeries: _parseList(json['diveProfileSeries']),
      tankPressureSeries: _parseList(json['tankPressureSeries']),
    );
  }

  static List<Map<String, dynamic>> _parseList(dynamic value) {
    if (value == null) return [];
    return (value as List).map((e) => e as Map<String, dynamic>).toList();
  }
}

/// Service for serializing and deserializing sync data
/// Bytes of packed series blob one base-export page may hold.
///
/// The streamed base pages every other table at a row count, which bounds
/// memory only while a row is small. A packed series row is not: a 1 Hz
/// hour-long dive is tens of kilobytes, and a page holds the blobs AND the
/// base64 the JSON carries, so 2,000 of them is hundreds of megabytes on
/// the very path that exists to keep a large library from materialising
/// whole (#358). Four mebibytes of blob is roughly 5.5 MB of base64 and a
/// page that stays in the tens of megabytes on any library.
const int kBaseBlobPageBytes = 4 * 1024 * 1024;

/// The prefix of [rows] whose blob bytes fit in [budget].
///
/// Always at least one row, however large: a row over the budget on its own
/// still has to move or the export never advances past it.
///
/// Top-level and public so the budgeting rule can be tested without an
/// export; nothing outside this file and its test should need it.
List<({String id, int bytes})> idsWithinBlobBudget(
  List<({String id, int bytes})> rows,
  int budget,
) {
  final taken = <({String id, int bytes})>[];
  var total = 0;
  for (final row in rows) {
    if (taken.isNotEmpty && total + row.bytes > budget) break;
    taken.add(row);
    total += row.bytes;
  }
  return taken;
}

class SyncDataSerializer {
  SyncDataSerializer({
    ImportedFileReclaimer? importedFileReclaimer,
    Future<void> Function(String trackId)? evictTrackGeometry,
  }) : _importedFileReclaimer =
           importedFileReclaimer ?? ImportedFileReclaimer(),
       _evictTrackGeometry =
           evictTrackGeometry ?? TrackGeometryCacheRepository().invalidate;

  AppDatabase get _db => DatabaseService.instance.database;
  final _log = LoggerService.forClass(SyncDataSerializer);
  final SyncRepository _syncRepository = SyncRepository();
  final ImportedFileReclaimer _importedFileReclaimer;

  /// Drops a track's cached geometry from the local cache database, which
  /// lives outside the library and so outside any delete cascade.
  final Future<void> Function(String trackId) _evictTrackGeometry;

  /// Evicts the cached geometry of each track in [trackIds].
  ///
  /// The cache is derived data, so failing to evict must never fail the
  /// merge. The local cache sweep catches a missed eviction for a deleted
  /// track; for an edited one the stale LODs stay until the track is next
  /// edited, which still beats aborting the merge over a cache.
  Future<void> _evictGeometryOf(Iterable<String> trackIds) async {
    for (final trackId in trackIds) {
      try {
        await _evictTrackGeometry(trackId);
      } catch (e, stackTrace) {
        _log.warning(
          'Could not evict cached geometry for track $trackId',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }
  }

  /// Ids of the [incoming] tracks whose cached LODs may no longer match, read
  /// BEFORE the upsert overwrites the stored rows.
  ///
  /// A trim or split made on this device evicts its own cached LODs
  /// (evictGpsTrackProvider, splitTrackProvider); one arriving from a peer only
  /// overwrites the row, and the cache has no TTL, so without this the map
  /// kept drawing the pre-trim polyline for good (issue #2447). Only a stored
  /// row that draws exactly like the incoming one proves the cache still
  /// valid, so a metadata-only edit (a rename) keeps it. A track with no
  /// stored row is included: LODs can outlive their track (a delete that
  /// predates eviction, or a failed eviction), and there is nothing to
  /// compare them against.
  Future<Set<String>> _gpsTracksWithNewGeometry(
    List<GpsTrackRow> incoming,
  ) async {
    final byId = {for (final track in incoming) track.id: track};
    final ids = byId.keys.toList();
    final geometryChanged = ids.toSet();
    // Chunked to stay under SQLite's bound-variable limit.
    for (final chunk in seriesIdChunks(ids)) {
      final stored = await (_db.select(
        _db.gpsTracks,
      )..where((t) => t.id.isIn(chunk))).get();
      for (final row in stored) {
        final next = byId[row.id]!;
        if (row.trimStartTime == next.trimStartTime &&
            row.trimEndTime == next.trimEndTime &&
            row.pointCount == next.pointCount &&
            // A null blob is left out of the upsert, so the stored points
            // stand and the cached lines still match them.
            (next.points == null || listEquals(row.points, next.points))) {
          geometryChanged.remove(row.id);
        }
      }
    }
    return geometryChanged;
  }

  /// The insert for a gps_tracks upsert.
  ///
  /// Null columns stay out of it, so a row arriving without its points blob
  /// cannot wipe the recording, but the trim bounds always go in: a null there
  /// is a peer's Reset trim, and leaving it out kept the old trim for good.
  /// Do not switch this to `.toCompanion(false)`, which would clear the blob.
  static GpsTracksCompanion _gpsTrackUpsert(GpsTrackRow track) => track
      .toCompanion(true)
      .copyWith(
        trimStartTime: Value(track.trimStartTime),
        trimEndTime: Value(track.trimEndTime),
      );

  Future<List<Map<String, dynamic>>> _safeExport(
    String label,
    Future<List<Map<String, dynamic>>> Function() loader,
  ) async {
    try {
      return await loader();
    } catch (e, stackTrace) {
      _log.error('Export failed for $label', error: e, stackTrace: stackTrace);
      throw Exception('Export failed for $label: $e');
    }
  }

  /// Full export of the entire library, used by the restore/adopt (Replace
  /// mode) path that re-materializes everything.
  ///
  /// This is NOT the changeset-log base publisher: a changeset-log base is
  /// published via [exportChangeset] with a null `hlcWatermark` -- that yields
  /// the same full snapshot but carries the changeset header fields (seq,
  /// sinceHlc, toHlc) the transport needs. Use [exportChangeset] for an
  /// incremental delta (non-null watermark).
  Future<SyncPayload> exportData({
    required String deviceId,
    int? lastSyncTimestamp,
    required List<DeletionLogData> deletions,
    String? uploadNonce,
    String? epochId,
  }) async {
    try {
      _log.info('Exporting full data snapshot');
      final data = await _buildSyncData(null);
      final checksum = await checksumOfOffIsolate(data);
      return SyncPayload(
        version: syncFormatVersion,
        exportedAt: DateTime.now().millisecondsSinceEpoch,
        deviceId: deviceId,
        lastSyncTimestamp: lastSyncTimestamp,
        checksum: checksum,
        data: data,
        deletions: _groupDeletions(deletions),
        uploadNonce: uploadNonce,
        epochId: epochId,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to export sync data',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Incremental delta: only rows changed since [hlcWatermark]. Mutable
  /// entities are filtered by their own hlc; write-once children are gathered
  /// by their HLC parent. Pass null to export everything.
  ///
  /// [childrenByOwnClock] also selects parent-gated children whose own clock
  /// is above [hlcWatermark]. Nearby sync needs it: it has no changeset log,
  /// so a child edit already published to the cloud has lost the pending
  /// mark that carries it here (issue #3731).
  ///
  /// [holdUnplacedMedia] leaves out media kept with no place, and its
  /// children, for a library with a device that would delete them (issue
  /// #5122). On by default: only a caller that knows every reader is new
  /// enough turns it off.
  Future<SyncPayload> exportChangeset({
    required String deviceId,
    required String? hlcWatermark,
    required List<DeletionLogData> deletions,
    int? seq,
    String? uploadNonce,
    String? epochId,
    bool childrenByOwnClock = false,
    bool holdUnplacedMedia = true,
  }) async {
    final data = await _buildSyncData(
      hlcWatermark,
      childrenByOwnClock: childrenByOwnClock,
      holdUnplacedMedia: holdUnplacedMedia,
    );
    // A base (null watermark) carries the FULL deletion log so a cold-start
    // reader can never miss a tombstone. An incremental changeset carries only
    // tombstones newer than the watermark; a null/legacy hlc is always included
    // (safety net), and since it is also in every base this can never drop one.
    // Comparison is String.compareTo on the canonical zero-padded HLC form,
    // matching _maxHlcInData and the row-level isBiggerThanValue data filter.
    final includedDeletions = hlcWatermark == null
        ? deletions
        : deletions
              .where((d) => d.hlc == null || d.hlc!.compareTo(hlcWatermark) > 0)
              .toList();
    final checksum = await checksumOfOffIsolate(data);
    return SyncPayload(
      version: syncFormatVersion,
      exportedAt: DateTime.now().millisecondsSinceEpoch,
      deviceId: deviceId,
      checksum: checksum,
      data: data,
      deletions: _groupDeletions(includedDeletions),
      seq: seq,
      sinceHlc: hlcWatermark,
      // Advance past BOTH data rows and included deletions so a deletion-only
      // changeset still lifts publishedHlcHigh -- otherwise the same tombstone
      // would re-publish on every sync. Keep the watermark as a floor so it can
      // never regress.
      toHlc: _maxHlc([
        _maxHlcInData(data),
        ...includedDeletions.map((d) => d.hlc),
        hlcWatermark,
      ]),
      uploadNonce: uploadNonce,
      epochId: epochId,
    );
  }

  /// [deletions] of rows of [settledRowKeys], with every row of the tables
  /// they are from: one of those took the place of each row dropped, and a
  /// deletion does not say which. Of links ([settledLinkKeys]), which can be
  /// many, only the deletions and rows that [_linksKeptFor] matches. Null
  /// when nothing is left to send.
  Future<SyncPayload?> exportDroppedRows({
    required String deviceId,
    required List<DeletionLogData> deletions,
    String? epochId,
  }) async {
    final byEntity = deletions.groupListsBy((d) => d.entityType);
    final sent = <DeletionLogData>[];
    final rows = <String, List<Map<String, dynamic>>>{};
    for (final MapEntry(key: entity, value: gone) in byEntity.entries) {
      if (settledLinkKeys.containsKey(entity)) {
        final kept = await _linksKeptFor(entity, gone);
        if (kept.isEmpty) continue;
        rows[entity] = kept;
        final clocks = {for (final row in kept) row['hlc']};
        sent.addAll(gone.where((d) => clocks.contains(d.originHlc)));
        continue;
      }
      sent.addAll(gone);
      rows[entity] = entity == 'equipmentAttributes'
          ? await _exportEquipmentAttributes(null)
          : await _exportEquipmentComponents(null);
    }
    if (sent.isEmpty) return null;
    final data = withoutHeldMedia(
      SyncData.fromJson(rows),
      await heldMediaIdsForExport(_db, holding: true),
    );
    return SyncPayload(
      version: syncFormatVersion,
      exportedAt: DateTime.now().millisecondsSinceEpoch,
      deviceId: deviceId,
      checksum: await checksumOfOffIsolate(data),
      data: data,
      deletions: _groupDeletions(sent),
      epochId: epochId,
    );
  }

  /// The links of [entityType] that may stand for ones in [gone] and that no
  /// clock shows a peer to lack: those with the very clock of a dropped one,
  /// or without one as it was. A link with a later clock goes out by that.
  Future<List<Map<String, dynamic>>> _linksKeptFor(
    String entityType,
    List<DeletionLogData> gone,
  ) async {
    final table = _syncTableFor(entityType).actualTableName;
    final clocks = {for (final d in gone) d.originHlc};
    final ids = <String>{};
    for (final chunk in clocks.slices(400)) {
      final known = chunk.nonNulls.toList();
      final where = [
        if (known.isNotEmpty)
          'hlc IN (${List.filled(known.length, '?').join(', ')})',
        if (known.length < chunk.length) 'hlc IS NULL',
      ].join(' OR ');
      final found = await _db
          .customSelect(
            'SELECT id FROM $table WHERE $where',
            variables: [for (final hlc in known) Variable.withString(hlc)],
          )
          .get();
      ids.addAll([for (final row in found) row.read<String>('id')]);
    }
    return _withPendingChildren(entityType, const [], {entityType: ids});
  }

  /// The rows a delete of [parents] takes with it ([cascadeChildIds]),
  /// whatever their clocks: for a peer that lost them so and is getting the
  /// parents back. [holdUnplacedMedia] as in [exportChangeset].
  Future<SyncPayload> exportCascadeChildren({
    required String deviceId,
    required Map<String, Set<String>> parents,
    required Map<String, List<ParentRef>> refs,
    bool holdUnplacedMedia = true,
    String? epochId,
  }) async {
    final found = await cascadeChildIds(parents: parents, refs: refs);
    final libraryDocuments = await libraryDocumentIds(_db);
    final rows = <String, List<Map<String, dynamic>>>{};
    for (final child in found.keys) {
      final own = await _withPendingChildren(child, const [], found);
      rows[child] = [
        for (final row
            in child == 'documents'
                ? withoutLibraryDocumentRows(child, own, libraryDocuments)
                : own)
          withoutDeviceLocalColumns(child, row),
      ];
    }
    final data = withoutHeldMedia(
      await _withHeldLinks(SyncData.fromJson(rows)),
      await heldMediaIdsForExport(_db, holding: holdUnplacedMedia),
    );
    return SyncPayload(
      version: syncFormatVersion,
      exportedAt: DateTime.now().millisecondsSinceEpoch,
      deviceId: deviceId,
      checksum: await checksumOfOffIsolate(data),
      data: data,
      deletions: const {},
      epochId: epochId,
    );
  }

  /// The ids of the rows a delete of [parents] (record ids by entity type)
  /// takes with it, and of those that go with them in turn. [refs] names each
  /// type's parents (SyncService.parentRefs).
  Future<Map<String, Set<String>>> cascadeChildIds({
    required Map<String, Set<String>> parents,
    required Map<String, List<ParentRef>> refs,
  }) async {
    final found = <String, Set<String>>{};
    var level = parents;
    while (level.isNotEmpty) {
      final next = <String, Set<String>>{};
      for (final MapEntry(key: child, value: childRefs) in refs.entries) {
        final ids = <String>{
          for (final ref in childRefs)
            if (!ref.nullable)
              if (level[ref.parent] case final above?)
                ...await _idsUnder(child, ref.field, above),
        }.difference(found[child] ?? const {});
        if (ids.isNotEmpty) next[child] = ids;
      }
      next.forEach((child, ids) => (found[child] ??= {}).addAll(ids));
      level = next;
    }
    return found;
  }

  /// The bytes of the blobs in the rows with [ids], by entity type. Read from
  /// the record headers, as [pendingSeriesBlobBytes] does.
  Future<int> blobBytesOf(Map<String, Set<String>> ids) async {
    var total = 0;
    for (final MapEntry(key: entityType, value: rows) in ids.entries) {
      final table = _syncTableFor(entityType);
      final lengths = [
        for (final column in table.$columns)
          if (column.type == DriftSqlType.blob)
            'COALESCE(LENGTH(${column.name}), 0)',
      ];
      if (lengths.isEmpty) continue;
      for (final chunk in rows.slices(400)) {
        final row = await _db
            .customSelect(
              'SELECT COALESCE(SUM(${lengths.join(' + ')}), 0) AS n '
              'FROM ${table.actualTableName} '
              'WHERE id IN (${List.filled(chunk.length, '?').join(', ')})',
              variables: [for (final id in chunk) Variable.withString(id)],
            )
            .getSingle();
        total += row.read<int>('n');
      }
    }
    return total;
  }

  /// The record ids of the [entityType] rows whose [field] is one of [above].
  Future<Set<String>> _idsUnder(
    String entityType,
    String field,
    Set<String> above,
  ) async {
    final table = _syncTableFor(entityType);
    final column = table.$columns
        .firstWhere((c) => wireKeyOf(c.name) == field)
        .name;
    final keys = [for (final c in table.$primaryKey) c.name];
    final ids = <String>{};
    for (final chunk in above.slices(400)) {
      final rows = await _db
          .customSelect(
            'SELECT ${keys.join(', ')} FROM ${table.actualTableName} '
            'WHERE $column IN (${List.filled(chunk.length, '?').join(', ')})',
            variables: [for (final id in chunk) Variable.withString(id)],
          )
          .get();
      ids.addAll([
        for (final row in rows)
          [for (final key in keys) row.read<String>(key)].join('|'),
      ]);
    }
    return ids;
  }

  /// Ordered table descriptors for a base snapshot, matching SyncData.toJson.
  /// `table != null` => keyset-page by `id`; otherwise `full` loads the whole
  /// (small, composite-key) table once. `blob` selects the base64 BLOB
  /// serializer (media / diveDataSources).
  List<
    ({
      String key,
      TableInfo<Table, dynamic>? table,
      bool blob,
      Future<List<Map<String, dynamic>>> Function()? full,
    })
  >
  get _baseTables => [
    (key: 'divers', table: _db.divers, blob: true, full: null),
    (key: 'diverSettings', table: _db.diverSettings, blob: false, full: null),
    (key: 'dives', table: _db.dives, blob: false, full: null),
    (key: 'diveTanks', table: _db.diveTanks, blob: false, full: null),
    (
      key: 'diveEquipment',
      table: null,
      blob: false,
      full: () => _exportDiveEquipment(null),
    ),
    (key: 'diveWeights', table: _db.diveWeights, blob: false, full: null),
    (key: 'diveSites', table: _db.diveSites, blob: false, full: null),
    (key: 'equipment', table: _db.equipment, blob: false, full: null),
    (key: 'equipmentSets', table: _db.equipmentSets, blob: false, full: null),
    (
      key: 'equipmentSetItems',
      table: null,
      blob: false,
      full: () => _exportEquipmentSetItems(null),
    ),
    (
      key: 'equipmentSetGeofences',
      table: _db.equipmentSetGeofences,
      blob: false,
      full: null,
    ),
    (
      key: 'cylinderConfigs',
      table: _db.cylinderConfigs,
      blob: false,
      full: null,
    ),
    (
      key: 'cylinderConfigItems',
      table: _db.cylinderConfigItems,
      blob: false,
      full: null,
    ),
    (
      key: 'qualityFindings',
      table: _db.qualityFindings,
      blob: false,
      full: null,
    ),
    (
      key: 'equipmentAttributes',
      table: _db.equipmentAttributes,
      blob: false,
      full: null,
    ),
    (
      key: 'equipmentComponents',
      table: _db.equipmentComponents,
      blob: false,
      full: null,
    ),
    (
      key: 'cylinderPairings',
      table: _db.cylinderPairings,
      blob: false,
      full: null,
    ),
    (
      key: 'mediaSmartAlbums',
      table: _db.mediaSmartAlbums,
      blob: false,
      full: null,
    ),
    (key: 'media', table: _db.media, blob: true, full: null),
    (
      key: 'mediaEnrichment',
      table: _db.mediaEnrichment,
      blob: false,
      full: null,
    ),
    (key: 'buddies', table: _db.buddies, blob: true, full: null),
    (key: 'mediaStores', table: _db.mediaStores, blob: false, full: null),
    (
      key: 'connectedAccounts',
      table: _db.connectedAccounts,
      blob: false,
      full: null,
    ),
    (
      key: 'mediaSubscriptions',
      table: _db.mediaSubscriptions,
      blob: false,
      full: null,
    ),
    (key: 'diveBuddies', table: _db.diveBuddies, blob: false, full: null),
    // The retired card photo BLOBs are stripped before emit (#3502), so the
    // rows page by count, not by byte budget.
    (key: 'certifications', table: _db.certifications, blob: false, full: null),
    (key: 'documents', table: _db.documents, blob: false, full: null),
    (key: 'documentPages', table: _db.documentPages, blob: true, full: null),
    (key: 'courses', table: _db.courses, blob: false, full: null),
    (
      key: 'courseInstructors',
      table: _db.courseInstructors,
      blob: false,
      full: null,
    ),
    (
      key: 'courseRequirements',
      table: _db.courseRequirements,
      blob: false,
      full: null,
    ),
    (
      key: 'courseRequirementDives',
      table: _db.courseRequirementDives,
      blob: false,
      full: null,
    ),
    (key: 'serviceRecords', table: _db.serviceRecords, blob: false, full: null),
    // serviceKinds excludes built-in reference data (isBuiltIn=false), so
    // reuse its exporter rather than paging all rows.
    (
      key: 'serviceKinds',
      table: null,
      blob: false,
      full: () => _exportServiceKinds(null),
    ),
    (
      key: 'serviceSchedules',
      table: _db.serviceSchedules,
      blob: false,
      full: null,
    ),
    // Built-in currency rules are reference data (mirrors serviceKinds).
    (
      key: 'certificationCurrencyRules',
      table: null,
      blob: false,
      full: () => _exportCertificationCurrencyRules(null),
    ),
    (
      key: 'certificationCurrencyPrefs',
      table: _db.certificationCurrencyPrefs,
      blob: false,
      full: null,
    ),
    (
      key: 'certificationCurrencyEvents',
      table: _db.certificationCurrencyEvents,
      blob: false,
      full: null,
    ),
    (key: 'diveCenters', table: _db.diveCenters, blob: true, full: null),
    (
      key: 'diveCenterGearNotes',
      table: _db.diveCenterGearNotes,
      blob: false,
      full: null,
    ),
    (
      key: 'diveCenterPrices',
      table: _db.diveCenterPrices,
      blob: false,
      full: null,
    ),
    (key: 'diveCenterTags', table: _db.diveCenterTags, blob: false, full: null),
    (key: 'buddyGroups', table: _db.buddyGroups, blob: false, full: null),
    (
      key: 'buddyGroupMembers',
      table: _db.buddyGroupMembers,
      blob: false,
      full: null,
    ),
    (key: 'buddyTags', table: _db.buddyTags, blob: false, full: null),
    (key: 'trips', table: _db.trips, blob: false, full: null),
    (
      key: 'liveaboardDetails',
      table: _db.liveaboardDetailRecords,
      blob: false,
      full: null,
    ),
    (
      key: 'itineraryDays',
      table: _db.tripItineraryDays,
      blob: false,
      full: null,
    ),
    (key: 'tripDayWeather', table: _db.tripDayWeather, blob: false, full: null),
    (key: 'tripSiteWishes', table: _db.tripSiteWishes, blob: false, full: null),
    (key: 'tripCourses', table: _db.tripCourses, blob: false, full: null),
    (
      key: 'siteTypeDiveTypes',
      table: _db.siteTypeDiveTypes,
      blob: false,
      full: null,
    ),
    (key: 'tripCosts', table: _db.tripCosts, blob: false, full: null),
    (key: 'tripCostDives', table: _db.tripCostDives, blob: false, full: null),
    (key: 'tripCylinders', table: _db.tripCylinders, blob: false, full: null),
    (
      key: 'tripCylinderEvents',
      table: _db.tripCylinderEvents,
      blob: false,
      full: null,
    ),
    (
      key: 'checklistTemplates',
      table: _db.checklistTemplates,
      blob: false,
      full: null,
    ),
    (
      key: 'checklistTemplateSections',
      table: _db.checklistTemplateSections,
      blob: false,
      full: null,
    ),
    (
      key: 'checklistTemplateItems',
      table: _db.checklistTemplateItems,
      blob: false,
      full: null,
    ),
    (key: 'tripChecklists', table: _db.tripChecklists, blob: false, full: null),
    (
      key: 'tripChecklistSections',
      table: _db.tripChecklistSections,
      blob: false,
      full: null,
    ),
    (
      key: 'tripChecklistItems',
      table: _db.tripChecklistItems,
      blob: false,
      full: null,
    ),
    // Built-in pre-dive templates (and the sections/items of built-in
    // templates) are re-seeded identically on every device, so all three
    // must be excluded from the base exactly as the incremental changeset
    // excludes them. Paging the raw table would ship the seeds and diverge
    // from exportChangeset (parity), so reuse the filtered exporters
    // (mirrors serviceKinds).
    (
      key: 'preDiveChecklistTemplates',
      table: null,
      blob: false,
      full: () => _exportPreDiveChecklistTemplates(null),
    ),
    (
      key: 'preDiveChecklistTemplateSections',
      table: null,
      blob: false,
      full: () => _exportPreDiveChecklistTemplateSections(null),
    ),
    (
      key: 'preDiveChecklistTemplateItems',
      table: null,
      blob: false,
      full: () => _exportPreDiveChecklistTemplateItems(null),
    ),
    (
      key: 'preDiveSessions',
      table: _db.preDiveSessions,
      blob: false,
      full: null,
    ),
    (
      key: 'preDiveSessionSections',
      table: _db.preDiveSessionSections,
      blob: false,
      full: null,
    ),
    (
      key: 'preDiveSessionItems',
      table: _db.preDiveSessionItems,
      blob: false,
      full: null,
    ),
    (key: 'gpsTracks', table: _db.gpsTracks, blob: true, full: null),
    (key: 'navTracks', table: _db.navTracks, blob: true, full: null),
    (key: 'divePlans', table: _db.divePlans, blob: false, full: null),
    (key: 'divePlanTanks', table: _db.divePlanTanks, blob: false, full: null),
    (
      key: 'divePlanSegments',
      table: _db.divePlanSegments,
      blob: false,
      full: null,
    ),
    (
      key: 'divePlanMissions',
      table: _db.divePlanMissions,
      blob: false,
      full: null,
    ),
    (
      key: 'divePlanMissionLegs',
      table: _db.divePlanMissionLegs,
      blob: false,
      full: null,
    ),
    (
      key: 'divePlanMissionMembers',
      table: _db.divePlanMissionMembers,
      blob: false,
      full: null,
    ),
    (
      key: 'divePlanEquipment',
      table: null,
      blob: false,
      full: () => _exportDivePlanEquipment(null),
    ),
    (key: 'divePlanSeries', table: _db.divePlanSeries, blob: false, full: null),
    (key: 'diveScenarios', table: _db.diveScenarios, blob: false, full: null),
    (
      key: 'diverWeightEntries',
      table: _db.diverWeightEntries,
      blob: false,
      full: null,
    ),
    (key: 'tags', table: _db.tags, blob: false, full: null),
    (key: 'diveTags', table: _db.diveTags, blob: false, full: null),
    (key: 'diveDiveTypes', table: _db.diveDiveTypes, blob: false, full: null),
    (key: 'diveCourses', table: _db.diveCourses, blob: false, full: null),
    // diveTypes/species/fieldPresets exclude built-in reference data
    // (isBuiltIn=false; species keeps a built-in the diver edited), so reuse
    // their exporters rather than paging all rows.
    (
      key: 'diveTypes',
      table: null,
      blob: false,
      full: () => _exportDiveTypes(null),
    ),
    (
      key: 'diveRoles',
      table: null,
      blob: false,
      full: () => _exportDiveRoles(null),
    ),
    (
      key: 'customCertificationAgencies',
      table: _db.customCertificationAgencies,
      blob: false,
      full: null,
    ),
    (
      key: 'customCertificationLevels',
      table: _db.customCertificationLevels,
      blob: false,
      full: null,
    ),
    (key: 'tankPresets', table: _db.tankPresets, blob: false, full: null),
    (key: 'weightPresets', table: _db.weightPresets, blob: false, full: null),
    (
      key: 'weightPresetEntries',
      table: _db.weightPresetEntries,
      blob: false,
      full: null,
    ),
    (
      key: 'equipmentSetIncludes',
      table: _db.equipmentSetIncludes,
      blob: false,
      full: null,
    ),
    (
      key: 'equipmentSetWeightPresets',
      table: _db.equipmentSetWeightPresets,
      blob: false,
      full: null,
    ),
    (
      key: 'equipmentSetCylinderConfigs',
      table: _db.equipmentSetCylinderConfigs,
      blob: false,
      full: null,
    ),
    (key: 'diveComputers', table: _db.diveComputers, blob: false, full: null),
    (key: 'transmitters', table: _db.transmitters, blob: false, full: null),
    (key: 'cylinderFills', table: _db.cylinderFills, blob: false, full: null),
    (key: 'connectionMaps', table: _db.connectionMaps, blob: false, full: null),
    (key: 'chartPresets', table: _db.chartPresets, blob: false, full: null),
    (key: 'savedQueries', table: _db.savedQueries, blob: false, full: null),
    (key: 'rules', table: _db.rules, blob: false, full: null),
    (key: 'ruleRuns', table: _db.ruleRuns, blob: false, full: null),
    (key: 'ruleRunChanges', table: _db.ruleRunChanges, blob: false, full: null),
    (
      key: 'insightObservationDismissals',
      table: _db.insightObservationDismissals,
      blob: false,
      full: null,
    ),
    (key: 'speciesCovers', table: _db.speciesCovers, blob: false, full: null),
    (
      key: 'speciesPractice',
      table: _db.speciesPractice,
      blob: false,
      full: null,
    ),
    (key: 'tideRecords', table: _db.tideRecords, blob: false, full: null),
    (
      key: 'diveHealthRecords',
      table: _db.diveHealthRecords,
      blob: false,
      full: null,
    ),
    (
      key: 'settings',
      table: null,
      blob: false,
      full: () => _exportSettings(null),
    ),
    (
      key: 'species',
      table: null,
      blob: false,
      full: () => _exportSpecies(null),
    ),
    (key: 'sightings', table: _db.sightings, blob: false, full: null),
    (
      key: 'diveProfileEvents',
      table: _db.diveProfileEvents,
      blob: false,
      full: null,
    ),
    (
      // PK is dive_id, not id, so the keyset pager can't stream it; the table
      // is tiny (3 columns, one row per analyzed dive) so full export is fine.
      key: 'diveSafetyReviews',
      table: null,
      blob: false,
      full: () => _exportDiveSafetyReviews(null),
    ),
    (
      key: 'diveSafetyFindings',
      table: _db.diveSafetyFindings,
      blob: false,
      full: null,
    ),
    (
      key: 'emergencyChambers',
      table: _db.emergencyChambers,
      blob: false,
      full: null,
    ),
    (key: 'incidents', table: _db.incidents, blob: false, full: null),
    (
      key: 'manualPressureObservations',
      table: _db.manualPressureObservations,
      blob: false,
      full: null,
    ),
    (
      key: 'equipmentObservations',
      table: _db.equipmentObservations,
      blob: false,
      full: null,
    ),
    (
      // No hlc: exported for equipment whose clock advanced, like the
      // safety findings ride on their dive. equipment_condition_reviews is
      // device-local and has no entry here on purpose.
      key: 'equipmentFindings',
      table: _db.equipmentFindings,
      blob: false,
      full: null,
    ),
    (key: 'gasSwitches', table: _db.gasSwitches, blob: false, full: null),
    (
      key: 'diveCustomFields',
      table: _db.diveCustomFields,
      blob: false,
      full: null,
    ),
    (key: 'importedFiles', table: _db.importedFiles, blob: true, full: null),
    (
      key: 'diveDataSources',
      table: _db.diveDataSources,
      blob: true,
      full: null,
    ),
    (key: 'siteSpecies', table: _db.siteSpecies, blob: false, full: null),
    // Custom site types only; built-ins are seeded on every device.
    (
      key: 'siteTypes',
      table: null,
      blob: false,
      full: () => _exportSiteTypes(null),
    ),
    (key: 'siteSiteTypes', table: _db.siteSiteTypes, blob: false, full: null),
    (key: 'diveDiverRoles', table: _db.diveDiverRoles, blob: false, full: null),
    (key: 'diveBuddyRoles', table: _db.diveBuddyRoles, blob: false, full: null),
    (key: 'siteTags', table: _db.siteTags, blob: false, full: null),
    (key: 'equipmentTags', table: _db.equipmentTags, blob: false, full: null),
    (key: 'mediaTags', table: _db.mediaTags, blob: false, full: null),
    (key: 'mediaEquipment', table: _db.mediaEquipment, blob: false, full: null),
    (
      key: 'mediaOwnerLinks',
      table: _db.mediaOwnerLinks,
      blob: false,
      full: null,
    ),
    (
      key: 'documentOwnerLinks',
      table: _db.documentOwnerLinks,
      blob: false,
      full: null,
    ),
    (key: 'documentTags', table: _db.documentTags, blob: false, full: null),
    (
      key: 'equipmentShares',
      table: _db.equipmentShares,
      blob: false,
      full: null,
    ),
    (key: 'tripEquipment', table: _db.tripEquipment, blob: false, full: null),
    (key: 'tripHides', table: _db.tripHides, blob: false, full: null),
    (key: 'siteHides', table: _db.siteHides, blob: false, full: null),
    (key: 'tripShares', table: _db.tripShares, blob: false, full: null),
    (key: 'siteShares', table: _db.siteShares, blob: false, full: null),
    (
      key: 'equipmentOwnershipEvents',
      table: _db.equipmentOwnershipEvents,
      blob: false,
      full: null,
    ),
    (
      key: 'equipmentLocations',
      table: _db.equipmentLocations,
      blob: false,
      full: null,
    ),
    (
      key: 'equipmentLocationMoves',
      table: _db.equipmentLocationMoves,
      blob: false,
      full: null,
    ),
    (
      key: 'diveComputerConnections',
      table: _db.diveComputerConnections,
      blob: false,
      full: null,
    ),
    (
      key: 'sharedLibraryMemberships',
      table: _db.sharedLibraryMemberships,
      blob: false,
      full: null,
    ),
    (
      key: 'librarySiteNotes',
      table: _db.librarySiteNotes,
      blob: false,
      full: null,
    ),
    (key: 'mediaSpecies', table: _db.mediaSpecies, blob: false, full: null),
    (key: 'mediaPeople', table: _db.mediaPeople, blob: false, full: null),
    (
      key: 'mediaDiverDismissals',
      table: _db.mediaDiverDismissals,
      blob: false,
      full: null,
    ),
    (
      // PK is media_id, not id, so the keyset pager can't stream it; a run
      // is small (its scanned stretches at most), one per analysed media.
      key: 'mediaIdentificationRuns',
      table: null,
      blob: false,
      full: () => _exportMediaIdentificationRuns(null),
    ),
    (
      key: 'mediaIdentifications',
      table: _db.mediaIdentifications,
      blob: true,
      full: null,
    ),
    (
      key: 'mediaIdentificationCrops',
      table: _db.mediaIdentificationCrops,
      blob: true,
      full: null,
    ),
    (key: 'siteFeatures', table: _db.siteFeatures, blob: false, full: null),
    (key: 'csvPresets', table: _db.csvPresets, blob: false, full: null),
    (key: 'viewConfigs', table: _db.viewConfigs, blob: false, full: null),
    (
      key: 'fieldPresets',
      table: null,
      blob: false,
      full: () => _exportFieldPresets(null),
    ),
    (
      key: 'diveProfileSeries',
      table: _db.diveProfileSeries,
      blob: true,
      full: null,
    ),
    (
      key: 'tankPressureSeries',
      table: _db.tankPressureSeries,
      blob: true,
      full: null,
    ),
  ];

  /// Test seam: the base table order, asserted equal to SyncData.toJson keys so
  /// a dropped/added/misordered entity is caught at build time.
  static List<String> get debugBaseTableKeys =>
      SyncDataSerializer()._baseTables.map((t) => t.key).toList();

  /// One keyset page of a BLOB table, bounded by [maxBytes] of blob rather
  /// than by a row count. Reads the ids and blob lengths first (no blob
  /// leaves SQLite for that), takes the prefix that fits, then loads only
  /// those rows.
  ///
  /// Returns an empty list at the end of the table, which is how the caller
  /// knows to stop: a short page here means the budget was reached, not that
  /// the rows ran out.
  Future<List<Map<String, dynamic>>> _pageBlobTableByBytes(
    TableInfo<Table, dynamic> table, {
    required String? cursor,
    required int limit,
    required int maxBytes,
  }) async {
    final name = table.actualTableName;
    // Every BLOB column of the table, from the schema rather than a name
    // this file would have to keep in step: `blob: true` marks any table
    // carrying one (a diver avatar, a data source fingerprint), not only
    // the packed series.
    // Intersected with what the table actually has: a database shaped by a
    // parallel branch can be missing a column this build declares, and the
    // row pager below tolerates that until a row needs mapping. Naming the
    // column in SQL would fail even on an empty table.
    final actual = {
      for (final r
          in await _db.customSelect('PRAGMA table_info("$name")').get())
        r.read<String>('name'),
    };
    final blobColumns = [
      for (final c in table.$columns)
        if (c.type == DriftSqlType.blob && actual.contains(c.name)) c.name,
    ];
    if (blobColumns.isEmpty) {
      return _pageBaseTableById(
        table,
        cursor: cursor,
        limit: limit,
        blob: true,
      );
    }
    final sizeExpr = blobColumns
        .map((c) => 'COALESCE(LENGTH("$c"), 0)')
        .join(' + ');
    final sizeRows = cursor == null
        ? await _db
              .customSelect(
                'SELECT id, $sizeExpr AS n FROM "$name" ORDER BY id LIMIT ?',
                variables: [Variable.withInt(limit)],
              )
              .get()
        : await _db
              .customSelect(
                'SELECT id, $sizeExpr AS n FROM "$name" WHERE id > ? '
                'ORDER BY id LIMIT ?',
                variables: [
                  Variable.withString(cursor),
                  Variable.withInt(limit),
                ],
              )
              .get();
    if (sizeRows.isEmpty) return const [];
    final take = idsWithinBlobBudget([
      for (final r in sizeRows)
        (id: r.read<String>('id'), bytes: r.readNullable<int>('n') ?? 0),
    ], maxBytes);
    final last = take.last.id;
    final rows = cursor == null
        ? await _db
              .customSelect(
                'SELECT * FROM "$name" WHERE id <= ? ORDER BY id',
                variables: [Variable.withString(last)],
              )
              .get()
        : await _db
              .customSelect(
                'SELECT * FROM "$name" WHERE id > ? AND id <= ? ORDER BY id',
                variables: [
                  Variable.withString(cursor),
                  Variable.withString(last),
                ],
              )
              .get();
    return [
      for (final r in rows)
        (table.map(r.data) as dynamic).toJson(serializer: _syncBlobSerializer)
            as Map<String, dynamic>,
    ];
  }

  /// One keyset page (`id > cursor`, ascending, up to [limit]) of an id-PK
  /// table, as JSON rows identical to the table's own `toJson` (BLOB serializer
  /// applied for BLOB tables). O(n) total across pages; never loads the whole
  /// table into memory.
  Future<List<Map<String, dynamic>>> _pageBaseTableById(
    TableInfo<Table, dynamic> table, {
    required String? cursor,
    required int limit,
    required bool blob,
  }) async {
    final name = table.actualTableName;
    final rows = cursor == null
        ? await _db
              .customSelect(
                'SELECT * FROM "$name" ORDER BY id LIMIT ?',
                variables: [Variable.withInt(limit)],
              )
              .get()
        : await _db
              .customSelect(
                'SELECT * FROM "$name" WHERE id > ? ORDER BY id LIMIT ?',
                variables: [
                  Variable.withString(cursor),
                  Variable.withInt(limit),
                ],
              )
              .get();
    return rows.map((r) {
      final data = table.map(r.data) as dynamic;
      return (blob
              ? data.toJson(serializer: _syncBlobSerializer)
              : data.toJson())
          as Map<String, dynamic>;
    }).toList();
  }

  /// Streams a full base snapshot to a temp file as exactly
  /// `jsonEncode(SyncPayload.toJson())`, in bounded memory (one keyset page +
  /// one write). Replaces `exportChangeset(null)` + `encodeChangeset` on the
  /// publish/compact path, whose full-graph materialization OOM-crashed iOS on
  /// large libraries (#358, write side). Rows stream in `id` order; the internal
  /// `checksum` is patched in over the streamed `data` bytes via a single
  /// seek-back so there is no second DB scan. Caller owns and must delete [path].
  ///
  /// [gzipped] writes the same document gzipped as it streams (a nearby full
  /// copy, issue #4256), so it is never on disk plain as well as compressed;
  /// the returned `byteLength` is then the compressed size.
  ///
  /// [holdUnplacedMedia] as in [exportChangeset] (issue #5122).
  Future<StreamedBase> exportBaseToTempFile({
    required String deviceId,
    required List<DeletionLogData> deletions,
    String? epochId,
    String? uploadNonce,
    int? seq,
    int pageSize = 2000,
    int blobPageBytes = kBaseBlobPageBytes,
    DateTime Function() now = DateTime.now,
    Future<Directory> Function()? tempDir,
    bool gzipped = false,
    bool holdUnplacedMedia = true,
  }) async {
    // The sink joins the directory and name itself (never a literal '/':
    // a mixed-separator path broke the Windows publish in #1304). A browser
    // has one temp directory and no provider to ask, so none is resolved.
    final directoryPath = tempDir == null && HostPlatform.isWeb
        ? null
        : (await (tempDir?.call() ?? resolveSyncTempDir())).path;
    final file = await SyncTempFiles.create(
      'ssv1_base_${deviceId}_${seq ?? 0}.${_baseTempUuid.v4()}'
      '.json${gzipped ? '.gz' : ''}',
      directoryPath: directoryPath,
    );
    final gzipSink = gzipped ? GzipTempSink(file) : null;
    final SyncTempSink out = gzipSink ?? file;
    final path = out.path;
    final digestSink = _Sha256DigestSink();
    final dataHash = sha256.startChunkedConversion(digestSink);
    final exportedAt = now().millisecondsSinceEpoch;
    String? maxRowHlc;
    var rowCount = 0;

    // Writes + hashes only the `data` object bytes (matches checksumOf,
    // which hashes jsonEncode(data.toJson())).
    Future<void> writeData(String s) async {
      final bytes = utf8.encode(s);
      dataHash.add(bytes);
      await out.add(bytes);
    }

    try {
      // Header up to (but not including) the checksum value.
      await out.add(
        utf8.encode(
          '{"version":$syncFormatVersion,"exportedAt":$exportedAt,'
          '"deviceId":${jsonEncode(deviceId)},"lastSyncTimestamp":null,'
          '"checksum":"',
        ),
      );
      final checksumOffset = out.length;
      await out.add(List.filled(64, 0x30)); // '0'*64 placeholder
      // Only the bytes up to here are patched later; the rest compresses.
      await gzipSink?.endHead();
      await out.add(utf8.encode('","data":'));

      // ---- data object (hashed) ----
      await writeData('{');
      final tables = _baseTables;
      // Library sites and their children stay out of the base (issue #2567),
      // and so do library documents (issue #4713).
      final librarySites = await librarySiteIds();
      // So does media kept with no place, while a device in the library
      // would delete it (issue #5122).
      final heldMedia = await heldMediaIdsForExport(
        _db,
        holding: holdUnplacedMedia,
        now: now,
      );
      // Media kept with no place after [heldMedia] was read, found by its
      // row's own state as the tables stream.
      final keptSince = <String>{};
      final libraryDocuments = await libraryDocumentIds(_db);
      // What each media row is on, which its own columns no longer say
      // (issue #5272), for the held check below.
      final ownerKeys = holdUnplacedMedia
          ? await mediaOwnerKeys(_db)
          : const <String, Map<String, String>>{};
      // A link this device still holds goes out as the value it held (issue
      // #4954), never as the repair's null.
      final heldLinks = await HeldReferenceStore(
        _db,
        entityTypeOf: _entityTypeForTable,
      ).exportFilter();
      for (var t = 0; t < tables.length; t++) {
        final spec = tables[t];
        if (t > 0) await writeData(',');
        await writeData('${jsonEncode(spec.key)}:[');
        var firstRow = true;

        // Fact clocks count toward the base's high-water mark as well as the
        // row clock (media sync program spec 5.1): a base whose newest change
        // is a fact write would otherwise leave the watermark below that
        // clock, and the first incremental after it would re-publish the row
        // for nothing.
        final factClockKeys = [
          for (final g in SyncFactGroups.of(spec.key)) g.clockKey,
        ];

        final heldTable = heldLinks.isEmpty ? null : _tableNameFor(spec.key);

        Future<void> emit(Map<String, dynamic> row) async {
          if (isHeldMediaRow(spec.key, row, heldMedia) ||
              isHeldMediaRow(spec.key, row, keptSince)) {
            return;
          }
          // Kept with no place while this export ran: held as well, with
          // the children that stream after it.
          if (holdUnplacedMedia &&
              spec.key == 'media' &&
              isHeldCandidateMediaRow({...row, ...?ownerKeys[row['id']]})) {
            final id = row['id'];
            if (id is String) keptSince.add(id);
            return;
          }
          if (isLibraryDocumentRow(spec.key, row, libraryDocuments)) return;
          if (librarySites.isNotEmpty) {
            if (spec.key == 'diveSites' && row['sharedLibraryId'] != null) {
              return;
            }
            if (librarySiteChildEntities.contains(spec.key) &&
                librarySites.contains(row['siteId'])) {
              return;
            }
          }
          if (!firstRow) await writeData(',');
          firstRow = false;
          rowCount++;
          for (final key in ['hlc', ...factClockKeys]) {
            final clock = row[key];
            if (clock is String &&
                (maxRowHlc == null || clock.compareTo(maxRowHlc!) > 0)) {
              maxRowHlc = clock;
            }
          }
          // Device-local columns never leave this device, in a base as in a
          // changeset (issue #2947).
          final local = withoutDeviceLocalColumns(spec.key, row);
          final wire = heldTable == null
              ? local
              : heldLinks.withHeldValues(heldTable, local);
          await writeData(jsonEncode(wire));
        }

        if (spec.table != null) {
          String? cursor;
          while (true) {
            // A blob page is short when it hit its byte budget, not when the
            // table ran out, so it pages until an empty one comes back.
            final rows = spec.blob
                ? await _pageBlobTableByBytes(
                    spec.table!,
                    cursor: cursor,
                    limit: pageSize,
                    maxBytes: blobPageBytes,
                  )
                : await _pageBaseTableById(
                    spec.table!,
                    cursor: cursor,
                    limit: pageSize,
                    blob: false,
                  );
            if (rows.isEmpty) break;
            for (final row in rows) {
              await emit(row);
            }
            cursor = rows.last['id'] as String;
            if (!spec.blob && rows.length < pageSize) break;
          }
        } else {
          for (final row in await spec.full!()) {
            await emit(row);
          }
        }
        await writeData(']');
      }
      await writeData('}');
      if (keptSince.isNotEmpty) {
        await HeldMediaStore(database: _db).hold(keptSince, at: now());
      }

      // ---- trailer (not part of the data checksum) ----
      final toHlc = _maxHlc([maxRowHlc, ...deletions.map((d) => d.hlc)]);
      final tail = <String, dynamic>{
        'deletions': _groupDeletions(
          deletions,
        ).map((k, v) => MapEntry(k, v.map((d) => d.toJson()).toList())),
        'uploadNonce': uploadNonce,
        'epochId': epochId,
        'seq': seq,
        'baseSeq': null,
        'sinceHlc': null,
        'toHlc': toHlc,
      };
      final tailBuf = StringBuffer();
      tail.forEach(
        (k, v) => tailBuf.write(',${jsonEncode(k)}:${jsonEncode(v)}'),
      );
      tailBuf.write('}');
      await out.add(utf8.encode(tailBuf.toString()));

      // ---- patch the checksum placeholder with the real data digest ----
      dataHash.close();
      await out.writeAt(
        checksumOffset,
        utf8.encode(digestSink.value.toString()),
      );
      await out.close();
      final byteLength = gzipSink?.diskLength ?? out.length;
      return (
        path: path,
        byteLength: byteLength,
        exportedAt: exportedAt,
        toHlc: toHlc,
        rowCount: rowCount,
      );
    } catch (_) {
      try {
        await out.close();
      } catch (_) {}
      try {
        await SyncTempFiles.delete(path);
      } catch (_) {}
      rethrow;
    }
  }

  /// Group a flat deletion list into the payload's entityType -> deletions map.
  Map<String, List<SyncDeletion>> _groupDeletions(
    List<DeletionLogData> deletions,
  ) {
    final deletionMap = <String, List<SyncDeletion>>{};
    for (final deletion in deletions) {
      deletionMap
          .putIfAbsent(deletion.entityType, () => [])
          .add(
            SyncDeletion(
              id: deletion.recordId,
              deletedAt: deletion.deletedAt,
              hlc: deletion.originHlc,
            ),
          );
    }
    return deletionMap;
  }

  /// The highest hlc among the HLC-stamped rows in [data] -- the watermark a
  /// changeset advances to. Null when the delta has no HLC-bearing rows.
  String? _maxHlcInData(SyncData data) {
    String? maxHlc;
    void consider(Object? h) {
      if (h is String && (maxHlc == null || h.compareTo(maxHlc!) > 0)) {
        maxHlc = h;
      }
    }

    for (final entry in data.toJson().entries) {
      final list = entry.value;
      if (list is! List) continue;
      // Fact clocks count too (spec 5.1): a row exported only because a fact
      // moved would otherwise leave the watermark below it and be re-sent on
      // every publish.
      final groups = SyncFactGroups.of(entry.key);
      for (final row in list) {
        if (row is! Map) continue;
        consider(row['hlc']);
        for (final g in groups) {
          consider(row[g.clockKey]);
        }
      }
    }
    return maxHlc;
  }

  /// The greatest of several nullable HLC strings (nulls skipped), or null when
  /// all are null. Uses String.compareTo on the canonical zero-padded form,
  /// consistent with [_maxHlcInData] and the row-level hlc filter.
  String? _maxHlc(Iterable<String?> hlcs) {
    String? maxHlc;
    for (final h in hlcs) {
      if (h == null) continue;
      if (maxHlc == null || h.compareTo(maxHlc) > 0) maxHlc = h;
    }
    return maxHlc;
  }

  /// The dive children a bulk edit writes without restamping the dive
  /// (issue #4651): tanks, weights, tags, dive types, courses and gear links.
  /// They arrive here on their own clocks, without the dive row, so applying
  /// one ticks `dives` as well: many screens, the dive list among them,
  /// refresh only on a `dives` tick.
  static const Set<String> diveChildEntitiesThatTickDives = {
    'diveTanks',
    'diveWeights',
    'diveTags',
    'diveDiveTypes',
    'diveCourses',
    'diveEquipment',
  };

  /// Ticks `dives` after a row of [entityType] was applied, when it is one of
  /// [diveChildEntitiesThatTickDives]. Inside a transaction the tick is
  /// delivered on commit, like a write's.
  void _tickDivesForChild(String entityType) {
    if (!diveChildEntitiesThatTickDives.contains(entityType)) return;
    _db.notifyUpdates({
      TableUpdate.onTable(_db.dives, kind: UpdateKind.update),
    });
  }

  /// Children with no clock of their own whose incremental export selects
  /// rows through a parent's HLC (a dive's tanks, gear links, tags and so
  /// on). A change to only such a child reached peers only if the parent was
  /// re-stamped, and a re-stamp makes this device's whole parent row win
  /// under last-writer-wins, overwriting a newer edit to it made elsewhere.
  /// So a child marked pending is also exported on its own, without its
  /// parent (see [_withPendingChildren]). Each also carries its own clock
  /// (v210), so the merge refuses a remote copy strictly older than the
  /// local one (SyncService._mergeEntity).
  static const Set<String> parentGatedChildEntities = {
    'diveTanks',
    'diveEquipment',
    'divePlanEquipment',
    'diveWeights',
    'equipmentSetItems',
    'diveBuddies',
    'courseRequirementDives',
    'tripCostDives',
    'diveTags',
    'diveDiveTypes',
    'diveCourses',
    'diveDiverRoles',
    'diveBuddyRoles',
    'siteSiteTypes',
    'siteTags',
    'equipmentTags',
    'mediaTags',
    'mediaEquipment',
    'mediaOwnerLinks',
    'documentOwnerLinks',
    'documentTags',
    'diveCenterTags',
    'buddyGroupMembers',
    'buddyTags',
    'equipmentShares',
    'tripEquipment',
    'tripHides',
    'siteHides',
    'tripShares',
    'siteShares',
    'equipmentOwnershipEvents',
    'weightPresetEntries',
    'equipmentSetIncludes',
    'equipmentSetWeightPresets',
    'equipmentSetCylinderConfigs',
    'equipmentLocationMoves',
    'diveCenterGearNotes',
    'diveCenterPrices',
    'tideRecords',
    'diveHealthRecords',
    'sightings',
    'diveCustomFields',
    'diveDataSources',
    'siteSpecies',
    'diveProfileEvents',
    'diveSafetyReviews',
    'diveSafetyFindings',
    'gasSwitches',
  };

  /// Rows that export on their own clock but merge as blind upserts (no
  /// conflict cards). Like [parentGatedChildEntities] they carry an hlc, so
  /// the merge refuses a copy strictly older than the local row
  /// (SyncService._mergeEntity); unlike them they are selected for export by
  /// their own clock, so they must not join that set, which also drives the
  /// pending-children export.
  static const Set<String> clockGuardedEntities = {
    'media',
    'mediaEnrichment',
    'mediaSpecies',
    'mediaPeople',
    'mediaDiverDismissals',
    'mediaIdentificationRuns',
    'mediaIdentifications',
    'mediaIdentificationCrops',
    'mediaStores',
    'species',
    'importedFiles',
    'fieldPresets',
  };

  /// Every entity whose rows carry their own HLC, whether they reach a peer
  /// through a parent ([parentGatedChildEntities]) or on their own clock
  /// ([clockGuardedEntities]).
  ///
  /// Tombstone and revival decisions read this, not the parent-gated set
  /// alone. The media tables joined the stale-copy guard through their own
  /// set, and the deletion paths were left comparing them by `updatedAt`:
  /// `mediaSpecies` has no such column, so a local edit made after a peer's
  /// delete was treated as ageless and deleted as stale.
  static final Set<String> ownClockEntities = {
    ...parentGatedChildEntities,
    ...clockGuardedEntities,
  };

  /// Writes one fact group's columns and clock with explicit values, nulls
  /// included. The media upsert builds its insert with nullToAbsent, so a
  /// cleared stamp would never land through it (media sync program spec
  /// 5.1).
  Future<void> writeFactGroup(
    String entityType,
    String recordId,
    SyncFactGroup group,
    Map<String, dynamic> values,
  ) async {
    final target = SyncFactGroups.tables[entityType];
    if (target == null) return;
    // Only the keys the merge resolved: a column absent from [values] is one
    // neither side carried, and writing null for it would clear a fact
    // nobody asked to clear (an explicit null IS present and does clear).
    final assignments = {
      for (final e in {
        ...group.columns,
        group.clockKey: group.clockColumn,
      }.entries)
        if (values.containsKey(e.key)) e.key: e.value,
    };
    if (assignments.isEmpty) return;
    final set = assignments.values.map((c) => '"$c" = ?').join(', ');
    final args = [
      for (final key in assignments.keys)
        switch (values[key]) {
          final bool b => b ? 1 : 0,
          final Object? v => v,
        },
    ];
    // customUpdate, not customStatement: a stale remote row whose fact group
    // is newer skips the batched upsert, so this is the ONLY write for that
    // record. customStatement tells Drift nothing about what changed, so the
    // media query streams would not rebuild and a peer's new upload or
    // verification facts stayed invisible to whatever was on screen until an
    // unrelated reload.
    await _db.customUpdate(
      'UPDATE "${target.table}" SET $set WHERE "${target.pk}" = ?',
      variables: [
        for (final a in args)
          switch (a) {
            final int v => Variable.withInt(v),
            final String v => Variable.withString(v),
            final double v => Variable.withReal(v),
            final bool v => Variable.withBool(v),
            null => const Variable<String>(null),
            final Object v => Variable.withString(v.toString()),
          },
        Variable.withString(recordId),
      ],
      updates: {_tableNamed(target.table)},
      updateKind: UpdateKind.update,
    );
  }

  /// The clearable columns of each parent-gated type (see clearableColumns),
  /// by JSON key. Fixed by the schema, so an adopt's many batches build it
  /// once; the table itself is looked up per call, since [_db] follows
  /// whichever database is open.
  final Map<String, Map<String, String>> _clearableChildColumns = {};

  /// Clock-guarded types whose explicit nulls land the way a parent-gated
  /// child's do (#2644): applied with the same blind upsert, which drops
  /// nulls, so a deliberate clear needs [clearChildColumns] too. A species
  /// tag the app applied is confirmed by clearing its marks to null (issue
  /// #4727); without this the confirm would never reach a peer.
  static const Map<String, String> clockGuardedClearTables = {
    'mediaSpecies': 'media_species',
    // A rescan from the start sets a video's scan back to nothing, and a
    // run named again with no place clears its cell (issue #4876).
    'mediaIdentificationRuns': 'media_identification_runs',
  };

  /// The only JSON keys a clock-guarded type's copy may clear: the marks a
  /// confirm clears. Its other nullable columns (a tag's notes, box and
  /// sighting) keep the blind upsert's rule, so a newer copy that simply
  /// lacks them never erases what this device holds.
  static const Map<String, Set<String>> clockGuardedClearKeys = {
    'mediaSpecies': {'unconfirmed', 'createdSighting', 'createdSpecies'},
    'mediaIdentificationRuns': {
      'scannedMs',
      'videoDurationMs',
      'scannedRanges',
      'locationCell',
    },
  };

  /// The SQL table [clearChildColumns] writes for [entityType], or null for
  /// a type whose clears it does not handle.
  static String? clearTableFor(String entityType) =>
      parentGatedTables[entityType] ?? clockGuardedClearTables[entityType];

  TableInfo<Table, Object?> _parentGatedTable(String entityType) {
    final tableName = clearTableFor(entityType)!;
    return _db.allTables.firstWhere((t) => t.actualTableName == tableName);
  }

  Map<String, String> _clearableFor(String entityType) =>
      _clearableChildColumns.putIfAbsent(entityType, () {
        final all = clearableColumns(
          _parentGatedTable(entityType),
          keyColumns: _parentGatedKeyColumns[entityType] ?? const ['id'],
        );
        final allowed = clockGuardedClearKeys[entityType];
        return allowed == null
            ? all
            : {
                for (final e in all.entries)
                  if (allowed.contains(e.key)) e.key: e.value,
              };
      });

  /// The JSON keys a clear on [entityType] may name (see clearableColumns):
  /// empty for a type outside [parentGatedChildEntities] or one with nothing
  /// clearable, so a caller can skip collecting clears for it (#2644).
  Iterable<String> clearableChildKeys(String entityType) =>
      clearTableFor(entityType) != null
      ? _clearableFor(entityType).keys
      : const [];

  /// Writes deliberate clears on parent-gated children (#2644).
  ///
  /// The upsert that applied each row builds with nullToAbsent, so a null it
  /// carries never lands. The merge collects the keys a strictly newer copy
  /// set to null (see isNewerChildCopy), and adopt the keys each replayed
  /// row sets to null, and both hand them here; [clears] maps a sync record
  /// id to those JSON keys. Only nullable, undefaulted columns outside the
  /// row's key are written, so a malformed payload can neither fail on a
  /// NOT NULL column nor move a row.
  ///
  /// Rows clearing the same columns share one statement per chunk of ids,
  /// and a row whose columns are already null is not rewritten: an adopt
  /// replays every row, each carrying explicit nulls, and a statement per
  /// row made a large adopt crawl.
  ///
  /// A junction applied lowest-id-per-pair can keep a local id over the
  /// remote one; its clear then matches no row. Those junctions carry no
  /// nullable user columns worth clearing.
  Future<void> clearChildColumns(
    String entityType,
    Map<String, Set<String>> clears,
  ) async {
    final tableName = clearTableFor(entityType);
    if (tableName == null || clears.isEmpty) return;
    final table = _parentGatedTable(entityType);
    final keys = _parentGatedKeyColumns[entityType] ?? const ['id'];
    final clearable = _clearableFor(entityType);
    // Rows clearing the same columns, keyed by those columns joined.
    final groups =
        <String, ({List<String> columns, List<List<String>> rows})>{};
    for (final MapEntry(key: recordId, value: jsonKeys) in clears.entries) {
      final columns = {for (final k in jsonKeys) ?clearable[k]}.toList()
        ..sort();
      if (columns.isEmpty) continue;
      final keyValues = keys.length == 1 ? [recordId] : recordId.split('|');
      if (keyValues.length != keys.length) continue;
      (groups[columns.join(',')] ??= (
        columns: columns,
        rows: [],
      )).rows.add(keyValues);
    }
    final keyList = keys.length == 1
        ? '"${keys.single}"'
        : '(${keys.map((k) => '"$k"').join(', ')})';
    // A composite key binds a variable per column (see
    // _fetchParentGatedChildren).
    final perStatement = 900 ~/ keys.length;
    for (final (:columns, :rows) in groups.values) {
      for (var i = 0; i < rows.length; i += perStatement) {
        final chunk = rows.sublist(i, math.min(i + perStatement, rows.length));
        final placeholders = keys.length == 1
            ? chunk.map((_) => '?').join(', ')
            : 'VALUES ${chunk.map((_) => '(${keys.map((_) => '?').join(', ')})').join(', ')}';
        // customUpdate, not customStatement, so Drift's query streams
        // rebuild (the same reason as writeFactGroup).
        await _db.customUpdate(
          'UPDATE "$tableName" '
          'SET ${columns.map((c) => '"$c" = NULL').join(', ')} '
          'WHERE $keyList IN ($placeholders) '
          'AND (${columns.map((c) => '"$c" IS NOT NULL').join(' OR ')})',
          variables: [
            for (final row in chunk)
              for (final v in row) Variable.withString(v),
          ],
          updates: {table},
          updateKind: UpdateKind.update,
        );
      }
    }
  }

  /// The sync record id of a [parentGatedChildEntities] row: the
  /// [syncRecordId] the merge keys it by (a composite key is joined with
  /// `|`).
  @visibleForTesting
  static String? parentGatedRecordId(
    String entityType,
    Map<String, dynamic> row,
  ) => syncRecordId(entityType, row);

  /// The SQL table of each [parentGatedChildEntities] type. A test pins it
  /// to SyncRepository.hlcTargets, which stamps the same tables.
  @visibleForTesting
  static const Map<String, String> parentGatedTables = {
    'diveTanks': 'dive_tanks',
    'diveEquipment': 'dive_equipment',
    'divePlanEquipment': 'dive_plan_equipment',
    'diveWeights': 'dive_weights',
    'equipmentSetItems': 'equipment_set_items',
    'diveBuddies': 'dive_buddies',
    'courseRequirementDives': 'course_requirement_dives',
    'tripCostDives': 'trip_cost_dives',
    'diveTags': 'dive_tags',
    'siteSiteTypes': 'site_site_types',
    'diveDiverRoles': 'dive_diver_roles',
    'diveBuddyRoles': 'dive_buddy_roles',
    'siteTags': 'site_tags',
    'equipmentTags': 'equipment_tags',
    'mediaTags': 'media_tags',
    'mediaEquipment': 'media_equipment',
    'mediaOwnerLinks': 'media_owner_links',
    'documentOwnerLinks': 'document_owner_links',
    'documentTags': 'document_tags',
    'diveCenterTags': 'dive_center_tags',
    'buddyGroupMembers': 'buddy_group_members',
    'buddyTags': 'buddy_tags',
    'equipmentShares': 'equipment_shares',
    'tripEquipment': 'trip_equipment',
    'tripHides': 'trip_hides',
    'siteHides': 'site_hides',
    'tripShares': 'trip_shares',
    'siteShares': 'site_shares',
    'equipmentOwnershipEvents': 'equipment_ownership_events',
    'equipmentLocationMoves': 'equipment_location_moves',
    'diveDiveTypes': 'dive_dive_types',
    'diveCourses': 'dive_courses',
    'weightPresetEntries': 'weight_preset_entries',
    'equipmentSetIncludes': 'equipment_set_includes',
    'equipmentSetWeightPresets': 'equipment_set_weight_presets',
    'equipmentSetCylinderConfigs': 'equipment_set_cylinder_configs',
    'diveCenterGearNotes': 'dive_center_gear_notes',
    'diveCenterPrices': 'dive_center_prices',
    'tideRecords': 'tide_records',
    'diveHealthRecords': 'dive_health_records',
    'sightings': 'sightings',
    'diveCustomFields': 'dive_custom_fields',
    'diveDataSources': 'dive_data_sources',
    'siteSpecies': 'site_species',
    'diveProfileEvents': 'dive_profile_events',
    'diveSafetyReviews': 'dive_safety_reviews',
    'diveSafetyFindings': 'dive_safety_findings',
    'gasSwitches': 'gas_switches',
  };

  /// The key columns of a [parentGatedChildEntities] table, in the order
  /// its sync record id joins them with `|`.
  static const Map<String, List<String>> _parentGatedKeyColumns = {
    'diveEquipment': ['dive_id', 'equipment_id'],
    'divePlanEquipment': ['plan_id', 'equipment_id'],
    'equipmentSetItems': ['set_id', 'equipment_id'],
    'diveSafetyReviews': ['dive_id'],
    // Clock-guarded, not parent-gated: listed for its clears (issue #4876).
    'mediaIdentificationRuns': ['media_id'],
  };

  /// [ids] of a [parentGatedChildEntities] type in one query (per chunk the
  /// caller hands in), keyed by sync record id; a missing id is absent. A
  /// read per row turned every export or merge carrying many children (a
  /// re-parse's events, a bulk edit's links) into hundreds of queries.
  Future<Map<String, Map<String, dynamic>>> _fetchParentGatedChildren(
    String entityType,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return {};
    final tableName = parentGatedTables[entityType]!;
    final table = _db.allTables.firstWhere(
      (t) => t.actualTableName == tableName,
    );
    final keys = _parentGatedKeyColumns[entityType] ?? const ['id'];
    // A composite key binds a variable per column, so a batch sized for
    // single ids would bind twice SQLite's ~999 limit.
    final perStatement = 900 ~/ keys.length;
    if (ids.length > perStatement) {
      final merged = <String, Map<String, dynamic>>{};
      for (var i = 0; i < ids.length; i += perStatement) {
        final end = math.min(i + perStatement, ids.length);
        merged.addAll(
          await _fetchParentGatedChildren(entityType, ids.sublist(i, end)),
        );
      }
      return merged;
    }
    final tuples = [
      for (final id in ids)
        if (keys.length == 1)
          [id]
        else if (id.split('|') case final parts when parts.length == 2)
          parts,
    ];
    if (tuples.isEmpty) return {};
    final placeholders = keys.length == 1
        ? tuples.map((_) => '?').join(', ')
        : 'VALUES ${tuples.map((_) => '(${keys.map((_) => '?').join(', ')})').join(', ')}';
    final keyList = keys.length == 1 ? keys.single : '(${keys.join(', ')})';
    final rows = await _db
        .customSelect(
          'SELECT * FROM $tableName WHERE $keyList IN ($placeholders)',
          variables: [
            for (final tuple in tuples)
              for (final value in tuple) Variable.withString(value),
          ],
          readsFrom: {table},
        )
        .get();
    final byId = <String, Map<String, dynamic>>{};
    for (final row in rows) {
      final data = table.map(row.data);
      if (data is! DataClass) continue;
      final json = data.toJson(serializer: _syncBlobSerializer);
      final id = parentGatedRecordId(entityType, json);
      if (id != null) byId[id] = json;
    }
    return byId;
  }

  /// Pending sync record ids for [parentGatedChildEntities], by entity type.
  Future<Map<String, Set<String>>> _pendingParentGatedChildIds() async {
    final rows =
        await (_db.select(_db.syncRecords)..where(
              (t) =>
                  t.syncStatus.isIn(SyncMarkStatus.outgoing) &
                  t.entityType.isIn(parentGatedChildEntities),
            ))
            .get();
    final byType = <String, Set<String>>{};
    for (final row in rows) {
      byType.putIfAbsent(row.entityType, () => <String>{}).add(row.recordId);
    }
    return byType;
  }

  /// Record ids of [parentGatedChildEntities] rows whose own clock is above
  /// [hlc], by entity type. Tables a partial database lacks are skipped.
  Future<Map<String, Set<String>>> _parentGatedChildIdsAbove(String hlc) async {
    final present = {
      for (final r
          in await _db
              .customSelect(
                "SELECT name FROM sqlite_master WHERE type = 'table'",
              )
              .get())
        r.read<String>('name'),
    };
    final byType = <String, Set<String>>{};
    for (final entry in parentGatedTables.entries) {
      if (!present.contains(entry.value)) continue;
      final table = _db.allTables.firstWhere(
        (t) => t.actualTableName == entry.value,
      );
      final rows = await _db
          .customSelect(
            'SELECT * FROM ${entry.value} WHERE hlc > ?',
            variables: [Variable.withString(hlc)],
            readsFrom: {table},
          )
          .get();
      for (final row in rows) {
        final data = table.map(row.data);
        if (data is! DataClass) continue;
        final id = parentGatedRecordId(
          entry.key,
          data.toJson(serializer: _syncBlobSerializer),
        );
        if (id != null) byType.putIfAbsent(entry.key, () => <String>{}).add(id);
      }
    }
    return byType;
  }

  /// [rows] from the parent-gated export plus every pending [entityType] row
  /// it did not already include. A pending id whose row is gone is skipped:
  /// its deletion travels as a tombstone.
  Future<List<Map<String, dynamic>>> _withPendingChildren(
    String entityType,
    List<Map<String, dynamic>> rows,
    Map<String, Set<String>> pendingChildren,
  ) async {
    final pending = pendingChildren[entityType];
    if (pending == null || pending.isEmpty) return rows;
    final present = {
      for (final row in rows) ?parentGatedRecordId(entityType, row),
    };
    final missing = [
      for (final id in pending)
        if (!present.contains(id)) id,
    ];
    if (missing.isEmpty) return rows;
    var extra = (await fetchRecords(entityType, missing)).values.toList();
    if (librarySiteChildEntities.contains(entityType)) {
      extra = await _withoutLibrarySiteRows(entityType, extra);
    }
    if (libraryDocumentChildEntities.contains(entityType)) {
      extra = withoutLibraryDocumentRows(
        entityType,
        extra,
        await libraryDocumentIds(_db),
      );
    }
    return extra.isEmpty ? rows : [...rows, ...extra];
  }

  /// Build the full SyncData, filtering by [hlcSince] (null = full export).
  Future<SyncData> _buildSyncData(
    String? hlcSince, {
    bool childrenByOwnClock = false,
    bool holdUnplacedMedia = true,
  }) async {
    final heldMedia = await heldMediaIdsForExport(
      _db,
      holding: holdUnplacedMedia,
    );
    final data = await _withHeldLinks(
      await _withLibrarySiteIdsMemo(
        () => _buildSyncDataUnmemoised(
          hlcSince,
          childrenByOwnClock: childrenByOwnClock,
        ),
      ),
    );
    // A file kept with no place while the export ran is held as well, and
    // recorded so the release finds it.
    final keptSince = holdUnplacedMedia
        ? unplacedKeptMediaIn(
            data,
            ownerKeys: await mediaOwnerKeys(_db),
          ).difference(heldMedia)
        : const <String>{};
    if (keptSince.isNotEmpty) {
      await HeldMediaStore(database: _db).hold(keptSince, at: DateTime.now());
    }
    return withoutHeldMedia(data, {...heldMedia, ...keptSince});
  }

  /// The wire entity type whose rows live in the SQL table [table], or null
  /// for a table that does not sync. Read by the held references to match
  /// tombstones, which are keyed by entity type.
  String? _entityTypeForTable(String table) => (_entityTypesByTable ??= {
    for (final type in const SyncData().toJson().keys.toList().reversed)
      ?_tableNameFor(type): type,
  })[table];

  static Map<String, String>? _entityTypesByTable;

  /// The SQL table behind the wire key [entityType], or null for a key with
  /// no table of its own.
  String? _tableNameFor(String entityType) {
    try {
      return _syncTableFor(entityType).actualTableName;
    } on ArgumentError {
      return null;
    }
  }

  /// [data] with each link this device still holds carrying the value it
  /// held (issue #4954). A held link is cleared here only because its parent
  /// has not arrived yet; sending that null would clear it on every device.
  /// Sending the held value (rather than leaving the column out) also gives
  /// the link to a device that has never had the row: it keeps the link, or
  /// holds it in turn until the parent reaches it.
  Future<SyncData> _withHeldLinks(SyncData data) async {
    final filter = await HeldReferenceStore(
      _db,
      entityTypeOf: _entityTypeForTable,
    ).exportFilter();
    if (filter.isEmpty) return data;
    final json = data.toJson();
    var changed = false;
    final stripped = <String, dynamic>{};
    for (final entry in json.entries) {
      final table = _tableNameFor(entry.key);
      final rows = entry.value;
      if (table == null || !filter.covers(table) || rows is! List) {
        stripped[entry.key] = rows;
        continue;
      }
      changed = true;
      stripped[entry.key] = [
        for (final row in rows)
          filter.withHeldValues(table, row as Map<String, dynamic>),
      ];
    }
    return changed ? SyncData.fromJson(stripped) : data;
  }

  Future<SyncData> _buildSyncDataUnmemoised(
    String? hlcSince, {
    bool childrenByOwnClock = false,
  }) async {
    // A base (null hlcSince) already carries every row.
    final pending = hlcSince == null
        ? const <String, Set<String>>{}
        : await _pendingParentGatedChildIds();
    final byOwnClock = hlcSince != null && childrenByOwnClock
        ? await _parentGatedChildIdsAbove(hlcSince)
        : const <String, Set<String>>{};
    final pendingChildren = {
      for (final type in {...pending.keys, ...byOwnClock.keys})
        type: {...?pending[type], ...?byOwnClock[type]},
    };
    // Read ahead of the computers, which must cover every row below that
    // references one (issue #4368).
    final dives = await _safeExport('dives', () => _exportDives(hlcSince));
    final diveDataSources = await _safeExport(
      'diveDataSources',
      () async => _withPendingChildren(
        'diveDataSources',
        await _exportDiveDataSources(hlcSince),
        pendingChildren,
      ),
    );
    final diveTanks = await _safeExport(
      'diveTanks',
      () async => _withPendingChildren(
        'diveTanks',
        await _exportDiveTanks(hlcSince),
        pendingChildren,
      ),
    );
    final qualityFindings = await _safeExport(
      'qualityFindings',
      () => _exportQualityFindings(hlcSince),
    );
    final transmitters = await _safeExport(
      'transmitters',
      () => _exportTransmitters(hlcSince),
    );
    final diveProfileEvents = await _safeExport(
      'diveProfileEvents',
      () async => _withPendingChildren(
        'diveProfileEvents',
        await _exportDiveProfileEvents(hlcSince),
        pendingChildren,
      ),
    );
    final gasSwitches = await _safeExport(
      'gasSwitches',
      () async => _withPendingChildren(
        'gasSwitches',
        await _exportGasSwitches(hlcSince),
        pendingChildren,
      ),
    );
    final diveComputerConnections = await _safeExport(
      'diveComputerConnections',
      () => _exportDiveComputerConnections(hlcSince),
    );
    final diveProfileSeries = await _safeExport(
      'diveProfileSeries',
      () => _exportDiveProfileSeries(hlcSince),
    );
    final tankPressureSeries = await _safeExport(
      'tankPressureSeries',
      () => _exportTankPressureSeries(hlcSince),
    );
    return SyncData(
      divers: await _safeExport('divers', () => _exportDivers(hlcSince)),
      diverSettings: await _safeExport(
        'diverSettings',
        () => _exportDiverSettings(hlcSince),
      ),
      dives: dives,
      diveTanks: diveTanks,
      diveEquipment: await _safeExport(
        'diveEquipment',
        () async => _withPendingChildren(
          'diveEquipment',
          await _exportDiveEquipment(hlcSince),
          pendingChildren,
        ),
      ),
      diveWeights: await _safeExport(
        'diveWeights',
        () async => _withPendingChildren(
          'diveWeights',
          await _exportDiveWeights(hlcSince),
          pendingChildren,
        ),
      ),
      diveSites: await _safeExport(
        'diveSites',
        () => _exportDiveSites(hlcSince),
      ),
      equipment: await _safeExport(
        'equipment',
        () => _exportEquipment(hlcSince),
      ),
      equipmentSets: await _safeExport(
        'equipmentSets',
        () => _exportEquipmentSets(hlcSince),
      ),
      equipmentSetItems: await _safeExport(
        'equipmentSetItems',
        () async => _withPendingChildren(
          'equipmentSetItems',
          await _exportEquipmentSetItems(hlcSince),
          pendingChildren,
        ),
      ),
      equipmentSetGeofences: await _safeExport(
        'equipmentSetGeofences',
        () => _exportEquipmentSetGeofences(hlcSince),
      ),
      cylinderConfigs: await _safeExport(
        'cylinderConfigs',
        () => _exportCylinderConfigs(hlcSince),
      ),
      cylinderConfigItems: await _safeExport(
        'cylinderConfigItems',
        () => _exportCylinderConfigItems(hlcSince),
      ),
      qualityFindings: qualityFindings,
      equipmentAttributes: await _safeExport(
        'equipmentAttributes',
        () => _exportEquipmentAttributes(hlcSince),
      ),
      equipmentComponents: await _safeExport(
        'equipmentComponents',
        () => _exportEquipmentComponents(hlcSince),
      ),
      cylinderPairings: await _safeExport(
        'cylinderPairings',
        () => _exportCylinderPairings(hlcSince),
      ),
      mediaSmartAlbums: await _safeExport(
        'mediaSmartAlbums',
        () => _exportMediaSmartAlbums(hlcSince),
      ),
      media: await _safeExport('media', () => _exportMedia(hlcSince)),
      mediaEnrichment: await _safeExport(
        'mediaEnrichment',
        () => _exportMediaEnrichment(hlcSince),
      ),
      buddies: await _safeExport('buddies', () => _exportBuddies(hlcSince)),
      mediaStores: await _safeExport(
        'mediaStores',
        () => _exportMediaStores(hlcSince),
      ),
      connectedAccounts: await _safeExport(
        'connectedAccounts',
        () => _exportConnectedAccounts(hlcSince),
      ),
      mediaSubscriptions: await _safeExport(
        'mediaSubscriptions',
        () => _exportMediaSubscriptions(hlcSince),
      ),
      diveBuddies: await _safeExport(
        'diveBuddies',
        () async => _withPendingChildren(
          'diveBuddies',
          await _exportDiveBuddies(hlcSince),
          pendingChildren,
        ),
      ),
      courseInstructors: await _safeExport(
        'courseInstructors',
        () => _exportCourseInstructors(hlcSince),
      ),
      certifications: await _safeExport(
        'certifications',
        () => _exportCertifications(hlcSince),
      ),
      documents: await _safeExport(
        'documents',
        () => _exportDocuments(hlcSince),
      ),
      documentPages: await _safeExport(
        'documentPages',
        () => _exportDocumentPages(hlcSince),
      ),
      courses: await _safeExport('courses', () => _exportCourses(hlcSince)),
      courseRequirements: await _safeExport(
        'courseRequirements',
        () => _exportCourseRequirements(hlcSince),
      ),
      courseRequirementDives: await _safeExport(
        'courseRequirementDives',
        () async => _withPendingChildren(
          'courseRequirementDives',
          await _exportCourseRequirementDives(hlcSince),
          pendingChildren,
        ),
      ),
      serviceRecords: await _safeExport(
        'serviceRecords',
        () => _exportServiceRecords(hlcSince),
      ),
      serviceKinds: await _safeExport(
        'serviceKinds',
        () => _exportServiceKinds(hlcSince),
      ),
      serviceSchedules: await _safeExport(
        'serviceSchedules',
        () => _exportServiceSchedules(hlcSince),
      ),
      certificationCurrencyRules: await _safeExport(
        'certificationCurrencyRules',
        () => _exportCertificationCurrencyRules(hlcSince),
      ),
      certificationCurrencyPrefs: await _safeExport(
        'certificationCurrencyPrefs',
        () => _exportCertificationCurrencyPrefs(hlcSince),
      ),
      certificationCurrencyEvents: await _safeExport(
        'certificationCurrencyEvents',
        () => _exportCertificationCurrencyEvents(hlcSince),
      ),
      diveCenters: await _safeExport(
        'diveCenters',
        () => _exportDiveCenters(hlcSince),
      ),
      diveCenterGearNotes: await _safeExport(
        'diveCenterGearNotes',
        () async => _withPendingChildren(
          'diveCenterGearNotes',
          await _exportDiveCenterGearNotes(hlcSince),
          pendingChildren,
        ),
      ),
      diveCenterPrices: await _safeExport(
        'diveCenterPrices',
        () async => _withPendingChildren(
          'diveCenterPrices',
          await _exportDiveCenterPrices(hlcSince),
          pendingChildren,
        ),
      ),
      trips: await _safeExport('trips', () => _exportTrips(hlcSince)),
      liveaboardDetails: await _safeExport(
        'liveaboardDetails',
        () => _exportLiveaboardDetails(hlcSince),
      ),
      itineraryDays: await _safeExport(
        'itineraryDays',
        () => _exportItineraryDays(hlcSince),
      ),
      tripDayWeather: await _safeExport(
        'tripDayWeather',
        () => _exportTripDayWeather(hlcSince),
      ),
      tripSiteWishes: await _safeExport(
        'tripSiteWishes',
        () => _exportTripSiteWishes(hlcSince),
      ),
      tripCourses: await _safeExport(
        'tripCourses',
        () => _exportTripCourses(hlcSince),
      ),
      siteTypeDiveTypes: await _safeExport(
        'siteTypeDiveTypes',
        () => _exportSiteTypeDiveTypes(hlcSince),
      ),
      tripCosts: await _safeExport(
        'tripCosts',
        () => _exportTripCosts(hlcSince),
      ),
      tripCostDives: await _safeExport(
        'tripCostDives',
        () async => _withPendingChildren(
          'tripCostDives',
          await _exportTripCostDives(hlcSince),
          pendingChildren,
        ),
      ),
      tripCylinders: await _safeExport(
        'tripCylinders',
        () => _exportTripCylinders(hlcSince),
      ),
      tripCylinderEvents: await _safeExport(
        'tripCylinderEvents',
        () => _exportTripCylinderEvents(hlcSince),
      ),
      checklistTemplates: await _safeExport(
        'checklistTemplates',
        () => _exportChecklistTemplates(hlcSince),
      ),
      checklistTemplateSections: await _safeExport(
        'checklistTemplateSections',
        () => _exportChecklistTemplateSections(hlcSince),
      ),
      checklistTemplateItems: await _safeExport(
        'checklistTemplateItems',
        () => _exportChecklistTemplateItems(hlcSince),
      ),
      tripChecklists: await _safeExport(
        'tripChecklists',
        () => _exportTripChecklists(hlcSince),
      ),
      tripChecklistSections: await _safeExport(
        'tripChecklistSections',
        () => _exportTripChecklistSections(hlcSince),
      ),
      tripChecklistItems: await _safeExport(
        'tripChecklistItems',
        () => _exportTripChecklistItems(hlcSince),
      ),
      preDiveChecklistTemplates: await _safeExport(
        'preDiveChecklistTemplates',
        () => _exportPreDiveChecklistTemplates(hlcSince),
      ),
      preDiveChecklistTemplateSections: await _safeExport(
        'preDiveChecklistTemplateSections',
        () => _exportPreDiveChecklistTemplateSections(hlcSince),
      ),
      preDiveChecklistTemplateItems: await _safeExport(
        'preDiveChecklistTemplateItems',
        () => _exportPreDiveChecklistTemplateItems(hlcSince),
      ),
      preDiveSessions: await _safeExport(
        'preDiveSessions',
        () => _exportPreDiveSessions(hlcSince),
      ),
      preDiveSessionSections: await _safeExport(
        'preDiveSessionSections',
        () => _exportPreDiveSessionSections(hlcSince),
      ),
      preDiveSessionItems: await _safeExport(
        'preDiveSessionItems',
        () => _exportPreDiveSessionItems(hlcSince),
      ),
      gpsTracks: await _safeExport(
        'gpsTracks',
        () => _exportGpsTracks(hlcSince),
      ),
      navTracks: await _safeExport(
        'navTracks',
        () => _exportNavTracks(hlcSince),
      ),
      divePlans: await _safeExport(
        'divePlans',
        () => _exportDivePlans(hlcSince),
      ),
      divePlanTanks: await _safeExport(
        'divePlanTanks',
        () => _exportDivePlanTanks(hlcSince),
      ),
      divePlanSegments: await _safeExport(
        'divePlanSegments',
        () => _exportDivePlanSegments(hlcSince),
      ),
      divePlanMissions: await _safeExport(
        'divePlanMissions',
        () => _exportDivePlanMissions(hlcSince),
      ),
      divePlanMissionLegs: await _safeExport(
        'divePlanMissionLegs',
        () => _exportDivePlanMissionLegs(hlcSince),
      ),
      divePlanMissionMembers: await _safeExport(
        'divePlanMissionMembers',
        () => _exportDivePlanMissionMembers(hlcSince),
      ),
      divePlanEquipment: await _safeExport(
        'divePlanEquipment',
        () async => _withPendingChildren(
          'divePlanEquipment',
          await _exportDivePlanEquipment(hlcSince),
          pendingChildren,
        ),
      ),
      divePlanSeries: await _safeExport(
        'divePlanSeries',
        () => _exportDivePlanSeries(hlcSince),
      ),
      diveScenarios: await _safeExport(
        'diveScenarios',
        () => _exportDiveScenarios(hlcSince),
      ),
      diverWeightEntries: await _safeExport(
        'diverWeightEntries',
        () => _exportDiverWeightEntries(hlcSince),
      ),
      tags: await _safeExport('tags', () => _exportTags(hlcSince)),
      diveTags: await _safeExport(
        'diveTags',
        () async => _withPendingChildren(
          'diveTags',
          await _exportDiveTags(hlcSince),
          pendingChildren,
        ),
      ),
      diveDiveTypes: await _safeExport(
        'diveDiveTypes',
        () async => _withPendingChildren(
          'diveDiveTypes',
          await _exportDiveDiveTypes(hlcSince),
          pendingChildren,
        ),
      ),
      diveCourses: await _safeExport(
        'diveCourses',
        () async => _withPendingChildren(
          'diveCourses',
          await _exportDiveCourses(hlcSince),
          pendingChildren,
        ),
      ),
      diveDiverRoles: await _safeExport(
        'diveDiverRoles',
        () async => _withPendingChildren(
          'diveDiverRoles',
          await _exportDiveRoleRows(hlcSince, (diveIds) {
            final query = _db.select(_db.diveDiverRoles);
            if (diveIds != null) query.where((t) => t.diveId.isIn(diveIds));
            return query.get();
          }),
          pendingChildren,
        ),
      ),
      diveBuddyRoles: await _safeExport(
        'diveBuddyRoles',
        () async => _withPendingChildren(
          'diveBuddyRoles',
          await _exportDiveRoleRows(hlcSince, (diveIds) {
            final query = _db.select(_db.diveBuddyRoles);
            if (diveIds != null) query.where((t) => t.diveId.isIn(diveIds));
            return query.get();
          }),
          pendingChildren,
        ),
      ),
      diveTypes: await _safeExport(
        'diveTypes',
        () => _exportDiveTypes(hlcSince),
      ),
      diveRoles: await _safeExport(
        'diveRoles',
        () => _exportDiveRoles(hlcSince),
      ),
      customCertificationAgencies: await _safeExport(
        'customCertificationAgencies',
        () => _exportCustomCertificationAgencies(hlcSince),
      ),
      customCertificationLevels: await _safeExport(
        'customCertificationLevels',
        () => _exportCustomCertificationLevels(hlcSince),
      ),
      tankPresets: await _safeExport(
        'tankPresets',
        () => _exportTankPresets(hlcSince),
      ),
      weightPresets: await _safeExport(
        'weightPresets',
        () => _exportWeightPresets(hlcSince),
      ),
      weightPresetEntries: await _safeExport(
        'weightPresetEntries',
        () async => _withPendingChildren(
          'weightPresetEntries',
          await _exportWeightPresetEntries(hlcSince),
          pendingChildren,
        ),
      ),
      equipmentSetIncludes: await _safeExport(
        'equipmentSetIncludes',
        () async => _withPendingChildren(
          'equipmentSetIncludes',
          await _exportEquipmentSetIncludes(hlcSince),
          pendingChildren,
        ),
      ),
      equipmentSetWeightPresets: await _safeExport(
        'equipmentSetWeightPresets',
        () async => _withPendingChildren(
          'equipmentSetWeightPresets',
          await _exportEquipmentSetWeightPresets(hlcSince),
          pendingChildren,
        ),
      ),
      equipmentSetCylinderConfigs: await _safeExport(
        'equipmentSetCylinderConfigs',
        () async => _withPendingChildren(
          'equipmentSetCylinderConfigs',
          await _exportEquipmentSetCylinderConfigs(hlcSince),
          pendingChildren,
        ),
      ),
      diveComputers: await _safeExport(
        'diveComputers',
        () async => withReferencedComputers(
          _db,
          await _exportDiveComputers(hlcSince),
          hlcSince: hlcSince,
          referencing: {
            'dives': dives,
            'diveDataSources': diveDataSources,
            'diveTanks': diveTanks,
            'qualityFindings': qualityFindings,
            'transmitters': transmitters,
            'diveProfileEvents': diveProfileEvents,
            'gasSwitches': gasSwitches,
            'diveComputerConnections': diveComputerConnections,
            'diveProfileSeries': diveProfileSeries,
            'tankPressureSeries': tankPressureSeries,
          },
        ),
      ),
      transmitters: transmitters,
      cylinderFills: await _safeExport(
        'cylinderFills',
        () => _exportCylinderFills(hlcSince),
      ),
      connectionMaps: await _safeExport(
        'connectionMaps',
        () => _exportConnectionMaps(hlcSince),
      ),
      chartPresets: await _safeExport(
        'chartPresets',
        () => _exportChartPresets(hlcSince),
      ),
      savedQueries: await _safeExport(
        'savedQueries',
        () => _exportSavedQueries(hlcSince),
      ),
      rules: await _safeExport('rules', () => _exportRules(hlcSince)),
      ruleRuns: await _safeExport('ruleRuns', () => _exportRuleRuns(hlcSince)),
      ruleRunChanges: await _safeExport(
        'ruleRunChanges',
        () => _exportRuleRunChanges(hlcSince),
      ),
      insightObservationDismissals: await _safeExport(
        'insightObservationDismissals',
        () => _exportInsightObservationDismissals(hlcSince),
      ),
      speciesCovers: await _safeExport(
        'speciesCovers',
        () => _exportSpeciesCovers(hlcSince),
      ),
      speciesPractice: await _safeExport(
        'speciesPractice',
        () => _exportSpeciesPractice(hlcSince),
      ),
      tideRecords: await _safeExport(
        'tideRecords',
        () async => _withPendingChildren(
          'tideRecords',
          await _exportTideRecords(hlcSince),
          pendingChildren,
        ),
      ),
      diveHealthRecords: await _safeExport(
        'diveHealthRecords',
        () async => _withPendingChildren(
          'diveHealthRecords',
          await _exportDiveHealthRecords(hlcSince),
          pendingChildren,
        ),
      ),
      settings: await _safeExport('settings', () => _exportSettings(hlcSince)),
      species: await _safeExport('species', () => _exportSpecies(hlcSince)),
      sightings: await _safeExport(
        'sightings',
        () async => _withPendingChildren(
          'sightings',
          await _exportSightings(hlcSince),
          pendingChildren,
        ),
      ),
      diveProfileEvents: diveProfileEvents,
      diveSafetyReviews: await _safeExport(
        'diveSafetyReviews',
        () async => _withPendingChildren(
          'diveSafetyReviews',
          await _exportDiveSafetyReviews(hlcSince),
          pendingChildren,
        ),
      ),
      diveSafetyFindings: await _safeExport(
        'diveSafetyFindings',
        () async => _withPendingChildren(
          'diveSafetyFindings',
          await _exportDiveSafetyFindings(hlcSince),
          pendingChildren,
        ),
      ),
      emergencyChambers: await _safeExport(
        'emergencyChambers',
        () => _exportEmergencyChambers(hlcSince),
      ),
      incidents: await _safeExport(
        'incidents',
        () => _exportIncidents(hlcSince),
      ),
      manualPressureObservations: await _safeExport(
        'manualPressureObservations',
        () => _exportManualPressureObservations(hlcSince),
      ),
      equipmentObservations: await _safeExport(
        'equipmentObservations',
        () => _exportEquipmentObservations(hlcSince),
      ),
      equipmentFindings: await _safeExport(
        'equipmentFindings',
        () => _exportEquipmentFindings(hlcSince),
      ),
      gasSwitches: gasSwitches,
      diveCustomFields: await _safeExport(
        'diveCustomFields',
        () async => _withPendingChildren(
          'diveCustomFields',
          await _exportDiveCustomFields(hlcSince),
          pendingChildren,
        ),
      ),
      importedFiles: await _safeExport(
        'importedFiles',
        () => _exportImportedFiles(hlcSince),
      ),
      diveDataSources: diveDataSources,
      siteSpecies: await _safeExport(
        'siteSpecies',
        () async => _withPendingChildren(
          'siteSpecies',
          await _exportSiteSpecies(hlcSince),
          pendingChildren,
        ),
      ),
      siteSiteTypes: await _safeExport(
        'siteSiteTypes',
        () async => _withPendingChildren(
          'siteSiteTypes',
          await _exportSiteSiteTypes(hlcSince),
          pendingChildren,
        ),
      ),
      siteTags: await _safeExport(
        'siteTags',
        () async => _withPendingChildren(
          'siteTags',
          await _exportSiteTags(hlcSince),
          pendingChildren,
        ),
      ),
      equipmentTags: await _safeExport(
        'equipmentTags',
        () async => _withPendingChildren(
          'equipmentTags',
          await _exportEquipmentTags(hlcSince),
          pendingChildren,
        ),
      ),
      mediaTags: await _safeExport(
        'mediaTags',
        () async => _withPendingChildren(
          'mediaTags',
          await _exportMediaTags(hlcSince),
          pendingChildren,
        ),
      ),
      mediaEquipment: await _safeExport(
        'mediaEquipment',
        () async => _withPendingChildren(
          'mediaEquipment',
          await _exportMediaEquipment(hlcSince),
          pendingChildren,
        ),
      ),
      mediaOwnerLinks: await _safeExport(
        'mediaOwnerLinks',
        () async => _withPendingChildren(
          'mediaOwnerLinks',
          await _exportMediaOwnerLinks(hlcSince),
          pendingChildren,
        ),
      ),
      documentOwnerLinks: await _safeExport(
        'documentOwnerLinks',
        () async => _withPendingChildren(
          'documentOwnerLinks',
          await _exportDocumentOwnerLinks(hlcSince),
          pendingChildren,
        ),
      ),
      documentTags: await _safeExport(
        'documentTags',
        () async => _withPendingChildren(
          'documentTags',
          await _exportDocumentTags(hlcSince),
          pendingChildren,
        ),
      ),
      diveCenterTags: await _safeExport(
        'diveCenterTags',
        () async => _withPendingChildren(
          'diveCenterTags',
          await _exportDiveCenterTags(hlcSince),
          pendingChildren,
        ),
      ),
      buddyGroups: await _safeExport(
        'buddyGroups',
        () => _exportBuddyGroups(hlcSince),
      ),
      buddyGroupMembers: await _safeExport(
        'buddyGroupMembers',
        () async => _withPendingChildren(
          'buddyGroupMembers',
          await _exportBuddyGroupMembers(hlcSince),
          pendingChildren,
        ),
      ),
      buddyTags: await _safeExport(
        'buddyTags',
        () async => _withPendingChildren(
          'buddyTags',
          await _exportBuddyTags(hlcSince),
          pendingChildren,
        ),
      ),
      equipmentShares: await _safeExport(
        'equipmentShares',
        () async => _withPendingChildren(
          'equipmentShares',
          await _exportEquipmentShares(hlcSince),
          pendingChildren,
        ),
      ),
      tripEquipment: await _safeExport(
        'tripEquipment',
        () async => _withPendingChildren(
          'tripEquipment',
          await _exportTripEquipment(hlcSince),
          pendingChildren,
        ),
      ),
      tripHides: await _safeExport(
        'tripHides',
        () async => _withPendingChildren(
          'tripHides',
          await _exportTripHides(hlcSince),
          pendingChildren,
        ),
      ),
      siteHides: await _safeExport(
        'siteHides',
        () async => _withPendingChildren(
          'siteHides',
          await _exportSiteHides(hlcSince),
          pendingChildren,
        ),
      ),
      tripShares: await _safeExport(
        'tripShares',
        () async => _withPendingChildren(
          'tripShares',
          await _exportTripShares(hlcSince),
          pendingChildren,
        ),
      ),
      siteShares: await _safeExport(
        'siteShares',
        () async => _withPendingChildren(
          'siteShares',
          await _exportSiteShares(hlcSince),
          pendingChildren,
        ),
      ),
      equipmentOwnershipEvents: await _safeExport(
        'equipmentOwnershipEvents',
        () async => _withPendingChildren(
          'equipmentOwnershipEvents',
          await _exportEquipmentOwnershipEvents(hlcSince),
          pendingChildren,
        ),
      ),
      equipmentLocations: await _safeExport(
        'equipmentLocations',
        () => _exportEquipmentLocations(hlcSince),
      ),
      equipmentLocationMoves: await _safeExport(
        'equipmentLocationMoves',
        () async => _withPendingChildren(
          'equipmentLocationMoves',
          await _exportEquipmentLocationMoves(hlcSince),
          pendingChildren,
        ),
      ),
      diveComputerConnections: diveComputerConnections,
      sharedLibraryMemberships: await _safeExport(
        'sharedLibraryMemberships',
        () => _exportSharedLibraryMemberships(hlcSince),
      ),
      librarySiteNotes: await _safeExport(
        'librarySiteNotes',
        () => _exportLibrarySiteNotes(hlcSince),
      ),
      siteTypes: await _safeExport(
        'siteTypes',
        () => _exportSiteTypes(hlcSince),
      ),
      mediaSpecies: await _safeExport(
        'mediaSpecies',
        () => _exportMediaSpecies(hlcSince),
      ),
      mediaPeople: await _safeExport(
        'mediaPeople',
        () => _exportMediaPeople(hlcSince),
      ),
      mediaDiverDismissals: await _safeExport(
        'mediaDiverDismissals',
        () => _exportMediaDiverDismissals(hlcSince),
      ),
      mediaIdentificationRuns: await _safeExport(
        'mediaIdentificationRuns',
        () => _exportMediaIdentificationRuns(hlcSince),
      ),
      mediaIdentifications: await _safeExport(
        'mediaIdentifications',
        () => _exportMediaIdentifications(hlcSince),
      ),
      mediaIdentificationCrops: await _safeExport(
        'mediaIdentificationCrops',
        () => _exportMediaIdentificationCrops(hlcSince),
      ),
      siteFeatures: await _safeExport(
        'siteFeatures',
        () => _exportSiteFeatures(hlcSince),
      ),
      csvPresets: await _safeExport(
        'csvPresets',
        () => _exportCsvPresets(hlcSince),
      ),
      viewConfigs: await _safeExport(
        'viewConfigs',
        () => _exportViewConfigs(hlcSince),
      ),
      fieldPresets: await _safeExport(
        'fieldPresets',
        () => _exportFieldPresets(hlcSince),
      ),
      diveProfileSeries: diveProfileSeries,
      tankPressureSeries: tankPressureSeries,
    );
  }

  /// Packs legacy row-per-sample rows that an older peer's changeset staged
  /// (the real `dive_profiles` / `tank_pressure_profiles` tables are gone as
  /// of v183; see `legacy_sample_staging.dart`) into series rows. Dives that
  /// already have a series are left alone: the peer is held below the floor
  /// and will migrate its own rows when it upgrades.
  Future<ProfilePackReport> packLegacySamples() => packStagedLegacyRows(_db);

  /// True when a previous apply left rows staged that it could not place.
  Future<bool> hasStagedLegacySamples() => hasStagedLegacyRows(_db);

  /// Validate checksum of payload.
  ///
  /// Verified over the data section as received ([SyncPayload.rawDataJson])
  /// so payloads written by builds with fewer/more entity keys still
  /// validate; falls back to re-serializing for locally built payloads.
  static bool checksumIsValid(SyncPayload payload) {
    final dataJson = payload.rawDataJson ?? jsonEncode(payload.data.toJson());
    return _sha256Hex(dataJson) == payload.checksum;
  }

  /// The checksum a payload carrying [data] must have.
  static String checksumOf(SyncData data) =>
      _sha256Hex(jsonEncode(data.toJson()));

  /// [checksumOf] on a worker once [data] is substantial: hashing costs more
  /// than the JSON it covers, and a sync usually runs on the UI isolate. Static
  /// so that the closure holds [data] alone, not this serializer's database.
  static Future<String> checksumOfOffIsolate(
    SyncData data, {
    @visibleForTesting int minBytes = kOffIsolateMinBytes,
    @visibleForTesting OffIsolateRunner runner = isolateRun,
  }) {
    if (HostPlatform.isWeb) return _checksumInWorker(data, minBytes: minBytes);
    return runOffIsolate(
      () => checksumOf(data),
      bytes: syncJsonWeight(data.toJson(), limit: minBytes),
      minBytes: minBytes,
      runner: runner,
    );
  }

  /// [checksumOf] with the hash in the compute worker. The JSON is encoded
  /// here, since a Dart object cannot cross to a worker, and only the bytes
  /// go over; the hex form matches [checksumOf].
  static Future<String> _checksumInWorker(
    SyncData data, {
    required int minBytes,
  }) async {
    final json = Uint8List.fromList(utf8.encode(jsonEncode(data.toJson())));
    final digest = await ComputeJobs.sha256(json, minBytes: minBytes);
    return [for (final b in digest) b.toRadixString(16).padLeft(2, '0')].join();
  }

  static String _sha256Hex(String data) =>
      sha256.convert(utf8.encode(data)).toString();

  // ============================================================================
  // Import / Apply Methods
  // ============================================================================

  /// Runs [body] inside a single DB transaction with deferred FK checks.
  ///
  /// `PRAGMA defer_foreign_keys = ON` is per-transaction in SQLite, so it must
  /// be set as the first statement inside this transaction. It auto-resets at
  /// commit/rollback. Required for `_applyRemotePayload`: a single payload can
  /// contain rows that reference siblings appearing later in the merge order
  /// (e.g. a dive whose `siteId` points at a `diveSites` row applied after).
  Future<T> applyInDeferredFkTransaction<T>(Future<T> Function() body) async {
    return _db.transaction(() async {
      await _db.customStatement('PRAGMA defer_foreign_keys = ON');
      // Notes from an apply that rolled back describe writes that never
      // landed.
      _incomingCopies = IncomingCopies.none;
      return await body();
    });
  }

  /// Forgets every held reference (issue #4954). A replace of the whole
  /// library calls this: the holds describe the copy it discards, and one
  /// put back afterwards would bring a row the replacement removed back into
  /// the new library.
  Future<void> discardHeldReferences() async {
    _incomingCopies = IncomingCopies.none;
    await HeldReferenceStore(_db).discard();
  }

  /// The peers' copies of held rows seen since the last repair (issue
  /// #4954). Filled by [noteIncomingRows], read and cleared by the repair.
  var _incomingCopies = IncomingCopies.none;

  /// Notes which columns each peer row in [records] carries, for the rows
  /// whose links this device holds, before a merge or adopt overlays them
  /// onto the local rows (issue #4954). A held link is let go only when a
  /// copy that carried its column wins; a copy that left the column out (a
  /// peer whose build does not know it) keeps it held. Every apply path that
  /// merges into an existing library calls this with the rows as the payload
  /// carried them; a replace-adopt discards the holds instead.
  Future<void> noteIncomingRows(
    String entityType,
    List<Map<String, dynamic>> records,
  ) async {
    if (records.isEmpty) return;
    final table = _tableNameFor(entityType);
    if (table == null) return;
    _incomingCopies =
        await HeldReferenceStore(
          _db,
          entityTypeOf: _entityTypeForTable,
        ).noteIncoming(_incomingCopies, table, [
          for (final record in records) withCurrentWireKeys(entityType, record),
        ]);
  }

  /// Repairs every foreign key left dangling after a sync apply: a nullable
  /// reference is cleared; a non-nullable orphan is deleted (a manual cascade).
  /// Unless the parent is known deleted, each change is held and undone once
  /// the parent arrives, and a held link goes out in this device's exports
  /// as the value it held (issue #4954; see held_references.dart).
  /// Applying a remote deletion of a parent can leave a local row pointing at
  /// it via a non-cascading FK, which would otherwise fail the deferred-FK
  /// COMMIT and abort the whole sync. Must run inside
  /// [applyInDeferredFkTransaction] so COMMIT sees a consistent graph. Loops
  /// because deleting an orphan can in turn dangle its own children. Each
  /// raw write announces its table, since a parent deleted without an FK
  /// action of its own leaves Drift no rule that would reach the child.
  ///
  /// Every batch apply path ends here, so it then re-derives the one value a
  /// peer's row may not carry: a linked route's owner (see
  /// [alignLinkedRouteOwners]).
  Future<void> repairDanglingForeignKeys() async {
    // Before the repair, which would hold an old owner column whose owner
    // this apply wrote after the item (issue #5719).
    await foldArrivedLegacyOwners(_db);
    await _repairDanglingReferences();
    await _rederivePeerValues();
  }

  /// [repairDanglingForeignKeys] for one row just written from a peer, which a
  /// diver resolving a list of conflicts runs once per row. PRAGMA
  /// foreign_key_check reads every row of every table, and writing one row can
  /// only leave its own table dangling, so the whole-database pass runs only
  /// when that table reports something. Must run inside
  /// [applyInDeferredFkTransaction].
  Future<void> repairAfterRowWrite(String entityType) async {
    final table = _syncTableFor(entityType).actualTableName;
    final dangling = await _db
        .customSelect('PRAGMA foreign_key_check("$table")')
        .get();
    // A restored orphan can itself name a parent that is still missing, so
    // a restore that put rows back runs the whole repair after it.
    if (dangling.isNotEmpty || await _restoreHeldReferences()) {
      await _repairDanglingReferences();
    }
    // The owner this row may be names an old owner column an earlier apply
    // kept, which no hold writes back where the column has no foreign key
    // (issue #5719). Reads only the columns this row's type can settle.
    await foldArrivedLegacyOwners(_db, writtenEntityType: entityType);
    await _rederivePeerValues(writtenEntityType: entityType);
  }

  /// The values a peer's row may not carry, derived again after every apply.
  /// [writtenEntityType] names the one row type a conflict resolution wrote,
  /// so steps that cannot be affected by it are skipped; null after a batch.
  Future<void> _rederivePeerValues({String? writtenEntityType}) async {
    await alignLinkedRouteOwners();
    await seedRepresentativeCourseLinks();
    await anchorTankInspectionClocks();
    if (writtenEntityType == null ||
        _sourceComputerAlignInputs.contains(writtenEntityType)) {
      await alignDownloadedSourcesWithComputers();
    }
  }

  /// The row types [alignDownloadedSourcesWithComputers] reads: a write to
  /// any other leaves nothing new for it to do.
  static const _sourceComputerAlignInputs = {
    'dives',
    'diveDataSources',
    'diveComputers',
  };

  /// The foreign-key repair above clears a data source's computer link when
  /// an apply ends without that computer's row, and a peer below the fix
  /// still sends empty or decimal serial copies (issue #4368). Gives a
  /// downloaded source back the link its own dive names, then brings the
  /// serial copies on downloaded sources and dives in line with their
  /// computer. Every apply path runs this, per-row conflict resolution
  /// included. Marks nothing pending: every device derives the same values
  /// from the same synced rows. Best-effort: a failure is logged and the
  /// apply goes on, since the next apply or open repeats it.
  Future<void> alignDownloadedSourcesWithComputers() async {
    try {
      final relinked = await relinkDiveAttributedSources(_db);
      final healed = await healDownloadedSnapshotSerials(_db);
      if (relinked + healed > 0) {
        _db.notifyUpdates({
          TableUpdate.onTable(_db.diveDataSources, kind: UpdateKind.update),
          TableUpdate.onTable(_db.dives, kind: UpdateKind.update),
          TableUpdate.onTable(_db.diveProfileSeries, kind: UpdateKind.update),
          TableUpdate.onTable(_db.tankPressureSeries, kind: UpdateKind.update),
        });
      }
    } catch (e, stackTrace) {
      _log.warning(
        'Aligning downloaded sources with their computers failed (non-fatal)',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// A peer below v317 saves a tank's last visual inspection and last hydro
  /// dates without anchoring its VIP and hydro clocks on them (#3662), and
  /// this device ran its v317 backfill before those rows arrived. Runs the
  /// same backfill again, so the received tank counts from its dates. Marks
  /// nothing pending: every device derives the same values from the same
  /// synced rows.
  Future<void> anchorTankInspectionClocks() async {
    if (await _db.backfillTankInspectionBaselines() > 0) {
      _db.notifyUpdates({
        TableUpdate.onTable(_db.serviceSchedules, kind: UpdateKind.update),
      });
    }
  }

  /// An older app version writes only the representative `dives.course_id`
  /// (#2515). Adds that course to the dive's `dive_courses` set when the pair
  /// is missing; never removes one. Runs after the FK repair so a just-cleared
  /// link is not re-added. Marks nothing pending: every device derives the
  /// same deterministic rows from the same synced dives.
  Future<void> seedRepresentativeCourseLinks() async {
    if (await seedDiveCourseLinks(_db) > 0) {
      _db.notifyUpdates({
        TableUpdate.onTable(_db.diveCourses, kind: UpdateKind.insert),
      });
    }
  }

  /// A linked route belongs to its dive's diver (v252). A peer below v252,
  /// still inside the compatibility floor, sends `navTracks` rows without
  /// `diverId`, so its link would land ownerless (or keep a stale local
  /// owner) and show to the wrong divers. Called by
  /// [repairDanglingForeignKeys] after the FK repair, so a route whose dive
  /// was just deleted is already unlinked and keeps its owner, and directly
  /// by the conflict resolution's single-record writes, which skip that
  /// repair. Not marked pending: every device derives the same owner from
  /// the same synced dive.
  ///
  /// Raw SQL that Drift cannot see, and usually the dive alone changed in
  /// this apply, so it announces a re-owned route itself; otherwise the
  /// routes list keeps showing the route to its old owner (#2851). Only when
  /// a row actually changed, so an ordinary sync wakes no route watcher.
  Future<void> alignLinkedRouteOwners() async {
    final reowned = await _db.customUpdate('''
      UPDATE nav_tracks
      SET diver_id = (
        SELECT d.diver_id FROM dives d WHERE d.id = nav_tracks.dive_id
      )
      WHERE dive_id IS NOT NULL
        AND diver_id IS NOT (
          SELECT d.diver_id FROM dives d WHERE d.id = nav_tracks.dive_id
        )
    ''');
    if (reowned > 0) {
      _db.notifyUpdates({
        TableUpdate.onTable(_db.navTracks, kind: UpdateKind.update),
      });
    }
  }

  /// Gives back the held rows whose parents arrived (issue #4954), without
  /// running the whole-database foreign key check. True when it put back a
  /// held orphan, whose rows the full repair must then check.
  Future<bool> _restoreHeldReferences() async {
    final store = HeldReferenceStore(_db, entityTypeOf: _entityTypeForTable);
    final loaded = await store.load();
    if (loaded.isEmpty) {
      _incomingCopies = IncomingCopies.none;
      return false;
    }
    final held = await _restoreArrived(store, loaded);
    await store.save(held, previous: loaded);
    // An orphan that left the hold was put back or dropped; either way the
    // full check after it is cheap next to a failed commit.
    return loaded.orphans.keys.any((id) => !held.orphans.containsKey(id));
  }

  /// [HeldReferenceStore.restoreArrived], announcing the tables it wrote.
  Future<HeldReferences> _restoreArrived(
    HeldReferenceStore store,
    HeldReferences held,
  ) async {
    final restored = await store.restoreArrived(held, _incomingCopies);
    _incomingCopies = IncomingCopies.none;
    if (restored.tables.isNotEmpty) {
      _log.info(
        'Sync repair: restored held references in '
        '${(restored.tables.toList()..sort()).join(', ')}',
      );
      // A dive's children tick the dives a watcher reads them through, as
      // every other write of them does (see [_tickDivesForChild]).
      final ticksDives = diveChildEntitiesThatTickDives.any(
        (type) => restored.tables.contains(_tableNameFor(type)),
      );
      _db.notifyUpdates({
        for (final table in restored.tables)
          TableUpdate(table, kind: UpdateKind.insert),
        for (final table in restored.tables)
          TableUpdate(table, kind: UpdateKind.update),
        if (ticksDives) TableUpdate.onTable(_db.dives, kind: UpdateKind.update),
      });
    }
    return restored.held;
  }

  /// Clears or deletes every row left naming a missing parent, holding each
  /// change so it can be undone once that parent arrives (issue #4954): the
  /// parent can come from another peer, applied in its own transaction or a
  /// later pull. First gives back whatever an earlier repair held whose
  /// parent has arrived since.
  Future<void> _repairDanglingReferences() async {
    final store = HeldReferenceStore(_db, entityTypeOf: _entityTypeForTable);
    final loaded = await store.load();
    var held = await _restoreArrived(store, loaded);
    for (var pass = 0; pass < 5; pass++) {
      final violations = await _db
          .customSelect('PRAGMA foreign_key_check')
          .get();
      if (violations.isEmpty) {
        await store.save(held, previous: loaded);
        return;
      }

      for (final v in violations) {
        final table = v.read<String>('table');
        final rowid = v.data['rowid'] as int?;
        if (rowid == null) continue; // WITHOUT ROWID tables: not in sync schema
        final fkid = v.read<int>('fkid');

        final fk = await heldForeignKey(_db, table, fkid);
        if (fk == null) continue;
        final column = fk.from;

        final info = await _db
            .customSelect('PRAGMA table_info("$table")')
            .get();
        final col = info
            .where((c) => c.read<String>('name') == column)
            .toList();
        final notNull = col.isNotEmpty && col.first.read<int>('notnull') == 1;

        if (notNull) {
          _log.warning(
            'Sync repair: deleting orphaned $table row (no parent for "$column")',
          );
          held = await store.holdOrphan(held, table, rowid, fk);
          await _db.customStatement('DELETE FROM "$table" WHERE rowid = ?', [
            rowid,
          ]);
          _db.notifyUpdates({TableUpdate(table, kind: UpdateKind.delete)});
        } else {
          _log.warning('Sync repair: clearing dangling $table."$column"');
          held = await store.holdLink(held, table, rowid, fk);
          await _db.customStatement(
            'UPDATE "$table" SET "$column" = NULL WHERE rowid = ?',
            [rowid],
          );
          _db.notifyUpdates({TableUpdate(table, kind: UpdateKind.update)});
        }
      }
    }
    // Still inconsistent after the cap: fail now with a targeted error rather
    // than letting the deferred-FK COMMIT throw a context-free 787.
    final remaining = await _db.customSelect('PRAGMA foreign_key_check').get();
    _log.error(
      'Foreign-key repair did not converge after 5 passes; '
      '${remaining.length} violation(s) remain',
    );
    throw StateError(
      'Sync foreign-key repair did not converge: '
      '${remaining.length} dangling reference(s) remain after 5 passes',
    );
  }

  Future<Map<String, dynamic>?> fetchRecord(
    String entityType,
    String recordId,
  ) async {
    switch (entityType) {
      case 'divers':
        final row = await (_db.select(
          _db.divers,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson(serializer: _syncBlobSerializer);
      case 'diverSettings':
        final row = await (_db.select(
          _db.diverSettings,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row == null
            ? null
            : withoutDeviceLocalColumns('diverSettings', row.toJson());
      case 'dives':
        final row = await (_db.select(
          _db.dives,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveTanks':
        final row = await (_db.select(
          _db.diveTanks,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveEquipment':
        final parts = _splitCompositeId(recordId);
        if (parts.length != 2) return null;
        final row =
            await (_db.select(_db.diveEquipment)
                  ..where((t) => t.diveId.equals(parts[0]))
                  ..where((t) => t.equipmentId.equals(parts[1])))
                .getSingleOrNull();
        return row?.toJson();
      case 'diveWeights':
        final row = await (_db.select(
          _db.diveWeights,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveSites':
        final row = await (_db.select(
          _db.diveSites,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipment':
        final row = await (_db.select(
          _db.equipment,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentSets':
        final row = await (_db.select(
          _db.equipmentSets,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentSetGeofences':
        final row = await (_db.select(
          _db.equipmentSetGeofences,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'cylinderConfigs':
        final row = await (_db.select(
          _db.cylinderConfigs,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'cylinderConfigItems':
        final row = await (_db.select(
          _db.cylinderConfigItems,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'qualityFindings':
        final row = await (_db.select(
          _db.qualityFindings,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentAttributes':
        final row = await (_db.select(
          _db.equipmentAttributes,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentComponents':
        final row = await (_db.select(
          _db.equipmentComponents,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'cylinderPairings':
        final row = await (_db.select(
          _db.cylinderPairings,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentSetItems':
        final parts = _splitCompositeId(recordId);
        if (parts.length != 2) return null;
        final row =
            await (_db.select(_db.equipmentSetItems)
                  ..where((t) => t.setId.equals(parts[0]))
                  ..where((t) => t.equipmentId.equals(parts[1])))
                .getSingleOrNull();
        // toJson, not a hand-built pair: the merge's age guards read
        // updatedAt off this map, and a hand-built one silently drops it
        // (issue #1728). The other two junctions already use toJson.
        return row?.toJson();
      case 'media':
        final row = await (_db.select(
          _db.media,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson(serializer: _syncBlobSerializer);
      case 'buddies':
        final row = await (_db.select(
          _db.buddies,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson(serializer: _syncBlobSerializer);
      case 'mediaStores':
        final row = await (_db.select(
          _db.mediaStores,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'mediaEnrichment':
        final row = await (_db.select(
          _db.mediaEnrichment,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'connectedAccounts':
        final row = await (_db.select(
          _db.connectedAccounts,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'mediaSubscriptions':
        final row = await (_db.select(
          _db.mediaSubscriptions,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveBuddies':
        final row = await (_db.select(
          _db.diveBuddies,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'courseInstructors':
        final row = await (_db.select(
          _db.courseInstructors,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'certifications':
        final row = await (_db.select(
          _db.certifications,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row == null
            ? null
            : withoutDeviceLocalColumns('certifications', row.toJson());
      case 'documents':
        final row = await (_db.select(
          _db.documents,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'documentPages':
        final row = await (_db.select(
          _db.documentPages,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson(serializer: _syncBlobSerializer);
      case 'courses':
        final row = await (_db.select(
          _db.courses,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        // Drift-generated toJson keeps fetch symmetric with import.
        return row?.toJson();
      case 'courseRequirements':
        final row = await (_db.select(
          _db.courseRequirements,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'courseRequirementDives':
        final row = await (_db.select(
          _db.courseRequirementDives,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tripCostDives':
        final row = await (_db.select(
          _db.tripCostDives,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'serviceRecords':
        final row = await (_db.select(
          _db.serviceRecords,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'serviceKinds':
        final row = await (_db.select(
          _db.serviceKinds,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'serviceSchedules':
        final row = await (_db.select(
          _db.serviceSchedules,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'certificationCurrencyRules':
        final row = await (_db.select(
          _db.certificationCurrencyRules,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'certificationCurrencyPrefs':
        final row = await (_db.select(
          _db.certificationCurrencyPrefs,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'certificationCurrencyEvents':
        final row = await (_db.select(
          _db.certificationCurrencyEvents,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveCenters':
        final row = await (_db.select(
          _db.diveCenters,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson(serializer: _syncBlobSerializer);
      case 'diveCenterGearNotes':
        final row = await (_db.select(
          _db.diveCenterGearNotes,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveCenterPrices':
        final row = await (_db.select(
          _db.diveCenterPrices,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'trips':
        final row = await (_db.select(
          _db.trips,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'liveaboardDetails':
        final row = await (_db.select(
          _db.liveaboardDetailRecords,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'itineraryDays':
        final row = await (_db.select(
          _db.tripItineraryDays,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tripDayWeather':
        final row = await (_db.select(
          _db.tripDayWeather,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tripSiteWishes':
        final row = await (_db.select(
          _db.tripSiteWishes,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tripCourses':
        final row = await (_db.select(
          _db.tripCourses,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'siteTypeDiveTypes':
        final row = await (_db.select(
          _db.siteTypeDiveTypes,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tripCosts':
        final row = await (_db.select(
          _db.tripCosts,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tripCylinders':
        final row = await (_db.select(
          _db.tripCylinders,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tripCylinderEvents':
        final row = await (_db.select(
          _db.tripCylinderEvents,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'checklistTemplates':
        final row = await (_db.select(
          _db.checklistTemplates,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'checklistTemplateSections':
        final row = await (_db.select(
          _db.checklistTemplateSections,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'checklistTemplateItems':
        final row = await (_db.select(
          _db.checklistTemplateItems,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tripChecklists':
        final row = await (_db.select(
          _db.tripChecklists,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tripChecklistSections':
        final row = await (_db.select(
          _db.tripChecklistSections,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tripChecklistItems':
        final row = await (_db.select(
          _db.tripChecklistItems,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'preDiveChecklistTemplates':
        final row = await (_db.select(
          _db.preDiveChecklistTemplates,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'preDiveChecklistTemplateSections':
        final row = await (_db.select(
          _db.preDiveChecklistTemplateSections,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'preDiveChecklistTemplateItems':
        final row = await (_db.select(
          _db.preDiveChecklistTemplateItems,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'preDiveSessions':
        final row = await (_db.select(
          _db.preDiveSessions,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'preDiveSessionSections':
        final row = await (_db.select(
          _db.preDiveSessionSections,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'preDiveSessionItems':
        final row = await (_db.select(
          _db.preDiveSessionItems,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'gpsTracks':
        final row = await (_db.select(
          _db.gpsTracks,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        // The points BLOB rides as base64, matching _exportGpsTracks.
        return row?.toJson(serializer: _syncBlobSerializer);
      case 'navTracks':
        final row = await (_db.select(
          _db.navTracks,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        // The points BLOB rides as base64, matching _exportNavTracks.
        return row?.toJson(serializer: _syncBlobSerializer);
      case 'divePlans':
        final row = await (_db.select(
          _db.divePlans,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'divePlanSeries':
        final row = await (_db.select(
          _db.divePlanSeries,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveScenarios':
        final row = await (_db.select(
          _db.diveScenarios,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'divePlanTanks':
        final row = await (_db.select(
          _db.divePlanTanks,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'divePlanSegments':
        final row = await (_db.select(
          _db.divePlanSegments,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'divePlanMissions':
        final row = await (_db.select(
          _db.divePlanMissions,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'divePlanMissionLegs':
        final row = await (_db.select(
          _db.divePlanMissionLegs,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'divePlanMissionMembers':
        final row = await (_db.select(
          _db.divePlanMissionMembers,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'divePlanEquipment':
        final parts = _splitCompositeId(recordId);
        if (parts.length != 2) return null;
        final row =
            await (_db.select(_db.divePlanEquipment)
                  ..where((t) => t.planId.equals(parts[0]))
                  ..where((t) => t.equipmentId.equals(parts[1])))
                .getSingleOrNull();
        return row?.toJson();
      case 'diverWeightEntries':
        final row = await (_db.select(
          _db.diverWeightEntries,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tags':
        final row = await (_db.select(
          _db.tags,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveTags':
        final row = await (_db.select(
          _db.diveTags,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveDiveTypes':
        final row = await (_db.select(
          _db.diveDiveTypes,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveCourses':
        final row = await (_db.select(
          _db.diveCourses,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveTypes':
        final row = await (_db.select(
          _db.diveTypes,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'siteTypes':
        final row = await (_db.select(
          _db.siteTypes,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'siteSiteTypes':
        final row = await (_db.select(
          _db.siteSiteTypes,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveDiverRoles':
        final row = await (_db.select(
          _db.diveDiverRoles,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveBuddyRoles':
        final row = await (_db.select(
          _db.diveBuddyRoles,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'siteTags':
        final row = await (_db.select(
          _db.siteTags,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentTags':
        final row = await (_db.select(
          _db.equipmentTags,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'mediaTags':
        final row = await (_db.select(
          _db.mediaTags,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'documentTags':
        final row = await (_db.select(
          _db.documentTags,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveCenterTags':
        final row = await (_db.select(
          _db.diveCenterTags,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'buddyGroups':
        final row = await (_db.select(
          _db.buddyGroups,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'buddyGroupMembers':
        final row = await (_db.select(
          _db.buddyGroupMembers,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'buddyTags':
        final row = await (_db.select(
          _db.buddyTags,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentShares':
        final row = await (_db.select(
          _db.equipmentShares,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'mediaEquipment':
        final row = await (_db.select(
          _db.mediaEquipment,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'mediaOwnerLinks':
        final row = await (_db.select(
          _db.mediaOwnerLinks,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'documentOwnerLinks':
        final row = await (_db.select(
          _db.documentOwnerLinks,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tripEquipment':
        final row = await (_db.select(
          _db.tripEquipment,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tripHides':
        final row = await (_db.select(
          _db.tripHides,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'siteHides':
        final row = await (_db.select(
          _db.siteHides,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tripShares':
        final row = await (_db.select(
          _db.tripShares,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'siteShares':
        final row = await (_db.select(
          _db.siteShares,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentOwnershipEvents':
        final row = await (_db.select(
          _db.equipmentOwnershipEvents,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentLocations':
        final row = await (_db.select(
          _db.equipmentLocations,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentLocationMoves':
        final row = await (_db.select(
          _db.equipmentLocationMoves,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveRoles':
        final row = await (_db.select(
          _db.diveRoles,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'customCertificationAgencies':
        final row = await (_db.select(
          _db.customCertificationAgencies,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'customCertificationLevels':
        final row = await (_db.select(
          _db.customCertificationLevels,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tankPresets':
        final row = await (_db.select(
          _db.tankPresets,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'weightPresets':
        final row = await (_db.select(
          _db.weightPresets,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'weightPresetEntries':
        final row = await (_db.select(
          _db.weightPresetEntries,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentSetIncludes':
        final row = await (_db.select(
          _db.equipmentSetIncludes,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentSetWeightPresets':
        final row = await (_db.select(
          _db.equipmentSetWeightPresets,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentSetCylinderConfigs':
        final row = await (_db.select(
          _db.equipmentSetCylinderConfigs,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveComputers':
        final row = await (_db.select(
          _db.diveComputers,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row == null
            ? null
            : withoutDeviceLocalColumns('diveComputers', row.toJson());
      case 'diveComputerConnections':
        final row = await (_db.select(
          _db.diveComputerConnections,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row == null
            ? null
            : withoutDeviceLocalColumns(
                'diveComputerConnections',
                row.toJson(),
              );
      case 'sharedLibraryMemberships':
        final row = await (_db.select(
          _db.sharedLibraryMemberships,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'librarySiteNotes':
        final row = await (_db.select(
          _db.librarySiteNotes,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'transmitters':
        final row = await (_db.select(
          _db.transmitters,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'cylinderFills':
        final row = await (_db.select(
          _db.cylinderFills,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'connectionMaps':
        final row = await (_db.select(
          _db.connectionMaps,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'chartPresets':
        final row = await (_db.select(
          _db.chartPresets,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'savedQueries':
        final row = await (_db.select(
          _db.savedQueries,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'rules':
        final row = await (_db.select(
          _db.rules,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'ruleRuns':
        final row = await (_db.select(
          _db.ruleRuns,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'ruleRunChanges':
        final row = await (_db.select(
          _db.ruleRunChanges,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'insightObservationDismissals':
        final row = await (_db.select(
          _db.insightObservationDismissals,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'speciesCovers':
        final row = await (_db.select(
          _db.speciesCovers,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'speciesPractice':
        final row = await (_db.select(
          _db.speciesPractice,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'mediaSmartAlbums':
        final row = await (_db.select(
          _db.mediaSmartAlbums,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'tideRecords':
        final row = await (_db.select(
          _db.tideRecords,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveHealthRecords':
        final row = await (_db.select(
          _db.diveHealthRecords,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'settings':
        final row = await (_db.select(
          _db.settings,
        )..where((t) => t.key.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'species':
        final row = await (_db.select(
          _db.species,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'sightings':
        final row = await (_db.select(
          _db.sightings,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveProfileEvents':
        final row = await (_db.select(
          _db.diveProfileEvents,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveSafetyReviews':
        final row = await (_db.select(
          _db.diveSafetyReviews,
        )..where((t) => t.diveId.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveSafetyFindings':
        final row = await (_db.select(
          _db.diveSafetyFindings,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'emergencyChambers':
        final row = await (_db.select(
          _db.emergencyChambers,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'incidents':
        final row = await (_db.select(
          _db.incidents,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'manualPressureObservations':
        final row = await (_db.select(
          _db.manualPressureObservations,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentObservations':
        final row = await (_db.select(
          _db.equipmentObservations,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'equipmentFindings':
        final row = await (_db.select(
          _db.equipmentFindings,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'gasSwitches':
        final row = await (_db.select(
          _db.gasSwitches,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveCustomFields':
        final row = await (_db.select(
          _db.diveCustomFields,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'importedFiles':
        final row = await (_db.select(
          _db.importedFiles,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson(serializer: _syncBlobSerializer);
      case 'diveDataSources':
        final row = await (_db.select(
          _db.diveDataSources,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson(serializer: _syncBlobSerializer);
      case 'siteSpecies':
        final row = await (_db.select(
          _db.siteSpecies,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'mediaSpecies':
        final row = await (_db.select(
          _db.mediaSpecies,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'mediaPeople':
        final row = await (_db.select(
          _db.mediaPeople,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'mediaDiverDismissals':
        final row = await (_db.select(
          _db.mediaDiverDismissals,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'mediaIdentificationRuns':
        final row = await (_db.select(
          _db.mediaIdentificationRuns,
        )..where((t) => t.mediaId.equals(recordId))).getSingleOrNull();
        return row?.toJson(serializer: _syncBlobSerializer);
      case 'mediaIdentifications':
        final row = await (_db.select(
          _db.mediaIdentifications,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson(serializer: _syncBlobSerializer);
      case 'mediaIdentificationCrops':
        final row = await (_db.select(
          _db.mediaIdentificationCrops,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson(serializer: _syncBlobSerializer);
      case 'siteFeatures':
        final row = await (_db.select(
          _db.siteFeatures,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'csvPresets':
        final row = await (_db.select(
          _db.csvPresets,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'viewConfigs':
        final row = await (_db.select(
          _db.viewConfigs,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'fieldPresets':
        final row = await (_db.select(
          _db.fieldPresets,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson();
      case 'diveProfileSeries':
        final row = await (_db.select(
          _db.diveProfileSeries,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson(serializer: _syncBlobSerializer);
      case 'tankPressureSeries':
        final row = await (_db.select(
          _db.tankPressureSeries,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        return row?.toJson(serializer: _syncBlobSerializer);
    }
    return null;
  }

  /// Batched [fetchRecord] for the `hasUpdatedAt` (LWW) entities the merge
  /// compares against: local rows keyed by record id, fetched with one
  /// `WHERE id IN (...)` select. Mirrors [fetchRecord] per entity --
  /// `settings` keys on its `key` column and `certifications` carries a BLOB.
  /// Any other entity (the clockless composite-key junctions, which the merge
  /// never fetches) falls back to a per-id loop so the method stays total.
  Future<Map<String, Map<String, dynamic>>> fetchRecords(
    String entityType,
    Iterable<String> ids,
  ) async {
    final idList = ids.toList();
    if (idList.isEmpty) return {};
    // Chunk to stay under SQLite's bound-variable limit (~999): a large
    // changeset apply can pass thousands of ids, which would overflow a single
    // `WHERE id IN (...)` with "too many SQL variables". Each chunk recurses to
    // the per-entity switch below (a slice <= idChunk skips this branch).
    const idChunk = 900;
    if (idList.length > idChunk) {
      final merged = <String, Map<String, dynamic>>{};
      for (var i = 0; i < idList.length; i += idChunk) {
        final end = (i + idChunk < idList.length) ? i + idChunk : idList.length;
        merged.addAll(await fetchRecords(entityType, idList.sublist(i, end)));
      }
      return merged;
    }
    if (parentGatedChildEntities.contains(entityType)) {
      return _fetchParentGatedChildren(entityType, idList);
    }
    switch (entityType) {
      case 'divers':
        final rows = await (_db.select(
          _db.divers,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows) r.id: r.toJson(serializer: _syncBlobSerializer),
        };
      case 'diverSettings':
        final rows = await (_db.select(
          _db.diverSettings,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows)
            r.id: withoutDeviceLocalColumns('diverSettings', r.toJson()),
        };
      case 'dives':
        final rows = await (_db.select(
          _db.dives,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'diveSites':
        final rows = await (_db.select(
          _db.diveSites,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'equipment':
        final rows = await (_db.select(
          _db.equipment,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'equipmentSets':
        final rows = await (_db.select(
          _db.equipmentSets,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'equipmentSetGeofences':
        final rows = await (_db.select(
          _db.equipmentSetGeofences,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'cylinderConfigs':
        final rows = await (_db.select(
          _db.cylinderConfigs,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'cylinderConfigItems':
        final rows = await (_db.select(
          _db.cylinderConfigItems,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'qualityFindings':
        final rows = await (_db.select(
          _db.qualityFindings,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'equipmentAttributes':
        final rows = await (_db.select(
          _db.equipmentAttributes,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'equipmentComponents':
        final rows = await (_db.select(
          _db.equipmentComponents,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'cylinderPairings':
        final rows = await (_db.select(
          _db.cylinderPairings,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'buddies':
        final rows = await (_db.select(
          _db.buddies,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows) r.id: r.toJson(serializer: _syncBlobSerializer),
        };
      case 'media':
        final rows = await (_db.select(
          _db.media,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows) r.id: r.toJson(serializer: _syncBlobSerializer),
        };
      case 'mediaSpecies':
        final rows = await (_db.select(
          _db.mediaSpecies,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'mediaPeople':
        final rows = await (_db.select(
          _db.mediaPeople,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'mediaDiverDismissals':
        final rows = await (_db.select(
          _db.mediaDiverDismissals,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'mediaIdentificationRuns':
        final rows = await (_db.select(
          _db.mediaIdentificationRuns,
        )..where((t) => t.mediaId.isIn(idList))).get();
        return {
          for (final r in rows)
            r.mediaId: r.toJson(serializer: _syncBlobSerializer),
        };
      case 'mediaIdentifications':
        final rows = await (_db.select(
          _db.mediaIdentifications,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows) r.id: r.toJson(serializer: _syncBlobSerializer),
        };
      case 'mediaIdentificationCrops':
        final rows = await (_db.select(
          _db.mediaIdentificationCrops,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows) r.id: r.toJson(serializer: _syncBlobSerializer),
        };
      case 'species':
        final rows = await (_db.select(
          _db.species,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'importedFiles':
        final rows = await (_db.select(
          _db.importedFiles,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'fieldPresets':
        final rows = await (_db.select(
          _db.fieldPresets,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'mediaStores':
        final rows = await (_db.select(
          _db.mediaStores,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'mediaEnrichment':
        final rows = await (_db.select(
          _db.mediaEnrichment,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'connectedAccounts':
        final rows = await (_db.select(
          _db.connectedAccounts,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'mediaSubscriptions':
        final rows = await (_db.select(
          _db.mediaSubscriptions,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'diveCenters':
        final rows = await (_db.select(
          _db.diveCenters,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows) r.id: r.toJson(serializer: _syncBlobSerializer),
        };
      case 'diveCenterGearNotes':
        final rows = await (_db.select(
          _db.diveCenterGearNotes,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'diveCenterPrices':
        final rows = await (_db.select(
          _db.diveCenterPrices,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'buddyGroups':
        final rows = await (_db.select(
          _db.buddyGroups,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'trips':
        final rows = await (_db.select(
          _db.trips,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'liveaboardDetails':
        final rows = await (_db.select(
          _db.liveaboardDetailRecords,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'itineraryDays':
        final rows = await (_db.select(
          _db.tripItineraryDays,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'tripDayWeather':
        final rows = await (_db.select(
          _db.tripDayWeather,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'tripSiteWishes':
        final rows = await (_db.select(
          _db.tripSiteWishes,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'tripCourses':
        final rows = await (_db.select(
          _db.tripCourses,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'siteTypeDiveTypes':
        final rows = await (_db.select(
          _db.siteTypeDiveTypes,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'tripCosts':
        final rows = await (_db.select(
          _db.tripCosts,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'tripCylinders':
        final rows = await (_db.select(
          _db.tripCylinders,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'tripCylinderEvents':
        final rows = await (_db.select(
          _db.tripCylinderEvents,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'checklistTemplates':
        final rows = await (_db.select(
          _db.checklistTemplates,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'checklistTemplateSections':
        final rows = await (_db.select(
          _db.checklistTemplateSections,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'checklistTemplateItems':
        final rows = await (_db.select(
          _db.checklistTemplateItems,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'tripChecklists':
        final rows = await (_db.select(
          _db.tripChecklists,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'tripChecklistSections':
        final rows = await (_db.select(
          _db.tripChecklistSections,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'tripChecklistItems':
        final rows = await (_db.select(
          _db.tripChecklistItems,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'preDiveChecklistTemplates':
        final rows = await (_db.select(
          _db.preDiveChecklistTemplates,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'preDiveChecklistTemplateSections':
        final rows = await (_db.select(
          _db.preDiveChecklistTemplateSections,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'preDiveChecklistTemplateItems':
        final rows = await (_db.select(
          _db.preDiveChecklistTemplateItems,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'preDiveSessions':
        final rows = await (_db.select(
          _db.preDiveSessions,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'preDiveSessionSections':
        final rows = await (_db.select(
          _db.preDiveSessionSections,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'preDiveSessionItems':
        final rows = await (_db.select(
          _db.preDiveSessionItems,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'divePlans':
        final rows = await (_db.select(
          _db.divePlans,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'divePlanSeries':
        final rows = await (_db.select(
          _db.divePlanSeries,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'diveScenarios':
        final rows = await (_db.select(
          _db.diveScenarios,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'divePlanTanks':
        final rows = await (_db.select(
          _db.divePlanTanks,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'divePlanSegments':
        final rows = await (_db.select(
          _db.divePlanSegments,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'divePlanMissions':
        final rows = await (_db.select(
          _db.divePlanMissions,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'divePlanMissionLegs':
        final rows = await (_db.select(
          _db.divePlanMissionLegs,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'divePlanMissionMembers':
        final rows = await (_db.select(
          _db.divePlanMissionMembers,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'diverWeightEntries':
        final rows = await (_db.select(
          _db.diverWeightEntries,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'diveTypes':
        final rows = await (_db.select(
          _db.diveTypes,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'siteTypes':
        final rows = await (_db.select(
          _db.siteTypes,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'diveRoles':
        final rows = await (_db.select(
          _db.diveRoles,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'customCertificationAgencies':
        final rows = await (_db.select(
          _db.customCertificationAgencies,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'customCertificationLevels':
        final rows = await (_db.select(
          _db.customCertificationLevels,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'tankPresets':
        final rows = await (_db.select(
          _db.tankPresets,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'weightPresets':
        final rows = await (_db.select(
          _db.weightPresets,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'weightPresetEntries':
        final rows = await (_db.select(
          _db.weightPresetEntries,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'equipmentSetIncludes':
        final rows = await (_db.select(
          _db.equipmentSetIncludes,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'equipmentSetWeightPresets':
        final rows = await (_db.select(
          _db.equipmentSetWeightPresets,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'equipmentSetCylinderConfigs':
        final rows = await (_db.select(
          _db.equipmentSetCylinderConfigs,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'diveComputers':
        final rows = await (_db.select(
          _db.diveComputers,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows)
            r.id: withoutDeviceLocalColumns('diveComputers', r.toJson()),
        };
      case 'diveComputerConnections':
        final rows = await (_db.select(
          _db.diveComputerConnections,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows)
            r.id: withoutDeviceLocalColumns(
              'diveComputerConnections',
              r.toJson(),
            ),
        };
      case 'sharedLibraryMemberships':
        final rows = await (_db.select(
          _db.sharedLibraryMemberships,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'librarySiteNotes':
        final rows = await (_db.select(
          _db.librarySiteNotes,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'transmitters':
        final rows = await (_db.select(
          _db.transmitters,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'cylinderFills':
        final rows = await (_db.select(
          _db.cylinderFills,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'connectionMaps':
        final rows = await (_db.select(
          _db.connectionMaps,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'chartPresets':
        final rows = await (_db.select(
          _db.chartPresets,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'savedQueries':
        final rows = await (_db.select(
          _db.savedQueries,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'rules':
        final rows = await (_db.select(
          _db.rules,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'ruleRuns':
        final rows = await (_db.select(
          _db.ruleRuns,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'ruleRunChanges':
        final rows = await (_db.select(
          _db.ruleRunChanges,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'insightObservationDismissals':
        final rows = await (_db.select(
          _db.insightObservationDismissals,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'speciesCovers':
        final rows = await (_db.select(
          _db.speciesCovers,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'speciesPractice':
        final rows = await (_db.select(
          _db.speciesPractice,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'mediaSmartAlbums':
        final rows = await (_db.select(
          _db.mediaSmartAlbums,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'tags':
        final rows = await (_db.select(
          _db.tags,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'courses':
        final rows = await (_db.select(
          _db.courses,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'courseRequirements':
        final rows = await (_db.select(
          _db.courseRequirements,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'serviceRecords':
        final rows = await (_db.select(
          _db.serviceRecords,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'serviceKinds':
        final rows = await (_db.select(
          _db.serviceKinds,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'serviceSchedules':
        final rows = await (_db.select(
          _db.serviceSchedules,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'certificationCurrencyRules':
        final rows = await (_db.select(
          _db.certificationCurrencyRules,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'certificationCurrencyPrefs':
        final rows = await (_db.select(
          _db.certificationCurrencyPrefs,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'certificationCurrencyEvents':
        final rows = await (_db.select(
          _db.certificationCurrencyEvents,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'csvPresets':
        final rows = await (_db.select(
          _db.csvPresets,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'equipmentLocations':
        final rows = await (_db.select(
          _db.equipmentLocations,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'viewConfigs':
        final rows = await (_db.select(
          _db.viewConfigs,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'certifications':
        final rows = await (_db.select(
          _db.certifications,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows)
            r.id: withoutDeviceLocalColumns('certifications', r.toJson()),
        };
      case 'documents':
        final rows = await (_db.select(
          _db.documents,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'documentPages':
        final rows = await (_db.select(
          _db.documentPages,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows) r.id: r.toJson(serializer: _syncBlobSerializer),
        };
      case 'settings':
        final rows = await (_db.select(
          _db.settings,
        )..where((t) => t.key.isIn(idList))).get();
        return {for (final r in rows) r.key: r.toJson()};
      case 'diveProfileSeries':
        final rows = await (_db.select(
          _db.diveProfileSeries,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows) r.id: r.toJson(serializer: _syncBlobSerializer),
        };
      case 'tankPressureSeries':
        final rows = await (_db.select(
          _db.tankPressureSeries,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows) r.id: r.toJson(serializer: _syncBlobSerializer),
        };
      case 'emergencyChambers':
        final rows = await (_db.select(
          _db.emergencyChambers,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'incidents':
        final rows = await (_db.select(
          _db.incidents,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'manualPressureObservations':
        final rows = await (_db.select(
          _db.manualPressureObservations,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'equipmentObservations':
        final rows = await (_db.select(
          _db.equipmentObservations,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'equipmentFindings':
        final rows = await (_db.select(
          _db.equipmentFindings,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      case 'siteFeatures':
        final rows = await (_db.select(
          _db.siteFeatures,
        )..where((t) => t.id.isIn(idList))).get();
        return {for (final r in rows) r.id: r.toJson()};
      // The points BLOB rides as base64, matching fetchRecord.
      case 'gpsTracks':
        final rows = await (_db.select(
          _db.gpsTracks,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows) r.id: r.toJson(serializer: _syncBlobSerializer),
        };
      case 'navTracks':
        final rows = await (_db.select(
          _db.navTracks,
        )..where((t) => t.id.isIn(idList))).get();
        return {
          for (final r in rows) r.id: r.toJson(serializer: _syncBlobSerializer),
        };
      default:
        // Clockless / composite-key entities are never fetched by the merge;
        // fall back to per-id reads so the method is total and correct.
        final out = <String, Map<String, dynamic>>{};
        for (final id in idList) {
          final row = await fetchRecord(entityType, id);
          if (row != null) out[id] = row;
        }
        return out;
    }
  }

  // ==========================================================================
  // Tag identity (issue #1032)
  // ==========================================================================

  /// Remote tag ids this device has folded into a local tag of the same name,
  /// mapped to the id that survived.
  ///
  /// A peer's junction rows reference the peer's tag id, which may be the one
  /// that lost the fold and therefore no longer exists here. Rewriting those
  /// references keeps the tag on the dive instead of leaving a dangling
  /// foreign key for the repair pass to delete. Entries never go stale (the
  /// survivor is chosen deterministically from the ids themselves), so the map
  /// is not cleared between payloads.
  final Map<String, String> _tagIdAliases = {};

  Map<String, dynamic> _withTagAlias(Map<String, dynamic> data) {
    final tagId = data['tagId'];
    final survivor = tagId is String ? _tagIdAliases[tagId] : null;
    return survivor == null ? data : {...data, 'tagId': survivor};
  }

  /// Applies a remote `tags` row, converging on ONE row per (diver scope,
  /// case-folded name) -- the invariant `idx_tags_diver_name_unique` enforces.
  ///
  /// Upserting by primary key alone is what produced #1032: two devices each
  /// minted a uuid for the same auto-generated import tag name, so the peer's
  /// row landed beside the local one and the dive showed the tag twice.
  ///
  /// The survivor is the lexically lowest id among the rivals. It has to be a
  /// property of the rows rather than of this device -- "the one we had first"
  /// differs per device and would make the two flip-flop forever, each
  /// adopting the other's id on every sync. Lowest-id matches the v149
  /// migration's rule, so a device that healed by migration and a device that
  /// healed by merge land on the same tag.
  ///
  /// Both sides normalize to `unicode_lower(trim(name))`: the trim and case
  /// fold `idx_tags_diver_name_unique` keys on, with non-ASCII capitals folded
  /// too (#3032). The index's lower() folds ASCII only, so a stored "Épave"
  /// never met an incoming "épave"; folding more than the index can only find
  /// more rivals, never fewer. Trimming only the INCOMING name made
  /// the comparison asymmetric -- a local " Wreck" would not match a remote
  /// "Wreck" while the reverse did -- so whether two devices converged
  /// depended on which of them happened to hold the padded spelling
  /// (PR #1033 review).
  Future<void> _applyTagRecord(Tag remote) async {
    final rivals =
        await (_db.select(_db.tags)..where(
              (t) =>
                  t.name.trim().unicodeLower().equals(
                    remote.name.trim().toLowerCase(),
                  ) &
                  coalesce([
                    t.diverId,
                    const Constant(''),
                  ]).equals(remote.diverId ?? '') &
                  t.id.equals(remote.id).not(),
            ))
            .get();

    if (rivals.isEmpty) {
      await _db
          .into(_db.tags)
          .insertOnConflictUpdate(_normalizedTag(remote).toCompanion(false));
      await _sweepNarrowedTagScopes(remote.id, tagScopesOf(remote));
      return;
    }

    final ids = [remote.id, for (final r in rivals) r.id]..sort();
    final survivor = ids.first;
    // The survivor keeps every use the folded rows had (v217, issue #1765):
    // folding a dive tag and a site tag of the same name must not drop
    // either scope. The union runs over the tag scope registry (#1942).
    final scopes = {
      ...tagScopesOf(remote),
      for (final rival in rivals) ...tagScopesOf(rival),
    };
    for (final loser in ids.skip(1)) {
      await _foldTagInto(loser: loser, survivor: survivor);
    }
    if (survivor == remote.id) {
      await _db
          .into(_db.tags)
          .insertOnConflictUpdate(
            RawValuesInsertable<Tag>({
              ..._normalizedTag(remote).toColumns(false),
              ...tagScopeColumns(scopes),
            }),
          );
    } else {
      await (_db.update(_db.tags)..where((t) => t.id.equals(survivor))).write(
        RawValuesInsertable<Tag>(tagScopeColumns(scopes)),
      );
    }
    // After the fold, so a link moved onto the survivor from a losing tag is
    // swept too when the scope it belongs to is off.
    await _sweepNarrowedTagScopes(survivor, scopes);
  }

  /// Unlinks [tagId] from every registry scope [scopes] does NOT cover.
  ///
  /// `updateTag` unlinks and tombstones a narrowed scope's links on the device
  /// that narrows it, but a link that device never saw (added concurrently on
  /// another device) survived on the peer holding it, and nothing filters on
  /// the flag when links are read, so the item went on showing a tag whose
  /// scope no longer applies (issue #2003).
  ///
  /// Driven by [tagScopeTables], so dives, sites and any scope added later are
  /// covered by the registry entry alone, exactly as [_foldTagInto] is. No
  /// tombstones: every device applying the same tag row performs the identical
  /// repair from its own copy, which is how [_foldTagInto] already reasons
  /// about the links it folds.
  Future<void> _sweepNarrowedTagScopes(
    String tagId,
    Set<tag_domain.TagScope> scopes,
  ) async {
    final covered = {for (final scope in scopes) scope.table.junctionTable};
    for (final junction in tagScopeTables) {
      if (covered.contains(junction.junctionTable)) continue;
      await _db.customUpdate(
        'DELETE FROM ${junction.junctionTable} WHERE tag_id = ?',
        variables: [Variable.withString(tagId)],
        updates: {_tableNamed(junction.junctionTable)},
        updateKind: UpdateKind.delete,
      );
    }
  }

  /// A remote tag with its name normalized the way everything else keys on it.
  ///
  /// The v149 migration trims every stored name so a row reads back as what
  /// lookups compare against. Writing a peer's value verbatim would undo that
  /// on the first sync from a device predating the change: uniqueness would
  /// still hold (the index keys on `lower(trim(name))`), but the stored value
  /// would drift from the invariant the migration establishes, and the tag
  /// would render with whitespace the user never typed (PR #1033 review).
  Tag _normalizedTag(Tag remote) {
    final trimmed = remote.name.trim();
    return trimmed == remote.name ? remote : remote.copyWith(name: trimmed);
  }

  /// Moves [loser]'s links onto [survivor] in every junction of the tag
  /// scope registry (#1942), drops the losing tag row and remembers the
  /// alias.
  ///
  /// An item that carries both tags keeps the link with the lower id, as
  /// [_reconcileJunctionIds] would, and the other id is logged as deleted.
  ///
  /// Convergence does NOT depend on republishing these rows, and deliberately
  /// so: the survivor rule is deterministic, so every device that sees both
  /// tags performs the identical fold from its own copy. The repointed rows
  /// are still marked for sending, and a marked junction is exported on its
  /// own ([parentGatedChildEntities]) without bumping the dive, which would
  /// risk clobbering a peer's newer edit to that dive under LWW.
  ///
  /// A device where the two names never met holds the links on the losing
  /// tag still. The repointed rows move them there ([dropRetaggedLinks]).
  ///
  /// The residual gap is narrow and known: a junction referencing a tag folded
  /// away in an EARLIER sync run arrives with no alias to rewrite it, so
  /// `repairDanglingForeignKeys` drops it and that one dive loses the tag
  /// locally until something touches it. Closing it means a durable alias
  /// table (PR #1033 review).
  Future<void> _foldTagInto({
    required String loser,
    required String survivor,
  }) async {
    for (final junction in tagScopeTables) {
      await _foldTagLinks(junction, loser: loser, survivor: survivor);
    }
    // Saved smart albums filtered by the loser follow it too (issue #1970).
    await repointSmartAlbumTags(
      _db,
      _syncRepository,
      fromTagIds: [loser],
      toTagId: survivor,
      now: DateTime.now().millisecondsSinceEpoch,
    );
    await (_db.delete(_db.tags)..where((t) => t.id.equals(loser))).go();
    _tagIdAliases[loser] = survivor;
  }

  /// Repoints [junction]'s links from [loser] to [survivor], each marked for
  /// sending under a new clock ([markForResend]). An item that carries both keeps the link with the lower id: a
  /// device that meets both links after the fold settles them by id, and two
  /// devices that kept different ones would delete each other's. Without the
  /// repoint, deleting the loser would cascade every link away. No parent is
  /// re-stamped (see [_foldTagInto]).
  Future<void> _foldTagLinks(
    TagScopeTable junction, {
    required String loser,
    required String survivor,
  }) async {
    final table = junction.junctionTable;
    final parent = junction.parentColumn;
    final moving = await _db
        .customSelect(
          'SELECT id, $parent AS parent_id FROM $table WHERE tag_id = ?',
          variables: [Variable.withString(loser)],
        )
        .get();
    if (moving.isEmpty) return;

    final covered = {
      for (final row
          in await _db
              .customSelect(
                'SELECT id, $parent AS parent_id FROM $table WHERE tag_id = ?',
                variables: [Variable.withString(survivor)],
              )
              .get())
        row.read<String>('parent_id'): row.read<String>('id'),
    };
    // Named so Drift refreshes the streams over this junction.
    final updates = {_tableNamed(table)};
    for (final row in moving) {
      final id = row.read<String>('id');
      final parentId = row.read<String>('parent_id');
      final rival = covered[parentId];
      if (rival != null) {
        final dropped = rival.compareTo(id) < 0 ? id : rival;
        await _db.customUpdate(
          'DELETE FROM $table WHERE id = ?',
          variables: [Variable.withString(dropped)],
          updates: updates,
          updateKind: UpdateKind.delete,
        );
        await _syncRepository.logDeletion(
          entityType: junction.syncEntity,
          recordId: dropped,
        );
        if (dropped == id) {
          await markForResend(_db, junction.syncEntity, [rival]);
          continue;
        }
      }
      covered[parentId] = id;
      await _db.customUpdate(
        'UPDATE $table SET tag_id = ? WHERE id = ?',
        variables: [Variable.withString(survivor), Variable.withString(id)],
        updates: updates,
        updateKind: UpdateKind.update,
      );
      await markForResend(_db, junction.syncEntity, [id], newClock: true);
    }
  }

  /// The Drift table called [name], so a raw statement can tell Drift what it
  /// touched and the stream queries over that table refresh.
  TableInfo<Table, dynamic> _tableNamed(String name) =>
      _db.allTables.firstWhere((t) => t.actualTableName == name);

  /// Reconciles every pair in [pairs] to the LOWER of the two ids, by
  /// deleting this device's row whenever the incoming id sorts below it.
  ///
  /// `dive_tags`, `dive_dive_types`, `site_site_types` and `site_tags` carry a
  /// surrogate uuid primary key (#347: a re-added pair must never collide with
  /// its predecessor's tombstone), so two devices that add the same pair while
  /// apart mint two ids for it. Absorbing the peer's row with DO NOTHING alone
  /// kept the pair but FORGOT the peer's id, and [deleteRecord] removes a
  /// junction row BY ID: a delete on one device then matched nothing on the
  /// other and the link came back (issue #2003). `diveEquipment` and
  /// `divePlanEquipment` never had this problem because their sync id IS the
  /// natural key (see [_splitCompositeId]).
  ///
  /// Lowest id wins, the rule [_applyTagRecord] already uses for rival tags:
  /// the survivor has to be a property of the rows rather than of this device,
  /// or the two would flip-flop forever, each adopting the other's id on every
  /// sync. Both sides run the identical comparison from their own copy. The id
  /// that loses is logged as deleted by [applySettlingLinks], which every
  /// apply runs through, because the file of the device that made it still
  /// lists it for a device that joins later. SQLite compares TEXT byte by byte and Dart `compareTo` compares
  /// code units, which agree on the ASCII uuids these ids are.
  ///
  /// The caller still inserts with DO NOTHING afterwards: that insert now
  /// lands the peer's row when the local rival lost, and stays the no-op it
  /// always was when the local id won. The remaining gap is narrow and known:
  /// a pair deleted on one device BEFORE the two adds ever crossed is still
  /// tombstoned under an id the peer never held, because a tombstone carries
  /// only the id.
  Future<void> _reconcileJunctionIds(
    String table, {
    required String parentColumn,
    required String childColumn,
    required List<JunctionPair> pairs,
  }) async {
    if (pairs.isEmpty) return;
    await _db.batch((batch) {
      for (final pair in pairs) {
        batch.customStatement(
          'DELETE FROM $table '
          'WHERE $parentColumn = ? AND $childColumn = ? AND id > ?',
          [pair.parent, pair.child, pair.id],
        );
      }
    });
  }

  /// The three lists an equipment set carries besides gear (v364, issue
  /// #4525), as entity type to (table, column naming what the set lists).
  static const Map<String, (String, String)> _setBundleListTables = {
    'equipmentSetIncludes': ('equipment_set_includes', 'included_set_id'),
    'equipmentSetWeightPresets': ('equipment_set_weight_presets', 'preset_id'),
    'equipmentSetCylinderConfigs': (
      'equipment_set_cylinder_configs',
      'config_id',
    ),
  };

  /// Applies incoming rows of one of [_setBundleListTables].
  ///
  /// A row has its own uuid and a unique (set, target) pair, so two devices
  /// that each add the same preset to the same set mint two ids for one
  /// pair, and an upsert keyed on the id alone would fail the whole batch on
  /// the pair's unique index. The pair is first settled on the lowest id, as
  /// [_reconcileJunctionIds] does for every such junction. The insert then
  /// updates a row arriving again under its own id, which is how a reorder
  /// travels, and does nothing for a pair this device still holds under a
  /// lower id: the peer drops its copy when this device's row reaches it.
  Future<void> _applySetBundleListRows(
    String entityType,
    List<Map<String, dynamic>> records,
  ) async {
    final (table, targetColumn) = _setBundleListTables[entityType]!;
    final targetField = switch (entityType) {
      'equipmentSetIncludes' => 'includedSetId',
      'equipmentSetWeightPresets' => 'presetId',
      _ => 'configId',
    };
    final rows = _lowestIdPerPair(
      records,
      (r) => (
        parent: r['setId'] as String,
        child: r[targetField] as String,
        id: r['id'] as String,
      ),
    );
    await _reconcileJunctionIds(
      table,
      parentColumn: 'set_id',
      childColumn: targetColumn,
      pairs: [
        for (final r in rows)
          (
            parent: r['setId'] as String,
            child: r[targetField] as String,
            id: r['id'] as String,
          ),
      ],
    );
    await _db.batch((batch) {
      for (final r in rows) {
        batch.customStatement(
          'INSERT INTO $table '
          '(id, set_id, $targetColumn, sort_order, created_at, hlc) '
          'VALUES (?, ?, ?, ?, ?, ?) '
          'ON CONFLICT(id) DO UPDATE SET '
          'set_id = excluded.set_id, '
          '$targetColumn = excluded.$targetColumn, '
          'sort_order = excluded.sort_order, '
          'created_at = excluded.created_at, '
          'hlc = excluded.hlc '
          'ON CONFLICT DO NOTHING',
          [
            r['id'],
            r['setId'],
            r[targetField],
            (r['sortOrder'] as num?)?.toInt() ?? 0,
            (r['createdAt'] as num).toInt(),
            r['hlc'],
          ],
        );
      }
    });
    // A raw statement tells no watcher; the set pages refresh from these.
    if (rows.isNotEmpty) {
      _db.notifyUpdates({TableUpdate.onTable(_tableNamed(table))});
    }
  }

  /// Applies incoming `trip_site_wishes` rows.
  ///
  /// A wish has a unique (trip, site) pair and an id made from it, but a wish
  /// stored before that id existed has a random one, so two devices can hold
  /// two ids for one pair. Both copies are settled into one: the lowest id survives, as
  /// [_reconcileJunctionIds] rules for every junction, and it carries the
  /// tick of whichever copy changed last ([_settleWishes]), so a tick or
  /// untick made on either device outlives the copy it was made on. Both
  /// devices run the same rule over the same two copies and converge without
  /// republishing.
  ///
  /// When the incoming copy survives, the local one is replaced and its
  /// pending sync mark moves to the surviving id, so a tick made here and not
  /// yet published still goes out. When the local copy survives, it takes
  /// the incoming tick if that is newer and the incoming row is not stored.
  /// A row arriving again under its own id updates it, which is how a tick
  /// travels. The id that did not survive is kept with its wish, for a removal
  /// that names it alone ([ReplacedWishIds]).
  Future<void> _applyTripSiteWishRows(
    List<Map<String, dynamic>> records,
  ) async {
    if (records.isEmpty) return;
    // The ids that lose here, each with the shared id of its wish.
    final replaced = <String, String>{};
    TripSiteWishRow settle(TripSiteWishRow a, TripSiteWishRow b) {
      final settled = _settleWishes(a, b);
      final sharedId = tripSiteWishId(settled.tripId, settled.siteId);
      for (final id in {a.id, b.id}.difference({settled.id, sharedId})) {
        replaced[id] = sharedId;
      }
      return settled;
    }

    final incoming = <(String, String), TripSiteWishRow>{};
    for (final r in records.map(TripSiteWishRow.fromJson)) {
      final pair = (r.tripId, r.siteId);
      final held = incoming[pair];
      incoming[pair] = held == null ? r : settle(held, r);
    }
    final tripIds = {for (final (tripId, _) in incoming.keys) tripId};
    final local = {
      for (final row in await (_db.select(
        _db.tripSiteWishes,
      )..where((t) => t.tripId.isIn(tripIds))).get())
        (row.tripId, row.siteId): row,
    };
    // Together: a dropped id nobody remembers could not be removed later.
    await _db.transaction(() async {
      await _db.batch((batch) {
        for (final MapEntry(key: pair, value: row) in incoming.entries) {
          final rival = local[pair];
          if (rival == null || rival.id == row.id) {
            _upsertWish(batch, row);
            continue;
          }
          final settled = settle(rival, row);
          if (settled.id == rival.id) {
            if (settled != rival) _upsertWish(batch, settled);
            continue;
          }
          batch.customStatement(
            'UPDATE sync_records SET record_id = ? '
            "WHERE entity_type = 'tripSiteWishes' AND record_id = ? "
            'AND NOT EXISTS (SELECT 1 FROM sync_records '
            "WHERE entity_type = 'tripSiteWishes' AND record_id = ?)",
            [settled.id, rival.id, settled.id],
          );
          batch.customStatement('DELETE FROM trip_site_wishes WHERE id = ?', [
            rival.id,
          ]);
          _upsertWish(batch, settled);
        }
      });
      await ReplacedWishIds(_db).add(replaced);
    });
    // A raw statement tells no watcher; the trip's Dives tab refreshes from
    // these.
    _db.notifyUpdates({TableUpdate.onTable(_db.tripSiteWishes)});
  }

  /// One wish from two copies of the same (trip, site) pair: the lower id,
  /// with the tick and clocks of the copy changed last. The clock decides
  /// when both copies carry one, `updated_at` otherwise, and the lower id
  /// when they tie, so every device settles the same pair the same way.
  static TripSiteWishRow _settleWishes(TripSiteWishRow a, TripSiteWishRow b) {
    final (low, high) = a.id.compareTo(b.id) <= 0 ? (a, b) : (b, a);
    int changedLater(TripSiteWishRow x, TripSiteWishRow y) {
      final (xh, yh) = (x.hlc, y.hlc);
      // Sync writes canonical, padded HLCs, which order as strings.
      if (xh != null && yh != null && xh != yh) return xh.compareTo(yh);
      return x.updatedAt.compareTo(y.updatedAt);
    }

    final latest = changedLater(high, low) > 0 ? high : low;
    return low.copyWith(
      checkedOffAt: Value(latest.checkedOffAt),
      updatedAt: latest.updatedAt,
      hlc: Value(latest.hlc),
    );
  }

  /// Applies incoming `site_type_dive_types` rows (v422, issue #2026).
  ///
  /// A row has its own uuid and a unique (diver, site type, dive type) key,
  /// so two devices that each edit the same pair while apart mint two ids
  /// for it. As for trip wishes ([_applyTripSiteWishRows]), both copies are
  /// settled into one: the lowest id survives and carries `linked` from the
  /// copy changed last ([_settleMappingRows]), and a pending sync mark on a
  /// replaced local copy moves to the survivor.
  Future<void> _applySiteTypeDiveTypeRows(
    List<Map<String, dynamic>> records,
  ) async {
    if (records.isEmpty) return;
    final incoming = <(String, String, String), SiteTypeDiveTypeRow>{};
    for (final r in records.map(SiteTypeDiveTypeRow.fromJson)) {
      final key = (r.diverId, r.siteTypeId, r.diveTypeId);
      final held = incoming[key];
      incoming[key] = held == null ? r : _settleMappingRows(held, r);
    }
    final diverIds = {for (final (diverId, _, _) in incoming.keys) diverId};
    final local = {
      for (final row in await (_db.select(
        _db.siteTypeDiveTypes,
      )..where((t) => t.diverId.isIn(diverIds))).get())
        (row.diverId, row.siteTypeId, row.diveTypeId): row,
    };
    await _db.batch((batch) {
      for (final MapEntry(key: key, value: row) in incoming.entries) {
        final rival = local[key];
        if (rival == null || rival.id == row.id) {
          _upsertMappingRow(batch, row);
          continue;
        }
        final settled = _settleMappingRows(rival, row);
        if (settled.id == rival.id) {
          if (settled != rival) _upsertMappingRow(batch, settled);
          continue;
        }
        batch.customStatement(
          'UPDATE sync_records SET record_id = ? '
          "WHERE entity_type = 'siteTypeDiveTypes' AND record_id = ? "
          'AND NOT EXISTS (SELECT 1 FROM sync_records '
          "WHERE entity_type = 'siteTypeDiveTypes' AND record_id = ?)",
          [settled.id, rival.id, settled.id],
        );
        batch.customStatement('DELETE FROM site_type_dive_types WHERE id = ?', [
          rival.id,
        ]);
        _upsertMappingRow(batch, settled);
      }
    });
    _db.notifyUpdates({TableUpdate.onTable(_db.siteTypeDiveTypes)});
  }

  /// One mapping row from two copies of the same pair: the lower id, with
  /// `linked` and the clocks of the copy changed last, decided as
  /// [_settleWishes] decides it.
  static SiteTypeDiveTypeRow _settleMappingRows(
    SiteTypeDiveTypeRow a,
    SiteTypeDiveTypeRow b,
  ) {
    final (low, high) = a.id.compareTo(b.id) <= 0 ? (a, b) : (b, a);
    final (lh, hh) = (low.hlc, high.hlc);
    final highLater = lh != null && hh != null && lh != hh
        ? hh.compareTo(lh) > 0
        : high.updatedAt > low.updatedAt;
    final latest = highLater ? high : low;
    return low.copyWith(
      linked: latest.linked,
      updatedAt: latest.updatedAt,
      hlc: Value(latest.hlc),
    );
  }

  /// Stages [row] over the mapping row of the same id, or as a new one.
  static void _upsertMappingRow(Batch batch, SiteTypeDiveTypeRow row) {
    batch.customStatement(
      'INSERT INTO site_type_dive_types '
      '(id, diver_id, site_type_id, dive_type_id, linked, created_at, '
      'updated_at, hlc) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(id) DO UPDATE SET '
      'diver_id = excluded.diver_id, '
      'site_type_id = excluded.site_type_id, '
      'dive_type_id = excluded.dive_type_id, '
      'linked = excluded.linked, '
      'created_at = excluded.created_at, '
      'updated_at = excluded.updated_at, '
      'hlc = excluded.hlc '
      'ON CONFLICT DO NOTHING',
      [
        row.id,
        row.diverId,
        row.siteTypeId,
        row.diveTypeId,
        row.linked ? 1 : 0,
        row.createdAt,
        row.updatedAt,
        row.hlc,
      ],
    );
  }

  /// Stages [row] over the wish of the same id, or as a new wish.
  static void _upsertWish(Batch batch, TripSiteWishRow row) {
    batch.customStatement(
      'INSERT INTO trip_site_wishes '
      '(id, trip_id, site_id, checked_off_at, created_at, updated_at, hlc) '
      'VALUES (?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(id) DO UPDATE SET '
      'trip_id = excluded.trip_id, '
      'site_id = excluded.site_id, '
      'checked_off_at = excluded.checked_off_at, '
      'created_at = excluded.created_at, '
      'updated_at = excluded.updated_at, '
      'hlc = excluded.hlc '
      'ON CONFLICT DO NOTHING',
      [
        row.id,
        row.tripId,
        row.siteId,
        row.checkedOffAt,
        row.createdAt,
        row.updatedAt,
        row.hlc,
      ],
    );
  }

  /// [rows] reduced to one entry per natural pair, the LOWEST id winning.
  ///
  /// One payload can carry two rows that mean the same pair: [_withTagAlias]
  /// rewrites a link's tag id to the survivor of a tag fold, so a peer's links
  /// for two same-name tags on one item both land on the surviving tag, and
  /// rows predating the unique indexes can hold a true duplicate. `insertAll`
  /// with DO NOTHING keeps whichever came FIRST, which is arrival order rather
  /// than the deterministic rule [_reconcileJunctionIds] applies to a local
  /// rival. A device with no local copy would then settle on a different
  /// survivor from one that already held a rival row, and neither republishes
  /// to heal the split (PR #2004 review).
  ///
  /// The map is keyed by the pair itself (records compare structurally) and
  /// iterates in first-insertion order, so the surviving rows keep the order
  /// their pairs first appeared in.
  List<T> _lowestIdPerPair<T>(List<T> rows, JunctionPair Function(T) pairOf) {
    if (rows.length < 2) return rows;
    final lowest = <(String, String), T>{};
    for (final row in rows) {
      final pair = pairOf(row);
      final key = (pair.parent, pair.child);
      final held = lowest[key];
      if (held == null || pair.id.compareTo(pairOf(held).id) < 0) {
        lowest[key] = row;
      }
    }
    return lowest.values.toList();
  }

  /// The tags NOT offered in [junction]'s scope, so a link naming one can be
  /// refused as it arrives.
  ///
  /// Read whole rather than probed per link: a tag vocabulary is tens of rows
  /// (the reason [upsertRecords] reconciles tags one at a time), while the
  /// junctions run to one row per tagged dive, and neither carries an index
  /// that leads with `tag_id`.
  Future<Set<String>> _tagsOutsideScope(TagScopeTable junction) async {
    final rows = await _db
        .customSelect('SELECT id FROM tags WHERE ${junction.scopeColumn} = 0')
        .get();
    return {for (final row in rows) row.read<String>('id')};
  }

  /// Applies a remote `dive_tags` row.
  ///
  /// `DO NOTHING` on ANY uniqueness conflict, not just the primary key: a peer
  /// that linked the same tag to the same dive minted its own uuid for the
  /// junction row, so the pair is already applied even though the id is new.
  /// Skipping it is the whole point -- with `idx_dive_tags_dive_tag_unique` in
  /// place an unguarded insert would throw and fail the entire sync, which is
  /// far worse than the duplicate it replaces.
  ///
  /// Junction rows are immutable (they are deleted and re-inserted with fresh
  /// ids, never edited), so declining to update an existing row loses nothing.
  /// The one exception, a link moved to another tag, is made room for first
  /// ([dropRetaggedLinks]).
  /// Which of the two ids survives is settled first by [_reconcileJunctionIds],
  /// so a later tombstone naming either device's id finds the row.
  ///
  /// A link whose tag no longer covers the dive scope is refused outright
  /// rather than inserted and repaired: links apply AFTER their parent tag
  /// within a payload, so one for a switched-off scope would otherwise land
  /// straight back on top of the sweep [_sweepNarrowedTagScopes] just did.
  Future<void> _applyDiveTagRecord(DiveTag record) async {
    if ((await _tagsOutsideScope(diveTagScopeTable)).contains(record.tagId)) {
      return;
    }
    await _reconcileJunctionIds(
      diveTagScopeTable.junctionTable,
      parentColumn: diveTagScopeTable.parentColumn,
      childColumn: 'tag_id',
      pairs: [(parent: record.diveId, child: record.tagId, id: record.id)],
    );
    await _db
        .into(_db.diveTags)
        .insert(
          record,
          onConflict: DoNothing<$DiveTagsTable, DiveTag>(target: const []),
        );
  }

  /// Applies one incoming `dive_dive_types` row.
  ///
  /// `dive_dive_types` carries a unique index on (dive, type) since v178, and
  /// its primary key is a surrogate uuid minted per device. A peer's row for a
  /// pair this device already has is therefore NOT a primary-key conflict:
  /// `insertOnConflictUpdate` targets the PK, misses, hits the index, and
  /// throws SqliteException(2067) -- failing the whole merge.
  ///
  /// An empty `target` means plain `ON CONFLICT DO NOTHING`, which absorbs a
  /// conflict on ANY uniqueness constraint. Dropping the peer's row loses
  /// nothing once [_reconcileJunctionIds] has settled which id the pair keeps:
  /// the pair is the entire meaning of a junction row, apart from the order
  /// `created_at` carries, which [_applyDiveTypeOrder] writes afterwards.
  /// Before that index existed, keeping both rows is exactly how one dive came
  /// to show the same type twice on every device in the fleet (issue #1360).
  Future<void> _applyDiveDiveTypeRecord(DiveDiveType record) async {
    await _reconcileJunctionIds(
      'dive_dive_types',
      parentColumn: 'dive_id',
      childColumn: 'dive_type_id',
      pairs: [(parent: record.diveId, child: record.diveTypeId, id: record.id)],
    );
    await _db
        .into(_db.diveDiveTypes)
        .insert(
          record,
          onConflict: DoNothing<$DiveDiveTypesTable, DiveDiveType>(
            target: const [],
          ),
        );
    await _applyDiveTypeOrder([record]);
  }

  /// Writes the order each of [records] carries onto the row this device
  /// holds under the same id. A dive's types read back in `created_at` order,
  /// and a reorder renumbers the rows it keeps in place (issue #4477), so the
  /// peer's copy hits the primary key and the DO NOTHING insert drops it. A
  /// pair held under another id is left alone: [_reconcileJunctionIds] kept
  /// the lower id, and that row's own edits carry its order.
  Future<void> _applyDiveTypeOrder(List<DiveDiveType> records) => _db.batch((
    batch,
  ) {
    for (final record in records) {
      batch.update(
        _db.diveDiveTypes,
        DiveDiveTypesCompanion(
          createdAt: Value(record.createdAt),
          hlc: record.hlc == null ? const Value.absent() : Value(record.hlc),
        ),
        where: (t) =>
            t.id.equals(record.id) & t.createdAt.equals(record.createdAt).not(),
      );
    }
  });

  /// Applies one incoming `site_site_types` row (v217, issue #1765). The
  /// table has its (site, type) unique index from the day it exists, so a
  /// peer's copy of a pair this device holds under another id is reconciled
  /// to the lower id and then skipped with DO NOTHING, for the reasons
  /// [_applyDiveDiveTypeRecord] gives.
  Future<void> _applySiteSiteTypeRecord(SiteSiteType record) async {
    await _reconcileJunctionIds(
      'site_site_types',
      parentColumn: 'site_id',
      childColumn: 'site_type_id',
      pairs: [(parent: record.siteId, child: record.siteTypeId, id: record.id)],
    );
    await _db
        .into(_db.siteSiteTypes)
        .insert(
          record,
          onConflict: DoNothing<$SiteSiteTypesTable, SiteSiteType>(
            target: const [],
          ),
        );
  }

  /// Applies one incoming `dive_diver_roles` row (v272, issue #1221): the
  /// (dive, role) key is unique, so a peer's copy under another id is
  /// reconciled to the lower id and then skipped with DO NOTHING, for the
  /// reasons [_applyDiveDiveTypeRecord] gives.
  Future<void> _applyDiveDiverRoleRecord(DiveDiverRole record) async {
    await _reconcileJunctionIds(
      'dive_diver_roles',
      parentColumn: 'dive_id',
      childColumn: 'role_id',
      pairs: [(parent: record.diveId, child: record.roleId, id: record.id)],
    );
    await _db
        .into(_db.diveDiverRoles)
        .insert(
          record,
          onConflict: DoNothing<$DiveDiverRolesTable, DiveDiverRole>(
            target: const [],
          ),
        );
  }

  /// Applies one incoming `dive_buddy_roles` row (v272). Its key is a
  /// triple, so it reconciles through [_reconcileBuddyRoleIds].
  Future<void> _applyDiveBuddyRoleRecord(DiveBuddyRole record) async {
    await _reconcileBuddyRoleIds([record]);
    await _db
        .into(_db.diveBuddyRoles)
        .insert(
          record,
          onConflict: DoNothing<$DiveBuddyRolesTable, DiveBuddyRole>(
            target: const [],
          ),
        );
  }

  /// [_reconcileJunctionIds] for the (dive, buddy, role) key of
  /// `dive_buddy_roles`: this device's row goes whenever the incoming id
  /// sorts below it.
  Future<void> _reconcileBuddyRoleIds(List<DiveBuddyRole> rows) async {
    if (rows.isEmpty) return;
    await _db.batch((batch) {
      for (final row in rows) {
        batch.customStatement(
          'DELETE FROM dive_buddy_roles WHERE dive_id = ? AND buddy_id = ? '
          'AND role_id = ? AND id > ?',
          [row.diveId, row.buddyId, row.roleId, row.id],
        );
      }
    });
  }

  /// Applies one incoming `site_tags` row (v217, issue #1765), the site twin
  /// of [_applyDiveTagRecord].
  Future<void> _applySiteTagRecord(SiteTag record) async {
    if ((await _tagsOutsideScope(siteTagScopeTable)).contains(record.tagId)) {
      return;
    }
    await _reconcileJunctionIds(
      siteTagScopeTable.junctionTable,
      parentColumn: siteTagScopeTable.parentColumn,
      childColumn: 'tag_id',
      pairs: [(parent: record.siteId, child: record.tagId, id: record.id)],
    );
    await _db
        .into(_db.siteTags)
        .insert(
          record,
          onConflict: DoNothing<$SiteTagsTable, SiteTag>(target: const []),
        );
  }

  /// Applies one incoming `equipment_tags` row (v219, issue #1942), the
  /// equipment twin of [_applySiteTagRecord]: a link to a tag not offered on
  /// equipment is refused, and a peer's copy of a pair this device holds
  /// under another id is reconciled to the lower id, so a later tombstone
  /// for either id removes the link on every device (#1970 review).
  Future<void> _applyEquipmentTagRecord(EquipmentTag record) async {
    if (!await _reconcileScopedTagLink(equipmentTagScopeTable, (
      parent: record.equipmentId,
      child: record.tagId,
      id: record.id,
    ))) {
      return;
    }
    await _db
        .into(_db.equipmentTags)
        .insert(
          record,
          onConflict: DoNothing<$EquipmentTagsTable, EquipmentTag>(
            target: const [],
          ),
        );
  }

  /// Applies one incoming `media_tags` row (v309, issue #1970), the media
  /// twin of [_applyEquipmentTagRecord].
  Future<void> _applyMediaTagRecord(MediaTag record) async {
    if (!await _reconcileScopedTagLink(mediaTagScopeTable, (
      parent: record.mediaId,
      child: record.tagId,
      id: record.id,
    ))) {
      return;
    }
    await _db
        .into(_db.mediaTags)
        .insert(
          record,
          onConflict: DoNothing<$MediaTagsTable, MediaTag>(target: const []),
        );
  }

  /// Applies one incoming `document_tags` row (v309, issue #1970), the
  /// document twin of [_applyEquipmentTagRecord].
  Future<void> _applyDocumentTagRecord(DocumentTag record) async {
    if (!await _reconcileScopedTagLink(documentTagScopeTable, (
      parent: record.documentId,
      child: record.tagId,
      id: record.id,
    ))) {
      return;
    }
    await _db
        .into(_db.documentTags)
        .insert(
          record,
          onConflict: DoNothing<$DocumentTagsTable, DocumentTag>(
            target: const [],
          ),
        );
  }

  /// Applies one incoming `dive_center_tags` row (v414, issue #5286), the
  /// centre twin of [_applyDocumentTagRecord].
  Future<void> _applyDiveCenterTagRecord(DiveCenterTag record) async {
    if (!await _reconcileScopedTagLink(diveCenterTagScopeTable, (
      parent: record.diveCenterId,
      child: record.tagId,
      id: record.id,
    ))) {
      return;
    }
    await _db
        .into(_db.diveCenterTags)
        .insert(
          record,
          onConflict: DoNothing<$DiveCenterTagsTable, DiveCenterTag>(
            target: const [],
          ),
        );
  }

  /// Applies one incoming `buddy_tags` row (v451, issue #5814), the buddy
  /// twin of [_applyDiveCenterTagRecord].
  Future<void> _applyBuddyTagRecord(BuddyTagRow record) async {
    if (!await _reconcileScopedTagLink(buddyTagScopeTable, (
      parent: record.buddyId,
      child: record.tagId,
      id: record.id,
    ))) {
      return;
    }
    await _db
        .into(_db.buddyTags)
        .insert(
          record,
          onConflict: DoNothing<$BuddyTagsTable, BuddyTagRow>(target: const []),
        );
  }

  /// Applies one incoming `buddy_group_members` row (v451, issue #5814).
  /// Two devices that each add the same buddy to a group hold the pair under
  /// different ids; every device keeps the lowest, as [_reconcileJunctionIds]
  /// does for the other junctions, so they agree and a later removal reaches
  /// them all. A higher-id local copy is dropped; an incoming copy the device
  /// already holds under a lower id is not inserted.
  Future<void> _applyBuddyGroupMemberRecord(BuddyGroupMemberRow record) async {
    await _reconcileJunctionIds(
      'buddy_group_members',
      parentColumn: 'group_id',
      childColumn: 'buddy_id',
      pairs: [(parent: record.groupId, child: record.buddyId, id: record.id)],
    );
    final lower =
        await (_db.select(_db.buddyGroupMembers)..where(
              (t) =>
                  t.groupId.equals(record.groupId) &
                  t.buddyId.equals(record.buddyId) &
                  t.id.isSmallerThanValue(record.id),
            ))
            .getSingleOrNull();
    if (lower != null) return;
    await _db.into(_db.buddyGroupMembers).insertOnConflictUpdate(record);
  }

  /// Readies one incoming tag link of [junction] for insertion: false when
  /// its tag is not offered in that scope (the link is refused), otherwise
  /// any local copy of the same pair under a higher id is dropped first, as
  /// [_applySiteTagRecord] does.
  Future<bool> _reconcileScopedTagLink(
    TagScopeTable junction,
    JunctionPair pair,
  ) async {
    if ((await _tagsOutsideScope(junction)).contains(pair.child)) return false;
    await _reconcileJunctionIds(
      junction.junctionTable,
      parentColumn: junction.parentColumn,
      childColumn: 'tag_id',
      pairs: [pair],
    );
    return true;
  }

  /// [rows] of [junction] ready for a batch insert: links to tags not
  /// offered in that scope dropped, one row per pair (the lowest id), and
  /// any local copy of a pair under a higher id deleted, as the `siteTags`
  /// batch does.
  Future<List<T>> _reconcileScopedTagLinks<T>(
    TagScopeTable junction,
    List<T> rows,
    JunctionPair Function(T row) pairOf,
  ) async {
    final offScope = await _tagsOutsideScope(junction);
    final kept = _lowestIdPerPair(
      rows.where((row) => !offScope.contains(pairOf(row).child)).toList(),
      pairOf,
    );
    await _reconcileJunctionIds(
      junction.junctionTable,
      parentColumn: junction.parentColumn,
      childColumn: 'tag_id',
      pairs: [for (final row in kept) pairOf(row)],
    );
    return kept;
  }

  /// Applies one incoming `media_equipment` row (v395, issue #5046). The
  /// (photo, gear) pair is unique, so a peer's copy of a pair this device
  /// holds under another id is reconciled to the lower id and then skipped
  /// with DO NOTHING, as [_applyEquipmentShareRecord] does.
  Future<void> _applyMediaEquipmentRecord(MediaEquipmentData record) async {
    await _reconcileJunctionIds(
      'media_equipment',
      parentColumn: 'media_id',
      childColumn: 'equipment_id',
      pairs: [
        (parent: record.mediaId, child: record.equipmentId, id: record.id),
      ],
    );
    await _db
        .into(_db.mediaEquipment)
        .insert(
          record,
          onConflict: DoNothing<$MediaEquipmentTable, MediaEquipmentData>(
            target: const [],
          ),
        );
  }

  /// Applies one incoming `media_owner_links` row (v433, issue #5272). The
  /// id is derived from the (media, owner) pair, so a peer's copy of a pair
  /// this device holds is the same row and DO NOTHING skips it.
  Future<void> _applyMediaOwnerLinkRecord(MediaOwnerLink record) async {
    await _db
        .into(_db.mediaOwnerLinks)
        .insert(
          record,
          onConflict: DoNothing<$MediaOwnerLinksTable, MediaOwnerLink>(
            target: const [],
          ),
        );
  }

  /// Applies one incoming `document_owner_links` row (v433, issue #5272),
  /// as [_applyMediaOwnerLinkRecord] does.
  Future<void> _applyDocumentOwnerLinkRecord(DocumentOwnerLink record) async {
    await _db
        .into(_db.documentOwnerLinks)
        .insert(
          record,
          onConflict: DoNothing<$DocumentOwnerLinksTable, DocumentOwnerLink>(
            target: const [],
          ),
        );
  }

  /// Applies one incoming `equipment_shares` row (v234, issue #2046). The
  /// (item, diver) pair is unique, so a peer's copy of a pair this device
  /// holds under another id is reconciled to the lower id and then skipped
  /// with DO NOTHING, as [_applySiteSiteTypeRecord] does.
  Future<void> _applyEquipmentShareRecord(EquipmentShareRow record) async {
    await _reconcileJunctionIds(
      'equipment_shares',
      parentColumn: 'equipment_id',
      childColumn: 'diver_id',
      pairs: [
        (parent: record.equipmentId, child: record.diverId, id: record.id),
      ],
    );
    await _db
        .into(_db.equipmentShares)
        .insert(
          record,
          onConflict: DoNothing<$EquipmentSharesTable, EquipmentShareRow>(
            target: const [],
          ),
        );
  }

  /// Reconciles copies of the same packed item to the lowest id while keeping
  /// the newest bag assignment (issue #4945).
  ///
  /// Steps per row, so no step can fail the batch: the local copy of the
  /// pair takes the incoming bag when its bag clock is newer; the local
  /// copy moves to the incoming id when that is lower and no other row holds
  /// it, without its sync mark; then the incoming row lands if neither its
  /// pair nor its id is held. A bag change made here and not yet published
  /// still goes out: [applySettlingLinks] marks the row the copies became.
  ///
  /// The bag has its own clock, `bag_hlc`. A row from a peer that does not
  /// know bags carries no bag key and lands with no bag clock, so any bag
  /// assignment, however old its clock, still takes it.
  Future<void> _applyTripEquipmentRecords(
    List<Map<String, dynamic>> records,
  ) async {
    if (records.isEmpty) return;
    const localCopy =
        'SELECT id FROM trip_equipment '
        'WHERE trip_id = ? AND equipment_id = ? AND id > ? '
        'AND NOT EXISTS (SELECT 1 FROM trip_equipment WHERE id = ?)';
    await _db.batch((batch) {
      for (final data in records) {
        final row = TripEquipmentRow.fromJson(data);
        final knowsBags = data.containsKey('bagEquipmentId');
        final bagHlc = knowsBags ? row.bagHlc : null;
        // Sync writes canonical, padded HLCs, which order as strings.
        if (bagHlc != null) {
          batch.customStatement(
            'UPDATE trip_equipment SET bag_equipment_id = ?, bag_hlc = ? '
            'WHERE trip_id = ? AND equipment_id = ? '
            'AND (bag_hlc IS NULL OR bag_hlc < ?)',
            [row.bagEquipmentId, bagHlc, row.tripId, row.equipmentId, bagHlc],
          );
        }
        final pair = [row.tripId, row.equipmentId, row.id, row.id];
        batch.customStatement(
          "DELETE FROM sync_records WHERE entity_type = 'tripEquipment' "
          'AND record_id IN ($localCopy)',
          pair,
        );
        batch.customStatement(
          'UPDATE trip_equipment SET id = ?, created_at = ? '
          'WHERE id IN ($localCopy)',
          [row.id, row.createdAt, ...pair],
        );
        batch.customStatement(
          'INSERT INTO trip_equipment '
          '(id, trip_id, equipment_id, bag_equipment_id, bag_hlc, '
          'created_at, hlc) '
          'VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING',
          [
            row.id,
            row.tripId,
            row.equipmentId,
            knowsBags ? row.bagEquipmentId : null,
            bagHlc,
            row.createdAt,
            row.hlc,
          ],
        );
      }
    });
    _db.notifyUpdates({TableUpdate.onTable(_db.tripEquipment)});
  }

  /// Applies one incoming `trip_hides` row (v250, issue #2594). The
  /// (trip, profile) pair is unique: a peer's copy under another id is
  /// reconciled to the lower id and then skipped, as
  /// [_applyTripEquipmentRecords] does.
  Future<void> _applyTripHideRecord(TripHideRow record) async {
    await _reconcileJunctionIds(
      'trip_hides',
      parentColumn: 'trip_id',
      childColumn: 'diver_id',
      pairs: [(parent: record.tripId, child: record.diverId, id: record.id)],
    );
    await _db
        .into(_db.tripHides)
        .insert(
          record,
          onConflict: DoNothing<$TripHidesTable, TripHideRow>(target: const []),
        );
  }

  /// As [_applyTripHideRecord], for `site_hides`.
  Future<void> _applySiteHideRecord(SiteHideRow record) async {
    await _reconcileJunctionIds(
      'site_hides',
      parentColumn: 'site_id',
      childColumn: 'diver_id',
      pairs: [(parent: record.siteId, child: record.diverId, id: record.id)],
    );
    await _db
        .into(_db.siteHides)
        .insert(
          record,
          onConflict: DoNothing<$SiteHidesTable, SiteHideRow>(target: const []),
        );
  }

  /// Applies one incoming `trip_shares` row (v311, issue #2151). The
  /// (trip, profile) pair is unique: a peer's copy under another id is
  /// reconciled to the lower id and then skipped, as
  /// [_applyTripEquipmentRecords] does.
  Future<void> _applyTripShareRecord(TripShareRow record) async {
    await _reconcileJunctionIds(
      'trip_shares',
      parentColumn: 'trip_id',
      childColumn: 'diver_id',
      pairs: [(parent: record.tripId, child: record.diverId, id: record.id)],
    );
    await _db
        .into(_db.tripShares)
        .insert(
          record,
          onConflict: DoNothing<$TripSharesTable, TripShareRow>(
            target: const [],
          ),
        );
  }

  /// As [_applyTripShareRecord], for `site_shares`.
  Future<void> _applySiteShareRecord(SiteShareRow record) async {
    await _reconcileJunctionIds(
      'site_shares',
      parentColumn: 'site_id',
      childColumn: 'diver_id',
      pairs: [(parent: record.siteId, child: record.diverId, id: record.id)],
    );
    await _db
        .into(_db.siteShares)
        .insert(
          record,
          onConflict: DoNothing<$SiteSharesTable, SiteShareRow>(
            target: const [],
          ),
        );
  }

  /// Applies one incoming record.
  ///
  /// HLC-bearing entities (`entityHasUpdatedAt == true`) apply via
  /// `.toCompanion(false)` so an explicit `null` overwrites the receiver's
  /// value -- this is what makes clearing a field (e.g. a dive name, #474)
  /// propagate.
  ///
  /// A key [data] OMITS keeps the value of the row this device already holds
  /// ([overlayOntoLocal]), so a peer on an older build, whose rows lack every
  /// column its schema does not know, neither clears those columns nor
  /// resets them to their schema default (#2553). Only a row new to this
  /// device takes the default. `_mergeEntity` overlays before it calls here,
  /// so its rows arrive full and cost no extra read.
  ///
  /// Clockless children (`entityHasUpdatedAt == false`: tanks, profiles, the
  /// junction tables, media, ...) are applied UNCONDITIONALLY by `_mergeEntity`
  /// (no HLC to compare), so they deliberately keep the default data-class
  /// upsert (`nullToAbsent: true`): a re-applied base's `null` column is
  /// omitted rather than written, preserving a value set by a non-synced direct
  /// write (e.g. the consolidation `computerId` backfill). Do NOT add
  /// `.toCompanion(false)` to a clockless case -- it reintroduces that clobber.
  /// A parent-gated child's deliberate clear lands afterwards instead, through
  /// [clearChildColumns]: on the merge only from a copy whose clock is
  /// strictly newer, on adopt in replay order (#2644).
  Future<void> upsertRecord(
    String entityType,
    Map<String, dynamic> data,
  ) async {
    await _settlingLinks(entityType, [
      data,
    ], () => _upsertRecordApply(entityType, data));
    _tickDivesForChild(entityType);
  }

  /// What makes two rows of [entityType] the same, for the tables that keep
  /// one of them.
  static List<String>? _settledKeyOf(String entityType) =>
      settledLinkKeys[entityType] ?? settledRowKeys[entityType];

  /// Makes the marks of a finished pull ready for the publish; see
  /// [settleResendMarks]. With [keepAwaited] false, a deletion whose
  /// replacement did not come stops waiting for it.
  Future<void> settlePullMarks({bool keepAwaited = true}) async {
    await settleResendMarks(
      _db,
      _syncRepository,
      keyOf: (entityType) {
        final columns = _settledKeyOf(entityType);
        final table = _tableNameFor(entityType);
        return columns == null || table == null
            ? null
            : (table: table, columns: columns);
      },
    );
    if (!keepAwaited) await clearAwaitedReplacements(_db);
  }

  /// Notes what [record] of [entityType] stood for, whose id a peer's deletion
  /// removed or refused. This device passes the deletion on, and a peer can
  /// read it and not the row that took its place, which is in the file of
  /// another device: one it has yet to download, or one from an app version
  /// it cannot read. So that row is passed on too ([awaitReplacement]).
  Future<void> noteDeletedRow(
    String entityType,
    Map<String, dynamic>? record,
  ) async {
    final columns = _settledKeyOf(entityType);
    if (record == null || columns == null) return;
    await awaitReplacement(
      _db,
      entityType,
      deletedId: record['id'] as String,
      key: keyValuesOf(
        columns,
        _withSchemaDefaults(entityType, _withTagAlias(record)),
      ),
    );
  }

  /// Runs [apply], which writes [records], and records what settling them
  /// dropped, all of it or nothing. See [applySettlingLinks].
  Future<void> _settlingLinks(
    String entityType,
    List<Map<String, dynamic>> records,
    Future<void> Function() apply,
  ) async {
    if (!settledLinkKeys.containsKey(entityType)) return apply();
    final links = [for (final record in records) _withTagAlias(record)];
    await _db.transaction(() async {
      await dropRetaggedLinks(_db, entityType, links);
      await applySettlingLinks(
        _db,
        _syncRepository,
        entityType,
        links,
        table: _syncTableFor(entityType).actualTableName,
        relinked: {
          for (final record in records)
            if (_tagIdAliases.containsKey(record['tagId']))
              if (record['id'] case final String id) id,
        },
        apply: apply,
      );
    });
  }

  /// The write behind [upsertRecord].
  Future<void> _upsertRecordApply(
    String entityType,
    Map<String, dynamic> data,
  ) async {
    await _ensureLegacyDefaultChecklists(entityType, [data]);
    data = _withoutUnsetNulls(
      entityType,
      withCurrentWireKeys(
        entityType,
        withoutDeviceLocalColumns(entityType, data),
      ),
    );
    data = (await _withDeviceLocalFromHere(entityType, [data])).single;
    data = _withSchemaDefaults(
      entityType,
      withDerivedFlagSwitches(
        entityType,
        _withDerivedDistanceUnit(
          entityType,
          withDiveRatingInScale(
            entityType,
            (await _withLocalForOmitted(entityType, [data])).single,
          ),
        ),
      ),
    );
    switch (entityType) {
      case 'divers':
        await _db
            .into(_db.divers)
            .insertOnConflictUpdate(
              Diver.fromJson(
                data,
                serializer: _syncBlobSerializer,
              ).toCompanion(false),
            );
        return;
      case 'diverSettings':
        await _db
            .into(_db.diverSettings)
            .insertOnConflictUpdate(
              DiverSetting.fromJson(
                _applyDiverSettingDefaults(data),
              ).toCompanion(false),
            );
        return;
      case 'dives':
        await _db
            .into(_db.dives)
            .insertOnConflictUpdate(Dive.fromJson(data).toCompanion(false));
        return;
      case 'diveProfiles':
        // The row-per-sample tables are gone (v183): an older peer's row
        // stages in a TEMP table instead and is packed into a series after
        // the merge (SyncService._packLegacySamplesIfPresent).
        await ensureLegacyStagingTables(_db);
        await stageLegacyProfileRows(_db, [data]);
        return;
      case 'diveTanks':
        await _db
            .into(_db.diveTanks)
            .insertOnConflictUpdate(DiveTank.fromJson(data));
        return;
      case 'diveEquipment':
        await _upsertGearJunction(entityType, [data]);
        return;
      case 'diveWeights':
        await _db
            .into(_db.diveWeights)
            .insertOnConflictUpdate(DiveWeight.fromJson(data));
        return;
      case 'diveSites':
        await _db
            .into(_db.diveSites)
            .insertOnConflictUpdate(DiveSite.fromJson(data).toCompanion(false));
        return;
      case 'equipment':
        await _db
            .into(_db.equipment)
            .insertOnConflictUpdate(
              EquipmentData.fromJson(data).toCompanion(false),
            );
        return;
      case 'equipmentSets':
        await _db
            .into(_db.equipmentSets)
            .insertOnConflictUpdate(
              EquipmentSet.fromJson(data).toCompanion(false),
            );
        return;
      case 'equipmentSetGeofences':
        await _db
            .into(_db.equipmentSetGeofences)
            .insertOnConflictUpdate(
              EquipmentSetGeofence.fromJson(data).toCompanion(false),
            );
        return;
      case 'cylinderConfigs':
        await _db
            .into(_db.cylinderConfigs)
            .insertOnConflictUpdate(
              CylinderConfig.fromJson(data).toCompanion(false),
            );
        return;
      case 'cylinderConfigItems':
        await _db
            .into(_db.cylinderConfigItems)
            .insertOnConflictUpdate(
              CylinderConfigItem.fromJson(data).toCompanion(false),
            );
        return;
      case 'qualityFindings':
        await _db
            .into(_db.qualityFindings)
            .insertOnConflictUpdate(
              QualityFindingRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'equipmentAttributes':
        await _upsertRecordsApply(entityType, [data]);
        return;
      case 'equipmentComponents':
        await _upsertRecordsApply(entityType, [data]);
        return;
      case 'cylinderPairings':
        await _db
            .into(_db.cylinderPairings)
            .insertOnConflictUpdate(
              CylinderPairingRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'equipmentSetItems':
        await _upsertGearJunction(entityType, [data]);
        return;
      case 'media':
        await _db
            .into(_db.media)
            .insertOnConflictUpdate(
              MediaData.fromJson(data, serializer: _syncBlobSerializer),
            );
        return;
      case 'buddies':
        await _db
            .into(_db.buddies)
            .insertOnConflictUpdate(
              Buddy.fromJson(
                data,
                serializer: _syncBlobSerializer,
              ).toCompanion(false),
            );
        return;
      case 'mediaStores':
        await _db
            .into(_db.mediaStores)
            .insertOnConflictUpdate(
              MediaStore.fromJson(data).toCompanion(false),
            );
        return;
      case 'mediaEnrichment':
        await _db
            .into(_db.mediaEnrichment)
            .insertOnConflictUpdate(
              MediaEnrichmentData.fromJson(data).toCompanion(false),
            );
        return;
      case 'connectedAccounts':
        await _db
            .into(_db.connectedAccounts)
            .insertOnConflictUpdate(
              ConnectedAccount.fromJson(data).toCompanion(false),
            );
        return;
      case 'mediaSubscriptions':
        await _db
            .into(_db.mediaSubscriptions)
            .insertOnConflictUpdate(
              MediaSubscription.fromJson(data).toCompanion(false),
            );
        return;
      case 'diveBuddies':
        await _db
            .into(_db.diveBuddies)
            .insertOnConflictUpdate(DiveBuddy.fromJson(data));
        return;
      case 'courseInstructors':
        // Its name, number and buddy can be cleared, so nulls write through.
        await _db
            .into(_db.courseInstructors)
            .insertOnConflictUpdate(
              CourseInstructorRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'certifications':
        await _db
            .into(_db.certifications)
            .insertOnConflictUpdate(
              Certification.fromJson(
                data,
                serializer: _syncBlobSerializer,
              ).toCompanion(false),
            );
        return;
      case 'documents':
        await _db
            .into(_db.documents)
            .insertOnConflictUpdate(
              DocumentRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'documentPages':
        await _db
            .into(_db.documentPages)
            .insertOnConflictUpdate(
              DocumentPageRow.fromJson(
                data,
                serializer: _syncBlobSerializer,
              ).toCompanion(false),
            );
        return;
      case 'courses':
        await _db
            .into(_db.courses)
            .insertOnConflictUpdate(Course.fromJson(data).toCompanion(false));
        return;
      case 'courseRequirements':
        await _db
            .into(_db.courseRequirements)
            .insertOnConflictUpdate(
              CourseRequirementRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'courseRequirementDives':
        // Clockless junction: plain fromJson, no null-overwrite semantics
        // (#474 rule -- .toCompanion(false) is for HLC entities only).
        await _db
            .into(_db.courseRequirementDives)
            .insertOnConflictUpdate(CourseRequirementDiveRow.fromJson(data));
        return;
      case 'serviceRecords':
        await _db
            .into(_db.serviceRecords)
            .insertOnConflictUpdate(
              ServiceRecord.fromJson(data).toCompanion(false),
            );
        return;
      case 'serviceKinds':
        await _db
            .into(_db.serviceKinds)
            .insertOnConflictUpdate(
              ServiceKindRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'serviceSchedules':
        await _db
            .into(_db.serviceSchedules)
            .insertOnConflictUpdate(
              ServiceScheduleRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'certificationCurrencyRules':
        await _db
            .into(_db.certificationCurrencyRules)
            .insertOnConflictUpdate(
              CurrencyRuleRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'certificationCurrencyPrefs':
        await _db
            .into(_db.certificationCurrencyPrefs)
            .insertOnConflictUpdate(
              CurrencyPrefRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'certificationCurrencyEvents':
        await _db
            .into(_db.certificationCurrencyEvents)
            .insertOnConflictUpdate(
              CurrencyEventRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'diveCenters':
        await _db
            .into(_db.diveCenters)
            .insertOnConflictUpdate(
              DiveCenter.fromJson(
                data,
                serializer: _syncBlobSerializer,
              ).toCompanion(false),
            );
        return;
      case 'diveCenterGearNotes':
        await _db
            .into(_db.diveCenterGearNotes)
            .insertOnConflictUpdate(DiveCenterGearNoteRow.fromJson(data));
        return;
      case 'diveCenterPrices':
        await _db
            .into(_db.diveCenterPrices)
            .insertOnConflictUpdate(DiveCenterPriceRow.fromJson(data));
        return;
      case 'buddyGroups':
        await _db
            .into(_db.buddyGroups)
            .insertOnConflictUpdate(BuddyGroupRow.fromJson(data));
        return;
      case 'buddyGroupMembers':
        await _applyBuddyGroupMemberRecord(BuddyGroupMemberRow.fromJson(data));
        return;
      case 'trips':
        await _db
            .into(_db.trips)
            .insertOnConflictUpdate(Trip.fromJson(data).toCompanion(false));
        return;
      case 'liveaboardDetails':
        await _db
            .into(_db.liveaboardDetailRecords)
            .insertOnConflictUpdate(
              LiveaboardDetailRecord.fromJson(data).toCompanion(false),
            );
        return;
      case 'itineraryDays':
        await _db
            .into(_db.tripItineraryDays)
            .insertOnConflictUpdate(
              TripItineraryDay.fromJson(data).toCompanion(false),
            );
        return;
      case 'tripDayWeather':
        await _db
            .into(_db.tripDayWeather)
            .insertOnConflictUpdate(
              TripDayWeatherData.fromJson(data).toCompanion(false),
            );
        return;
      case 'tripSiteWishes':
        await _applyTripSiteWishRows([data]);
        return;
      case 'tripCourses':
        await _db
            .into(_db.tripCourses)
            .insertOnConflictUpdate(
              TripCourseRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'siteTypeDiveTypes':
        await _applySiteTypeDiveTypeRows([data]);
        return;
      case 'tripCosts':
        // toCompanion(false) writes nulls, so a count, course, centre or paid
        // date cleared on one device clears here too (issue #5959). A key an
        // older peer omits keeps its value: the merge overlays it first.
        await _db
            .into(_db.tripCosts)
            .insertOnConflictUpdate(
              TripCostRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'tripCostDives':
        await _db
            .into(_db.tripCostDives)
            .insertOnConflictUpdate(TripCostDiveRow.fromJson(data));
        return;
      case 'tripCylinders':
        await _db
            .into(_db.tripCylinders)
            .insertOnConflictUpdate(
              TripCylinderRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'tripCylinderEvents':
        await _db
            .into(_db.tripCylinderEvents)
            .insertOnConflictUpdate(
              TripCylinderEventRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'checklistTemplates':
        await _db
            .into(_db.checklistTemplates)
            .insertOnConflictUpdate(
              ChecklistTemplate.fromJson(data).toCompanion(false),
            );
        return;
      case 'checklistTemplateSections':
        await _db
            .into(_db.checklistTemplateSections)
            .insertOnConflictUpdate(
              ChecklistTemplateSectionRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'checklistTemplateItems':
        await _db
            .into(_db.checklistTemplateItems)
            .insertOnConflictUpdate(
              ChecklistTemplateItem.fromJson(data).toCompanion(false),
            );
        return;
      case 'tripChecklists':
        await _db
            .into(_db.tripChecklists)
            .insertOnConflictUpdate(
              TripChecklistRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'tripChecklistSections':
        await _db
            .into(_db.tripChecklistSections)
            .insertOnConflictUpdate(
              TripChecklistSectionRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'tripChecklistItems':
        await _db
            .into(_db.tripChecklistItems)
            .insertOnConflictUpdate(
              TripChecklistItem.fromJson(data).toCompanion(false),
            );
        return;
      case 'preDiveChecklistTemplates':
        await _db
            .into(_db.preDiveChecklistTemplates)
            .insertOnConflictUpdate(
              PreDiveChecklistTemplate.fromJson(data).toCompanion(false),
            );
        return;
      case 'preDiveChecklistTemplateSections':
        await _db
            .into(_db.preDiveChecklistTemplateSections)
            .insertOnConflictUpdate(
              PreDiveChecklistTemplateSectionRow.fromJson(
                data,
              ).toCompanion(false),
            );
        return;
      case 'preDiveChecklistTemplateItems':
        await _db
            .into(_db.preDiveChecklistTemplateItems)
            .insertOnConflictUpdate(
              PreDiveChecklistTemplateItem.fromJson(data).toCompanion(false),
            );
        return;
      case 'preDiveSessions':
        await _db
            .into(_db.preDiveSessions)
            .insertOnConflictUpdate(
              PreDiveSession.fromJson(data).toCompanion(false),
            );
        return;
      case 'preDiveSessionSections':
        await _db
            .into(_db.preDiveSessionSections)
            .insertOnConflictUpdate(
              PreDiveSessionSectionRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'preDiveSessionItems':
        await _db
            .into(_db.preDiveSessionItems)
            .insertOnConflictUpdate(
              PreDiveSessionItem.fromJson(data).toCompanion(false),
            );
        return;
      case 'gpsTracks':
        final track = GpsTrackRow.fromJson(
          data,
          serializer: _syncBlobSerializer,
        );
        final geometryChanged = await _gpsTracksWithNewGeometry([track]);
        await _db
            .into(_db.gpsTracks)
            .insertOnConflictUpdate(_gpsTrackUpsert(track));
        await _evictGeometryOf(geometryChanged);
        return;
      case 'navTracks':
        // The data-class upsert leaves null columns out (nullToAbsent), so a
        // peer below v252 that omits diverId keeps the local owner on the
        // adopt and restore paths, which skip the merge overlay. Do not
        // switch this to `.toCompanion(false)`: that would clear it.
        await _db
            .into(_db.navTracks)
            .insertOnConflictUpdate(
              NavTrackRow.fromJson(data, serializer: _syncBlobSerializer),
            );
        return;
      case 'divePlans':
        await _db
            .into(_db.divePlans)
            .insertOnConflictUpdate(DivePlan.fromJson(data).toCompanion(false));
        return;
      case 'divePlanSeries':
        await _db
            .into(_db.divePlanSeries)
            .insertOnConflictUpdate(
              DivePlanSeriesRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'diveScenarios':
        await _db
            .into(_db.diveScenarios)
            .insertOnConflictUpdate(
              DiveScenario.fromJson(data).toCompanion(false),
            );
        return;
      case 'divePlanTanks':
        await _db
            .into(_db.divePlanTanks)
            .insertOnConflictUpdate(
              DivePlanTank.fromJson(data).toCompanion(false),
            );
        return;
      case 'divePlanSegments':
        await _db
            .into(_db.divePlanSegments)
            .insertOnConflictUpdate(
              DivePlanSegment.fromJson(data).toCompanion(false),
            );
        return;
      case 'divePlanMissions':
        await _db
            .into(_db.divePlanMissions)
            .insertOnConflictUpdate(
              DivePlanMission.fromJson(data).toCompanion(false),
            );
        return;
      case 'divePlanMissionLegs':
        await _db
            .into(_db.divePlanMissionLegs)
            .insertOnConflictUpdate(
              DivePlanMissionLeg.fromJson(data).toCompanion(false),
            );
        return;
      case 'divePlanMissionMembers':
        await _db
            .into(_db.divePlanMissionMembers)
            .insertOnConflictUpdate(
              DivePlanMissionMember.fromJson(data).toCompanion(false),
            );
        return;
      case 'divePlanEquipment':
        await _upsertGearJunction(entityType, [data]);
        return;
      case 'diverWeightEntries':
        await _db
            .into(_db.diverWeightEntries)
            .insertOnConflictUpdate(
              DiverWeightEntryRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'tags':
        await _applyTagRecord(Tag.fromJson(data));
        return;
      case 'diveTags':
        await _applyDiveTagRecord(DiveTag.fromJson(_withTagAlias(data)));
        return;
      case 'diveDiveTypes':
        await _applyDiveDiveTypeRecord(DiveDiveType.fromJson(data));
        return;
      case 'diveCourses':
        // Deterministic ids plus a unique (dive, course) index: DoNothing with
        // an empty target absorbs a conflict on either constraint, and the
        // pair is the row's whole meaning (#2515).
        await _db
            .into(_db.diveCourses)
            .insert(
              DiveCourseRow.fromJson(data),
              onConflict: DoNothing<$DiveCoursesTable, DiveCourseRow>(
                target: const [],
              ),
            );
        return;
      case 'diveTypes':
        await _db
            .into(_db.diveTypes)
            .insertOnConflictUpdate(DiveType.fromJson(data).toCompanion(false));
        return;
      case 'siteTypes':
        await _db
            .into(_db.siteTypes)
            .insertOnConflictUpdate(SiteType.fromJson(data).toCompanion(false));
        return;
      case 'siteSiteTypes':
        await _applySiteSiteTypeRecord(SiteSiteType.fromJson(data));
        return;
      case 'diveDiverRoles':
        await _applyDiveDiverRoleRecord(DiveDiverRole.fromJson(data));
        return;
      case 'diveBuddyRoles':
        await _applyDiveBuddyRoleRecord(DiveBuddyRole.fromJson(data));
        return;
      case 'siteTags':
        await _applySiteTagRecord(SiteTag.fromJson(_withTagAlias(data)));
        return;
      case 'equipmentTags':
        await _applyEquipmentTagRecord(
          EquipmentTag.fromJson(_withTagAlias(data)),
        );
        return;
      case 'mediaTags':
        await _applyMediaTagRecord(MediaTag.fromJson(_withTagAlias(data)));
        return;
      case 'documentTags':
        await _applyDocumentTagRecord(
          DocumentTag.fromJson(_withTagAlias(data)),
        );
        return;
      case 'diveCenterTags':
        await _applyDiveCenterTagRecord(
          DiveCenterTag.fromJson(_withTagAlias(data)),
        );
        return;
      case 'buddyTags':
        await _applyBuddyTagRecord(BuddyTagRow.fromJson(_withTagAlias(data)));
        return;
      case 'equipmentShares':
        await _applyEquipmentShareRecord(EquipmentShareRow.fromJson(data));
        return;
      case 'mediaEquipment':
        await _applyMediaEquipmentRecord(MediaEquipmentData.fromJson(data));
        return;
      case 'mediaOwnerLinks':
        await _applyMediaOwnerLinkRecord(MediaOwnerLink.fromJson(data));
        return;
      case 'documentOwnerLinks':
        await _applyDocumentOwnerLinkRecord(DocumentOwnerLink.fromJson(data));
        return;
      case 'tripEquipment':
        await _applyTripEquipmentRecords([data]);
        return;
      case 'tripHides':
        await _applyTripHideRecord(TripHideRow.fromJson(data));
        return;
      case 'siteHides':
        await _applySiteHideRecord(SiteHideRow.fromJson(data));
        return;
      case 'tripShares':
        await _applyTripShareRecord(TripShareRow.fromJson(data));
        return;
      case 'siteShares':
        await _applySiteShareRecord(SiteShareRow.fromJson(data));
        return;
      case 'equipmentOwnershipEvents':
        await _db
            .into(_db.equipmentOwnershipEvents)
            .insertOnConflictUpdate(EquipmentOwnershipEventRow.fromJson(data));
        return;
      case 'equipmentLocations':
        await _db
            .into(_db.equipmentLocations)
            .insertOnConflictUpdate(
              EquipmentLocationRow.fromJson(
                _withTimestampDefaults(data),
              ).toCompanion(false),
            );
        return;
      case 'equipmentLocationMoves':
        await _db
            .into(_db.equipmentLocationMoves)
            .insertOnConflictUpdate(EquipmentLocationMoveRow.fromJson(data));
        return;
      case 'diveRoles':
        await _db
            .into(_db.diveRoles)
            .insertOnConflictUpdate(
              DiveRoleRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'customCertificationAgencies':
        await _db
            .into(_db.customCertificationAgencies)
            .insertOnConflictUpdate(
              CustomCertificationAgencyRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'customCertificationLevels':
        await _db
            .into(_db.customCertificationLevels)
            .insertOnConflictUpdate(
              CustomCertificationLevelRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'tankPresets':
        await _db
            .into(_db.tankPresets)
            .insertOnConflictUpdate(
              TankPreset.fromJson(data).toCompanion(false),
            );
        return;
      case 'weightPresets':
        await _db
            .into(_db.weightPresets)
            .insertOnConflictUpdate(
              WeightPresetRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'weightPresetEntries':
        await _db
            .into(_db.weightPresetEntries)
            .insertOnConflictUpdate(WeightPresetEntryRow.fromJson(data));
        return;
      case 'equipmentSetIncludes':
      case 'equipmentSetWeightPresets':
      case 'equipmentSetCylinderConfigs':
        await _applySetBundleListRows(entityType, [data]);
        return;
      case 'diveComputers':
        await _db
            .into(_db.diveComputers)
            .insertOnConflictUpdate(
              DiveComputer.fromJson(data).toCompanion(false),
            );
        return;
      case 'diveComputerConnections':
        await _db
            .into(_db.diveComputerConnections)
            .insertOnConflictUpdate(
              DiveComputerConnectionRow.fromJson(
                _withTimestampDefaults(data),
              ).toCompanion(false),
            );
        return;
      case 'sharedLibraryMemberships':
        await _db
            .into(_db.sharedLibraryMemberships)
            .insertOnConflictUpdate(
              SharedLibraryMembershipRow.fromJson(
                _withTimestampDefaults(data),
              ).toCompanion(false),
            );
        return;
      case 'librarySiteNotes':
        await _db
            .into(_db.librarySiteNotes)
            .insertOnConflictUpdate(
              LibrarySiteNoteRow.fromJson(
                _withTimestampDefaults(data),
              ).toCompanion(false),
            );
        return;
      case 'transmitters':
        await _db
            .into(_db.transmitters)
            .insertOnConflictUpdate(
              TransmitterRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'cylinderFills':
        await _db
            .into(_db.cylinderFills)
            .insertOnConflictUpdate(
              CylinderFillRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'connectionMaps':
        await _db
            .into(_db.connectionMaps)
            .insertOnConflictUpdate(
              ConnectionMapRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'chartPresets':
        await _db
            .into(_db.chartPresets)
            .insertOnConflictUpdate(
              ChartPresetRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'savedQueries':
        await _db
            .into(_db.savedQueries)
            .insertOnConflictUpdate(
              SavedQueryRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'rules':
        await _db
            .into(_db.rules)
            .insertOnConflictUpdate(RuleRow.fromJson(data).toCompanion(false));
        return;
      case 'ruleRuns':
        await _db
            .into(_db.ruleRuns)
            .insertOnConflictUpdate(
              RuleRunRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'ruleRunChanges':
        await _db
            .into(_db.ruleRunChanges)
            .insertOnConflictUpdate(
              RuleRunChangeRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'insightObservationDismissals':
        await _db
            .into(_db.insightObservationDismissals)
            .insertOnConflictUpdate(
              InsightObservationDismissalRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'speciesCovers':
        await _db
            .into(_db.speciesCovers)
            .insertOnConflictUpdate(
              SpeciesCoverRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'speciesPractice':
        await _db
            .into(_db.speciesPractice)
            .insertOnConflictUpdate(
              SpeciesPracticeRow.fromJson(data).toCompanion(false),
            );
        return;
      case 'mediaSmartAlbums':
        await _db
            .into(_db.mediaSmartAlbums)
            .insertOnConflictUpdate(
              MediaSmartAlbum.fromJson(data).toCompanion(false),
            );
        return;
      case 'tankPressureProfiles':
        // See the 'diveProfiles' case above: stages into a TEMP table and
        // packs after the merge.
        await ensureLegacyStagingTables(_db);
        await stageLegacyTankRows(_db, [data]);
        return;
      case 'tideRecords':
        await _db
            .into(_db.tideRecords)
            .insertOnConflictUpdate(TideRecord.fromJson(data));
        return;
      case 'diveHealthRecords':
        await _db
            .into(_db.diveHealthRecords)
            .insertOnConflictUpdate(DiveHealthRecord.fromJson(data));
        return;
      case 'settings':
        // Never let an incoming payload overwrite a device-local settings key
        // (e.g. active_diver_id). Export filters these, but a peer on an older
        // build may still ship them; applying would switch this device's
        // active diver. Symmetric with _exportSettings.
        if (deviceLocalSettingsKeys.contains(data['key'])) {
          return;
        }
        await _db
            .into(_db.settings)
            .insertOnConflictUpdate(Setting.fromJson(data).toCompanion(false));
        return;
      case 'species':
        await _db
            .into(_db.species)
            .insertOnConflictUpdate(Specy.fromJson(data));
        return;
      case 'sightings':
        await _db
            .into(_db.sightings)
            .insertOnConflictUpdate(Sighting.fromJson(data));
        return;
      case 'diveProfileEvents':
        // Back-compat: payloads from pre-v68 peers lack `source`. Default to
        // 'imported' to match the v67→v68 migration's DEFAULT for existing rows.
        final diveProfileEventData = data['source'] == null
            ? {...data, 'source': 'imported'}
            : data;
        await _db
            .into(_db.diveProfileEvents)
            .insertOnConflictUpdate(
              DiveProfileEvent.fromJson(diveProfileEventData),
            );
        return;
      case 'diveSafetyReviews':
        await _db
            .into(_db.diveSafetyReviews)
            .insertOnConflictUpdate(DiveSafetyReview.fromJson(data));
        return;
      case 'diveSafetyFindings':
        await _db
            .into(_db.diveSafetyFindings)
            .insertOnConflictUpdate(DiveSafetyFinding.fromJson(data));
        return;
      case 'emergencyChambers':
        await _db
            .into(_db.emergencyChambers)
            .insertOnConflictUpdate(EmergencyChamber.fromJson(data));
        return;
      case 'incidents':
        await _db
            .into(_db.incidents)
            .insertOnConflictUpdate(Incident.fromJson(data));
        return;
      case 'manualPressureObservations':
        await _db
            .into(_db.manualPressureObservations)
            .insertOnConflictUpdate(
              ManualPressureObservationRow.fromJson(data),
            );
        return;
      case 'equipmentObservations':
        await _db
            .into(_db.equipmentObservations)
            .insertOnConflictUpdate(EquipmentObservationRow.fromJson(data));
        return;
      case 'equipmentFindings':
        await _db
            .into(_db.equipmentFindings)
            .insertOnConflictUpdate(EquipmentFindingRow.fromJson(data));
        return;
      case 'gasSwitches':
        await _db
            .into(_db.gasSwitches)
            .insertOnConflictUpdate(GasSwitche.fromJson(data));
        return;
      case 'diveCustomFields':
        await _db
            .into(_db.diveCustomFields)
            .insertOnConflictUpdate(
              DiveCustomField.fromJson(_withTimestampDefaults(data)),
            );
        return;
      case 'importedFiles':
        await _db
            .into(_db.importedFiles)
            .insertOnConflictUpdate(
              ImportedFile.fromJson(
                _withTimestampDefaults(data),
                serializer: _syncBlobSerializer,
              ),
            );
        return;
      case 'diveDataSources':
        await _db
            .into(_db.diveDataSources)
            .insertOnConflictUpdate(
              DiveDataSourcesData.fromJson(
                _withTimestampDefaults(data),
                serializer: _syncBlobSerializer,
              ),
            );
        return;
      case 'siteSpecies':
        await _db
            .into(_db.siteSpecies)
            .insertOnConflictUpdate(
              SiteSpecy.fromJson(_withTimestampDefaults(data)),
            );
        return;
      case 'mediaSpecies':
        await _db
            .into(_db.mediaSpecies)
            .insertOnConflictUpdate(
              MediaSpecy.fromJson(_withTimestampDefaults(data)),
            );
        return;
      case 'mediaPeople':
        await _db
            .into(_db.mediaPeople)
            .insertOnConflictUpdate(
              MediaPeopleData.fromJson(_withTimestampDefaults(data)),
            );
        return;
      case 'mediaDiverDismissals':
        await _db
            .into(_db.mediaDiverDismissals)
            .insertOnConflictUpdate(
              MediaDiverDismissal.fromJson(_withTimestampDefaults(data)),
            );
        return;
      case 'mediaIdentificationRuns':
        await _db
            .into(_db.mediaIdentificationRuns)
            .insertOnConflictUpdate(
              MediaIdentificationRunRow.fromJson(
                data,
                serializer: _syncBlobSerializer,
              ),
            );
        return;
      case 'mediaIdentifications':
        await _db
            .into(_db.mediaIdentifications)
            .insertOnConflictUpdate(
              MediaIdentificationRow.fromJson(
                data,
                serializer: _syncBlobSerializer,
              ),
            );
        return;
      case 'mediaIdentificationCrops':
        await _db
            .into(_db.mediaIdentificationCrops)
            .insertOnConflictUpdate(
              MediaIdentificationCropRow.fromJson(
                data,
                serializer: _syncBlobSerializer,
              ),
            );
        return;
      case 'siteFeatures':
        await _db
            .into(_db.siteFeatures)
            .insertOnConflictUpdate(
              SiteFeature.fromJson(_withTimestampDefaults(data)),
            );
        return;
      case 'csvPresets':
        await _db
            .into(_db.csvPresets)
            .insertOnConflictUpdate(
              CsvPreset.fromJson(
                _withTimestampDefaults(data),
              ).toCompanion(false),
            );
        return;
      case 'viewConfigs':
        await applyViewConfigRecord(
          _db,
          ViewConfig.fromJson(_withTimestampDefaults(data)),
          syncRepository: _syncRepository,
        );
        return;
      case 'fieldPresets':
        await _db
            .into(_db.fieldPresets)
            .insertOnConflictUpdate(
              FieldPreset.fromJson(_withTimestampDefaults(data)),
            );
        return;
      case 'diveProfileSeries':
        // Parsed inside a try for the reason the batch path documents: a
        // truncated base64 `samples` string throws FormatException and a
        // missing key throws TypeError, both before the soundness filter
        // can run. resolveConflict and the adopt/restore loop call this
        // with no per-record catch, so an unguarded parse turns one
        // malformed peer record into a failed restore. `on Object` because
        // [data] is untrusted wire data from a peer.
        final DiveProfileSeriesRow row;
        try {
          row = DiveProfileSeriesRow.fromJson(
            data,
            serializer: _syncBlobSerializer,
          );
          // Inside the same guard as the parse, matching the batch path:
          // the check only catches ProfileSeriesCodecException today, and
          // resolveConflict and the adopt/restore loop call this with no
          // per-record catch, so a decoder that ever leaked another error
          // would take down a whole restore rather than one record.
          if (!_profileSeriesBlobIsSound(row)) return;
        } on Object catch (e) {
          _log.warning('Skipping a malformed diveProfileSeries record: $e');
          return;
        }
        await _db.into(_db.diveProfileSeries).insertOnConflictUpdate(row);
        return;
      case 'tankPressureSeries':
        // See the diveProfileSeries case above: same per-record try, same
        // reason.
        final TankPressureSeriesRow row;
        try {
          row = TankPressureSeriesRow.fromJson(
            data,
            serializer: _syncBlobSerializer,
          );
          // Inside the same guard as the parse, matching the batch path:
          // the check only catches ProfileSeriesCodecException today, and
          // resolveConflict and the adopt/restore loop call this with no
          // per-record catch, so a decoder that ever leaked another error
          // would take down a whole restore rather than one record.
          if (!_tankSeriesBlobIsSound(row)) return;
        } on Object catch (e) {
          _log.warning('Skipping a malformed tankPressureSeries record: $e');
          return;
        }
        await _db.into(_db.tankPressureSeries).insertOnConflictUpdate(row);
        return;
    }
  }

  /// Compares one header scalar against the value the blob decodes to, by
  /// bit pattern rather than with `!=`.
  ///
  /// `!=` reports -0.0 as equal to 0.0, so a header that genuinely
  /// disagrees with its blob at that value would pass the very check that
  /// exists to catch a tampered one. It also reports NaN as different from
  /// itself, which would be the wrong answer for a header that matches its
  /// blob exactly; [_profileSeriesHeaderIsStorable] rejects a non-finite
  /// header before this ever has to decide, for a different reason.
  static bool _headerDoubleDiffers(double fromBlob, double fromHeader) =>
      fromBlob.compareTo(fromHeader) != 0;

  /// False when a scalar the row carries cannot be stored in its column.
  ///
  /// `max_depth`, `first_depth` and `last_depth` are NOT NULL REAL columns
  /// and SQLite stores a non-finite double as NULL, so an infinite or NaN
  /// header fails the insert. That insert is one batch for every series
  /// record in the payload and runs inside the merge transaction, so one
  /// such row would take down the whole batch rather than itself: this
  /// filter drops it here, where a skip costs one record and one log line.
  ///
  /// Non-finite depths are a real input class ([ProfileSeriesSummary.of]
  /// seeds `maxDepth` from the first sample with a `>` that never
  /// overwrites a NaN seed, and the data-quality builder filters on
  /// `depth.isFinite`), even though no peer can send one through JSON,
  /// which encodes neither NaN nor infinity.
  static bool _profileSeriesHeaderIsStorable(DiveProfileSeriesRow row) =>
      row.maxDepth.isFinite &&
      row.firstDepth.isFinite &&
      row.lastDepth.isFinite;

  /// A peer's packed samples are decoded once before they are written so a
  /// corrupt or truncated blob never reaches the readers. Returns false (and
  /// logs) when the blob does not decode or when the summary computed from
  /// the decoded samples disagrees with any scalar the row carries.
  ///
  /// The scalars are recomputed rather than only compared by count because
  /// seven SQL consumers read them directly without ever decoding the blob
  /// (deco classification, runtime fallback, quality neighbours and more):
  /// a row whose header was tampered with, or corrupted independently of
  /// the blob, would otherwise write scalars that disagree with the samples
  /// they claim to summarize.
  bool _profileSeriesBlobIsSound(DiveProfileSeriesRow row) {
    if (!_profileSeriesHeaderIsStorable(row)) {
      _log.warning(
        'Skipping diveProfileSeries ${row.id}: a non-finite depth scalar '
        'cannot be stored in a NOT NULL REAL column',
      );
      return false;
    }
    try {
      final decoded = const ProfileSeriesCodec().decode(row.samples);
      final summary = ProfileSeriesSummary.of(decoded);
      if (summary.sampleCount != row.sampleCount ||
          summary.startTimestamp != row.startTimestamp ||
          summary.endTimestamp != row.endTimestamp ||
          _headerDoubleDiffers(summary.maxDepth, row.maxDepth) ||
          _headerDoubleDiffers(summary.firstDepth, row.firstDepth) ||
          _headerDoubleDiffers(summary.lastDepth, row.lastDepth) ||
          summary.hasDecoType != row.hasDecoType ||
          summary.hasDecoStop != row.hasDecoStop ||
          summary.hasPositiveCeiling != row.hasPositiveCeiling) {
        _log.warning(
          'Skipping diveProfileSeries ${row.id}: the header scalars do not '
          'match the summary the blob decodes to',
        );
        return false;
      }
      return true;
    } on UnknownSeriesVersionException catch (e) {
      // Forward compatibility, not corruption: a codec version above
      // everything this build knows is a series a NEWER peer wrote, and the
      // rules for raising the compatibility floor do not classify adding a
      // codec version as breaking, so no floor holds that peer back. The
      // samples are fine and this device will read them once it updates;
      // discarding the row at the door would lose them for good, because
      // nothing re-requests a record the sender believes it delivered. The
      // row is stored with the scalars the peer computed (this build cannot
      // recompute them without the field table), and every local reader
      // skips a blob it cannot decode.
      if (e.isForwardVersion) {
        _log.info(
          'Storing diveProfileSeries ${row.id} written by a newer codec '
          '(version ${e.blobVersion}); it reads once this device updates',
        );
        return true;
      }
      _log.warning('Skipping diveProfileSeries ${row.id}: $e');
      return false;
    } on ProfileSeriesCodecException catch (e) {
      _log.warning('Skipping diveProfileSeries ${row.id}: $e');
      return false;
    }
  }

  /// The tank twin of [_profileSeriesBlobIsSound].
  ///
  /// [TankPressureSeriesSummary] carries only counts and timestamps, so every
  /// scalar compared here is an int; a double scalar added later belongs in
  /// [_headerDoubleDiffers] rather than behind a plain `!=`.
  bool _tankSeriesBlobIsSound(TankPressureSeriesRow row) {
    try {
      final decoded = const TankPressureSeriesCodec().decode(row.samples);
      final summary = TankPressureSeriesSummary.of(decoded);
      if (summary.sampleCount != row.sampleCount ||
          summary.startTimestamp != row.startTimestamp ||
          summary.endTimestamp != row.endTimestamp) {
        _log.warning(
          'Skipping tankPressureSeries ${row.id}: the header scalars do not '
          'match the summary the blob decodes to',
        );
        return false;
      }
      return true;
    } on UnknownSeriesVersionException catch (e) {
      // See _profileSeriesBlobIsSound: a newer codec version is stored, not
      // discarded.
      if (e.isForwardVersion) {
        _log.info(
          'Storing tankPressureSeries ${row.id} written by a newer codec '
          '(version ${e.blobVersion}); it reads once this device updates',
        );
        return true;
      }
      _log.warning('Skipping tankPressureSeries ${row.id}: $e');
      return false;
    } on ProfileSeriesCodecException catch (e) {
      _log.warning('Skipping tankPressureSeries ${row.id}: $e');
      return false;
    }
  }

  /// Batched [upsertRecord]: writes all [records] for [entityType] in one Drift
  /// `batch()` (reused prepared statements), in list order, with identical
  /// conflict semantics. Mirrors [upsertRecord]'s per-entity logic per record --
  /// the same `<Type>.fromJson`, the same per-record transforms, and the same
  /// `settings` device-local-key filter.
  Future<void> upsertRecords(
    String entityType,
    List<Map<String, dynamic>> records,
  ) async {
    if (records.isEmpty) return;
    await _settlingLinks(
      entityType,
      records,
      () => _upsertRecordsApply(entityType, records),
    );
    _tickDivesForChild(entityType);
  }

  /// The write behind [upsertRecords].
  Future<void> _upsertRecordsApply(
    String entityType,
    List<Map<String, dynamic>> records,
  ) async {
    await _ensureLegacyDefaultChecklists(entityType, records);
    records = await _withLocalForOmitted(
      entityType,
      await _withDeviceLocalFromHere(entityType, [
        for (final record in records)
          _withoutUnsetNulls(
            entityType,
            withCurrentWireKeys(
              entityType,
              withoutDeviceLocalColumns(entityType, record),
            ),
          ),
      ]),
    );
    records = [
      for (final record in records)
        _withSchemaDefaults(
          entityType,
          withDerivedFlagSwitches(
            entityType,
            _withDerivedDistanceUnit(
              entityType,
              withDiveRatingInScale(entityType, record),
            ),
          ),
        ),
    ];
    switch (entityType) {
      case 'divers':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.divers,
            records
                .map(
                  (r) => Diver.fromJson(
                    r,
                    serializer: _syncBlobSerializer,
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'diverSettings':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diverSettings,
            records
                .map(
                  (r) => DiverSetting.fromJson(
                    _applyDiverSettingDefaults(r),
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'dives':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.dives,
            records.map((r) => Dive.fromJson(r).toCompanion(false)).toList(),
          ),
        );
        return;
      case 'diveProfiles':
        // See upsertRecord's 'diveProfiles' case: stages into a TEMP table
        // and packs after the merge.
        await ensureLegacyStagingTables(_db);
        await stageLegacyProfileRows(_db, records);
        return;
      case 'diveTanks':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveTanks,
            records.map((r) => DiveTank.fromJson(r)).toList(),
          ),
        );
        return;
      case 'diveEquipment':
        await _upsertGearJunction(entityType, records);
        return;
      case 'diveWeights':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveWeights,
            records.map((r) => DiveWeight.fromJson(r)).toList(),
          ),
        );
        return;
      case 'diveSites':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveSites,
            records
                .map((r) => DiveSite.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'equipment':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.equipment,
            records
                .map((r) => EquipmentData.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'equipmentSets':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.equipmentSets,
            records
                .map((r) => EquipmentSet.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'equipmentSetGeofences':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.equipmentSetGeofences,
            records
                .map((r) => EquipmentSetGeofence.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'cylinderConfigs':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.cylinderConfigs,
            records
                .map((r) => CylinderConfig.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'cylinderConfigItems':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.cylinderConfigItems,
            records
                .map((r) => CylinderConfigItem.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'qualityFindings':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.qualityFindings,
            records
                .map((r) => QualityFindingRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'equipmentAttributes':
        await applySettlingRows(
          _db,
          _syncRepository,
          entityType,
          records,
          table: _db.equipmentAttributes,
          write: (rows) => _db.batch(
            (b) => b.insertAllOnConflictUpdate(_db.equipmentAttributes, [
              for (final row in rows)
                EquipmentAttributeRow.fromJson(row).toCompanion(false),
            ]),
          ),
        );
        return;
      case 'equipmentComponents':
        await applySettlingRows(
          _db,
          _syncRepository,
          entityType,
          records,
          table: _db.equipmentComponents,
          write: (rows) => _db.batch(
            (b) => b.insertAllOnConflictUpdate(_db.equipmentComponents, [
              for (final row in rows)
                EquipmentComponentRow.fromJson(row).toCompanion(false),
            ]),
          ),
        );
        return;
      case 'cylinderPairings':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.cylinderPairings,
            records
                .map((r) => CylinderPairingRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'equipmentSetItems':
        await _upsertGearJunction(entityType, records);
        return;
      case 'media':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.media,
            records
                .map(
                  (r) => MediaData.fromJson(r, serializer: _syncBlobSerializer),
                )
                .toList(),
          ),
        );
        return;
      case 'buddies':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.buddies,
            records
                .map(
                  (r) => Buddy.fromJson(
                    r,
                    serializer: _syncBlobSerializer,
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'mediaStores':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.mediaStores,
            records
                .map((r) => MediaStore.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'mediaEnrichment':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.mediaEnrichment,
            records
                .map((r) => MediaEnrichmentData.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'connectedAccounts':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.connectedAccounts,
            records
                .map((r) => ConnectedAccount.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'mediaSubscriptions':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.mediaSubscriptions,
            records
                .map((r) => MediaSubscription.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'diveBuddies':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveBuddies,
            records.map((r) => DiveBuddy.fromJson(r)).toList(),
          ),
        );
        return;
      case 'courseInstructors':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.courseInstructors,
            records
                .map((r) => CourseInstructorRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'certifications':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.certifications,
            records
                .map(
                  (r) => Certification.fromJson(
                    r,
                    serializer: _syncBlobSerializer,
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'documents':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.documents,
            records
                .map((r) => DocumentRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'documentPages':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.documentPages,
            records
                .map(
                  (r) => DocumentPageRow.fromJson(
                    r,
                    serializer: _syncBlobSerializer,
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'courses':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.courses,
            records.map((r) => Course.fromJson(r).toCompanion(false)).toList(),
          ),
        );
        return;
      case 'courseRequirements':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.courseRequirements,
            records
                .map((r) => CourseRequirementRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'courseRequirementDives':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.courseRequirementDives,
            records.map(CourseRequirementDiveRow.fromJson).toList(),
          ),
        );
        return;
      case 'serviceRecords':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.serviceRecords,
            records
                .map((r) => ServiceRecord.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'serviceKinds':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.serviceKinds,
            records
                .map((r) => ServiceKindRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'serviceSchedules':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.serviceSchedules,
            records
                .map((r) => ServiceScheduleRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'certificationCurrencyRules':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.certificationCurrencyRules,
            records
                .map((r) => CurrencyRuleRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'certificationCurrencyPrefs':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.certificationCurrencyPrefs,
            records
                .map((r) => CurrencyPrefRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'certificationCurrencyEvents':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.certificationCurrencyEvents,
            records
                .map((r) => CurrencyEventRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'diveCenters':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveCenters,
            records
                .map(
                  (r) => DiveCenter.fromJson(
                    r,
                    serializer: _syncBlobSerializer,
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'diveCenterGearNotes':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveCenterGearNotes,
            records.map((r) => DiveCenterGearNoteRow.fromJson(r)).toList(),
          ),
        );
        return;
      case 'diveCenterPrices':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveCenterPrices,
            records.map((r) => DiveCenterPriceRow.fromJson(r)).toList(),
          ),
        );
        return;
      case 'buddyGroups':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.buddyGroups,
            records.map((r) => BuddyGroupRow.fromJson(r)).toList(),
          ),
        );
        return;
      case 'buddyGroupMembers':
        // Row by row: see [_applyBuddyGroupMemberRecord].
        for (final r in records) {
          await _applyBuddyGroupMemberRecord(BuddyGroupMemberRow.fromJson(r));
        }
        return;
      case 'trips':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.trips,
            records.map((r) => Trip.fromJson(r).toCompanion(false)).toList(),
          ),
        );
        return;
      case 'liveaboardDetails':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.liveaboardDetailRecords,
            records
                .map(
                  (r) => LiveaboardDetailRecord.fromJson(r).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'itineraryDays':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.tripItineraryDays,
            records
                .map((r) => TripItineraryDay.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'tripDayWeather':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.tripDayWeather,
            records
                .map((r) => TripDayWeatherData.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'tripSiteWishes':
        await _applyTripSiteWishRows(records);
        return;
      case 'tripCourses':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.tripCourses,
            records
                .map((r) => TripCourseRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'siteTypeDiveTypes':
        await _applySiteTypeDiveTypeRows(records);
        return;
      case 'tripCosts':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.tripCosts,
            records
                .map((r) => TripCostRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'tripCostDives':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.tripCostDives,
            records.map(TripCostDiveRow.fromJson).toList(),
          ),
        );
        return;
      case 'tripCylinders':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.tripCylinders,
            records
                .map((r) => TripCylinderRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'tripCylinderEvents':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.tripCylinderEvents,
            records
                .map((r) => TripCylinderEventRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'checklistTemplates':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.checklistTemplates,
            records
                .map((r) => ChecklistTemplate.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'checklistTemplateSections':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.checklistTemplateSections,
            records
                .map(
                  (r) => ChecklistTemplateSectionRow.fromJson(
                    r,
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'checklistTemplateItems':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.checklistTemplateItems,
            records
                .map(
                  (r) => ChecklistTemplateItem.fromJson(r).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'tripChecklists':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.tripChecklists,
            records
                .map((r) => TripChecklistRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'tripChecklistSections':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.tripChecklistSections,
            records
                .map(
                  (r) => TripChecklistSectionRow.fromJson(r).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'tripChecklistItems':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.tripChecklistItems,
            records
                .map((r) => TripChecklistItem.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'preDiveChecklistTemplates':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.preDiveChecklistTemplates,
            records
                .map(
                  (r) =>
                      PreDiveChecklistTemplate.fromJson(r).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'preDiveChecklistTemplateSections':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.preDiveChecklistTemplateSections,
            records
                .map(
                  (r) => PreDiveChecklistTemplateSectionRow.fromJson(
                    r,
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'preDiveChecklistTemplateItems':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.preDiveChecklistTemplateItems,
            records
                .map(
                  (r) => PreDiveChecklistTemplateItem.fromJson(
                    r,
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'preDiveSessions':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.preDiveSessions,
            records
                .map((r) => PreDiveSession.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'preDiveSessionSections':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.preDiveSessionSections,
            records
                .map(
                  (r) =>
                      PreDiveSessionSectionRow.fromJson(r).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'preDiveSessionItems':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.preDiveSessionItems,
            records
                .map((r) => PreDiveSessionItem.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'gpsTracks':
        final tracks = records
            .map(
              (r) => GpsTrackRow.fromJson(r, serializer: _syncBlobSerializer),
            )
            .toList();
        final geometryChanged = await _gpsTracksWithNewGeometry(tracks);
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(_db.gpsTracks, [
            for (final track in tracks) _gpsTrackUpsert(track),
          ]),
        );
        await _evictGeometryOf(geometryChanged);
        return;
      case 'navTracks':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.navTracks,
            records
                .map(
                  (r) =>
                      NavTrackRow.fromJson(r, serializer: _syncBlobSerializer),
                )
                .toList(),
          ),
        );
        return;
      case 'divePlans':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.divePlans,
            records
                .map((r) => DivePlan.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'divePlanSeries':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.divePlanSeries,
            records
                .map((r) => DivePlanSeriesRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'diveScenarios':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveScenarios,
            records
                .map((r) => DiveScenario.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'divePlanTanks':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.divePlanTanks,
            records
                .map((r) => DivePlanTank.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'divePlanSegments':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.divePlanSegments,
            records
                .map((r) => DivePlanSegment.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'divePlanMissions':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.divePlanMissions,
            records
                .map((r) => DivePlanMission.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'divePlanMissionLegs':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.divePlanMissionLegs,
            records
                .map((r) => DivePlanMissionLeg.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'divePlanMissionMembers':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.divePlanMissionMembers,
            records
                .map(
                  (r) => DivePlanMissionMember.fromJson(r).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'divePlanEquipment':
        await _upsertGearJunction(entityType, records);
        return;
      case 'diverWeightEntries':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diverWeightEntries,
            records
                .map((r) => DiverWeightEntryRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      // Tags reconcile one at a time: each row may fold a local tag of the
      // same name into itself (or be folded into one), which a single batched
      // insert cannot express. Tag vocabularies are tens of rows, not the
      // per-sample volumes the batch path exists for.
      case 'tags':
        for (final record in records) {
          await _applyTagRecord(Tag.fromJson(record));
        }
        return;
      case 'diveTags':
        final diveTagsOffScope = await _tagsOutsideScope(diveTagScopeTable);
        final diveTagRows = _lowestIdPerPair(
          records
              .map((record) => DiveTag.fromJson(_withTagAlias(record)))
              .where((row) => !diveTagsOffScope.contains(row.tagId))
              .toList(),
          (row) => (parent: row.diveId, child: row.tagId, id: row.id),
        );
        await _reconcileJunctionIds(
          diveTagScopeTable.junctionTable,
          parentColumn: diveTagScopeTable.parentColumn,
          childColumn: 'tag_id',
          pairs: [
            for (final row in diveTagRows)
              (parent: row.diveId, child: row.tagId, id: row.id),
          ],
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.diveTags,
            diveTagRows,
            onConflict: DoNothing<$DiveTagsTable, DiveTag>(target: const []),
          ),
        );
        return;
      case 'diveDiveTypes':
        // DoNothing, not insertAllOnConflictUpdate: see
        // [_applyDiveDiveTypeRecord].
        final diveTypeRows = _lowestIdPerPair(
          records.map((r) => DiveDiveType.fromJson(r)).toList(),
          (row) => (parent: row.diveId, child: row.diveTypeId, id: row.id),
        );
        await _reconcileJunctionIds(
          'dive_dive_types',
          parentColumn: 'dive_id',
          childColumn: 'dive_type_id',
          pairs: [
            for (final row in diveTypeRows)
              (parent: row.diveId, child: row.diveTypeId, id: row.id),
          ],
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.diveDiveTypes,
            diveTypeRows,
            onConflict: DoNothing<$DiveDiveTypesTable, DiveDiveType>(
              target: const [],
            ),
          ),
        );
        await _applyDiveTypeOrder(diveTypeRows);
        return;
      case 'diveCourses':
        // See the single-row apply in [upsertRecord].
        await _db.batch(
          (b) => b.insertAll(
            _db.diveCourses,
            records.map(DiveCourseRow.fromJson).toList(),
            onConflict: DoNothing<$DiveCoursesTable, DiveCourseRow>(
              target: const [],
            ),
          ),
        );
        return;
      case 'diveTypes':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveTypes,
            records
                .map((r) => DiveType.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'siteTypes':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.siteTypes,
            records
                .map((r) => SiteType.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'siteSiteTypes':
        // DoNothing: see [_applySiteSiteTypeRecord].
        final siteTypeRows = _lowestIdPerPair(
          records.map((r) => SiteSiteType.fromJson(r)).toList(),
          (row) => (parent: row.siteId, child: row.siteTypeId, id: row.id),
        );
        await _reconcileJunctionIds(
          'site_site_types',
          parentColumn: 'site_id',
          childColumn: 'site_type_id',
          pairs: [
            for (final row in siteTypeRows)
              (parent: row.siteId, child: row.siteTypeId, id: row.id),
          ],
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.siteSiteTypes,
            siteTypeRows,
            onConflict: DoNothing<$SiteSiteTypesTable, SiteSiteType>(
              target: const [],
            ),
          ),
        );
        return;
      case 'diveDiverRoles':
        // DoNothing: see [_applyDiveDiverRoleRecord].
        final diverRoleRows = _lowestIdPerPair(
          records.map((r) => DiveDiverRole.fromJson(r)).toList(),
          (row) => (parent: row.diveId, child: row.roleId, id: row.id),
        );
        await _reconcileJunctionIds(
          'dive_diver_roles',
          parentColumn: 'dive_id',
          childColumn: 'role_id',
          pairs: [
            for (final row in diverRoleRows)
              (parent: row.diveId, child: row.roleId, id: row.id),
          ],
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.diveDiverRoles,
            diverRoleRows,
            onConflict: DoNothing<$DiveDiverRolesTable, DiveDiverRole>(
              target: const [],
            ),
          ),
        );
        return;
      case 'diveBuddyRoles':
        // The pair key folds (dive, buddy) into one string; it only keys
        // the in-memory dedupe, never SQL.
        final buddyRoleRows = _lowestIdPerPair(
          records.map((r) => DiveBuddyRole.fromJson(r)).toList(),
          (row) => (
            parent: '${row.diveId}|${row.buddyId}',
            child: row.roleId,
            id: row.id,
          ),
        );
        await _reconcileBuddyRoleIds(buddyRoleRows);
        await _db.batch(
          (b) => b.insertAll(
            _db.diveBuddyRoles,
            buddyRoleRows,
            onConflict: DoNothing<$DiveBuddyRolesTable, DiveBuddyRole>(
              target: const [],
            ),
          ),
        );
        return;
      case 'siteTags':
        final siteTagsOffScope = await _tagsOutsideScope(siteTagScopeTable);
        final siteTagRows = _lowestIdPerPair(
          records
              .map((record) => SiteTag.fromJson(_withTagAlias(record)))
              .where((row) => !siteTagsOffScope.contains(row.tagId))
              .toList(),
          (row) => (parent: row.siteId, child: row.tagId, id: row.id),
        );
        await _reconcileJunctionIds(
          siteTagScopeTable.junctionTable,
          parentColumn: siteTagScopeTable.parentColumn,
          childColumn: 'tag_id',
          pairs: [
            for (final row in siteTagRows)
              (parent: row.siteId, child: row.tagId, id: row.id),
          ],
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.siteTags,
            siteTagRows,
            onConflict: DoNothing<$SiteTagsTable, SiteTag>(target: const []),
          ),
        );
        return;
      case 'equipmentTags':
        final equipmentTagsRows = await _reconcileScopedTagLinks(
          equipmentTagScopeTable,
          records.map((r) => EquipmentTag.fromJson(_withTagAlias(r))).toList(),
          (row) => (parent: row.equipmentId, child: row.tagId, id: row.id),
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.equipmentTags,
            equipmentTagsRows,
            onConflict: DoNothing<$EquipmentTagsTable, EquipmentTag>(
              target: const [],
            ),
          ),
        );
        return;
      case 'mediaTags':
        final mediaTagsRows = await _reconcileScopedTagLinks(
          mediaTagScopeTable,
          records.map((r) => MediaTag.fromJson(_withTagAlias(r))).toList(),
          (row) => (parent: row.mediaId, child: row.tagId, id: row.id),
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.mediaTags,
            mediaTagsRows,
            onConflict: DoNothing<$MediaTagsTable, MediaTag>(target: const []),
          ),
        );
        return;
      case 'documentTags':
        final documentTagsRows = await _reconcileScopedTagLinks(
          documentTagScopeTable,
          records.map((r) => DocumentTag.fromJson(_withTagAlias(r))).toList(),
          (row) => (parent: row.documentId, child: row.tagId, id: row.id),
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.documentTags,
            documentTagsRows,
            onConflict: DoNothing<$DocumentTagsTable, DocumentTag>(
              target: const [],
            ),
          ),
        );
        return;
      case 'diveCenterTags':
        final diveCenterTagsRows = await _reconcileScopedTagLinks(
          diveCenterTagScopeTable,
          records.map((r) => DiveCenterTag.fromJson(_withTagAlias(r))).toList(),
          (row) => (parent: row.diveCenterId, child: row.tagId, id: row.id),
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.diveCenterTags,
            diveCenterTagsRows,
            onConflict: DoNothing<$DiveCenterTagsTable, DiveCenterTag>(
              target: const [],
            ),
          ),
        );
        return;
      case 'buddyTags':
        final buddyTagsRows = await _reconcileScopedTagLinks(
          buddyTagScopeTable,
          records.map((r) => BuddyTagRow.fromJson(_withTagAlias(r))).toList(),
          (row) => (parent: row.buddyId, child: row.tagId, id: row.id),
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.buddyTags,
            buddyTagsRows,
            onConflict: DoNothing<$BuddyTagsTable, BuddyTagRow>(
              target: const [],
            ),
          ),
        );
        return;
      case 'equipmentShares':
        // DoNothing: see [_applyEquipmentShareRecord].
        final shareRows = _lowestIdPerPair(
          records.map((r) => EquipmentShareRow.fromJson(r)).toList(),
          (row) => (parent: row.equipmentId, child: row.diverId, id: row.id),
        );
        await _reconcileJunctionIds(
          'equipment_shares',
          parentColumn: 'equipment_id',
          childColumn: 'diver_id',
          pairs: [
            for (final row in shareRows)
              (parent: row.equipmentId, child: row.diverId, id: row.id),
          ],
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.equipmentShares,
            shareRows,
            onConflict: DoNothing<$EquipmentSharesTable, EquipmentShareRow>(
              target: const [],
            ),
          ),
        );
        return;
      case 'mediaEquipment':
        // DoNothing: see [_applyMediaEquipmentRecord].
        final gearRows = _lowestIdPerPair(
          records.map((r) => MediaEquipmentData.fromJson(r)).toList(),
          (row) => (parent: row.mediaId, child: row.equipmentId, id: row.id),
        );
        await _reconcileJunctionIds(
          'media_equipment',
          parentColumn: 'media_id',
          childColumn: 'equipment_id',
          pairs: [
            for (final row in gearRows)
              (parent: row.mediaId, child: row.equipmentId, id: row.id),
          ],
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.mediaEquipment,
            gearRows,
            onConflict: DoNothing<$MediaEquipmentTable, MediaEquipmentData>(
              target: const [],
            ),
          ),
        );
        return;
      case 'mediaOwnerLinks':
        // DoNothing: see [_applyMediaOwnerLinkRecord].
        await _db.batch(
          (b) => b.insertAll(
            _db.mediaOwnerLinks,
            records.map((r) => MediaOwnerLink.fromJson(r)).toList(),
            onConflict: DoNothing<$MediaOwnerLinksTable, MediaOwnerLink>(
              target: const [],
            ),
          ),
        );
        return;
      case 'documentOwnerLinks':
        await _db.batch(
          (b) => b.insertAll(
            _db.documentOwnerLinks,
            records.map((r) => DocumentOwnerLink.fromJson(r)).toList(),
            onConflict: DoNothing<$DocumentOwnerLinksTable, DocumentOwnerLink>(
              target: const [],
            ),
          ),
        );
        return;
      case 'tripEquipment':
        await _applyTripEquipmentRecords(records);
        return;
      case 'tripHides':
        // DoNothing: see [_applyTripHideRecord].
        final tripHideRows = _lowestIdPerPair(
          records.map((r) => TripHideRow.fromJson(r)).toList(),
          (row) => (parent: row.tripId, child: row.diverId, id: row.id),
        );
        await _reconcileJunctionIds(
          'trip_hides',
          parentColumn: 'trip_id',
          childColumn: 'diver_id',
          pairs: [
            for (final row in tripHideRows)
              (parent: row.tripId, child: row.diverId, id: row.id),
          ],
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.tripHides,
            tripHideRows,
            onConflict: DoNothing<$TripHidesTable, TripHideRow>(
              target: const [],
            ),
          ),
        );
        return;
      case 'siteHides':
        // DoNothing: see [_applySiteHideRecord].
        final siteHideRows = _lowestIdPerPair(
          records.map((r) => SiteHideRow.fromJson(r)).toList(),
          (row) => (parent: row.siteId, child: row.diverId, id: row.id),
        );
        await _reconcileJunctionIds(
          'site_hides',
          parentColumn: 'site_id',
          childColumn: 'diver_id',
          pairs: [
            for (final row in siteHideRows)
              (parent: row.siteId, child: row.diverId, id: row.id),
          ],
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.siteHides,
            siteHideRows,
            onConflict: DoNothing<$SiteHidesTable, SiteHideRow>(
              target: const [],
            ),
          ),
        );
        return;
      case 'tripShares':
        // DoNothing: see [_applyTripShareRecord].
        final tripShareRows = _lowestIdPerPair(
          records.map((r) => TripShareRow.fromJson(r)).toList(),
          (row) => (parent: row.tripId, child: row.diverId, id: row.id),
        );
        await _reconcileJunctionIds(
          'trip_shares',
          parentColumn: 'trip_id',
          childColumn: 'diver_id',
          pairs: [
            for (final row in tripShareRows)
              (parent: row.tripId, child: row.diverId, id: row.id),
          ],
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.tripShares,
            tripShareRows,
            onConflict: DoNothing<$TripSharesTable, TripShareRow>(
              target: const [],
            ),
          ),
        );
        return;
      case 'siteShares':
        // DoNothing: see [_applySiteShareRecord].
        final siteShareRows = _lowestIdPerPair(
          records.map((r) => SiteShareRow.fromJson(r)).toList(),
          (row) => (parent: row.siteId, child: row.diverId, id: row.id),
        );
        await _reconcileJunctionIds(
          'site_shares',
          parentColumn: 'site_id',
          childColumn: 'diver_id',
          pairs: [
            for (final row in siteShareRows)
              (parent: row.siteId, child: row.diverId, id: row.id),
          ],
        );
        await _db.batch(
          (b) => b.insertAll(
            _db.siteShares,
            siteShareRows,
            onConflict: DoNothing<$SiteSharesTable, SiteShareRow>(
              target: const [],
            ),
          ),
        );
        return;
      case 'equipmentOwnershipEvents':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.equipmentOwnershipEvents,
            records.map((r) => EquipmentOwnershipEventRow.fromJson(r)).toList(),
          ),
        );
        return;
      case 'equipmentLocations':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.equipmentLocations,
            records
                .map(
                  (r) => EquipmentLocationRow.fromJson(
                    _withTimestampDefaults(r),
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'equipmentLocationMoves':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.equipmentLocationMoves,
            records.map((r) => EquipmentLocationMoveRow.fromJson(r)).toList(),
          ),
        );
        return;
      case 'diveRoles':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveRoles,
            records
                .map((r) => DiveRoleRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'customCertificationAgencies':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.customCertificationAgencies,
            records
                .map(
                  (r) => CustomCertificationAgencyRow.fromJson(
                    r,
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'customCertificationLevels':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.customCertificationLevels,
            records
                .map(
                  (r) => CustomCertificationLevelRow.fromJson(
                    r,
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'tankPresets':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.tankPresets,
            records
                .map((r) => TankPreset.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'weightPresets':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.weightPresets,
            records
                .map((r) => WeightPresetRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'weightPresetEntries':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.weightPresetEntries,
            records.map((r) => WeightPresetEntryRow.fromJson(r)).toList(),
          ),
        );
        return;
      case 'equipmentSetIncludes':
      case 'equipmentSetWeightPresets':
      case 'equipmentSetCylinderConfigs':
        await _applySetBundleListRows(entityType, records);
        return;
      case 'diveComputers':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveComputers,
            records
                .map((r) => DiveComputer.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'diveComputerConnections':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveComputerConnections,
            records
                .map(
                  (r) => DiveComputerConnectionRow.fromJson(
                    _withTimestampDefaults(r),
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'sharedLibraryMemberships':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.sharedLibraryMemberships,
            records
                .map(
                  (r) => SharedLibraryMembershipRow.fromJson(
                    _withTimestampDefaults(r),
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'librarySiteNotes':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.librarySiteNotes,
            records
                .map(
                  (r) => LibrarySiteNoteRow.fromJson(
                    _withTimestampDefaults(r),
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'transmitters':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.transmitters,
            records
                .map((r) => TransmitterRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'cylinderFills':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.cylinderFills,
            records
                .map((r) => CylinderFillRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'connectionMaps':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.connectionMaps,
            records
                .map((r) => ConnectionMapRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'chartPresets':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.chartPresets,
            records
                .map((r) => ChartPresetRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'savedQueries':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.savedQueries,
            records
                .map((r) => SavedQueryRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'rules':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.rules,
            records.map((r) => RuleRow.fromJson(r).toCompanion(false)).toList(),
          ),
        );
        return;
      case 'ruleRuns':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.ruleRuns,
            records
                .map((r) => RuleRunRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'ruleRunChanges':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.ruleRunChanges,
            records
                .map((r) => RuleRunChangeRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'insightObservationDismissals':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.insightObservationDismissals,
            records
                .map(
                  (r) => InsightObservationDismissalRow.fromJson(
                    r,
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'speciesCovers':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.speciesCovers,
            records
                .map((r) => SpeciesCoverRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'speciesPractice':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.speciesPractice,
            records
                .map((r) => SpeciesPracticeRow.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'mediaSmartAlbums':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.mediaSmartAlbums,
            records
                .map((r) => MediaSmartAlbum.fromJson(r).toCompanion(false))
                .toList(),
          ),
        );
        return;
      case 'tankPressureProfiles':
        // See upsertRecord's 'tankPressureProfiles' case: stages into a TEMP
        // table and packs after the merge.
        await ensureLegacyStagingTables(_db);
        await stageLegacyTankRows(_db, records);
        return;
      case 'tideRecords':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.tideRecords,
            records.map((r) => TideRecord.fromJson(r)).toList(),
          ),
        );
        return;
      case 'diveHealthRecords':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveHealthRecords,
            records.map((r) => DiveHealthRecord.fromJson(r)).toList(),
          ),
        );
        return;
      case 'settings':
        // Mirror upsertRecord: never overwrite a device-local settings key.
        final settingsRows = records
            .where((r) => !deviceLocalSettingsKeys.contains(r['key']))
            .map((r) => Setting.fromJson(r).toCompanion(false))
            .toList();
        if (settingsRows.isEmpty) return;
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(_db.settings, settingsRows),
        );
        return;
      case 'species':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.species,
            records.map((r) => Specy.fromJson(r)).toList(),
          ),
        );
        return;
      case 'sightings':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.sightings,
            records.map((r) => Sighting.fromJson(r)).toList(),
          ),
        );
        return;
      case 'diveProfileEvents':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveProfileEvents,
            records
                .map(
                  (r) => DiveProfileEvent.fromJson(
                    r['source'] == null ? {...r, 'source': 'imported'} : r,
                  ),
                )
                .toList(),
          ),
        );
        return;
      case 'diveSafetyReviews':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveSafetyReviews,
            records.map((r) => DiveSafetyReview.fromJson(r)).toList(),
          ),
        );
        return;
      case 'diveSafetyFindings':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveSafetyFindings,
            records.map((r) => DiveSafetyFinding.fromJson(r)).toList(),
          ),
        );
        return;
      case 'emergencyChambers':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.emergencyChambers,
            records.map((r) => EmergencyChamber.fromJson(r)).toList(),
          ),
        );
        return;
      case 'incidents':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.incidents,
            records.map((r) => Incident.fromJson(r)).toList(),
          ),
        );
        return;
      case 'manualPressureObservations':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.manualPressureObservations,
            records
                .map((r) => ManualPressureObservationRow.fromJson(r))
                .toList(),
          ),
        );
        return;
      case 'equipmentObservations':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.equipmentObservations,
            records.map((r) => EquipmentObservationRow.fromJson(r)).toList(),
          ),
        );
        return;
      case 'equipmentFindings':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.equipmentFindings,
            records.map((r) => EquipmentFindingRow.fromJson(r)).toList(),
          ),
        );
        return;
      case 'gasSwitches':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.gasSwitches,
            records.map((r) => GasSwitche.fromJson(r)).toList(),
          ),
        );
        return;
      case 'diveCustomFields':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveCustomFields,
            records
                .map((r) => DiveCustomField.fromJson(_withTimestampDefaults(r)))
                .toList(),
          ),
        );
        return;
      case 'importedFiles':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.importedFiles,
            records
                .map(
                  (r) => ImportedFile.fromJson(
                    _withTimestampDefaults(r),
                    serializer: _syncBlobSerializer,
                  ),
                )
                .toList(),
          ),
        );
        return;
      case 'diveDataSources':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.diveDataSources,
            records
                .map(
                  (r) => DiveDataSourcesData.fromJson(
                    _withTimestampDefaults(r),
                    serializer: _syncBlobSerializer,
                  ),
                )
                .toList(),
          ),
        );
        return;
      case 'siteSpecies':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.siteSpecies,
            records
                .map((r) => SiteSpecy.fromJson(_withTimestampDefaults(r)))
                .toList(),
          ),
        );
        return;
      case 'mediaSpecies':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.mediaSpecies,
            records
                .map((r) => MediaSpecy.fromJson(_withTimestampDefaults(r)))
                .toList(),
          ),
        );
        return;
      case 'mediaPeople':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.mediaPeople,
            records
                .map((r) => MediaPeopleData.fromJson(_withTimestampDefaults(r)))
                .toList(),
          ),
        );
        return;
      case 'mediaDiverDismissals':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(_db.mediaDiverDismissals, [
            for (final r in records)
              MediaDiverDismissal.fromJson(_withTimestampDefaults(r)),
          ]),
        );
        return;
      case 'mediaIdentificationRuns':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(_db.mediaIdentificationRuns, [
            for (final r in records)
              MediaIdentificationRunRow.fromJson(
                r,
                serializer: _syncBlobSerializer,
              ),
          ]),
        );
        return;
      case 'mediaIdentifications':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(_db.mediaIdentifications, [
            for (final r in records)
              MediaIdentificationRow.fromJson(
                r,
                serializer: _syncBlobSerializer,
              ),
          ]),
        );
        return;
      case 'mediaIdentificationCrops':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(_db.mediaIdentificationCrops, [
            for (final r in records)
              MediaIdentificationCropRow.fromJson(
                r,
                serializer: _syncBlobSerializer,
              ),
          ]),
        );
        return;
      case 'siteFeatures':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.siteFeatures,
            records
                .map((r) => SiteFeature.fromJson(_withTimestampDefaults(r)))
                .toList(),
          ),
        );
        return;
      case 'csvPresets':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.csvPresets,
            records
                .map(
                  (r) => CsvPreset.fromJson(
                    _withTimestampDefaults(r),
                  ).toCompanion(false),
                )
                .toList(),
          ),
        );
        return;
      case 'viewConfigs':
        // One at a time rather than one batch: a peer's row may need merging
        // with a rival this device holds for the same view (issue #3343).
        // A diver has a handful of these rows, so the batch saved nothing.
        for (final r in records) {
          await applyViewConfigRecord(
            _db,
            ViewConfig.fromJson(_withTimestampDefaults(r)),
            syncRepository: _syncRepository,
          );
        }
        return;
      case 'fieldPresets':
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(
            _db.fieldPresets,
            records
                .map((r) => FieldPreset.fromJson(_withTimestampDefaults(r)))
                .toList(),
          ),
        );
        return;
      case 'diveProfileSeries':
        // Each record is parsed inside its own try: a truncated base64
        // `samples` string throws FormatException, a missing key throws
        // TypeError, and either one, eagerly parsed before the soundness
        // filter, used to fail the whole batch instead of just that record.
        // `on Object` is deliberate here: [r] is untrusted wire data from a
        // peer, so any parse failure it can provoke must be caught, not
        // just the two shapes seen so far.
        final rows = <DiveProfileSeriesRow>[];
        for (final r in records) {
          try {
            final row = DiveProfileSeriesRow.fromJson(
              r,
              serializer: _syncBlobSerializer,
            );
            if (_profileSeriesBlobIsSound(row)) rows.add(row);
          } on Object catch (e) {
            _log.warning('Skipping a malformed diveProfileSeries record: $e');
          }
        }
        if (rows.isEmpty) return;
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(_db.diveProfileSeries, rows),
        );
        return;
      case 'tankPressureSeries':
        // See the diveProfileSeries case above: same per-record try, same
        // reason.
        final rows = <TankPressureSeriesRow>[];
        for (final r in records) {
          try {
            final row = TankPressureSeriesRow.fromJson(
              r,
              serializer: _syncBlobSerializer,
            );
            if (_tankSeriesBlobIsSound(row)) rows.add(row);
          } on Object catch (e) {
            _log.warning('Skipping a malformed tankPressureSeries record: $e');
          }
        }
        if (rows.isEmpty) return;
        await _db.batch(
          (b) => b.insertAllOnConflictUpdate(_db.tankPressureSeries, rows),
        );
        return;
      default:
        throw ArgumentError('upsertRecords: unknown entityType $entityType');
    }
  }

  /// Every local row id for [entityType], in the id form [deleteRecord]
  /// accepts: plain `id` for most entities, `key` for `settings`, and the
  /// composite `a|b` form (matching [_compositeId]) for the two junction
  /// tables. Reads only the id column(s) -- never full rows -- so the streaming
  /// replace-adopt can enumerate row-per-sample tables (diveProfiles,
  /// tankPressureProfiles) to delete local rows absent from the restored
  /// library (#358) without materializing their payloads. Memory still scales
  /// with the entity's row count (the result is a Set of ids and `get()` loads
  /// all id rows at once), but ids are orders of magnitude smaller than the
  /// rows they stand in for. Mirrors the entity -> table mapping in
  /// [upsertRecord] / [deleteRecord], and THROWS on an entity with no case so a
  /// newly added synced entity that forgets one fails loudly rather than
  /// silently skipping its stale-row deletion (asserted by the
  /// "every synced entity" test).
  Future<Set<String>> recordIdsFor(String entityType) async {
    Future<Set<String>> plain(
      ResultSetImplementation<HasResultSet, dynamic> table,
      GeneratedColumn<String> idColumn,
    ) async {
      final query = _db.selectOnly(table)..addColumns([idColumn]);
      return {for (final row in await query.get()) row.read(idColumn)!};
    }

    switch (entityType) {
      case 'settings':
        return plain(_db.settings, _db.settings.key);
      case 'diveEquipment':
        final query = _db.selectOnly(_db.diveEquipment)
          ..addColumns([
            _db.diveEquipment.diveId,
            _db.diveEquipment.equipmentId,
          ]);
        return {
          for (final row in await query.get())
            '${row.read(_db.diveEquipment.diveId)}|'
                '${row.read(_db.diveEquipment.equipmentId)}',
        };
      case 'divePlanEquipment':
        final query = _db.selectOnly(_db.divePlanEquipment)
          ..addColumns([
            _db.divePlanEquipment.planId,
            _db.divePlanEquipment.equipmentId,
          ]);
        return {
          for (final row in await query.get())
            '${row.read(_db.divePlanEquipment.planId)}|'
                '${row.read(_db.divePlanEquipment.equipmentId)}',
        };
      case 'diverWeightEntries':
        return plain(_db.diverWeightEntries, _db.diverWeightEntries.id);
      case 'equipmentSetItems':
        final query = _db.selectOnly(_db.equipmentSetItems)
          ..addColumns([
            _db.equipmentSetItems.setId,
            _db.equipmentSetItems.equipmentId,
          ]);
        return {
          for (final row in await query.get())
            '${row.read(_db.equipmentSetItems.setId)}|'
                '${row.read(_db.equipmentSetItems.equipmentId)}',
        };
      case 'divers':
        return plain(_db.divers, _db.divers.id);
      case 'diverSettings':
        return plain(_db.diverSettings, _db.diverSettings.id);
      case 'buddies':
        return plain(_db.buddies, _db.buddies.id);
      case 'mediaStores':
        return plain(_db.mediaStores, _db.mediaStores.id);
      case 'mediaEnrichment':
        return plain(_db.mediaEnrichment, _db.mediaEnrichment.id);
      case 'connectedAccounts':
        return plain(_db.connectedAccounts, _db.connectedAccounts.id);
      case 'mediaSubscriptions':
        return plain(_db.mediaSubscriptions, _db.mediaSubscriptions.id);
      case 'diveCenters':
        return plain(_db.diveCenters, _db.diveCenters.id);
      case 'diveCenterGearNotes':
        return plain(_db.diveCenterGearNotes, _db.diveCenterGearNotes.id);
      case 'diveCenterPrices':
        return plain(_db.diveCenterPrices, _db.diveCenterPrices.id);
      case 'trips':
        return plain(_db.trips, _db.trips.id);
      case 'liveaboardDetails':
        return plain(
          _db.liveaboardDetailRecords,
          _db.liveaboardDetailRecords.id,
        );
      case 'itineraryDays':
        return plain(_db.tripItineraryDays, _db.tripItineraryDays.id);
      case 'tripDayWeather':
        return plain(_db.tripDayWeather, _db.tripDayWeather.id);
      case 'tripSiteWishes':
        return plain(_db.tripSiteWishes, _db.tripSiteWishes.id);
      case 'tripCourses':
        return plain(_db.tripCourses, _db.tripCourses.id);
      case 'siteTypeDiveTypes':
        return plain(_db.siteTypeDiveTypes, _db.siteTypeDiveTypes.id);
      case 'tripCosts':
        return plain(_db.tripCosts, _db.tripCosts.id);
      case 'tripCostDives':
        return plain(_db.tripCostDives, _db.tripCostDives.id);
      case 'tripCylinders':
        return plain(_db.tripCylinders, _db.tripCylinders.id);
      case 'tripCylinderEvents':
        return plain(_db.tripCylinderEvents, _db.tripCylinderEvents.id);
      case 'checklistTemplates':
        return plain(_db.checklistTemplates, _db.checklistTemplates.id);
      case 'checklistTemplateSections':
        return plain(
          _db.checklistTemplateSections,
          _db.checklistTemplateSections.id,
        );
      case 'checklistTemplateItems':
        return plain(_db.checklistTemplateItems, _db.checklistTemplateItems.id);
      case 'tripChecklists':
        return plain(_db.tripChecklists, _db.tripChecklists.id);
      case 'tripChecklistSections':
        return plain(_db.tripChecklistSections, _db.tripChecklistSections.id);
      case 'tripChecklistItems':
        return plain(_db.tripChecklistItems, _db.tripChecklistItems.id);
      case 'preDiveChecklistTemplates':
        return plain(
          _db.preDiveChecklistTemplates,
          _db.preDiveChecklistTemplates.id,
        );
      case 'preDiveChecklistTemplateSections':
        return plain(
          _db.preDiveChecklistTemplateSections,
          _db.preDiveChecklistTemplateSections.id,
        );
      case 'preDiveChecklistTemplateItems':
        return plain(
          _db.preDiveChecklistTemplateItems,
          _db.preDiveChecklistTemplateItems.id,
        );
      case 'preDiveSessions':
        return plain(_db.preDiveSessions, _db.preDiveSessions.id);
      case 'preDiveSessionSections':
        return plain(_db.preDiveSessionSections, _db.preDiveSessionSections.id);
      case 'preDiveSessionItems':
        return plain(_db.preDiveSessionItems, _db.preDiveSessionItems.id);
      case 'gpsTracks':
        return plain(_db.gpsTracks, _db.gpsTracks.id);
      case 'navTracks':
        return plain(_db.navTracks, _db.navTracks.id);
      case 'divePlans':
        return plain(_db.divePlans, _db.divePlans.id);
      case 'divePlanSeries':
        return plain(_db.divePlanSeries, _db.divePlanSeries.id);
      case 'diveScenarios':
        return plain(_db.diveScenarios, _db.diveScenarios.id);
      case 'divePlanTanks':
        return plain(_db.divePlanTanks, _db.divePlanTanks.id);
      case 'divePlanSegments':
        return plain(_db.divePlanSegments, _db.divePlanSegments.id);
      case 'divePlanMissions':
        return plain(_db.divePlanMissions, _db.divePlanMissions.id);
      case 'divePlanMissionLegs':
        return plain(_db.divePlanMissionLegs, _db.divePlanMissionLegs.id);
      case 'divePlanMissionMembers':
        return plain(_db.divePlanMissionMembers, _db.divePlanMissionMembers.id);
      case 'equipment':
        return plain(_db.equipment, _db.equipment.id);
      case 'equipmentSets':
        return plain(_db.equipmentSets, _db.equipmentSets.id);
      case 'equipmentSetGeofences':
        return plain(_db.equipmentSetGeofences, _db.equipmentSetGeofences.id);
      case 'cylinderConfigs':
        return plain(_db.cylinderConfigs, _db.cylinderConfigs.id);
      case 'cylinderConfigItems':
        return plain(_db.cylinderConfigItems, _db.cylinderConfigItems.id);
      case 'qualityFindings':
        return plain(_db.qualityFindings, _db.qualityFindings.id);
      case 'equipmentAttributes':
        return plain(_db.equipmentAttributes, _db.equipmentAttributes.id);
      case 'equipmentComponents':
        return plain(_db.equipmentComponents, _db.equipmentComponents.id);
      case 'cylinderPairings':
        return plain(_db.cylinderPairings, _db.cylinderPairings.id);
      case 'diveTypes':
        return plain(_db.diveTypes, _db.diveTypes.id);
      case 'siteTypes':
        return plain(_db.siteTypes, _db.siteTypes.id);
      case 'siteSiteTypes':
        return plain(_db.siteSiteTypes, _db.siteSiteTypes.id);
      case 'diveDiverRoles':
        return plain(_db.diveDiverRoles, _db.diveDiverRoles.id);
      case 'diveBuddyRoles':
        return plain(_db.diveBuddyRoles, _db.diveBuddyRoles.id);
      case 'siteTags':
        return plain(_db.siteTags, _db.siteTags.id);
      case 'equipmentTags':
        return plain(_db.equipmentTags, _db.equipmentTags.id);
      case 'mediaTags':
        return plain(_db.mediaTags, _db.mediaTags.id);
      case 'documentTags':
        return plain(_db.documentTags, _db.documentTags.id);
      case 'diveCenterTags':
        return plain(_db.diveCenterTags, _db.diveCenterTags.id);
      case 'buddyGroups':
        return plain(_db.buddyGroups, _db.buddyGroups.id);
      case 'buddyGroupMembers':
        return plain(_db.buddyGroupMembers, _db.buddyGroupMembers.id);
      case 'buddyTags':
        return plain(_db.buddyTags, _db.buddyTags.id);
      case 'equipmentShares':
        return plain(_db.equipmentShares, _db.equipmentShares.id);
      case 'mediaEquipment':
        return plain(_db.mediaEquipment, _db.mediaEquipment.id);
      case 'mediaOwnerLinks':
        return plain(_db.mediaOwnerLinks, _db.mediaOwnerLinks.id);
      case 'documentOwnerLinks':
        return plain(_db.documentOwnerLinks, _db.documentOwnerLinks.id);
      case 'tripEquipment':
        return plain(_db.tripEquipment, _db.tripEquipment.id);
      case 'tripHides':
        return plain(_db.tripHides, _db.tripHides.id);
      case 'siteHides':
        return plain(_db.siteHides, _db.siteHides.id);
      case 'tripShares':
        return plain(_db.tripShares, _db.tripShares.id);
      case 'siteShares':
        return plain(_db.siteShares, _db.siteShares.id);
      case 'equipmentOwnershipEvents':
        return plain(
          _db.equipmentOwnershipEvents,
          _db.equipmentOwnershipEvents.id,
        );
      case 'equipmentLocations':
        return plain(_db.equipmentLocations, _db.equipmentLocations.id);
      case 'equipmentLocationMoves':
        return plain(_db.equipmentLocationMoves, _db.equipmentLocationMoves.id);
      case 'diveRoles':
        return plain(_db.diveRoles, _db.diveRoles.id);
      case 'customCertificationAgencies':
        return plain(
          _db.customCertificationAgencies,
          _db.customCertificationAgencies.id,
        );
      case 'customCertificationLevels':
        return plain(
          _db.customCertificationLevels,
          _db.customCertificationLevels.id,
        );
      case 'tankPresets':
        return plain(_db.tankPresets, _db.tankPresets.id);
      case 'weightPresets':
        return plain(_db.weightPresets, _db.weightPresets.id);
      case 'weightPresetEntries':
        return plain(_db.weightPresetEntries, _db.weightPresetEntries.id);
      case 'equipmentSetIncludes':
        return plain(_db.equipmentSetIncludes, _db.equipmentSetIncludes.id);
      case 'equipmentSetWeightPresets':
        return plain(
          _db.equipmentSetWeightPresets,
          _db.equipmentSetWeightPresets.id,
        );
      case 'equipmentSetCylinderConfigs':
        return plain(
          _db.equipmentSetCylinderConfigs,
          _db.equipmentSetCylinderConfigs.id,
        );
      case 'diveComputers':
        return plain(_db.diveComputers, _db.diveComputers.id);
      case 'diveComputerConnections':
        return plain(
          _db.diveComputerConnections,
          _db.diveComputerConnections.id,
        );
      case 'sharedLibraryMemberships':
        return plain(
          _db.sharedLibraryMemberships,
          _db.sharedLibraryMemberships.id,
        );
      case 'librarySiteNotes':
        return plain(_db.librarySiteNotes, _db.librarySiteNotes.id);
      case 'transmitters':
        return plain(_db.transmitters, _db.transmitters.id);
      case 'cylinderFills':
        return plain(_db.cylinderFills, _db.cylinderFills.id);
      case 'connectionMaps':
        return plain(_db.connectionMaps, _db.connectionMaps.id);
      case 'chartPresets':
        return plain(_db.chartPresets, _db.chartPresets.id);
      case 'savedQueries':
        return plain(_db.savedQueries, _db.savedQueries.id);
      case 'rules':
        return plain(_db.rules, _db.rules.id);
      case 'ruleRuns':
        return plain(_db.ruleRuns, _db.ruleRuns.id);
      case 'ruleRunChanges':
        return plain(_db.ruleRunChanges, _db.ruleRunChanges.id);
      case 'insightObservationDismissals':
        return plain(
          _db.insightObservationDismissals,
          _db.insightObservationDismissals.id,
        );
      case 'speciesCovers':
        return plain(_db.speciesCovers, _db.speciesCovers.id);
      case 'speciesPractice':
        return plain(_db.speciesPractice, _db.speciesPractice.id);
      case 'species':
        return plain(_db.species, _db.species.id);
      case 'tags':
        return plain(_db.tags, _db.tags.id);
      case 'courses':
        return plain(_db.courses, _db.courses.id);
      case 'courseRequirements':
        return plain(_db.courseRequirements, _db.courseRequirements.id);
      case 'courseRequirementDives':
        return plain(_db.courseRequirementDives, _db.courseRequirementDives.id);
      case 'dives':
        return plain(_db.dives, _db.dives.id);
      case 'diveSites':
        return plain(_db.diveSites, _db.diveSites.id);
      case 'diveTanks':
        return plain(_db.diveTanks, _db.diveTanks.id);
      case 'diveWeights':
        return plain(_db.diveWeights, _db.diveWeights.id);
      case 'diveTags':
        return plain(_db.diveTags, _db.diveTags.id);
      case 'diveDiveTypes':
        return plain(_db.diveDiveTypes, _db.diveDiveTypes.id);
      case 'diveCourses':
        return plain(_db.diveCourses, _db.diveCourses.id);
      case 'diveBuddies':
        return plain(_db.diveBuddies, _db.diveBuddies.id);
      case 'courseInstructors':
        return plain(_db.courseInstructors, _db.courseInstructors.id);
      case 'diveProfileEvents':
        return plain(_db.diveProfileEvents, _db.diveProfileEvents.id);
      case 'diveSafetyReviews':
        return plain(_db.diveSafetyReviews, _db.diveSafetyReviews.diveId);
      case 'diveSafetyFindings':
        return plain(_db.diveSafetyFindings, _db.diveSafetyFindings.id);
      case 'emergencyChambers':
        return plain(_db.emergencyChambers, _db.emergencyChambers.id);
      case 'incidents':
        return plain(_db.incidents, _db.incidents.id);
      case 'manualPressureObservations':
        return plain(
          _db.manualPressureObservations,
          _db.manualPressureObservations.id,
        );
      case 'equipmentObservations':
        return plain(_db.equipmentObservations, _db.equipmentObservations.id);
      case 'equipmentFindings':
        return plain(_db.equipmentFindings, _db.equipmentFindings.id);
      case 'gasSwitches':
        return plain(_db.gasSwitches, _db.gasSwitches.id);
      case 'diveCustomFields':
        return plain(_db.diveCustomFields, _db.diveCustomFields.id);
      case 'importedFiles':
        return plain(_db.importedFiles, _db.importedFiles.id);
      case 'diveDataSources':
        return plain(_db.diveDataSources, _db.diveDataSources.id);
      case 'siteSpecies':
        return plain(_db.siteSpecies, _db.siteSpecies.id);
      case 'mediaSpecies':
        return plain(_db.mediaSpecies, _db.mediaSpecies.id);
      case 'mediaPeople':
        return plain(_db.mediaPeople, _db.mediaPeople.id);
      case 'mediaDiverDismissals':
        return plain(_db.mediaDiverDismissals, _db.mediaDiverDismissals.id);
      case 'mediaIdentificationRuns':
        return plain(
          _db.mediaIdentificationRuns,
          _db.mediaIdentificationRuns.mediaId,
        );
      case 'mediaIdentifications':
        return plain(_db.mediaIdentifications, _db.mediaIdentifications.id);
      case 'mediaIdentificationCrops':
        return plain(
          _db.mediaIdentificationCrops,
          _db.mediaIdentificationCrops.id,
        );
      case 'siteFeatures':
        return plain(_db.siteFeatures, _db.siteFeatures.id);
      case 'csvPresets':
        return plain(_db.csvPresets, _db.csvPresets.id);
      case 'viewConfigs':
        return plain(_db.viewConfigs, _db.viewConfigs.id);
      case 'fieldPresets':
        return plain(_db.fieldPresets, _db.fieldPresets.id);
      case 'tideRecords':
        return plain(_db.tideRecords, _db.tideRecords.id);
      case 'diveHealthRecords':
        return plain(_db.diveHealthRecords, _db.diveHealthRecords.id);
      case 'sightings':
        return plain(_db.sightings, _db.sightings.id);
      case 'certifications':
        return plain(_db.certifications, _db.certifications.id);
      case 'documents':
        return plain(_db.documents, _db.documents.id);
      case 'documentPages':
        return plain(_db.documentPages, _db.documentPages.id);
      case 'serviceRecords':
        return plain(_db.serviceRecords, _db.serviceRecords.id);
      case 'serviceKinds':
        return plain(_db.serviceKinds, _db.serviceKinds.id);
      case 'serviceSchedules':
        return plain(_db.serviceSchedules, _db.serviceSchedules.id);
      case 'certificationCurrencyRules':
        return plain(
          _db.certificationCurrencyRules,
          _db.certificationCurrencyRules.id,
        );
      case 'certificationCurrencyPrefs':
        return plain(
          _db.certificationCurrencyPrefs,
          _db.certificationCurrencyPrefs.id,
        );
      case 'certificationCurrencyEvents':
        return plain(
          _db.certificationCurrencyEvents,
          _db.certificationCurrencyEvents.id,
        );
      case 'media':
        return plain(_db.media, _db.media.id);
      case 'mediaSmartAlbums':
        return plain(_db.mediaSmartAlbums, _db.mediaSmartAlbums.id);
      case 'diveProfileSeries':
        return plain(_db.diveProfileSeries, _db.diveProfileSeries.id);
      case 'tankPressureSeries':
        return plain(_db.tankPressureSeries, _db.tankPressureSeries.id);
      default:
        // Fail loud: a synced entity without a case here would silently
        // enumerate zero local ids, so streaming adopt would never delete its
        // stale rows. Callers only pass entityHasUpdatedAt keys, all of which
        // have a case (asserted by sync_data_serializer_record_ids_test.dart).
        throw ArgumentError.value(
          entityType,
          'entityType',
          'recordIdsFor has no case for this synced entity',
        );
    }
  }

  /// Puts every built-in species the diver edited back to its catalog text,
  /// untouched (no hlc), for [deleteAllRecords]. An edited built-in exports
  /// (issue #3669), so the cloud base carries it whenever the cloud has the
  /// edit, and the refill re-applies it; one the base lacks is a local edit
  /// the replace must drop. Restored in place rather than deleted: sightings,
  /// photo tags and expected species reference the row.
  Future<void> _restoreEditedBuiltInSpecies() async {
    final catalog = await SpeciesSeedService.loadBundledSpecies();
    await _db.batch((batch) {
      for (final species in catalog) {
        batch.update(
          _db.species,
          SpeciesCompanion(
            commonName: Value(species.commonName),
            scientificName: Value(species.scientificName),
            category: Value(species.category.name),
            taxonomyClass: Value(species.taxonomyClass),
            description: Value(species.description),
            hlc: const Value(null),
          ),
          where: (t) =>
              t.id.equals(species.id) &
              t.isBuiltIn.equals(true) &
              t.hlc.isNotNull(),
        );
      }
    });
  }

  /// Delete every row of the table backing [entityType]. Used by streaming
  /// Replace-adopt (#358): clearing each table then re-inserting the cloud
  /// union is equivalent to upsert-then-delete-not-in-cloud but needs no in-RAM
  /// id set to diff against, so adopt memory stays bounded regardless of size.
  ///
  /// Device-local settings keys ([deviceLocalSettingsKeys], e.g.
  /// `active_diver_id`) are preserved: they are never part of a synced or
  /// replaced library, so an adopt must not wipe them (they are also excluded
  /// from the base by [_exportSettings], so re-insert would not restore them).
  ///
  /// Built-in reference rows are preserved for the same reason:
  /// [_exportDiveTypes], [_exportSpecies] and [_exportFieldPresets] all omit
  /// `isBuiltIn` rows (species omits only untouched ones), so the refill that
  /// follows this clear cannot put them back. Deleting them would leave the
  /// catalog permanently empty.
  ///
  /// Device-local columns ([deviceLocalSyncColumns]) of the cleared rows are
  /// remembered first, so the refill keeps this device's values.
  Future<void> deleteAllRecords(String entityType) async {
    if (deviceLocalSyncColumns.containsKey(entityType)) {
      _adoptKeptDeviceLocal[entityType] = Map.of(
        await _deviceLocalValuesHere(entityType),
      );
    }
    switch (entityType) {
      case 'settings':
        await (_db.delete(
          _db.settings,
        )..where((t) => t.key.isNotIn(deviceLocalSettingsKeys.toList()))).go();
        return;
      case 'diveTypes':
        await (_db.delete(
          _db.diveTypes,
        )..where((t) => t.isBuiltIn.equals(false))).go();
        return;
      case 'siteTypes':
        await (_db.delete(
          _db.siteTypes,
        )..where((t) => t.isBuiltIn.equals(false))).go();
        return;
      case 'diveRoles':
        await (_db.delete(
          _db.diveRoles,
        )..where((t) => t.isBuiltIn.equals(false))).go();
        return;
      case 'species':
        await (_db.delete(
          _db.species,
        )..where((t) => t.isBuiltIn.equals(false))).go();
        await _restoreEditedBuiltInSpecies();
        return;
      case 'fieldPresets':
        await (_db.delete(
          _db.fieldPresets,
        )..where((t) => t.isBuiltIn.equals(false))).go();
        return;
      case 'preDiveChecklistTemplates':
        await (_db.delete(
          _db.preDiveChecklistTemplates,
        )..where((t) => t.isBuiltIn.equals(false))).go();
        return;
      case 'preDiveChecklistTemplateSections':
        // Sections of built-in templates are seeded reference data too
        // (issue #3360); same reasoning as preDiveChecklistTemplateItems
        // just below.
        final builtinSectionIds = _db.selectOnly(_db.preDiveChecklistTemplates)
          ..addColumns([_db.preDiveChecklistTemplates.id])
          ..where(_db.preDiveChecklistTemplates.isBuiltIn.equals(true));
        await (_db.delete(
          _db.preDiveChecklistTemplateSections,
        )..where((t) => t.templateId.isNotInQuery(builtinSectionIds))).go();
        return;
      case 'preDiveChecklistTemplateItems':
        // Items of built-in templates are seeded reference data; clearing
        // them would also trip the FK on the preserved built-in parents.
        final builtinIds = _db.selectOnly(_db.preDiveChecklistTemplates)
          ..addColumns([_db.preDiveChecklistTemplates.id])
          ..where(_db.preDiveChecklistTemplates.isBuiltIn.equals(true));
        await (_db.delete(
          _db.preDiveChecklistTemplateItems,
        )..where((t) => t.templateId.isNotInQuery(builtinIds))).go();
        return;
      case 'serviceKinds':
        await (_db.delete(
          _db.serviceKinds,
        )..where((t) => t.isBuiltIn.equals(false))).go();
        return;
      // Built-in currency rules are seeded, never exported: an unguarded
      // clear here would delete ten rules that no refill restores.
      case 'certificationCurrencyRules':
        await (_db.delete(
          _db.certificationCurrencyRules,
        )..where((t) => t.isBuiltIn.equals(false))).go();
        return;
    }
    await _db.delete(_syncTableFor(entityType)).go();
  }

  /// Upsert for the three composite-natural-key gear junctions, shared by the
  /// single- and batch-record paths so the two cannot drift apart.
  ///
  /// The subtlety is the clock these tables gained in v207 (issue #1728). A
  /// peer on an older build puts only the key pair on the wire, and Drift's
  /// insert uses `toColumns(nullToAbsent: true)`, so the absent `updatedAt`
  /// falls through to the column's `clientDefault` and arrives as `now`. Let
  /// that reach the row and every base import from an old peer restamps every
  /// gear link as freshly edited, which flips the new age guard the other way:
  /// legitimate removals stop applying and pile up as conflicts instead.
  ///
  /// So rows are split on whether the WIRE carried a clock. Rows that did
  /// upsert normally. Rows that did not leave an existing row's `updated_at`
  /// untouched, while a genuinely new row still gets the `clientDefault`
  /// stamp on insert.
  ///
  /// On `diveEquipment` and `divePlanEquipment` the provenance pointers
  /// (`viaEquipmentId`, `viaSetId`) are overwritten either way, including with
  /// null: a peer that deleted the parent clears them on purpose.
  /// `equipmentSetItems` has no provenance columns; its whole payload is the
  /// key, so a clockless row that already exists is simply ignored.
  Future<void> _upsertGearJunction(
    String entityType,
    List<Map<String, dynamic>> records,
  ) async {
    if (records.isEmpty) return;
    final clocked = <Map<String, dynamic>>[];
    final clockless = <Map<String, dynamic>>[];
    for (final record in records) {
      (record['updatedAt'] is int ? clocked : clockless).add(record);
    }

    switch (entityType) {
      case 'diveEquipment':
        if (clocked.isNotEmpty) {
          await _db.batch(
            (b) => b.insertAllOnConflictUpdate(
              _db.diveEquipment,
              clocked.map(DiveEquipmentData.fromJson).toList(),
            ),
          );
        }
        if (clockless.isNotEmpty) {
          await _db.batch(
            (b) => b.insertAll(
              _db.diveEquipment,
              clockless.map(DiveEquipmentData.fromJson).toList(),
              onConflict:
                  DoUpdate<$DiveEquipmentTable, DiveEquipmentData>.withExcluded(
                    (old, excluded) => DiveEquipmentCompanion.custom(
                      viaEquipmentId: excluded.viaEquipmentId,
                      viaSetId: excluded.viaSetId,
                    ),
                  ),
            ),
          );
        }
        return;
      case 'divePlanEquipment':
        if (clocked.isNotEmpty) {
          await _db.batch(
            (b) => b.insertAllOnConflictUpdate(
              _db.divePlanEquipment,
              clocked.map(DivePlanEquipmentData.fromJson).toList(),
            ),
          );
        }
        if (clockless.isNotEmpty) {
          await _db.batch(
            (b) => b.insertAll(
              _db.divePlanEquipment,
              clockless.map(DivePlanEquipmentData.fromJson).toList(),
              onConflict:
                  DoUpdate<
                    $DivePlanEquipmentTable,
                    DivePlanEquipmentData
                  >.withExcluded(
                    (old, excluded) => DivePlanEquipmentCompanion.custom(
                      viaEquipmentId: excluded.viaEquipmentId,
                      viaSetId: excluded.viaSetId,
                    ),
                  ),
            ),
          );
        }
        return;
      case 'equipmentSetItems':
        if (clocked.isNotEmpty) {
          await _db.batch(
            (b) => b.insertAllOnConflictUpdate(
              _db.equipmentSetItems,
              clocked.map(EquipmentSetItem.fromJson).toList(),
            ),
          );
        }
        if (clockless.isNotEmpty) {
          // The row's whole payload is its key, so there is nothing to update
          // on conflict; ignoring leaves the local clock standing.
          await _db.batch(
            (b) => b.insertAll(
              _db.equipmentSetItems,
              clockless.map(EquipmentSetItem.fromJson).toList(),
              mode: InsertMode.insertOrIgnore,
            ),
          );
        }
        return;
    }
    throw ArgumentError('Not a gear junction: $entityType');
  }

  /// The Drift table backing a synced [entityType] (mirrors recordIdsFor).
  /// Exposed for the structural test that pins every composite-key table to a
  /// [SyncService.recordIdForEntity] case (issue #1728).
  @visibleForTesting
  TableInfo<Table, dynamic> syncTableFor(String entityType) =>
      _syncTableFor(entityType);

  TableInfo<Table, dynamic> _syncTableFor(String entityType) {
    switch (entityType) {
      case 'settings':
        return _db.settings;
      case 'diveEquipment':
        return _db.diveEquipment;
      case 'divePlanEquipment':
        return _db.divePlanEquipment;
      case 'diverWeightEntries':
        return _db.diverWeightEntries;
      case 'equipmentSetItems':
        return _db.equipmentSetItems;
      case 'divers':
        return _db.divers;
      case 'diverSettings':
        return _db.diverSettings;
      case 'buddies':
        return _db.buddies;
      case 'mediaStores':
        return _db.mediaStores;
      case 'mediaEnrichment':
        return _db.mediaEnrichment;
      case 'connectedAccounts':
        return _db.connectedAccounts;
      case 'mediaSubscriptions':
        return _db.mediaSubscriptions;
      case 'diveCenters':
        return _db.diveCenters;
      case 'diveCenterGearNotes':
        return _db.diveCenterGearNotes;
      case 'diveCenterPrices':
        return _db.diveCenterPrices;
      case 'trips':
        return _db.trips;
      case 'liveaboardDetails':
        return _db.liveaboardDetailRecords;
      case 'itineraryDays':
        return _db.tripItineraryDays;
      case 'tripDayWeather':
        return _db.tripDayWeather;
      case 'tripSiteWishes':
        return _db.tripSiteWishes;
      case 'tripCourses':
        return _db.tripCourses;
      case 'siteTypeDiveTypes':
        return _db.siteTypeDiveTypes;
      case 'tripCosts':
        return _db.tripCosts;
      case 'tripCostDives':
        return _db.tripCostDives;
      case 'tripCylinders':
        return _db.tripCylinders;
      case 'tripCylinderEvents':
        return _db.tripCylinderEvents;
      case 'checklistTemplates':
        return _db.checklistTemplates;
      case 'checklistTemplateSections':
        return _db.checklistTemplateSections;
      case 'checklistTemplateItems':
        return _db.checklistTemplateItems;
      case 'tripChecklists':
        return _db.tripChecklists;
      case 'tripChecklistSections':
        return _db.tripChecklistSections;
      case 'tripChecklistItems':
        return _db.tripChecklistItems;
      case 'preDiveChecklistTemplates':
        return _db.preDiveChecklistTemplates;
      case 'preDiveChecklistTemplateSections':
        return _db.preDiveChecklistTemplateSections;
      case 'preDiveChecklistTemplateItems':
        return _db.preDiveChecklistTemplateItems;
      case 'preDiveSessions':
        return _db.preDiveSessions;
      case 'preDiveSessionSections':
        return _db.preDiveSessionSections;
      case 'preDiveSessionItems':
        return _db.preDiveSessionItems;
      case 'gpsTracks':
        return _db.gpsTracks;
      case 'navTracks':
        return _db.navTracks;
      case 'divePlans':
        return _db.divePlans;
      case 'divePlanSeries':
        return _db.divePlanSeries;
      case 'diveScenarios':
        return _db.diveScenarios;
      case 'divePlanTanks':
        return _db.divePlanTanks;
      case 'divePlanSegments':
        return _db.divePlanSegments;
      case 'divePlanMissions':
        return _db.divePlanMissions;
      case 'divePlanMissionLegs':
        return _db.divePlanMissionLegs;
      case 'divePlanMissionMembers':
        return _db.divePlanMissionMembers;
      case 'equipment':
        return _db.equipment;
      case 'equipmentSets':
        return _db.equipmentSets;
      case 'equipmentSetGeofences':
        return _db.equipmentSetGeofences;
      case 'cylinderConfigs':
        return _db.cylinderConfigs;
      case 'cylinderConfigItems':
        return _db.cylinderConfigItems;
      case 'qualityFindings':
        return _db.qualityFindings;
      case 'equipmentAttributes':
        return _db.equipmentAttributes;
      case 'equipmentComponents':
        return _db.equipmentComponents;
      case 'cylinderPairings':
        return _db.cylinderPairings;
      case 'diveTypes':
        return _db.diveTypes;
      case 'siteTypes':
        return _db.siteTypes;
      case 'siteSiteTypes':
        return _db.siteSiteTypes;
      case 'diveDiverRoles':
        return _db.diveDiverRoles;
      case 'diveBuddyRoles':
        return _db.diveBuddyRoles;
      case 'siteTags':
        return _db.siteTags;
      case 'equipmentTags':
        return _db.equipmentTags;
      case 'mediaTags':
        return _db.mediaTags;
      case 'mediaEquipment':
        return _db.mediaEquipment;
      case 'mediaOwnerLinks':
        return _db.mediaOwnerLinks;
      case 'documentOwnerLinks':
        return _db.documentOwnerLinks;
      case 'documentTags':
        return _db.documentTags;
      case 'diveCenterTags':
        return _db.diveCenterTags;
      case 'buddyGroups':
        return _db.buddyGroups;
      case 'buddyGroupMembers':
        return _db.buddyGroupMembers;
      case 'buddyTags':
        return _db.buddyTags;
      case 'equipmentShares':
        return _db.equipmentShares;
      case 'tripEquipment':
        return _db.tripEquipment;
      case 'tripHides':
        return _db.tripHides;
      case 'siteHides':
        return _db.siteHides;
      case 'tripShares':
        return _db.tripShares;
      case 'siteShares':
        return _db.siteShares;
      case 'equipmentOwnershipEvents':
        return _db.equipmentOwnershipEvents;
      case 'equipmentLocations':
        return _db.equipmentLocations;
      case 'equipmentLocationMoves':
        return _db.equipmentLocationMoves;
      case 'diveRoles':
        return _db.diveRoles;
      case 'customCertificationAgencies':
        return _db.customCertificationAgencies;
      case 'customCertificationLevels':
        return _db.customCertificationLevels;
      case 'tankPresets':
        return _db.tankPresets;
      case 'weightPresets':
        return _db.weightPresets;
      case 'weightPresetEntries':
        return _db.weightPresetEntries;
      case 'equipmentSetIncludes':
        return _db.equipmentSetIncludes;
      case 'equipmentSetWeightPresets':
        return _db.equipmentSetWeightPresets;
      case 'equipmentSetCylinderConfigs':
        return _db.equipmentSetCylinderConfigs;
      case 'diveComputers':
        return _db.diveComputers;
      case 'diveComputerConnections':
        return _db.diveComputerConnections;
      case 'sharedLibraryMemberships':
        return _db.sharedLibraryMemberships;
      case 'librarySiteNotes':
        return _db.librarySiteNotes;
      case 'transmitters':
        return _db.transmitters;
      case 'cylinderFills':
        return _db.cylinderFills;
      case 'connectionMaps':
        return _db.connectionMaps;
      case 'chartPresets':
        return _db.chartPresets;
      case 'savedQueries':
        return _db.savedQueries;
      case 'rules':
        return _db.rules;
      case 'ruleRuns':
        return _db.ruleRuns;
      case 'ruleRunChanges':
        return _db.ruleRunChanges;
      case 'insightObservationDismissals':
        return _db.insightObservationDismissals;
      case 'speciesCovers':
        return _db.speciesCovers;
      case 'speciesPractice':
        return _db.speciesPractice;
      case 'species':
        return _db.species;
      case 'tags':
        return _db.tags;
      case 'courses':
        return _db.courses;
      case 'courseRequirements':
        return _db.courseRequirements;
      case 'courseRequirementDives':
        return _db.courseRequirementDives;
      case 'dives':
        return _db.dives;
      case 'diveSites':
        return _db.diveSites;
      case 'diveTanks':
        return _db.diveTanks;
      case 'diveWeights':
        return _db.diveWeights;
      case 'diveTags':
        return _db.diveTags;
      case 'diveDiveTypes':
        return _db.diveDiveTypes;
      case 'diveCourses':
        return _db.diveCourses;
      case 'diveBuddies':
        return _db.diveBuddies;
      case 'courseInstructors':
        return _db.courseInstructors;
      case 'diveProfileEvents':
        return _db.diveProfileEvents;
      case 'diveSafetyReviews':
        return _db.diveSafetyReviews;
      case 'diveSafetyFindings':
        return _db.diveSafetyFindings;
      case 'emergencyChambers':
        return _db.emergencyChambers;
      case 'incidents':
        return _db.incidents;
      case 'manualPressureObservations':
        return _db.manualPressureObservations;
      case 'equipmentObservations':
        return _db.equipmentObservations;
      case 'equipmentFindings':
        return _db.equipmentFindings;
      case 'gasSwitches':
        return _db.gasSwitches;
      case 'diveCustomFields':
        return _db.diveCustomFields;
      case 'importedFiles':
        return _db.importedFiles;
      case 'diveDataSources':
        return _db.diveDataSources;
      case 'siteSpecies':
        return _db.siteSpecies;
      case 'mediaSpecies':
        return _db.mediaSpecies;
      case 'mediaPeople':
        return _db.mediaPeople;
      case 'mediaDiverDismissals':
        return _db.mediaDiverDismissals;
      case 'mediaIdentificationRuns':
        return _db.mediaIdentificationRuns;
      case 'mediaIdentifications':
        return _db.mediaIdentifications;
      case 'mediaIdentificationCrops':
        return _db.mediaIdentificationCrops;
      case 'siteFeatures':
        return _db.siteFeatures;
      case 'csvPresets':
        return _db.csvPresets;
      case 'viewConfigs':
        return _db.viewConfigs;
      case 'fieldPresets':
        return _db.fieldPresets;
      case 'tideRecords':
        return _db.tideRecords;
      case 'diveHealthRecords':
        return _db.diveHealthRecords;
      case 'sightings':
        return _db.sightings;
      case 'certifications':
        return _db.certifications;
      case 'documents':
        return _db.documents;
      case 'documentPages':
        return _db.documentPages;
      case 'serviceRecords':
        return _db.serviceRecords;
      case 'serviceKinds':
        return _db.serviceKinds;
      case 'serviceSchedules':
        return _db.serviceSchedules;
      case 'certificationCurrencyRules':
        return _db.certificationCurrencyRules;
      case 'certificationCurrencyPrefs':
        return _db.certificationCurrencyPrefs;
      case 'certificationCurrencyEvents':
        return _db.certificationCurrencyEvents;
      case 'media':
        return _db.media;
      case 'mediaSmartAlbums':
        return _db.mediaSmartAlbums;
      case 'diveProfileSeries':
        return _db.diveProfileSeries;
      case 'tankPressureSeries':
        return _db.tankPressureSeries;
      default:
        throw ArgumentError.value(
          entityType,
          'entityType',
          '_syncTableFor has no case for this synced entity',
        );
    }
  }

  // 'diveProfiles' / 'tankPressureProfiles' have no local row-per-sample
  // table left to delete from (v183), but a peer below the floor does still
  // tombstone its own rows, and a copy of one can be sitting in the receive
  // shim's staging table waiting for a dive that has not arrived. Packing
  // it later would resurrect what the peer deleted, so the tombstone clears
  // it there. Everything else falls through the switch with no default.
  Future<void> deleteRecord(String entityType, String recordId) async {
    await _deleteRecordApply(entityType, recordId);
    _tickDivesForChild(entityType);
  }

  /// The tombstone apply behind [deleteRecord].
  Future<void> _deleteRecordApply(String entityType, String recordId) async {
    await deleteStagedLegacyRow(_db, entityType, recordId);
    switch (entityType) {
      case 'divers':
        await (_db.delete(
          _db.divers,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diverSettings':
        await (_db.delete(
          _db.diverSettings,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'dives':
        // The FK cascade takes this dive's dive_data_sources rows, which on
        // the device that imported the file may hold the last reference to
        // the stored file, so the refcounted sweep runs here just as it does
        // on the local delete cascade (issue #478).
        await (_db.delete(_db.dives)..where((t) => t.id.equals(recordId))).go();
        await _importedFileReclaimer.reclaimOrphans();
        return;
      case 'diveTanks':
        await (_db.delete(
          _db.diveTanks,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveEquipment':
        final parts = _splitCompositeId(recordId);
        if (parts.length == 2) {
          await (_db.delete(_db.diveEquipment)
                ..where((t) => t.diveId.equals(parts[0]))
                ..where((t) => t.equipmentId.equals(parts[1])))
              .go();
        }
        return;
      case 'divePlanEquipment':
        final planParts = _splitCompositeId(recordId);
        if (planParts.length == 2) {
          await (_db.delete(_db.divePlanEquipment)
                ..where((t) => t.planId.equals(planParts[0]))
                ..where((t) => t.equipmentId.equals(planParts[1])))
              .go();
        }
        return;
      case 'diverWeightEntries':
        await (_db.delete(
          _db.diverWeightEntries,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveWeights':
        await (_db.delete(
          _db.diveWeights,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveSites':
        await (_db.delete(
          _db.diveSites,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipment':
        // A cylinder linked to the item (dive_tanks.equipment_id) keeps the
        // tombstone from applying on a database whose link predates v210's
        // ON DELETE SET NULL, so clear it first either way.
        await (_db.update(_db.diveTanks)
              ..where((t) => t.equipmentId.equals(recordId)))
            .write(const DiveTanksCompanion(equipmentId: Value(null)));
        // A fill card's link would be set null by the delete, its fill count
        // would not (issue #6093).
        await (_db.update(
          _db.diveTanks,
        )..where((t) => t.fillCardId.equals(recordId))).write(
          const DiveTanksCompanion(
            fillCardId: Value(null),
            fillCardFills: Value(null),
          ),
        );
        await (_db.delete(
          _db.equipment,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentSets':
        await (_db.delete(
          _db.equipmentSets,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentSetGeofences':
        await (_db.delete(
          _db.equipmentSetGeofences,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'cylinderConfigs':
        await (_db.delete(
          _db.cylinderConfigs,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'cylinderConfigItems':
        await (_db.delete(
          _db.cylinderConfigItems,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'qualityFindings':
        await (_db.delete(
          _db.qualityFindings,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentAttributes':
        await (_db.delete(
          _db.equipmentAttributes,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentComponents':
        await (_db.delete(
          _db.equipmentComponents,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'cylinderPairings':
        await (_db.delete(
          _db.cylinderPairings,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentSetItems':
        final parts = _splitCompositeId(recordId);
        if (parts.length == 2) {
          await (_db.delete(_db.equipmentSetItems)
                ..where((t) => t.setId.equals(parts[0]))
                ..where((t) => t.equipmentId.equals(parts[1])))
              .go();
        }
        return;
      case 'media':
        await (_db.delete(_db.media)..where((t) => t.id.equals(recordId))).go();
        return;
      case 'buddies':
        await (_db.delete(
          _db.buddies,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'mediaStores':
        await (_db.delete(
          _db.mediaStores,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'mediaEnrichment':
        await (_db.delete(
          _db.mediaEnrichment,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'connectedAccounts':
        await (_db.delete(
          _db.connectedAccounts,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'mediaSubscriptions':
        await (_db.delete(
          _db.mediaSubscriptions,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveBuddies':
        await (_db.delete(
          _db.diveBuddies,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'courseInstructors':
        await (_db.delete(
          _db.courseInstructors,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'certifications':
        await (_db.delete(
          _db.certifications,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'documents':
        await (_db.delete(
          _db.documents,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'documentPages':
        await (_db.delete(
          _db.documentPages,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'courses':
        await (_db.delete(
          _db.courses,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'courseRequirements':
        await (_db.delete(
          _db.courseRequirements,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'courseRequirementDives':
        await (_db.delete(
          _db.courseRequirementDives,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tripCostDives':
        await (_db.delete(
          _db.tripCostDives,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'serviceRecords':
        await (_db.delete(
          _db.serviceRecords,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'serviceKinds':
        await (_db.delete(
          _db.serviceKinds,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'serviceSchedules':
        await (_db.delete(
          _db.serviceSchedules,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'certificationCurrencyRules':
        await (_db.delete(
          _db.certificationCurrencyRules,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'certificationCurrencyPrefs':
        await (_db.delete(
          _db.certificationCurrencyPrefs,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'certificationCurrencyEvents':
        await (_db.delete(
          _db.certificationCurrencyEvents,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveCenters':
        await (_db.delete(
          _db.diveCenters,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveCenterGearNotes':
        await (_db.delete(
          _db.diveCenterGearNotes,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveCenterPrices':
        await (_db.delete(
          _db.diveCenterPrices,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'trips':
        // The photos on the trip itself (issue #1746) lose it, unstamped, as
        // ON DELETE SET NULL does: an upgraded database adds media.trip_id
        // with no foreign key, so a photo the deleting peer never saw would
        // keep naming the trip, hidden from every profile and never swept.
        await (_db.delete(
          _db.mediaOwnerLinks,
        )..where((l) => l.tripId.equals(recordId))).go();
        await (_db.delete(_db.trips)..where((t) => t.id.equals(recordId))).go();
        return;
      case 'liveaboardDetails':
        await (_db.delete(
          _db.liveaboardDetailRecords,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'itineraryDays':
        await (_db.delete(
          _db.tripItineraryDays,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tripDayWeather':
        await (_db.delete(
          _db.tripDayWeather,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tripSiteWishes':
        await (_db.delete(
          _db.tripSiteWishes,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tripCourses':
        await (_db.delete(
          _db.tripCourses,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'siteTypeDiveTypes':
        await (_db.delete(
          _db.siteTypeDiveTypes,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tripCosts':
        await (_db.delete(
          _db.tripCosts,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tripCylinders':
        await (_db.delete(
          _db.tripCylinders,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tripCylinderEvents':
        await (_db.delete(
          _db.tripCylinderEvents,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'checklistTemplates':
        await (_db.delete(
          _db.checklistTemplates,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'checklistTemplateSections':
        await (_db.delete(
          _db.checklistTemplateSections,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'checklistTemplateItems':
        await (_db.delete(
          _db.checklistTemplateItems,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tripChecklists':
        await (_db.delete(
          _db.tripChecklists,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tripChecklistSections':
        await (_db.delete(
          _db.tripChecklistSections,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tripChecklistItems':
        await (_db.delete(
          _db.tripChecklistItems,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'preDiveChecklistTemplates':
        await (_db.delete(
          _db.preDiveChecklistTemplates,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'preDiveChecklistTemplateSections':
        await (_db.delete(
          _db.preDiveChecklistTemplateSections,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'preDiveChecklistTemplateItems':
        await (_db.delete(
          _db.preDiveChecklistTemplateItems,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'preDiveSessions':
        await (_db.delete(
          _db.preDiveSessions,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'preDiveSessionSections':
        await (_db.delete(
          _db.preDiveSessionSections,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'preDiveSessionItems':
        await (_db.delete(
          _db.preDiveSessionItems,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'gpsTracks':
        await (_db.delete(
          _db.gpsTracks,
        )..where((t) => t.id.equals(recordId))).go();
        // A delete made on this device evicts the cached LODs itself
        // (deleteTrackProvider); one arriving from a peer has to do it here,
        // or up to three blobs outlive the track until the next local cache
        // sweep (issue #1929).
        await _evictGeometryOf([recordId]);
        return;
      case 'navTracks':
        await (_db.delete(
          _db.navTracks,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'divePlans':
        await (_db.delete(
          _db.divePlans,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'divePlanSeries':
        await (_db.delete(
          _db.divePlanSeries,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveScenarios':
        await (_db.delete(
          _db.diveScenarios,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'divePlanTanks':
        await (_db.delete(
          _db.divePlanTanks,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'divePlanSegments':
        await (_db.delete(
          _db.divePlanSegments,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'divePlanMissions':
        await (_db.delete(
          _db.divePlanMissions,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'divePlanMissionLegs':
        await (_db.delete(
          _db.divePlanMissionLegs,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'divePlanMissionMembers':
        await (_db.delete(
          _db.divePlanMissionMembers,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tags':
        await (_db.delete(_db.tags)..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveTags':
        await (_db.delete(
          _db.diveTags,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveDiveTypes':
        await (_db.delete(
          _db.diveDiveTypes,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveCourses':
        await (_db.delete(
          _db.diveCourses,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveTypes':
        // A custom type's mapping rows go too (issue #2026), as its site
        // type twin's links do below: a row made here concurrently has an
        // id the deleting device never saw, so no tombstone reaches it.
        // Built-ins are seeded on every device, so their rows stay.
        final diveType = await (_db.select(
          _db.diveTypes,
        )..where((t) => t.id.equals(recordId))).getSingleOrNull();
        if (diveType != null && !diveType.isBuiltIn) {
          await (_db.delete(
            _db.siteTypeDiveTypes,
          )..where((t) => t.diveTypeId.equals(recordId))).go();
        }
        await (_db.delete(
          _db.diveTypes,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'siteTypes':
        // The type's links go too, as a cascade would if
        // site_site_types.site_type_id had a foreign key: a link made here
        // concurrently, or whose own tombstone never arrives, must not
        // outlive its type. Local cleanup, not a user delete, so no
        // tombstones are logged (the deleting device logged them).
        // Built-ins are seeded on every device and never synced, so a
        // tombstone naming one is ignored rather than stripping every site.
        if (kBuiltInSiteTypeIds.contains(recordId)) return;
        await (_db.delete(
          _db.siteSiteTypes,
        )..where((t) => t.siteTypeId.equals(recordId))).go();
        // And its dive type mapping rows (issue #2026), for the same reason.
        await (_db.delete(
          _db.siteTypeDiveTypes,
        )..where((t) => t.siteTypeId.equals(recordId))).go();
        await (_db.delete(
          _db.siteTypes,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'siteSiteTypes':
        await (_db.delete(
          _db.siteSiteTypes,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveDiverRoles':
        await (_db.delete(
          _db.diveDiverRoles,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveBuddyRoles':
        await (_db.delete(
          _db.diveBuddyRoles,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'siteTags':
        await (_db.delete(
          _db.siteTags,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentTags':
        await (_db.delete(
          _db.equipmentTags,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'mediaTags':
        await (_db.delete(
          _db.mediaTags,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'documentTags':
        await (_db.delete(
          _db.documentTags,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveCenterTags':
        await (_db.delete(
          _db.diveCenterTags,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'buddyGroups':
        await (_db.delete(
          _db.buddyGroups,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'buddyGroupMembers':
        await (_db.delete(
          _db.buddyGroupMembers,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'buddyTags':
        await (_db.delete(
          _db.buddyTags,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentShares':
        await (_db.delete(
          _db.equipmentShares,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'mediaEquipment':
        await (_db.delete(
          _db.mediaEquipment,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'mediaOwnerLinks':
        await (_db.delete(
          _db.mediaOwnerLinks,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'documentOwnerLinks':
        await (_db.delete(
          _db.documentOwnerLinks,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tripEquipment':
        await (_db.delete(
          _db.tripEquipment,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tripHides':
        await (_db.delete(
          _db.tripHides,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'siteHides':
        await (_db.delete(
          _db.siteHides,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tripShares':
        await (_db.delete(
          _db.tripShares,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'siteShares':
        await (_db.delete(
          _db.siteShares,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentOwnershipEvents':
        await (_db.delete(
          _db.equipmentOwnershipEvents,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentLocations':
        await (_db.delete(
          _db.equipmentLocations,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentLocationMoves':
        await (_db.delete(
          _db.equipmentLocationMoves,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveRoles':
        await (_db.delete(
          _db.diveRoles,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'customCertificationAgencies':
        await (_db.delete(
          _db.customCertificationAgencies,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'customCertificationLevels':
        await (_db.delete(
          _db.customCertificationLevels,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tankPresets':
        await (_db.delete(
          _db.tankPresets,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'weightPresets':
        await (_db.delete(
          _db.weightPresets,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'weightPresetEntries':
        await (_db.delete(
          _db.weightPresetEntries,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentSetIncludes':
        await (_db.delete(
          _db.equipmentSetIncludes,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentSetWeightPresets':
        await (_db.delete(
          _db.equipmentSetWeightPresets,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentSetCylinderConfigs':
        await (_db.delete(
          _db.equipmentSetCylinderConfigs,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveComputers':
        await (_db.delete(
          _db.diveComputers,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveComputerConnections':
        await (_db.delete(
          _db.diveComputerConnections,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'sharedLibraryMemberships':
        await (_db.delete(
          _db.sharedLibraryMemberships,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'librarySiteNotes':
        await (_db.delete(
          _db.librarySiteNotes,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'transmitters':
        await (_db.delete(
          _db.transmitters,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'cylinderFills':
        await (_db.delete(
          _db.cylinderFills,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'connectionMaps':
        await (_db.delete(
          _db.connectionMaps,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'chartPresets':
        await (_db.delete(
          _db.chartPresets,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'savedQueries':
        await (_db.delete(
          _db.savedQueries,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'rules':
        await (_db.delete(_db.rules)..where((t) => t.id.equals(recordId))).go();
        return;
      case 'ruleRuns':
        await (_db.delete(
          _db.ruleRuns,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'ruleRunChanges':
        await (_db.delete(
          _db.ruleRunChanges,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'insightObservationDismissals':
        await (_db.delete(
          _db.insightObservationDismissals,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'speciesCovers':
        await (_db.delete(
          _db.speciesCovers,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'speciesPractice':
        await (_db.delete(
          _db.speciesPractice,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'mediaSmartAlbums':
        await (_db.delete(
          _db.mediaSmartAlbums,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tideRecords':
        await (_db.delete(
          _db.tideRecords,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveHealthRecords':
        await (_db.delete(
          _db.diveHealthRecords,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'settings':
        await (_db.delete(
          _db.settings,
        )..where((t) => t.key.equals(recordId))).go();
        return;
      case 'species':
        await (_db.delete(
          _db.species,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'sightings':
        await (_db.delete(
          _db.sightings,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveProfileEvents':
        await (_db.delete(
          _db.diveProfileEvents,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveSafetyReviews':
        await (_db.delete(
          _db.diveSafetyReviews,
        )..where((t) => t.diveId.equals(recordId))).go();
        return;
      case 'diveSafetyFindings':
        await (_db.delete(
          _db.diveSafetyFindings,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'emergencyChambers':
        await (_db.delete(
          _db.emergencyChambers,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'incidents':
        await (_db.delete(
          _db.incidents,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'manualPressureObservations':
        await (_db.delete(
          _db.manualPressureObservations,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentObservations':
        await (_db.delete(
          _db.equipmentObservations,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'equipmentFindings':
        await (_db.delete(
          _db.equipmentFindings,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'gasSwitches':
        await (_db.delete(
          _db.gasSwitches,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveCustomFields':
        await (_db.delete(
          _db.diveCustomFields,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'importedFiles':
        // Only while nothing here references it: the peer that reclaimed
        // the row cannot know this device still holds a dive pointing at
        // it, and the stored file is the only thing that makes that dive
        // resyncable (issue #478). A row left standing is swept by the
        // next local deletion that orphans it.
        await _importedFileReclaimer.deleteIfUnreferenced(recordId);
        return;
      case 'diveDataSources':
        // A peer can drop one source row without dropping its dive (its own
        // replaceSource re-download), and that row may hold the last
        // reference to the stored import file, so the refcounted sweep runs
        // here too (issue #478).
        await (_db.delete(
          _db.diveDataSources,
        )..where((t) => t.id.equals(recordId))).go();
        await _importedFileReclaimer.reclaimOrphans();
        return;
      case 'siteSpecies':
        await (_db.delete(
          _db.siteSpecies,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'mediaSpecies':
        await (_db.delete(
          _db.mediaSpecies,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'mediaPeople':
        await (_db.delete(
          _db.mediaPeople,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'mediaDiverDismissals':
        await (_db.delete(
          _db.mediaDiverDismissals,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'mediaIdentificationRuns':
        await (_db.delete(
          _db.mediaIdentificationRuns,
        )..where((t) => t.mediaId.equals(recordId))).go();
        return;
      case 'mediaIdentifications':
        await (_db.delete(
          _db.mediaIdentifications,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'mediaIdentificationCrops':
        await (_db.delete(
          _db.mediaIdentificationCrops,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'siteFeatures':
        await (_db.delete(
          _db.siteFeatures,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'csvPresets':
        await (_db.delete(
          _db.csvPresets,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'viewConfigs':
        await (_db.delete(
          _db.viewConfigs,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'fieldPresets':
        await (_db.delete(
          _db.fieldPresets,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'diveProfileSeries':
        await (_db.delete(
          _db.diveProfileSeries,
        )..where((t) => t.id.equals(recordId))).go();
        return;
      case 'tankPressureSeries':
        await (_db.delete(
          _db.tankPressureSeries,
        )..where((t) => t.id.equals(recordId))).go();
        return;
    }
  }

  List<String> _splitCompositeId(String recordId) {
    return recordId.split('|');
  }

  // ============================================================================
  // Export Methods
  // ============================================================================

  Future<List<Map<String, dynamic>>> _exportDivers(String? hlcSince) async {
    final query = _db.select(_db.divers);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    // Divers carry the profile photo BLOB; base64-encode it.
    return rows.map((r) => r.toJson(serializer: _syncBlobSerializer)).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiverSettings(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.diverSettings);
    if (hlcSince != null) {
      // A list arrangement change stamps its own clock, not the row clock
      // (issue #3748), and so does the marine life naming level (issue
      // #5844), so a row is due when any of them has moved past the
      // watermark.
      // A row queued with no new clock is due too: twin rows collapsing
      // move the naming level to the row kept under the clock it was chosen
      // under, which may predate the watermark (issue #5844).
      final pending =
          await (_db.select(_db.syncRecords)..where(
                (r) =>
                    r.entityType.equals('diverSettings') &
                    r.syncStatus.equals('pending'),
              ))
              .map((r) => r.recordId)
              .get();
      query.where(
        (t) =>
            t.hlc.isBiggerThanValue(hlcSince) |
            t.listArrangementHlc.isBiggerThanValue(hlcSince) |
            t.marineLifeNamingLevelHlc.isBiggerThanValue(hlcSince) |
            t.id.isIn(pending),
      );
    }
    final rows = await query.get();
    return rows
        .map((r) => withoutDeviceLocalColumns('diverSettings', r.toJson()))
        .toList();
  }

  Future<List<Map<String, dynamic>>> _exportDives(String? hlcSince) async {
    final query = _db.select(_db.dives);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    // Export via the generated data-class toJson() so the keys are symmetric
    // with Dive.fromJson used on import. A hand-maintained map silently drops
    // fields (e.g. bottomTime, GPS) and breaks cross-device sync.
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveTanks(String? hlcSince) async {
    // Similar to profiles, export for modified dives
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.diveTanks,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.diveTanks).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveEquipment(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.diveEquipment,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.diveEquipment).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Clockless junction: incremental exports key off the parent plan's HLC
  /// (the junction rows have no clock of their own).
  Future<List<Map<String, dynamic>>> _exportDivePlanEquipment(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedPlans = await (_db.select(
        _db.divePlans,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final planIds = modifiedPlans.map((p) => p.id).toSet();
      if (planIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.divePlanEquipment,
      )..where((t) => t.planId.isIn(planIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.divePlanEquipment).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiverWeightEntries(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.diverWeightEntries);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveWeights(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.diveWeights,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.diveWeights).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Child entities of `dive_sites` whose rows follow the site out of the
  /// personal sync when the site belongs to a shared site library (issue #2567).
  /// `siteHides` is not one: a hide is the profile's own preference and
  /// syncs to its other devices; the parent gate drops it on a device that
  /// holds no copy of the site.
  static const Set<String> librarySiteChildEntities = {
    'siteSiteTypes',
    'siteTags',
    'siteSpecies',
    'siteFeatures',
  };

  /// Ids of sites that belong to a shared site library (issue #2567): outside the
  /// personal sync in both directions.
  Future<Set<String>> librarySiteIds() async {
    final memo = _librarySiteIdsMemo;
    if (memo != null) return memo;
    final rows =
        await (_db.selectOnly(_db.diveSites)
              ..addColumns([_db.diveSites.id])
              ..where(_db.diveSites.sharedLibraryId.isNotNull()))
            .get();
    return rows.map((r) => r.read(_db.diveSites.id)!).toSet();
  }

  /// One read of the library site ids per export: set at the start of
  /// [_buildSyncData] and the base export, cleared when they return.
  Set<String>? _librarySiteIdsMemo;

  Future<T> _withLibrarySiteIdsMemo<T>(Future<T> Function() body) async {
    _librarySiteIdsMemo = await librarySiteIds();
    try {
      return await body();
    } finally {
      _librarySiteIdsMemo = null;
    }
  }

  /// Drops the rows of [entityType] that belong to a library site.
  Future<List<Map<String, dynamic>>> _withoutLibrarySiteRows(
    String entityType,
    List<Map<String, dynamic>> rows,
  ) async {
    if (rows.isEmpty) return rows;
    final guarded = await librarySiteIds();
    if (guarded.isEmpty) return rows;
    final key = entityType == 'diveSites' ? 'id' : 'siteId';
    return [
      for (final row in rows)
        if (!guarded.contains(row[key])) row,
    ];
  }

  Future<List<Map<String, dynamic>>> _exportDiveSites(String? hlcSince) async {
    final query = _db.select(_db.diveSites)
      // Library sites never enter the personal sync (issue #2567).
      ..where((t) => t.sharedLibraryId.isNull());
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportEquipment(String? hlcSince) async {
    final query = _db.select(_db.equipment);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportEquipmentSets(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.equipmentSets);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportEquipmentSetGeofences(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.equipmentSetGeofences);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportCylinderConfigs(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.cylinderConfigs);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportCylinderConfigItems(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.cylinderConfigItems);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportQualityFindings(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.qualityFindings);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportMediaSmartAlbums(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.mediaSmartAlbums);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// The rows of [entityType] waiting to be sent, whatever their clock. A row
  /// [applySettlingRows] settled keeps the clock of the values it took, which
  /// can lie below everything this device has published.
  JoinedSelectStatement<HasResultSet, dynamic> _pendingIdsOf(
    String entityType,
  ) => _db.selectOnly(_db.syncRecords)
    ..addColumns([_db.syncRecords.recordId])
    ..where(
      _db.syncRecords.entityType.equals(entityType) &
          _db.syncRecords.syncStatus.isIn(SyncMarkStatus.outgoing),
    );

  Future<List<Map<String, dynamic>>> _exportEquipmentAttributes(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.equipmentAttributes);
    if (hlcSince != null) {
      query.where(
        (t) =>
            t.hlc.isBiggerThanValue(hlcSince) |
            t.id.isInQuery(_pendingIdsOf('equipmentAttributes')),
      );
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportEquipmentComponents(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.equipmentComponents);
    if (hlcSince != null) {
      query.where(
        (t) =>
            t.hlc.isBiggerThanValue(hlcSince) |
            t.id.isInQuery(_pendingIdsOf('equipmentComponents')),
      );
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportCylinderPairings(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.cylinderPairings);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportEquipmentSetItems(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final changedSets = await (_db.select(
        _db.equipmentSets,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final setIds = changedSets.map((s) => s.id).toSet();
      if (setIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.equipmentSetItems,
      )..where((t) => t.setId.isIn(setIds))).get();
      // toJson, not a hand-built pair: the receiver's tombstone guards read
      // updatedAt off this map, so hand-building one keeps the column from
      // ever leaving this device (issue #1728).
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.equipmentSetItems).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportMedia(String? hlcSince) async {
    final query = _db.select(_db.media);
    if (hlcSince != null) {
      // A fact write stamps its group clock, not the row clock (media sync
      // program spec 5.1), so a row is due when either has moved past the
      // watermark.
      query.where(
        (t) =>
            t.hlc.isBiggerThanValue(hlcSince) |
            t.uploadFactsHlc.isBiggerThanValue(hlcSince) |
            t.verifyFactsHlc.isBiggerThanValue(hlcSince),
      );
    }
    final rows = await query.get();
    // Media carries the imageData BLOB; encode it as base64, not a byte array.
    return rows.map((r) => r.toJson(serializer: _syncBlobSerializer)).toList();
  }

  Future<List<Map<String, dynamic>>> _exportBuddies(String? hlcSince) async {
    final query = _db.select(_db.buddies);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    // Buddies carry the profile photo BLOB; base64-encode it.
    return rows.map((r) => r.toJson(serializer: _syncBlobSerializer)).toList();
  }

  Future<List<Map<String, dynamic>>> _exportMediaStores(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.mediaStores);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportMediaEnrichment(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.mediaEnrichment);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportConnectedAccounts(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.connectedAccounts);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportMediaSubscriptions(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.mediaSubscriptions);
    if (hlcSince != null) {
      // NULL-hlc rows are pre-v108 subscriptions the migration left
      // unstamped; a pure hlc > since filter would never export them.
      // Including them in every incremental changeset is safe (few rows,
      // idempotent upsert on apply) and stops once an edit stamps them.
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince) | t.hlc.isNull());
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveBuddies(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.diveBuddies,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.diveBuddies).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// An entry goes out when its own clock moved. One the migration made has
  /// no clock, so it goes along whenever its course changed: a device that
  /// got the course after its own upgrade never made that entry, and would
  /// see only the ones added since (issue #5728). Without a clock it merges
  /// by updatedAt, so it cannot undo an edit made elsewhere.
  Future<List<Map<String, dynamic>>> _exportCourseInstructors(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.courseInstructors);
    if (hlcSince != null) {
      final changedCourses = _db.selectOnly(_db.courses)
        ..addColumns([_db.courses.id])
        ..where(_db.courses.hlc.isBiggerThanValue(hlcSince));
      query.where(
        (t) =>
            t.hlc.isBiggerThanValue(hlcSince) |
            (t.hlc.isNull() & t.courseId.isInQuery(changedCourses)),
      );
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportCertifications(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.certifications);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    // The retired photoFront/photoBack BLOBs stay off the wire (#3502).
    return rows
        .map((r) => withoutDeviceLocalColumns('certifications', r.toJson()))
        .toList();
  }

  Future<List<Map<String, dynamic>>> _exportDocuments(String? hlcSince) async {
    final query = _db.select(_db.documents)
      // Library documents never enter the personal sync (issue #4713).
      ..where((t) => t.sharedLibraryId.isNull());
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    return (await query.get())
        .map((r) => withoutDeviceLocalColumns('documents', r.toJson()))
        .toList();
  }

  /// Pages carry their file as a BLOB; base64-encode it. Selected on the
  /// page's own clock, like diveProfileSeries.
  Future<List<Map<String, dynamic>>> _exportDocumentPages(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.documentPages);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return withoutLibraryDocumentRows('documentPages', [
      for (final r in rows)
        withoutDeviceLocalColumns(
          'documentPages',
          r.toJson(serializer: _syncBlobSerializer),
        ),
    ], await libraryDocumentIds(_db));
  }

  Future<List<Map<String, dynamic>>> _exportCourses(String? hlcSince) async {
    final query = _db.select(_db.courses);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportCourseRequirements(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.courseRequirements);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Clockless junction: delta export rides the PARENT requirement's hlc
  /// (linkDive/unlinkDive bump it), mirroring equipmentSetItems.
  Future<List<Map<String, dynamic>>> _exportCourseRequirementDives(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final changed = await (_db.select(
        _db.courseRequirements,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final requirementIds = changed.map((r) => r.id).toSet();
      if (requirementIds.isEmpty) return [];
      final rows = await (_db.select(
        _db.courseRequirementDives,
      )..where((t) => t.requirementId.isIn(requirementIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.courseRequirementDives).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Site features carry their own hlc (mutable LWW entity), so the delta
  /// filters on the row's clock rather than joining the parent site.
  Future<List<Map<String, dynamic>>> _exportSiteFeatures(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.siteFeatures);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return _withoutLibrarySiteRows(
      'siteFeatures',
      rows.map((r) => r.toJson()).toList(),
    );
  }

  Future<List<Map<String, dynamic>>> _exportServiceRecords(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.serviceRecords);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Built-in kinds are reference data (seeded on every device, undeletable)
  /// and are never exported -- mirrors the built-in dive-types convention.
  Future<List<Map<String, dynamic>>> _exportServiceKinds(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.serviceKinds)
      ..where((t) => t.isBuiltIn.equals(false));
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportServiceSchedules(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.serviceSchedules);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Built-in currency rules are re-seeded identically on every device, so
  /// exporting one publishes nothing. Custom rules, including the
  /// copy-on-write rules that supersede a built-in, are ordinary synced rows.
  Future<List<Map<String, dynamic>>> _exportCertificationCurrencyRules(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.certificationCurrencyRules)
      ..where((t) => t.isBuiltIn.equals(false));
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportCertificationCurrencyPrefs(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.certificationCurrencyPrefs);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportCertificationCurrencyEvents(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.certificationCurrencyEvents);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveCenters(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.diveCenters);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    // Dive centers carry the logo BLOB (v373); base64-encode it.
    return rows.map((r) => r.toJson(serializer: _syncBlobSerializer)).toList();
  }

  /// Rental gear notes ride their center: an incremental export re-sends
  /// the whole note set of every center whose hlc moved, mirroring
  /// [_exportWeightPresetEntries]. A note edited on its own reaches peers
  /// through the pending-children path.
  Future<List<Map<String, dynamic>>> _exportDiveCenterGearNotes(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modified = await (_db.select(
        _db.diveCenters,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final ids = modified.map((c) => c.id).toSet();
      if (ids.isEmpty) return [];
      final rows = await (_db.select(
        _db.diveCenterGearNotes,
      )..where((t) => t.diveCenterId.isIn(ids))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.diveCenterGearNotes).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// The ids of the centres whose clock moved past [hlcSince]: ids only, so
  /// the centres' logos are not read to find them.
  Future<Set<String>> _changedDiveCenterIds(String hlcSince) =>
      (_db.selectOnly(_db.diveCenters)
            ..addColumns([_db.diveCenters.id])
            ..where(_db.diveCenters.hlc.isBiggerThanValue(hlcSince)))
          .map((r) => r.read(_db.diveCenters.id)!)
          .get()
          .then((ids) => ids.toSet());

  /// A centre's prices (v414, issue #5286) ride their centre, as
  /// [_exportDiveCenterGearNotes] does; a price edited on its own reaches
  /// peers through the pending-children path.
  Future<List<Map<String, dynamic>>> _exportDiveCenterPrices(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final ids = await _changedDiveCenterIds(hlcSince);
      if (ids.isEmpty) return [];
      return _childRowsOf(
        ids,
        (chunk) => (_db.select(
          _db.diveCenterPrices,
        )..where((t) => t.diveCenterId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.diveCenterPrices).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// A centre's tag links (v414, issue #5286), gated on the centre's clock
  /// like [_exportDocumentTagRows].
  Future<List<Map<String, dynamic>>> _exportDiveCenterTags(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final ids = await _changedDiveCenterIds(hlcSince);
      if (ids.isEmpty) return [];
      return _childRowsOf(
        ids,
        (chunk) => (_db.select(
          _db.diveCenterTags,
        )..where((t) => t.diveCenterId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.diveCenterTags).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Buddy groups (v451, issue #5814), top-level rows on their own clock.
  Future<List<Map<String, dynamic>>> _exportBuddyGroups(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.buddyGroups);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// The ids of the buddy groups whose clock moved past [hlcSince].
  Future<Set<String>> _changedBuddyGroupIds(String hlcSince) =>
      (_db.selectOnly(_db.buddyGroups)
            ..addColumns([_db.buddyGroups.id])
            ..where(_db.buddyGroups.hlc.isBiggerThanValue(hlcSince)))
          .map((r) => r.read(_db.buddyGroups.id)!)
          .get()
          .then((ids) => ids.toSet());

  /// A group's members (v451, issue #5814) ride their group, as
  /// [_exportDiveCenterPrices] do their centre; a member added on its own
  /// reaches peers through the pending-children path.
  Future<List<Map<String, dynamic>>> _exportBuddyGroupMembers(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final ids = await _changedBuddyGroupIds(hlcSince);
      if (ids.isEmpty) return [];
      return _childRowsOf(
        ids,
        (chunk) => (_db.select(
          _db.buddyGroupMembers,
        )..where((t) => t.groupId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.buddyGroupMembers).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// The ids of the buddies whose clock moved past [hlcSince]: ids only, so
  /// the buddies' photos are not read to find them.
  Future<Set<String>> _changedBuddyIds(String hlcSince) =>
      (_db.selectOnly(_db.buddies)
            ..addColumns([_db.buddies.id])
            ..where(_db.buddies.hlc.isBiggerThanValue(hlcSince)))
          .map((r) => r.read(_db.buddies.id)!)
          .get()
          .then((ids) => ids.toSet());

  /// A buddy's tag links (v451, issue #5814), gated on the buddy's clock
  /// like [_exportDiveCenterTags].
  Future<List<Map<String, dynamic>>> _exportBuddyTags(String? hlcSince) async {
    if (hlcSince != null) {
      final ids = await _changedBuddyIds(hlcSince);
      if (ids.isEmpty) return [];
      return _childRowsOf(
        ids,
        (chunk) => (_db.select(
          _db.buddyTags,
        )..where((t) => t.buddyId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.buddyTags).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportTrips(String? hlcSince) async {
    final query = _db.select(_db.trips);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportLiveaboardDetails(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.liveaboardDetailRecords);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportItineraryDays(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.tripItineraryDays);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportTripDayWeather(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.tripDayWeather);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportTripSiteWishes(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.tripSiteWishes);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// The courses a diver takes on a trip (v520, issue #5913).
  Future<List<Map<String, dynamic>>> _exportTripCourses(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.tripCourses);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// The diver's site type to dive type mapping (v422, issue #2026).
  Future<List<Map<String, dynamic>>> _exportSiteTypeDiveTypes(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.siteTypeDiveTypes);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Trip cost lines (v414, issue #5286) carry their own clock, like
  /// [_exportTripSiteWishes].
  Future<List<Map<String, dynamic>>> _exportTripCosts(String? hlcSince) async {
    final query = _db.select(_db.tripCosts);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// The dives on trip cost lines (v477, issue #5959) go with a changed
  /// line; a changed link also goes on its own (see [_withPendingChildren]).
  Future<List<Map<String, dynamic>>> _exportTripCostDives(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.tripCostDives);
    if (hlcSince != null) {
      query.where(
        (t) => t.tripCostId.isInQuery(
          _db.selectOnly(_db.tripCosts)
            ..addColumns([_db.tripCosts.id])
            ..where(_db.tripCosts.hlc.isBiggerThanValue(hlcSince)),
        ),
      );
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportTripCylinders(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.tripCylinders);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportTripCylinderEvents(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.tripCylinderEvents);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportChecklistTemplates(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.checklistTemplates);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportChecklistTemplateSections(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.checklistTemplateSections);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportChecklistTemplateItems(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.checklistTemplateItems);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportTripChecklists(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.tripChecklists);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportTripChecklistSections(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.tripChecklistSections);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportTripChecklistItems(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.tripChecklistItems);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportPreDiveChecklistTemplates(
    String? hlcSince,
  ) async {
    // Built-ins are re-seeded identically on every device; export custom
    // templates only (mirrors _exportDiveTypes).
    final query = _db.select(_db.preDiveChecklistTemplates)
      ..where((t) => t.isBuiltIn.equals(false));
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportPreDiveChecklistTemplateSections(
    String? hlcSince,
  ) async {
    // Sections of built-in templates are seeded reference data too (issue
    // #3360), same exclusion as _exportPreDiveChecklistTemplateItems.
    final builtinIds = _db.selectOnly(_db.preDiveChecklistTemplates)
      ..addColumns([_db.preDiveChecklistTemplates.id])
      ..where(_db.preDiveChecklistTemplates.isBuiltIn.equals(true));
    final query = _db.select(_db.preDiveChecklistTemplateSections)
      ..where((t) => t.templateId.isNotInQuery(builtinIds));
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportPreDiveChecklistTemplateItems(
    String? hlcSince,
  ) async {
    // Items of built-in templates are seeded alongside their parents and
    // must not export either.
    final builtinIds = _db.selectOnly(_db.preDiveChecklistTemplates)
      ..addColumns([_db.preDiveChecklistTemplates.id])
      ..where(_db.preDiveChecklistTemplates.isBuiltIn.equals(true));
    final query = _db.select(_db.preDiveChecklistTemplateItems)
      ..where((t) => t.templateId.isNotInQuery(builtinIds));
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportPreDiveSessions(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.preDiveSessions);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportPreDiveSessionSections(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.preDiveSessionSections);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportPreDiveSessionItems(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.preDiveSessionItems);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportGpsTracks(String? hlcSince) async {
    final query = _db.select(_db.gpsTracks);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    // gps_tracks carries the points BLOB; encode it as base64, not a byte
    // array (same as media/certifications).
    return rows.map((r) => r.toJson(serializer: _syncBlobSerializer)).toList();
  }

  Future<List<Map<String, dynamic>>> _exportNavTracks(String? hlcSince) async {
    final query = _db.select(_db.navTracks);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    // nav_tracks carries the points BLOB; encode it as base64, like
    // gps_tracks.points.
    return rows.map((r) => r.toJson(serializer: _syncBlobSerializer)).toList();
  }

  /// The stored size, in bytes, of the packed sample/route blobs an
  /// incremental changeset would carry above [hlcSince] (everything when it
  /// is null).
  ///
  /// The changeset export builds its whole payload in memory, base64 and
  /// `jsonEncode` alive at once, which the base path deliberately avoids by
  /// streaming to a temp file. These are the entities whose rows carry a
  /// large blob AND can all move at once: the v182 migration stamps every
  /// packed profile/pressure row with one freshly issued HLC, so the first
  /// changeset after that upgrade would otherwise select the entire packed
  /// corpus into a single unstreamed payload -- and an imported nav_tracks
  /// route (or several) carries its own large `points` blob the same way.
  /// [ChangesetWriter] asks this first and publishes a streamed base instead
  /// when the answer is too big.
  ///
  /// `length()` on a blob column reads the record header, not the payload,
  /// so this costs a scan of a few small tables and no blob reads.
  Future<int> pendingSeriesBlobBytes(String? hlcSince) async {
    const blobColumnsByTable = {
      'dive_profile_series': ['samples'],
      'tank_pressure_series': ['samples'],
      // A route carries its original file next to its points (issue #4231),
      // which moves in the same delta.
      'nav_tracks': ['points', 'source_file'],
      // Document pages run up to 10 MB each (issue #2613): a burst of scans
      // must trip the streamed-base fallback rather than build one giant
      // in-memory delta.
      'document_pages': ['bytes'],
    };
    var total = 0;
    for (final entry in blobColumnsByTable.entries) {
      final table = entry.key;
      // Guarded per table and column: _assertProfileSeriesSchema and
      // _assertNavTracksSchema wait for each table's foreign key parents,
      // so a partially built database can reach a publish without one, or
      // with an older table that lacks a later column.
      final present = {
        for (final c
            in await _db.customSelect("PRAGMA table_info('$table')").get())
          c.read<String>('name'),
      };
      final columns = [
        for (final column in entry.value)
          if (present.contains(column)) column,
      ];
      if (columns.isEmpty) continue;
      final length = columns
          .map((column) => 'COALESCE(LENGTH($column), 0)')
          .join(' + ');
      final row = await _db
          .customSelect(
            'SELECT COALESCE(SUM($length), 0) AS n FROM $table'
            '${hlcSince == null ? '' : ' WHERE hlc > ?'}',
            variables: hlcSince == null
                ? const []
                : [Variable<String>(hlcSince)],
          )
          .getSingle();
      total += row.read<int>('n');
    }
    return total;
  }

  Future<List<Map<String, dynamic>>> _exportDiveProfileSeries(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.diveProfileSeries);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    // The packed samples BLOB rides as base64, like gps_tracks.points.
    return rows.map((r) => r.toJson(serializer: _syncBlobSerializer)).toList();
  }

  Future<List<Map<String, dynamic>>> _exportTankPressureSeries(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.tankPressureSeries);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson(serializer: _syncBlobSerializer)).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDivePlans(String? hlcSince) async {
    final query = _db.select(_db.divePlans);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDivePlanSeries(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.divePlanSeries);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveScenarios(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.diveScenarios);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDivePlanTanks(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.divePlanTanks);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDivePlanSegments(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.divePlanSegments);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDivePlanMissions(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.divePlanMissions);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDivePlanMissionLegs(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.divePlanMissionLegs);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDivePlanMissionMembers(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.divePlanMissionMembers);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportTags(String? hlcSince) async {
    final query = _db.select(_db.tags);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveTags(String? hlcSince) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.diveTags,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.diveTags).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveDiveTypes(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.diveDiveTypes,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.diveDiveTypes).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// A role junction's rows (v272, issue #1221), gated on the parent dive's
  /// clock like [_exportDiveDiveTypes]. [select] reads the junction rows of
  /// the given dives, or every row when passed null (a full export).
  Future<List<Map<String, dynamic>>> _exportDiveRoleRows<R extends DataClass>(
    String? hlcSince,
    Future<List<R>> Function(List<String>? diveIds) select,
  ) async {
    if (hlcSince == null) {
      return [for (final row in await select(null)) row.toJson()];
    }
    final diveIds = await _diveIdsModifiedSince(hlcSince);
    if (diveIds.isEmpty) return [];
    return _childRowsOf(diveIds, select);
  }

  Future<List<Map<String, dynamic>>> _exportDiveCourses(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final diveIds = await _diveIdsModifiedSince(hlcSince);
      if (diveIds.isEmpty) return [];
      final rows = await (_db.select(
        _db.diveCourses,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.diveCourses).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<Set<String>> _diveIdsModifiedSince(String hlcSince) async {
    final rows =
        await (_db.selectOnly(_db.dives)
              ..addColumns([_db.dives.id])
              ..where(_db.dives.hlc.isBiggerThanValue(hlcSince)))
            .get();
    return {for (final r in rows) r.read(_db.dives.id)!};
  }

  Future<List<Map<String, dynamic>>> _exportDiveTypes(String? hlcSince) async {
    // Built-in dive types are re-seeded identically on every device at first
    // launch and cannot be edited, so syncing them only risks cross-device
    // ID collisions and payload bloat. Export custom types only.
    final query = _db.select(_db.diveTypes)
      ..where((t) => t.isBuiltIn.equals(false));
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveRoles(String? hlcSince) async {
    // Built-in dive roles are re-seeded identically on every device, so
    // syncing them only risks collisions and payload bloat. Custom only.
    final query = _db.select(_db.diveRoles)
      ..where((t) => t.isBuiltIn.equals(false));
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Custom certification agencies (issue #690). Every row is user data;
  /// these tables hold no built-ins.
  Future<List<Map<String, dynamic>>> _exportCustomCertificationAgencies(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.customCertificationAgencies);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Custom certification levels (issue #690).
  Future<List<Map<String, dynamic>>> _exportCustomCertificationLevels(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.customCertificationLevels);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportTankPresets(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.tankPresets);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportWeightPresets(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.weightPresets);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Weight-preset entries have no hlc of their own; an incremental export
  /// re-sends the whole entry set of every preset whose hlc moved, mirroring
  /// [_exportDiveWeights] under dives.
  Future<List<Map<String, dynamic>>> _exportWeightPresetEntries(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modified = await (_db.select(
        _db.weightPresets,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final ids = modified.map((p) => p.id).toSet();
      if (ids.isEmpty) return [];
      final rows = await (_db.select(
        _db.weightPresetEntries,
      )..where((t) => t.presetId.isIn(ids))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.weightPresetEntries).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// What a set carries besides gear (issue #4525). Like the set's items,
  /// an incremental export re-sends the whole list of every set whose hlc
  /// moved; a row edited on its own reaches peers through its pending mark.
  Future<List<Map<String, dynamic>>> _exportEquipmentSetIncludes(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final ids = await _setIdsModifiedSince(hlcSince);
      if (ids.isEmpty) return [];
      final rows = await (_db.select(
        _db.equipmentSetIncludes,
      )..where((t) => t.setId.isIn(ids))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.equipmentSetIncludes).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// What a set carries besides gear (issue #4525). Like the set's items,
  /// an incremental export re-sends the whole list of every set whose hlc
  /// moved; a row edited on its own reaches peers through its pending mark.
  Future<List<Map<String, dynamic>>> _exportEquipmentSetWeightPresets(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final ids = await _setIdsModifiedSince(hlcSince);
      if (ids.isEmpty) return [];
      final rows = await (_db.select(
        _db.equipmentSetWeightPresets,
      )..where((t) => t.setId.isIn(ids))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.equipmentSetWeightPresets).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// What a set carries besides gear (issue #4525). Like the set's items,
  /// an incremental export re-sends the whole list of every set whose hlc
  /// moved; a row edited on its own reaches peers through its pending mark.
  Future<List<Map<String, dynamic>>> _exportEquipmentSetCylinderConfigs(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final ids = await _setIdsModifiedSince(hlcSince);
      if (ids.isEmpty) return [];
      final rows = await (_db.select(
        _db.equipmentSetCylinderConfigs,
      )..where((t) => t.setId.isIn(ids))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.equipmentSetCylinderConfigs).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Ids of the equipment sets whose clock moved past [hlcSince].
  Future<Set<String>> _setIdsModifiedSince(String hlcSince) async {
    final modified = await (_db.select(
      _db.equipmentSets,
    )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
    return modified.map((s) => s.id).toSet();
  }

  Future<List<Map<String, dynamic>>> _exportDiveComputers(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.diveComputers);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows
        .map((r) => withoutDeviceLocalColumns('diveComputers', r.toJson()))
        .toList();
  }

  /// Dive computer connections (v279, issue #3106): their own clock, and
  /// this device's address and last use stripped, like [_exportDiveComputers].
  Future<List<Map<String, dynamic>>> _exportDiveComputerConnections(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.diveComputerConnections);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows
        .map(
          (r) =>
              withoutDeviceLocalColumns('diveComputerConnections', r.toJson()),
        )
        .toList();
  }

  /// Shared site library memberships (v289, issue #2567), incremental by hlc.
  Future<List<Map<String, dynamic>>> _exportSharedLibraryMemberships(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.sharedLibraryMemberships);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Private notes on shared site library sites (v289, issue #2567),
  /// incremental by hlc.
  Future<List<Map<String, dynamic>>> _exportLibrarySiteNotes(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.librarySiteNotes);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportTransmitters(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.transmitters);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportCylinderFills(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.cylinderFills);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Named dive profile chart presets (v620, issue #5504), on their own
  /// clock.
  Future<List<Map<String, dynamic>>> _exportChartPresets(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.chartPresets);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportConnectionMaps(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.connectionMaps);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportSavedQueries(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.savedQueries);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportRules(String? hlcSince) async {
    final query = _db.select(_db.rules);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportRuleRuns(String? hlcSince) async {
    final query = _db.select(_db.ruleRuns);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportRuleRunChanges(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.ruleRunChanges);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Nullable columns where null means "never held a value" rather than a
  /// choice (v262, issue #2948): a device adopts its own old pref into such a
  /// column. A peer that has none carries no choice, so its null must not
  /// clear the value this device holds. An account's location (v293, issue
  /// #3482) is never cleared once written: a peer that has none yet has
  /// simply not seen it. Nor is the account id it signed in to (v457): a
  /// peer that has none has simply not recorded it.
  static const Map<String, Set<String>> _nullMeansUnsetKeys = {
    // profileZoomTimeOnly (v389, issue #5069) pairs with the viewport
    // choice and follows the same rule, as does the marine life naming level
    // (v456, issue #5844).
    'diverSettings': {
      'pscrRatio',
      'profileMetricsFollowViewport',
      'profileZoomTimeOnly',
      'marineLifeNamingLevel',
    },
    'connectedAccounts': {'location', 'providerAccountId'},
    'mediaStores': {'accountId'},
  };

  /// [data] without the [_nullMeansUnsetKeys] it carries as null, so
  /// [_withLocalForOmitted] keeps this device's value for them.
  static Map<String, dynamic> _withoutUnsetNulls(
    String entityType,
    Map<String, dynamic> data,
  ) {
    final keys = _nullMeansUnsetKeys[entityType];
    if (keys == null) return data;
    bool unsetNull(String key) => keys.contains(key) && data[key] == null;
    if (!data.keys.any(unsetNull)) return data;
    return {
      for (final entry in data.entries)
        if (!unsetNull(entry.key)) entry.key: entry.value,
    };
  }

  Future<List<Map<String, dynamic>>> _exportInsightObservationDismissals(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.insightObservationDismissals);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportSpeciesCovers(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.speciesCovers);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportSpeciesPractice(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.speciesPractice);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportTideRecords(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.tideRecords,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.tideRecords).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Apple Health readings (issue #637) travel with their dive, as tide
  /// records do; a record marked pending is added by [_withPendingChildren].
  Future<List<Map<String, dynamic>>> _exportDiveHealthRecords(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.diveHealthRecords,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.diveHealthRecords).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportSettings(String? hlcSince) async {
    final query = _db.select(_db.settings);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows
        .where((r) => !deviceLocalSettingsKeys.contains(r.key))
        .map((r) => r.toJson())
        .toList();
  }

  Future<List<Map<String, dynamic>>> _exportSpecies(String? hlcSince) async {
    // Built-in species come from a bundled asset re-seeded on every device,
    // so an untouched one has no value in shipping. A diver can edit (or
    // reset) a built-in, though, and every edit path stamps an hlc where the
    // seed never does: those rows travel so the change reaches every device
    // (issue #3669). Built-ins use stable bundled ids, so they land on the
    // peer's own copy of the row.
    final query = _db.select(_db.species)
      ..where((t) => t.isBuiltIn.equals(false) | t.hlc.isNotNull());
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportSightings(String? hlcSince) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.sightings,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.sightings).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveCustomFields(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.diveCustomFields,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.diveCustomFields).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Unlike `dive_data_sources`, which rides its dive's `hlc` and exports
  /// as a child of modified dives, a stored import file is a top-level
  /// entity with a clock of its own: storing it does not touch the dive, so
  /// gating on the dive would keep the bytes out of every changeset
  /// (issue #478).
  Future<List<Map<String, dynamic>>> _exportImportedFiles(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.importedFiles);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    // Carries the file's BLOB; base64-encode it.
    return rows.map((r) => r.toJson(serializer: _syncBlobSerializer)).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveDataSources(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.diveDataSources,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      // Carries rawData/rawFingerprint BLOBs; base64-encode them.
      return rows
          .map((r) => r.toJson(serializer: _syncBlobSerializer))
          .toList();
    }
    final rows = await _db.select(_db.diveDataSources).get();
    // Carries rawData/rawFingerprint BLOBs; base64-encode them.
    return rows.map((r) => r.toJson(serializer: _syncBlobSerializer)).toList();
  }

  Future<List<Map<String, dynamic>>> _exportSiteTypes(String? hlcSince) async {
    // Built-in site types are seeded identically on every device and cannot
    // be edited; export custom types only, as _exportDiveTypes does.
    final query = _db.select(_db.siteTypes)
      ..where((t) => t.isBuiltIn.equals(false));
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Site type links, gated on the parent site's clock like
  /// [_exportSiteSpecies]; a changed link travels on its own pending mark.
  Future<List<Map<String, dynamic>>> _exportSiteSiteTypes(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedSites =
          await (_db.select(_db.diveSites)..where(
                (t) =>
                    t.hlc.isBiggerThanValue(hlcSince) &
                    t.sharedLibraryId.isNull(),
              ))
              .get();
      final siteIds = modifiedSites.map((s) => s.id).toSet();
      if (siteIds.isEmpty) return [];

      return _childRowsOf(
        siteIds,
        (chunk) => (_db.select(
          _db.siteSiteTypes,
        )..where((t) => t.siteId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.siteSiteTypes).get();
    return _withoutLibrarySiteRows(
      'siteSiteTypes',
      rows.map((r) => r.toJson()).toList(),
    );
  }

  /// Site tag links, gated like [_exportSiteSiteTypes].
  Future<List<Map<String, dynamic>>> _exportSiteTags(String? hlcSince) async {
    if (hlcSince != null) {
      final modifiedSites =
          await (_db.select(_db.diveSites)..where(
                (t) =>
                    t.hlc.isBiggerThanValue(hlcSince) &
                    t.sharedLibraryId.isNull(),
              ))
              .get();
      final siteIds = modifiedSites.map((s) => s.id).toSet();
      if (siteIds.isEmpty) return [];

      return _childRowsOf(
        siteIds,
        (chunk) => (_db.select(
          _db.siteTags,
        )..where((t) => t.siteId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.siteTags).get();
    return _withoutLibrarySiteRows(
      'siteTags',
      rows.map((r) => r.toJson()).toList(),
    );
  }

  /// Equipment tag links (v219, issue #1942), gated on the parent item's
  /// clock like [_exportSiteTags]. A changed link travels on its own pending
  /// mark, never by re-stamping the item.
  Future<List<Map<String, dynamic>>> _exportEquipmentTags(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedItems = await (_db.select(
        _db.equipment,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final itemIds = modifiedItems.map((e) => e.id).toSet();
      if (itemIds.isEmpty) return [];

      return _childRowsOf(
        itemIds,
        (chunk) => (_db.select(
          _db.equipmentTags,
        )..where((t) => t.equipmentId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.equipmentTags).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Media tag links (v309, issue #1970), gated on the parent media row's
  /// clock like [_exportEquipmentTags]. A changed link travels on its own
  /// pending mark, never by re-stamping the photo.
  Future<List<Map<String, dynamic>>> _exportMediaTags(String? hlcSince) async {
    if (hlcSince != null) {
      // Ids only: a media row can carry a signature's image bytes.
      final ids =
          await (_db.selectOnly(_db.media)
                ..addColumns([_db.media.id])
                ..where(_db.media.hlc.isBiggerThanValue(hlcSince)))
              .map((r) => r.read(_db.media.id)!)
              .get()
              .then((ids) => ids.toSet());
      if (ids.isEmpty) return [];

      return _childRowsOf(
        ids,
        (chunk) => (_db.select(
          _db.mediaTags,
        )..where((t) => t.mediaId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.mediaTags).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Gear linked to photos (v395, issue #5046), gated on the photo's clock
  /// like [_exportMediaTags]. A changed link travels on its own pending
  /// mark, never by re-stamping the photo.
  Future<List<Map<String, dynamic>>> _exportMediaEquipment(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      // Ids only: a media row can carry a signature's image bytes.
      final ids =
          await (_db.selectOnly(_db.media)
                ..addColumns([_db.media.id])
                ..where(_db.media.hlc.isBiggerThanValue(hlcSince)))
              .map((r) => r.read(_db.media.id)!)
              .get()
              .then((ids) => ids.toSet());
      if (ids.isEmpty) return [];

      return _childRowsOf(
        ids,
        (chunk) => (_db.select(
          _db.mediaEquipment,
        )..where((t) => t.mediaId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.mediaEquipment).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// The records a photo or video belongs to (v433, issue #5272), gated on
  /// the photo's clock like [_exportMediaEquipment]. A link made or removed
  /// travels on its own pending mark, never by re-stamping the photo.
  Future<List<Map<String, dynamic>>> _exportMediaOwnerLinks(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      // Ids only: a media row can carry a signature's image bytes.
      final ids =
          await (_db.selectOnly(_db.media)
                ..addColumns([_db.media.id])
                ..where(_db.media.hlc.isBiggerThanValue(hlcSince)))
              .map((r) => r.read(_db.media.id)!)
              .get()
              .then((ids) => ids.toSet());
      if (ids.isEmpty) return [];

      return _childRowsOf(
        ids,
        (chunk) => (_db.select(
          _db.mediaOwnerLinks,
        )..where((t) => t.mediaId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.mediaOwnerLinks).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// The records a document is filed under (v433, issue #5272), gated on
  /// the document's clock; a shared library document's links stay off the
  /// personal wire, as its tags do.
  Future<List<Map<String, dynamic>>> _exportDocumentOwnerLinks(
    String? hlcSince,
  ) async {
    final List<Map<String, dynamic>> rows;
    if (hlcSince != null) {
      final ids =
          await (_db.selectOnly(_db.documents)
                ..addColumns([_db.documents.id])
                ..where(_db.documents.hlc.isBiggerThanValue(hlcSince)))
              .map((r) => r.read(_db.documents.id)!)
              .get()
              .then((ids) => ids.toSet());
      if (ids.isEmpty) return [];
      rows = await _childRowsOf(
        ids,
        (chunk) => (_db.select(
          _db.documentOwnerLinks,
        )..where((t) => t.documentId.isIn(chunk))).get(),
      );
    } else {
      rows = [
        for (final r in await _db.select(_db.documentOwnerLinks).get())
          r.toJson(),
      ];
    }
    return withoutLibraryDocumentRows(
      'documentOwnerLinks',
      rows,
      await libraryDocumentIds(_db),
    );
  }

  /// Document tag links (v309, issue #1970), gated on the parent document's
  /// clock like [_exportEquipmentTags].
  Future<List<Map<String, dynamic>>> _exportDocumentTags(
    String? hlcSince,
  ) async => withoutLibraryDocumentRows(
    'documentTags',
    await _exportDocumentTagRows(hlcSince),
    await libraryDocumentIds(_db),
  );

  Future<List<Map<String, dynamic>>> _exportDocumentTagRows(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final ids =
          await (_db.selectOnly(_db.documents)
                ..addColumns([_db.documents.id])
                ..where(_db.documents.hlc.isBiggerThanValue(hlcSince)))
              .map((r) => r.read(_db.documents.id)!)
              .get()
              .then((ids) => ids.toSet());
      if (ids.isEmpty) return [];

      return _childRowsOf(
        ids,
        (chunk) => (_db.select(
          _db.documentTags,
        )..where((t) => t.documentId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.documentTags).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Equipment shares (v234, issue #2046), gated on the parent item's clock
  /// like [_exportEquipmentTags].
  Future<List<Map<String, dynamic>>> _exportEquipmentShares(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final itemIds = await _equipmentModifiedSince(hlcSince);
      if (itemIds.isEmpty) return [];
      return _childRowsOf(
        itemIds,
        (chunk) => (_db.select(
          _db.equipmentShares,
        )..where((t) => t.equipmentId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.equipmentShares).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Packed gear (v248, issue #2338), gated on the parent trip's clock like
  /// [_exportEquipmentTags] is on the item's. A changed link travels on its
  /// own pending mark, never by re-stamping the trip.
  Future<List<Map<String, dynamic>>> _exportTripEquipment(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final trips = await (_db.select(
        _db.trips,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final tripIds = trips.map((t) => t.id).toSet();
      if (tripIds.isEmpty) return [];
      return _childRowsOf(
        tripIds,
        (chunk) => (_db.select(
          _db.tripEquipment,
        )..where((t) => t.tripId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.tripEquipment).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Hidden shared trips (v250, issue #2594), gated on the parent trip's
  /// clock like [_exportTripEquipment]. A hide travels on its own pending
  /// mark, never by re-stamping the trip.
  Future<List<Map<String, dynamic>>> _exportTripHides(String? hlcSince) async {
    if (hlcSince != null) {
      final trips = await (_db.select(
        _db.trips,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final tripIds = trips.map((t) => t.id).toSet();
      if (tripIds.isEmpty) return [];
      return _childRowsOf(
        tripIds,
        (chunk) => (_db.select(
          _db.tripHides,
        )..where((t) => t.tripId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.tripHides).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// As [_exportTripHides], for hidden shared sites.
  Future<List<Map<String, dynamic>>> _exportSiteHides(String? hlcSince) async {
    if (hlcSince != null) {
      final sites = await (_db.select(
        _db.diveSites,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final siteIds = sites.map((s) => s.id).toSet();
      if (siteIds.isEmpty) return [];
      return _childRowsOf(
        siteIds,
        (chunk) => (_db.select(
          _db.siteHides,
        )..where((t) => t.siteId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.siteHides).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// The profiles a trip is shared with (v311, issue #2151), gated on the
  /// parent trip's clock like [_exportTripEquipment]. A share travels on its
  /// own pending mark, never by re-stamping the trip.
  Future<List<Map<String, dynamic>>> _exportTripShares(String? hlcSince) async {
    if (hlcSince != null) {
      final trips = await (_db.select(
        _db.trips,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final tripIds = trips.map((t) => t.id).toSet();
      if (tripIds.isEmpty) return [];
      return _childRowsOf(
        tripIds,
        (chunk) => (_db.select(
          _db.tripShares,
        )..where((t) => t.tripId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.tripShares).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// As [_exportTripShares], for the profiles a site is shared with.
  Future<List<Map<String, dynamic>>> _exportSiteShares(String? hlcSince) async {
    if (hlcSince != null) {
      final sites = await (_db.select(
        _db.diveSites,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final siteIds = sites.map((s) => s.id).toSet();
      if (siteIds.isEmpty) return [];
      return _childRowsOf(
        siteIds,
        (chunk) => (_db.select(
          _db.siteShares,
        )..where((t) => t.siteId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.siteShares).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Equipment share and ownership events (v234, issue #2046), gated on the
  /// parent item's clock like [_exportEquipmentTags].
  Future<List<Map<String, dynamic>>> _exportEquipmentOwnershipEvents(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final itemIds = await _equipmentModifiedSince(hlcSince);
      if (itemIds.isEmpty) return [];
      return _childRowsOf(
        itemIds,
        (chunk) => (_db.select(
          _db.equipmentOwnershipEvents,
        )..where((t) => t.equipmentId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.equipmentOwnershipEvents).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportEquipmentLocations(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.equipmentLocations);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Equipment location moves (v268), gated on the parent item's clock like
  /// [_exportEquipmentOwnershipEvents]; a move edited on its own rides in
  /// through the pending children.
  Future<List<Map<String, dynamic>>> _exportEquipmentLocationMoves(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final itemIds = await _equipmentModifiedSince(hlcSince);
      if (itemIds.isEmpty) return [];
      return _childRowsOf(
        itemIds,
        (chunk) => (_db.select(
          _db.equipmentLocationMoves,
        )..where((t) => t.equipmentId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.equipmentLocationMoves).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Ids of equipment rows whose clock is past [hlcSince].
  Future<Set<String>> _equipmentModifiedSince(String hlcSince) async {
    final modifiedItems = await (_db.select(
      _db.equipment,
    )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
    return modifiedItems.map((e) => e.id).toSet();
  }

  Future<List<Map<String, dynamic>>> _exportSiteSpecies(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedSites =
          await (_db.select(_db.diveSites)..where(
                (t) =>
                    t.hlc.isBiggerThanValue(hlcSince) &
                    t.sharedLibraryId.isNull(),
              ))
              .get();
      final siteIds = modifiedSites.map((s) => s.id).toSet();
      if (siteIds.isEmpty) return [];

      return _childRowsOf(
        siteIds,
        (chunk) => (_db.select(
          _db.siteSpecies,
        )..where((t) => t.siteId.isIn(chunk))).get(),
      );
    }
    final rows = await _db.select(_db.siteSpecies).get();
    return _withoutLibrarySiteRows(
      'siteSpecies',
      rows.map((r) => r.toJson()).toList(),
    );
  }

  /// Rows of a clockless child table for [parentIds], fetched in chunks so
  /// a large changeset (every photo modified since the cursor, say) cannot
  /// overflow SQLite's bound-variable limit in one `IN (...)`.
  Future<List<Map<String, dynamic>>> _childRowsOf<R extends DataClass>(
    Set<String> parentIds,
    Future<List<R>> Function(List<String> chunk) select,
  ) async {
    const idChunk = 900;
    final ids = parentIds.toList();
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < ids.length; i += idChunk) {
      final end = i + idChunk < ids.length ? i + idChunk : ids.length;
      for (final r in await select(ids.sublist(i, end))) {
        out.add(r.toJson());
      }
    }
    return out;
  }

  /// `media_species` carries its own clock since v195, so an incremental
  /// export filters on the tag's `hlc`; a full export ships the table.
  ///
  /// It rode the parent `media.hlc` until then, which silently dropped every
  /// tag: tagging a photo does not edit the photo, so the parent clock never
  /// advanced past the peer watermark and the tag reached other devices only
  /// on a full base publish (issue #1638). Tags written before v195 have a
  /// NULL `hlc` (and `NULL > watermark` is not true, so they would never
  /// publish); `SyncRepository.backfillMissingHlc` stamps them at the start
  /// of the next sync.
  Future<List<Map<String, dynamic>>> _exportMediaSpecies(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.mediaSpecies);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// `media_people` (v326, issue #1745) carries its own clock from its first
  /// write, so an incremental export filters on the tag's `hlc` like
  /// [_exportMediaSpecies]; a full export ships the table.
  Future<List<Map<String, dynamic>>> _exportMediaPeople(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.mediaPeople);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Found divers not to be asked about (v462, issue #5887), on their own
  /// clock.
  Future<List<Map<String, dynamic>>> _exportMediaDiverDismissals(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.mediaDiverDismissals);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Marine life runs (v381, issue #4876), on their own clock.
  Future<List<Map<String, dynamic>>> _exportMediaIdentificationRuns(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.mediaIdentificationRuns);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson(serializer: _syncBlobSerializer)).toList();
  }

  /// Marine life identifications: due when the row clock or the decision
  /// clock has moved past the watermark, since a decision stamps only its
  /// own clock (SyncFactGroups.identificationDecision).
  Future<List<Map<String, dynamic>>> _exportMediaIdentifications(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.mediaIdentifications);
    if (hlcSince != null) {
      query.where(
        (t) =>
            t.hlc.isBiggerThanValue(hlcSince) |
            t.decisionHlc.isBiggerThanValue(hlcSince),
      );
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson(serializer: _syncBlobSerializer)).toList();
  }

  /// The crops of named identifications, written once each.
  Future<List<Map<String, dynamic>>> _exportMediaIdentificationCrops(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.mediaIdentificationCrops);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson(serializer: _syncBlobSerializer)).toList();
  }

  Future<List<Map<String, dynamic>>> _exportCsvPresets(String? hlcSince) async {
    final query = _db.select(_db.csvPresets);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportViewConfigs(
    String? hlcSince,
  ) async {
    final query = _db.select(_db.viewConfigs);
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportFieldPresets(
    String? hlcSince,
  ) async {
    // Built-in field presets are re-seeded per diver on every device; export
    // only user-created presets.
    final query = _db.select(_db.fieldPresets)
      ..where((t) => t.isBuiltIn.equals(false));
    if (hlcSince != null) {
      query.where((t) => t.hlc.isBiggerThanValue(hlcSince));
    }
    final rows = await query.get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveProfileEvents(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.diveProfileEvents,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.diveProfileEvents).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveSafetyReviews(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.diveSafetyReviews,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.diveSafetyReviews).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportDiveSafetyFindings(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.diveSafetyFindings,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.diveSafetyFindings).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportEmergencyChambers(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final rows = await (_db.select(
        _db.emergencyChambers,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.emergencyChambers).get();
    return rows.map((r) => r.toJson()).toList();
  }

  /// Findings carry no hlc; the repository bumps the parent equipment row
  /// on every write, so an incremental export follows that clock.
  Future<List<Map<String, dynamic>>> _exportEquipmentFindings(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modified = await (_db.select(
        _db.equipment,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final ids = modified.map((e) => e.id).toSet();
      if (ids.isEmpty) return [];
      final rows = await (_db.select(
        _db.equipmentFindings,
      )..where((t) => t.equipmentId.isIn(ids))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.equipmentFindings).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportManualPressureObservations(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final rows = await (_db.select(
        _db.manualPressureObservations,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.manualPressureObservations).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportEquipmentObservations(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final rows = await (_db.select(
        _db.equipmentObservations,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.equipmentObservations).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportIncidents(String? hlcSince) async {
    if (hlcSince != null) {
      final rows = await (_db.select(
        _db.incidents,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.incidents).get();
    return rows.map((r) => r.toJson()).toList();
  }

  Future<List<Map<String, dynamic>>> _exportGasSwitches(
    String? hlcSince,
  ) async {
    if (hlcSince != null) {
      final modifiedDives = await (_db.select(
        _db.dives,
      )..where((t) => t.hlc.isBiggerThanValue(hlcSince))).get();
      final diveIds = modifiedDives.map((d) => d.id).toSet();
      if (diveIds.isEmpty) return [];

      final rows = await (_db.select(
        _db.gasSwitches,
      )..where((t) => t.diveId.isIn(diveIds))).get();
      return rows.map((r) => r.toJson()).toList();
    }
    final rows = await _db.select(_db.gasSwitches).get();
    return rows.map((r) => r.toJson()).toList();
  }

  // ============================================================================
  // Default Value Helpers
  // ============================================================================

  /// Cached (jsonKey, fill) pairs per entity type: one entry for every
  /// non-nullable column of the entity's table whose schema-level default can
  /// be reconstructed at replay time (a primitive [Constant]). Built lazily
  /// from the live table metadata so new columns are covered without touching
  /// this file.
  final Map<String, List<MapEntry<String, Object? Function()>>>
  _schemaDefaultFills = {};

  /// Cached JSON keys of every column a synced row of each entity type
  /// carries, so [_withLocalForOmitted] can tell a full row from a partial
  /// one without a read. Empty for a type with no table here.
  final Map<String, Set<String>> _rowKeys = {};

  /// Device-local columns [deleteAllRecords] read before a replace-adopt
  /// cleared their table, by entity type and record id. The refill consumes
  /// an entry when its row comes back, so this device keeps its own values.
  final Map<String, Map<String, Map<String, dynamic>>> _adoptKeptDeviceLocal =
      {};

  /// The device-local columns ([deviceLocalSyncColumns]) of [entityType]'s
  /// rows on this device, by record id; every row when [ids] is null.
  Future<Map<String, Map<String, dynamic>>> _deviceLocalValuesHere(
    String entityType, [
    Iterable<String>? ids,
  ]) async {
    final keys = deviceLocalSyncColumns[entityType];
    if (keys == null) return const {};
    // Read through the entity's own table, so a new entry in
    // deviceLocalSyncColumns needs no code here. Every listed table is keyed
    // by a text id; the test that reads every entry fails on one that is not.
    final table = _syncTableFor(entityType);
    final idColumn = table.columnsByName['id']! as GeneratedColumn<String>;
    final query = _db.select(table);
    if (ids != null) query.where((_) => idColumn.isIn(ids));
    final rows = [
      for (final row in await query.get()) (row as DataClass).toJson(),
    ];
    return {
      for (final row in rows)
        row['id'] as String: {for (final key in keys) key: row[key]},
    };
  }

  /// Forgets what [deleteAllRecords] remembered for a replace-adopt's refill.
  /// The adopt calls this once the refill is done, so a row that comes back
  /// in a later sync is new to this device and takes the column defaults.
  void endAdoptRefill() => _adoptKeptDeviceLocal.clear();

  /// Fills each device-local column of [records] with this device's value:
  /// the row it holds, else what a replace-adopt cleared, else nothing (a row
  /// new here takes the column default). Stripping the wire values is not
  /// enough on its own: [_buildRowKeys] leaves these columns out, so
  /// [_withLocalForOmitted] would not refill them and the full-row upsert
  /// would write their defaults over this device's values.
  Future<List<Map<String, dynamic>>> _withDeviceLocalFromHere(
    String entityType,
    List<Map<String, dynamic>> records,
  ) async {
    if (!deviceLocalSyncColumns.containsKey(entityType)) return records;
    final ids = {
      for (final record in records) ?syncRecordId(entityType, record),
    };
    if (ids.isEmpty) return records;
    final here = await _deviceLocalValuesHere(entityType, ids);
    final kept = _adoptKeptDeviceLocal[entityType];
    final filled = <Map<String, dynamic>>[];
    for (final record in records) {
      final id = syncRecordId(entityType, record);
      final values = id == null ? null : (here[id] ?? kept?.remove(id));
      filled.add(values == null ? record : {...record, ...values});
    }
    return filled;
  }

  /// Issue #3356. A checklist row from a peer below v336 lands in its trip's
  /// default checklist ([withCurrentWireKeys]), which this device may not
  /// hold: the trip may have had nothing to migrate here, or be new here.
  /// The row is created unstamped, like the migration's own, so the next sync
  /// publishes it, and its id is deterministic, so every device that creates
  /// it creates the same row.
  Future<void> _ensureLegacyDefaultChecklists(
    String entityType,
    List<Map<String, dynamic>> records,
  ) async {
    final tripIds = {
      for (final record in records) ?legacyChecklistTripId(entityType, record),
    };
    if (tripIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.batch(
      (b) => b.insertAll(_db.tripChecklists, [
        for (final tripId in tripIds)
          TripChecklistsCompanion.insert(
            id: defaultTripChecklistId(tripId),
            tripId: tripId,
            name: kDefaultTripChecklistName,
            createdAt: now,
            updatedAt: now,
          ),
      ], mode: InsertMode.insertOrIgnore),
    );
  }

  /// Fills each key [records] omit from the row this device already holds
  /// for the same record (#2553), before [_withSchemaDefaults] would fill
  /// it with the column default. A peer on an older build omits every
  /// column its schema lacks, and the default would overwrite the value the
  /// diver set here. A record new to this device keeps the gap, so the
  /// default still fills it there.
  ///
  /// Only partial rows cost a read: same-version peers send full rows, and
  /// the merge overlays its winners before they get here.
  Future<List<Map<String, dynamic>>> _withLocalForOmitted(
    String entityType,
    List<Map<String, dynamic>> records,
  ) async {
    final keys = _rowKeys.putIfAbsent(
      entityType,
      () => _buildRowKeys(entityType),
    );
    if (keys.isEmpty) return records;
    final partialIds = <String>{
      for (final record in records)
        if (!keys.every(record.containsKey)) ?syncRecordId(entityType, record),
    };
    if (partialIds.isEmpty) return records;
    final local = await fetchRecords(entityType, partialIds);
    if (local.isEmpty) return records;
    return [
      for (final record in records)
        overlayOntoLocal(
          entityType,
          record,
          local[syncRecordId(entityType, record)],
        ),
    ];
  }

  Set<String> _buildRowKeys(String entityType) {
    // [_upsertGearJunction] routes on whether the wire carried a clock, and
    // writes only what the wire carried, so a missing key already keeps the
    // local value there. Filling the clock in would hide the signal.
    if (_gearJunctions.contains(entityType)) return const {};
    final TableInfo<Table, dynamic> table;
    try {
      table = _syncTableFor(entityType);
    } on ArgumentError {
      // The inbound-only legacy sample entities have no table here.
      return const {};
    }
    return {for (final column in table.$columns) columnJsonKey(column.name)}
      ..removeAll(deviceLocalSyncColumns[entityType] ?? const <String>{});
  }

  static const Set<String> _gearJunctions = {
    'diveEquipment',
    'divePlanEquipment',
    'equipmentSetItems',
  };

  /// Issue #2030. A diver_settings row from a peer older than v263 carries
  /// no `distanceUnit`. [_withLocalForOmitted] already kept this device's
  /// value for a row it holds; for a row new here, derive the unit from the
  /// payload's own depth unit before [_withSchemaDefaults] fills the column
  /// default, so a feet diver's settings do not arrive in kilometres.
  static Map<String, dynamic> _withDerivedDistanceUnit(
    String entityType,
    Map<String, dynamic> data,
  ) {
    if (entityType != 'diverSettings' || data['distanceUnit'] != null) {
      return data;
    }
    return {
      ...data,
      'distanceUnit': data['depthUnit'] == 'feet' ? 'miles' : 'kilometers',
    };
  }

  /// Hydrates missing (or explicitly null) non-nullable columns in [data]
  /// with their schema defaults before the generated `fromJson` runs (#858).
  ///
  /// A record exported before a schema change lacks the newer columns, and
  /// Drift's `fromJson` does a straight cast per column -- `null` where a
  /// non-nullable `bool`/`int`/`String` is expected throws, which permanently
  /// blocked library adoption (the only path that replays full changeset
  /// history through `fromJson`). Filling the column's own default mirrors
  /// what the `ALTER TABLE ... DEFAULT` migration produced for that row on
  /// the exporting device, so this is a faithful reconstruction, not a guess.
  Map<String, dynamic> _withSchemaDefaults(
    String entityType,
    Map<String, dynamic> data,
  ) {
    final fills = _schemaDefaultFills.putIfAbsent(
      entityType,
      () => _buildSchemaDefaultFills(entityType),
    );
    if (fills.isEmpty) return data;
    Map<String, dynamic>? patched;
    for (final fill in fills) {
      if (data[fill.key] != null) continue;
      final value = fill.value();
      if (value == null) continue;
      (patched ??= Map.of(data))[fill.key] = value;
    }
    return patched ?? data;
  }

  List<MapEntry<String, Object? Function()>> _buildSchemaDefaultFills(
    String entityType,
  ) {
    final TableInfo<Table, dynamic> table;
    try {
      table = _syncTableFor(entityType);
    } on ArgumentError {
      // upsertRecord silently ignores unknown entity types; mirror that.
      return const [];
    }
    final fills = <MapEntry<String, Object? Function()>>[];
    for (final column in table.$columns) {
      if (column.$nullable) continue;
      final defaultValue = column.defaultValue;
      if (defaultValue is! Constant<Object>) continue;
      final value = defaultValue.value;
      // Primitive constants only: they match the wire format for plain and
      // enum columns, and cover every replay-relevant column -- SQLite
      // requires a constant DEFAULT to add a NOT NULL column, so a column
      // that old records can be missing always has one. Non-constant SQL
      // defaults (e.g. currentDateAndTime) can't be evaluated here and keep
      // today's behavior.
      if (value is bool || value is num || value is String) {
        fills.add(MapEntry(columnJsonKey(column.name), () => value));
      }
    }
    return fills;
  }

  /// Applies default values for DiverSettings fields that may be missing
  /// from older sync data or incomplete conflict records.
  /// Defensive back-compat for the entities most recently added to SyncData:
  /// if a peer ever ships a partial record missing `createdAt`/`updatedAt`,
  /// fall back to "now" rather than letting Drift's strict `fromJson` throw
  /// when it sees `null` where `int` was expected. The new entities all use
  /// Unix-milliseconds for their timestamp columns.
  Map<String, dynamic> _withTimestampDefaults(Map<String, dynamic> data) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return {'createdAt': now, 'updatedAt': now, 'importedAt': now, ...data};
  }

  Map<String, dynamic> _applyDiverSettingDefaults(Map<String, dynamic> data) {
    final merged = {
      // Unit settings
      'depthUnit': 'meters',
      'temperatureUnit': 'celsius',
      'pressureUnit': 'bar',
      'volumeUnit': 'liters',
      'weightUnit': 'kilograms',
      'altitudeUnit': 'meters',
      'gasConsumptionDisplay': 'both',
      // Issue #828. Added in v155; seed it so a payload from a pre-v155 peer
      // hydrates to the documented default rather than null.
      'gasModel': 'real',
      // Issue #1041. v144's visibility columns were never given defaults
      // here; this one is, so a payload from a pre-v150 peer hydrates to the
      // documented default instead of null.
      'coordinateFormat': 'decimalDegrees',
      // Time/Date format settings
      'timeFormat': 'twelveHour',
      'dateFormat': 'mmmDYYYY',
      // Issue #4232. Added in v343; a payload from an older peer hydrates to
      // automatic, the column default.
      'firstDayOfWeek': 'auto',
      // Theme
      'themeMode': 'system',
      'themePreset': 'submersion',
      // Color accents. Non-nullable bools added in v135; seed payloads
      // predating the columns so fromJson hydrates instead of throwing.
      'accentNavIcons': false,
      'accentSectionHeaders': false,
      'accentListIcons': false,
      // Locale (language preference: 'system', 'en', 'es', 'fr', etc.)
      'locale': 'system',
      // Defaults
      'defaultDiveType': 'recreational',
      'defaultTankVolume': 12.0,
      'defaultStartPressure': 200.0,
      'defaultTankPreset': 'al80',
      'applyDefaultTankToImports': false,
      'suggestRegulatorFromLastDive': true,
      // Decompression settings
      'gfLow': 50,
      'gfHigh': 85,
      'ppO2MaxWorking': 1.4,
      'ppO2MaxDeco': 1.6,
      'cnsWarningThreshold': 80,
      'ascentRateWarning': 9.0,
      'ascentRateCritical': 12.0,
      'showCeilingOnProfile': true,
      'showAscentRateColors': false,
      'showNdlOnProfile': true,
      'lastStopDepth': 3.0,
      'decoStopIncrement': 3.0,
      'ascentGasSet': 0,
      'o2Narcotic': true,
      'endLimit': 30.0,
      'useDiveComputerCnsData': false,
      'defaultNdlSource': 1,
      'defaultTtsSource': 1,
      'defaultCnsSource': 1,
      // Appearance settings
      'showDepthColoredDiveCards': false,
      'cardColorAttribute': 'none',
      'cardColorGradientPreset': 'ocean',
      'cardColorGradientStart': null,
      'cardColorGradientEnd': null,
      // Tissue visualization settings
      'tissueColorScheme': 'classic',
      'tissueVizMode': 'heatMap',
      'showMapBackgroundOnDiveCards': false,
      'showPhotoBackgroundOnDiveCards': false,
      'cardPhotoOverlayDark': 0.6,
      'cardPhotoOverlayLight': 0.6,
      'groupTripsInDiveList': false,
      'autoTagImports': true,
      'downloadsFollowComputerOwner': true,
      'omitUnusedOcGases': false,
      'showMapBackgroundOnSiteCards': false,
      'showCountryFlags': true,
      'showDiveCountryFlags': true,
      'showBuddyCountryFlags': true,
      'showTripCountryFlags': true,
      'showDiveCenterCountryFlags': true,
      'autoTripCover': true,
      // Dive profile markers
      'showMaxDepthMarker': true,
      'showPressureThresholdMarkers': false,
      'pinProfileOnScroll': true,
      // v458: whether the diver arranged the Dive Details cards.
      'diveDetailOrderCustomised': false,
      // List view modes
      'diveListViewMode': 'detailed',
      'siteListViewMode': 'detailed',
      'tripListViewMode': 'detailed',
      'equipmentListViewMode': 'detailed',
      'buddyListViewMode': 'detailed',
      'diveCenterListViewMode': 'detailed',
      // v262: seed them so payloads predating the columns hydrate.
      'certificationListViewMode': 'detailed',
      'courseListViewMode': 'detailed',
      // Map style
      'mapStyle': 'openStreetMap',
      // Auto site matching sensitivity
      'siteMatchSensitivity': 'balanced',
      'autoAssignSiteOnDownload': true,
      'usePhoneLocationForSite': true,
      // Dive profile chart defaults
      'defaultRightAxisMetric': 'temperature',
      'defaultShowTemperature': true,
      'defaultShowPressure': true,
      'defaultShowHeartRate': false,
      'defaultShowSac': false,
      'defaultShowEvents': true,
      'defaultShowPpO2': false,
      'defaultShowPpN2': false,
      'defaultShowPpHe': false,
      'defaultShowGasDensity': false,
      'defaultShowGf': false,
      'defaultShowSurfaceGf': false,
      'defaultShowMeanDepth': false,
      'defaultShowTts': false,
      'defaultShowCns': false,
      'defaultShowOtu': false,
      'defaultShowGasSwitchMarkers': true,
      'defaultShowGasTimeline': false,
      // v161: seed it so payloads predating the column hydrate instead of
      // throwing in DiverSetting.fromJson.
      'defaultShowO2CellMv': false,
      // v366: seed it so payloads predating the column hydrate instead of
      // throwing in DiverSetting.fromJson (issue #4530).
      'defaultShowCounterdiffusion': false,
      // v370: seed it so payloads predating the column hydrate instead of
      // throwing in DiverSetting.fromJson (issue #4593).
      'defaultShowBuoyancy': false,
      // v379: the three Avelo profile lines (issue #4664).
      'defaultShowAveloBuoyancy': false,
      'defaultShowAveloGasRemaining': false,
      'defaultShowComputerRmv': false,
      // v177: GTR settings; seed them so payloads predating the columns
      // hydrate instead of throwing in DiverSetting.fromJson.
      'defaultShowGtr': false,
      'defaultGtrSource': 1,
      'gtrReservePressure': 50.0,
      // v264: seed it so payloads predating the column hydrate instead of
      // throwing in DiverSetting.fromJson (issue #2939).
      'defaultShowLateGasSwitches': true,
      // v166: seed it so payloads predating the column hydrate instead of
      // throwing in DiverSetting.fromJson (issue #1187).
      'placeNameLanguage': 'en',
      // Dive profile default-visible metrics. Non-nullable bool added in v91;
      // seed it so payloads predating the column hydrate instead of throwing in
      // DiverSetting.fromJson.
      'defaultShowAscentRateLine': false,
      // Non-nullable bool added in v96; seed payloads predating the column.
      'defaultShowPhotoMarkers': true,
      // v113: seed it so payloads predating the column hydrate instead of
      // throwing in DiverSetting.fromJson.
      'cnsCalculationMethod': 'shearwater',
      // v133: non-nullable columns; seed them so payloads predating the
      // columns hydrate instead of throwing in DiverSetting.fromJson.
      'showDecoStopsOnProfile': true,
      'defaultDecoStopSource': 1,
      // additional non-nullable
      'safetyReviewEnabled': true,
      'noFlyPreset': 'standard',
      // v202: non-nullable; seed them so payloads predating the columns
      // hydrate instead of throwing in DiverSetting.fromJson.
      'coldWaterThresholdC': 10.0,
      'deepDiveThresholdM': 30.0,
      'highO2ThresholdPercent': 40.0,
      'notificationsEnabled': true,
      'serviceReminderDays': '[7, 14, 30]',
      'reminderTime': '09:00',
      'tripServiceLeadDays': 14,
      // v281: seed it so payloads predating the column hydrate instead of
      // throwing in DiverSetting.fromJson (issue #3251).
      'trendGapCollapseMonths': 12,
      // v480: the same, for the checklist pause re-check (issue #6075).
      'checklistRecheckMinutes': 10,
      'showDataSourceBadges': true,
      'showModeledBuoyancy': true,
      'showProfilePanelInTableView': true,
      'showDetailsPaneDives': false,
      'showDetailsPaneSites': false,
      'showDetailsPaneBuddies': false,
      'showDetailsPaneTrips': false,
      'showDetailsPaneEquipment': false,
      'showDetailsPaneDiveCenters': false,
      'showDetailsPaneCertifications': false,
      'showDetailsPaneCourses': false,
      // Override with actual data (existing values take precedence)
      ...data,
    };
    // Backward compat: old exports have showDepthColoredDiveCards but not
    // cardColorAttribute. If the old boolean is true and no new key was
    // provided, infer depth coloring.
    if (merged['cardColorAttribute'] == 'none' &&
        data['showDepthColoredDiveCards'] == true &&
        !data.containsKey('cardColorAttribute')) {
      merged['cardColorAttribute'] = 'depth';
    }
    // A pre-170 peer spells the value as a unit. withCurrentWireKeys moved
    // the key; the value still needs the lane it meant.
    merged['gasConsumptionDisplay'] = currentGasConsumptionLane(
      merged['gasConsumptionDisplay'],
    );
    return merged;
  }
}

/// Captures the single digest a chunked SHA-256 conversion emits at close.
/// Mirrors the sink in base_part_file_sink.dart (crypto does not export
/// AccumulatorSink).
class _Sha256DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
