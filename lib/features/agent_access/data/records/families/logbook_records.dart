import 'package:submersion/core/query/names/name_index.dart';
import 'package:submersion/features/agent_access/data/documents/logbook_documents.dart';
import 'package:submersion/features/agent_access/data/documents/plan_documents.dart';
import 'package:submersion/features/agent_access/data/documents/track_documents.dart';
import 'package:submersion/features/agent_access/data/records/families/plan_record_loads.dart';
import 'package:submersion/features/agent_access/data/records/record_entity.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/records/record_scope.dart';
import 'package:submersion/features/connections/domain/entities/saved_connection_map.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/divers/data/repositories/diver_weight_entry_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/gps_log/domain/entities/gps_track.dart';
import 'package:submersion/features/media/domain/entities/media_smart_album.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/query/domain/entities/saved_query.dart';
import 'package:submersion/features/rules/domain/entities/rule.dart';
import 'package:submersion/features/safety/domain/entities/emergency_info.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/universal_import/data/csv/presets/csv_preset.dart';

/// The records that stand alone: documents, incidents, plans, rules, tracks,
/// computers and the views a diver has saved.
List<RecordEntry> logbookEntries(RecordRepositories r) => [
  RecordEntity<PreDiveSession>(
    name: 'pre_dive_sessions',
    table: 'pre_dive_sessions',
    scope: ownedOrNull(),
    orderBy: 'r0.started_at DESC',
    load: (ids, _) => loadEach(ids, r.preDiveSessions.getSessionById),
    document: preDiveSessionDocument,
    summaryKeys: const ['template_name', 'started_at', 'status', 'dive_id'],
    blocks: {
      'items': (session, _) async => {
        'sections': [
          for (final s in await r.preDiveSessions.getSectionsForSession(
            session.id,
          ))
            preDiveSessionSectionDocument(s),
        ],
        'items': [
          for (final i in await r.preDiveSessions.getItemsForSession(
            session.id,
          ))
            preDiveSessionItemDocument(i),
        ],
      },
    },
  ),
  // Each item of a run, for its state to be written one at a time.
  childEntity<PreDiveSessionItem>(
    r,
    name: 'pre_dive_session_items',
    table: 'pre_dive_session_items',
    scope: viaParent('pre_dive_sessions', 'session_id', ownedOrNull()),
    parentColumn: 'session_id',
    orderBy: 'r0.session_id, r0.sort_order',
    idOf: (i) => i.id,
    byParents: (sessions) =>
        eachParent(sessions, r.preDiveSessions.getItemsForSession),
    document: preDiveSessionItemDocument,
    summaryKeys: const ['session_id', 'title', 'state'],
  ),
  RecordEntity<Incident>(
    name: 'incidents',
    table: 'incidents',
    scope: ownedOrNull(),
    orderBy: 'r0.occurred_at DESC',
    load: (ids, _) => loadEach(ids, r.incidents.getIncidentById),
    document: incidentDocument,
    summaryKeys: const ['occurred_time', 'category', 'severity', 'dive_id'],
  ),
  RecordEntity<EmergencyChamber>(
    name: 'emergency_chambers',
    table: 'emergency_chambers',
    scope: ownedOrNull(),
    orderBy: 'r0.name COLLATE NOCASE',
    load: (ids, load) async => byId(
      await r.emergencyChambers.getUserChambers(diverId: load.diverId),
      (c) => c.id,
    ),
    document: emergencyChamberDocument,
    summaryKeys: const ['name', 'country', 'phone'],
  ),
  RecordEntity<SavedQuery>(
    name: 'saved_queries',
    table: 'saved_queries',
    scope: ownedOrNull(),
    orderBy: 'r0.subject, r0.sort_order, r0.name',
    load: (ids, _) => loadEach(ids, r.savedQueries.getById),
    document: savedQueryDocument,
    summaryKeys: const ['subject', 'name'],
  ),
  // The planner lists the diver's own plans and the ones no profile owns
  // (issue #4074). Each with where its dive stands in the log (issue #4203).
  RecordEntity<LoggedPlan>(
    name: 'dive_plans',
    table: 'dive_plans',
    scope: ownedOrNull(),
    orderBy: 'r0.updated_at DESC',
    load: (ids, _) => loadLoggedPlans(r, ids),
    document: (p) => divePlanDocument(p.plan, logged: p.logged),
    summaryKeys: const [
      'name',
      'mode',
      'start_date_time',
      'linked_dive_id',
      'log_state',
    ],
  ),
  // A saved repetitive series, listed as its plans are: its plans carry its
  // diver.
  RecordEntity<LoggedSeries>(
    name: 'dive_plan_series',
    table: 'dive_plan_series',
    scope: ownedOrNull(),
    orderBy: 'r0.updated_at DESC',
    load: (ids, _) => loadLoggedSeries(r, ids),
    document: (s) => divePlanSeriesDocument(s.series, logged: s.logged),
    summaryKeys: const ['name', 'followed_dive_id'],
  ),
  RecordEntity<Document>(
    name: 'documents',
    table: 'documents',
    scope: owned(),
    orderBy: 'r0.title COLLATE NOCASE',
    load: (ids, _) => loadEach(ids, r.documents.getById),
    document: documentDocument,
    summaryKeys: const ['title', 'type', 'issuer', 'expiry_date'],
    blocks: {
      'pages': (document, _) async => [
        for (final p in await r.documents.getPages(
          document.id,
          withBytes: false,
        ))
          documentPageDocument(p),
      ],
    },
  ),
  RecordEntity<Rule>(
    name: 'rules',
    table: 'rules',
    scope: owned(),
    orderBy: 'r0.subject, r0.sort_order, r0.name',
    // The document carries the stored JSON, so no name needs resolving.
    load: (ids, _) =>
        loadEach(ids, (id) => r.rules.getById(id, names: NameIndex.empty)),
    document: ruleDocument,
    summaryKeys: const ['subject', 'name', 'enabled'],
  ),
  RecordEntity<MediaSmartAlbum>(
    name: 'smart_albums',
    table: 'media_smart_albums',
    scope: everyone(),
    orderBy: 'r0.sort_order, r0.name',
    load: (ids, _) async => byId(await r.smartAlbums.getAll(), (a) => a.id),
    document: smartAlbumDocument,
    summaryKeys: const ['name'],
  ),
  RecordEntity<SavedConnectionMap>(
    name: 'connection_maps',
    table: 'connection_maps',
    scope: owned(),
    orderBy: 'r0.sort_order, r0.name',
    load: (ids, load) async =>
        byId(await r.connectionMaps.getAll(load.diverId), (m) => m.id),
    document: connectionMapDocument,
    summaryKeys: const ['name'],
  ),
  RecordEntity<CsvPreset>(
    name: 'csv_presets',
    table: 'csv_presets',
    scope: everyone(),
    orderBy: 'r0.name COLLATE NOCASE',
    load: (ids, _) async =>
        byId(await r.csvPresets.getAllPresets(), (p) => p.id),
    document: csvPresetDocument,
    summaryKeys: const ['name'],
  ),
  RecordEntity<DiveComputer>(
    name: 'dive_computers',
    table: 'dive_computers',
    scope: owned(),
    orderBy: 'r0.name COLLATE NOCASE',
    load: (ids, _) => loadEach(ids, r.computers.getComputerById),
    document: diveComputerDocument,
    summaryKeys: const ['name', 'manufacturer', 'model', 'dive_count'],
  ),
  RecordEntity<DiverWeightEntry>(
    name: 'weight_entries',
    table: 'diver_weight_entries',
    scope: owned(),
    orderBy: DiverWeightEntryRepository.newestFirstSql('r0'),
    load: (ids, load) async => byId(
      await r.weightEntries.getEntriesForDiver(load.diverId),
      (e) => e.id,
    ),
    document: weightEntryDocument,
    summaryKeys: const ['measured_at', 'weight_kg'],
  ),
  RecordEntity<NavTrack>(
    name: 'nav_tracks',
    table: 'nav_tracks',
    scope: ownedOrNull(),
    parentColumn: 'dive_id',
    orderBy: 'r0.start_time DESC',
    load: (ids, load) => loadEach(
      ids,
      (id) => r.navTracks.getById(
        id,
        includePoints: load.include.contains('points'),
      ),
    ),
    document: navTrackDocument,
    summaryKeys: const ['name', 'dive_id', 'start_time', 'point_count'],
    blocks: {
      'points': (track, load) async => navTrackPointsDocument(
        track.points,
        load.profileOffset,
        load.profileLimit,
      ),
    },
  ),
  RecordEntity<GpsTrack>(
    name: 'gps_tracks',
    table: 'gps_tracks',
    scope: everyone(),
    orderBy: 'r0.start_time DESC',
    load: (ids, load) => loadEach(
      ids,
      (id) => r.gpsTracks.getTrack(
        id,
        includePoints: load.include.contains('points'),
      ),
    ),
    document: gpsTrackDocument,
    summaryKeys: const ['name', 'start_time', 'point_count'],
    blocks: {
      'points': (track, load) async => gpsTrackPointsDocument(
        track.points,
        load.profileOffset,
        load.profileLimit,
      ),
    },
  ),
];
