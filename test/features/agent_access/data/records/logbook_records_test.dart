import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide CsvPreset;
import 'package:submersion/features/connections/data/repositories/connection_map_repository.dart';
import 'package:submersion/features/connections/domain/views/map_spec.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart' as log;
import 'package:submersion/features/divers/data/repositories/diver_weight_entry_repository.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/gps_log/domain/entities/gps_track.dart';
import 'package:submersion/features/gps_log/domain/track_point_codec.dart';
import 'package:submersion/features/media/data/repositories/media_smart_album_repository.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/nav_track/data/repositories/nav_track_repository.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track_point.dart';
import 'package:submersion/features/nav_track/domain/nav_track_point_codec.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_series_repository.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/stored_series.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_session_repository.dart';
import 'package:submersion/features/query/data/repositories/saved_query_repository.dart';
import 'package:submersion/features/rules/data/repositories/rule_repository.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/safety/data/repositories/emergency_chamber_repository.dart';
import 'package:submersion/features/safety/data/repositories/incident_repository.dart';
import 'package:submersion/features/universal_import/data/csv/presets/csv_preset.dart';
import 'package:submersion/features/universal_import/data/repositories/csv_preset_repository.dart';

import '../../../../helpers/test_database.dart';
import 'record_harness.dart';

void main() {
  late AppDatabase db;
  late RecordHarness h;
  const t = kSeedTime;

  setUp(() async {
    db = await setUpTestDatabase();
    h = RecordHarness(db);
    await seedTwoDivers(db);
    for (final (id, owner) in [
      ('a', kDiverA),
      ('b', kDiverB),
      ('none', null),
    ]) {
      await db
          .into(db.incidents)
          .insert(
            IncidentsCompanion.insert(
              id: 'inc-$id',
              occurredAt: t,
              category: 'equipment',
              severity: 'minor',
              narrative: 'Free flow',
              createdAt: t,
              updatedAt: t,
              diverId: Value(owner),
            ),
          );
      await db
          .into(db.emergencyChambers)
          .insert(
            EmergencyChambersCompanion.insert(
              id: 'chamber-$id',
              name: 'Chamber',
              country: 'Belize',
              phone: '+501',
              createdAt: t,
              updatedAt: t,
              diverId: Value(owner),
            ),
          );
      await db
          .into(db.savedQueries)
          .insert(
            SavedQueriesCompanion.insert(
              id: 'q-$id',
              subject: 'dives',
              name: 'Deep',
              queryJson: '{"version":1}',
              createdAt: t,
              updatedAt: t,
              diverId: Value(owner),
            ),
          );
      await db
          .into(db.preDiveSessions)
          .insert(
            PreDiveSessionsCompanion.insert(
              id: 'pre-$id',
              templateName: 'Boat',
              startedAt: t,
              createdAt: t,
              updatedAt: t,
              diverId: Value(owner),
            ),
          );
      await db
          .into(db.preDiveSessionItems)
          .insert(
            PreDiveSessionItemsCompanion.insert(
              id: 'pre-item-$id',
              sessionId: 'pre-$id',
              title: 'Tank',
              createdAt: t,
              updatedAt: t,
            ),
          );
    }
    for (final (id, owner) in [('a', kDiverA), ('b', kDiverB)]) {
      await db
          .into(db.documents)
          .insert(
            DocumentsCompanion.insert(
              id: 'doc-$id',
              diverId: Value(owner),
              type: 'insurance',
              createdAt: t,
              updatedAt: t,
              title: const Value('Policy'),
              referenceNumber: const Value('REF-1'),
              emergencyPhone: const Value('+1 800'),
            ),
          );
      await db
          .into(db.documentPages)
          .insert(
            DocumentPagesCompanion.insert(
              id: 'page-$id',
              documentId: 'doc-$id',
              pageIndex: 0,
              fileName: 'p.pdf',
              mimeType: 'application/pdf',
              sizeBytes: 3,
              bytes: Uint8List.fromList([1, 2, 3]),
              createdAt: t,
              updatedAt: t,
            ),
          );
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion.insert(
              id: 'pc-$id',
              name: 'Teric',
              createdAt: t,
              updatedAt: t,
              diverId: Value(owner),
              bluetoothAddress: const Value('AA:BB'),
              lastDiveFingerprint: const Value('fp'),
            ),
          );
      await db
          .into(db.diverWeightEntries)
          .insert(
            DiverWeightEntriesCompanion.insert(
              id: 'kg-$id',
              diverId: owner,
              measuredAt: t,
              weightKg: 80,
              createdAt: t,
              updatedAt: t,
            ),
          );
      await db
          .into(db.navTracks)
          .insert(
            NavTracksCompanion.insert(
              id: 'nav-$id',
              source: 'seacraft_enc',
              startTime: t,
              endTime: t + 1000,
              pointCount: 0,
              points: encodeNavTrackPoints(const []),
              createdAt: t,
              updatedAt: t,
              diverId: Value(owner),
              maxDepth: const Value(20),
            ),
          );
    }
    await db
        .into(db.gpsTracks)
        .insert(
          GpsTracksCompanion.insert(
            id: 'gps',
            startTime: t,
            createdAt: t,
            updatedAt: t,
            name: const Value('Boat day'),
          ),
        );
    await db
        .into(db.divePlans)
        .insert(
          DivePlansCompanion.insert(
            id: 'plan',
            name: 'Reef plan',
            createdAt: t,
            updatedAt: t,
          ),
        );
  });
  tearDown(tearDownTestDatabase);

  Future<Set<String>> listed(String entity) async =>
      (await h.list(entity)).toSet();

  group('documents', () {
    test('a document lists page metadata and no bytes', () async {
      final doc = (await h.one('documents', 'doc-a', include: ['pages']))!;
      expect(doc['reference_number'], 'REF-1');
      expect(doc['emergency_phone'], '+1 800');
      final page = (doc['pages'] as List).cast<Map>().single;
      expect(page['file_name'], 'p.pdf');
      expect(page['size_bytes'], 3);
      expect(page.keys, isNot(contains('bytes')));
    });

    test('another profile\'s document is missing', () async {
      expect(await h.one('documents', 'doc-b'), isNull);
    });

    test('scope matches getAllForDiver', () async {
      final expected = {
        for (final x in await DocumentRepository().getAllForDiver(kDiverA))
          x.document.id,
      };
      expect(await listed('documents'), expected);
    });
  });

  group('dive computers', () {
    test(
      'a dive computer leaves out its Bluetooth address and fingerprint',
      () async {
        final doc = (await h.one('dive_computers', 'pc-a'))!;
        expect(doc['name'], 'Teric');
        expect(doc.keys, isNot(contains('bluetooth_address')));
        expect(doc.keys, isNot(contains('last_dive_fingerprint')));
      },
    );

    test('scope matches getAllComputers', () async {
      final expected = {
        for (final x in await DiveComputerRepository().getAllComputers(
          diverId: kDiverA,
        ))
          x.id,
      };
      expect(await listed('dive_computers'), expected);
    });
  });

  group('plans', () {
    test('a plan carries tanks and segments', () async {
      final doc = (await h.one('dive_plans', 'plan'))!;
      expect(doc['name'], 'Reef plan');
      expect(doc['tanks'], isEmpty);
      expect(doc['segments'], isEmpty);
      expect(doc['linked_dive_id'], isNull);
    });

    test('a plan another profile owns stays with it, as the planner lists it '
        '(#4074)', () async {
      await db
          .into(db.divePlans)
          .insert(
            DivePlansCompanion.insert(
              id: 'b-plan',
              name: 'B plan',
              createdAt: t,
              updatedAt: t,
              diverId: const Value(kDiverB),
            ),
          );
      final planner = await DivePlanRepository().getAllPlanSummaries(
        diverId: kDiverA,
      );
      expect(await listed('dive_plans'), {for (final x in planner) x.id});
      expect(await listed('dive_plans'), {'plan'});
      expect(await h.one('dive_plans', 'b-plan'), isNull);
      expect(await h.one('dive_plans', 'b-plan', diverId: kDiverB), isNotNull);
    });

    test('a saved series lists its dives in order', () async {
      await DivePlanSeriesRepository().saveSeries(
        StoredSeries(
          id: 'series',
          name: 'Reef day',
          diverId: kDiverB,
          dives: [
            StoredSeriesDive(
              plan: domain.DivePlan(
                id: 'dive-a',
                name: 'Reef day',
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026),
              ),
              name: 'Wreck',
            ),
            StoredSeriesDive(
              plan: domain.DivePlan(
                id: 'dive-b',
                name: 'Reef day',
                surfaceInterval: const Duration(hours: 1),
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026),
              ),
            ),
          ],
        ),
      );

      // Read by its owner alone, as the planner lists it (#4074).
      expect(await h.one('dive_plan_series', 'series'), isNull);
      final doc = (await h.one(
        'dive_plan_series',
        'series',
        diverId: kDiverB,
      ))!;
      expect(doc['name'], 'Reef day');
      final dives = (doc['dives']! as List).cast<Map<String, Object?>>();
      expect(dives.map((d) => d['plan_id']), ['dive-a', 'dive-b']);
      expect(dives.first['name'], 'Wreck');
      expect(dives.last['surface_interval_s'], 3600);
    });

    group('log state', () {
      final when = DateTime.utc(2026, 11, 14, 9);

      Future<void> linkPlan(String planId, String? diveId) async {
        await db
            .into(db.divePlans)
            .insert(
              DivePlansCompanion.insert(
                id: planId,
                name: planId,
                createdAt: t,
                updatedAt: t,
                linkedDiveId: Value(diveId),
              ),
            );
      }

      Future<void> logDive(String id, {required bool planned}) async {
        await DiveRepository().createDive(
          log.Dive(
            id: id,
            dateTime: when,
            isPlanned: planned,
            diverId: kDiverA,
          ),
        );
      }

      test('a plan with no link is only planned', () async {
        final doc = (await h.one('dive_plans', 'plan'))!;
        expect(doc['log_state'], 'planned');
        expect(doc['linked_dive_id'], isNull);
      });

      test('a plan names its planned entry and its dived dive', () async {
        await logDive('entry', planned: true);
        await logDive('dived', planned: false);
        await linkPlan('p-entry', 'entry');
        await linkPlan('p-dived', 'dived');

        final entry = (await h.one('dive_plans', 'p-entry'))!;
        expect(entry['log_state'], 'logged_as_planned');
        expect(entry['linked_dive_id'], 'entry');
        final dived = (await h.one('dive_plans', 'p-dived'))!;
        expect(dived['log_state'], 'dived');
        expect(dived['linked_dive_id'], 'dived');
      });

      test("list_records shows each plan's log state", () async {
        await logDive('entry', planned: true);
        await linkPlan('p-entry', 'entry');
        final out = await h.listing('dive_plans');
        final states = {
          for (final r in (out['records'] as List).cast<Map>())
            r['id']: r['log_state'],
        };
        expect(states, {'plan': 'planned', 'p-entry': 'logged_as_planned'});
      });

      test(
        'a link to a dive no longer in the log reads as planned, unlinked',
        () async {
          // Deleted on another device: the link outlives its dive.
          await db.customStatement('PRAGMA foreign_keys = OFF');
          await linkPlan('p-gone', 'gone');
          await db.customStatement('PRAGMA foreign_keys = ON');
          final doc = (await h.one('dive_plans', 'p-gone'))!;
          expect(doc['log_state'], 'planned');
          expect(doc['linked_dive_id'], isNull);
        },
      );

      test('each dive of a series states where it stands', () async {
        await logDive('entry', planned: true);
        await logDive('dived', planned: false);
        domain.DivePlan plan(String id, String? diveId) => domain.DivePlan(
          id: id,
          name: 'Reef day',
          linkedDiveId: diveId,
          surfaceInterval: id == 's-1' ? null : const Duration(hours: 1),
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        );
        // Saving never writes a link; a restore keeps the ones it is given.
        await DivePlanSeriesRepository().restoreSeries(
          StoredSeries(
            id: 'series',
            name: 'Reef day',
            diverId: kDiverA,
            dives: [
              StoredSeriesDive(plan: plan('s-1', 'dived')),
              StoredSeriesDive(plan: plan('s-2', 'entry')),
              StoredSeriesDive(plan: plan('s-3', null)),
            ],
          ),
        );

        final doc = (await h.one('dive_plan_series', 'series'))!;
        final dives = (doc['dives']! as List).cast<Map<String, Object?>>();
        expect(dives.map((d) => d['log_state']), [
          'dived',
          'logged_as_planned',
          'planned',
        ]);
        expect(dives.map((d) => d['linked_dive_id']), ['dived', 'entry', null]);
      });
    });

    test(
      'ownerless plans read for every profile, as the app lists them',
      () async {
        expect(await h.one('dive_plans', 'plan', diverId: kDiverB), isNotNull);
        expect(await listed('dive_plans'), {'plan'});
      },
    );
  });

  group('rules', () {
    test('a rule carries its query and actions as JSON', () async {
      final id = await RuleRepository().create(
        diverId: kDiverA,
        subject: RuleSubject.dives,
        name: 'Tag deep',
        triggers: const {},
        condition: null,
        actions: const [],
      );
      final doc = (await h.one('rules', id))!;
      expect(doc['name'], 'Tag deep');
      expect(doc['subject'], 'dives');
      expect((doc['actions'] as Map)['actions'], isEmpty);
      expect(await h.one('rules', id, diverId: kDiverB), isNull);
    });

    test('a condition this read cannot resolve comes back as stored', () async {
      final id = await RuleRepository().create(
        diverId: kDiverA,
        subject: RuleSubject.dives,
        name: 'Named site',
        triggers: const {},
        condition: null,
        actions: const [],
      );
      const stored = {'version': 1, 'site': 'a site no index holds'};
      await (db.update(db.rules)..where((r) => r.id.equals(id))).write(
        RulesCompanion(conditionJson: Value(jsonEncode(stored))),
      );
      expect((await h.one('rules', id))!['condition'], stored);
    });
  });

  group('saved_queries', () {
    test('saved queries decode their JSON', () async {
      expect((await h.one('saved_queries', 'q-a'))!['query'], {'version': 1});
    });

    test(
      'stored JSON this build cannot parse stays readable as text',
      () async {
        await (db.update(db.savedQueries)..where((q) => q.id.equals('q-a')))
            .write(const SavedQueriesCompanion(queryJson: Value('not json')));
        expect((await h.one('saved_queries', 'q-a'))!['query'], 'not json');
      },
    );

    test('scope matches getAll', () async {
      final expected = {
        for (final x in await SavedQueryRepository().getAll(diverId: kDiverA))
          x.id,
      };
      expect(await listed('saved_queries'), expected);
    });
  });

  group('tracks', () {
    test('a track document reports points without a blob', () async {
      final doc = (await h.one('nav_tracks', 'nav-a'))!;
      expect(doc['point_count'], 0);
      expect(doc['max_depth_m'], 20.0);
      // The alignment's scale is part of the correction an agent can set.
      expect(doc['scale_factor'], 1.0);
      expect(doc.keys, isNot(contains('points')));
      expect(doc['start_time'], endsWith('Z'));
    });

    test('nav track points are paged and carry a wall clock', () async {
      await (db.update(db.navTracks)..where((n) => n.id.equals('nav-a'))).write(
        NavTracksCompanion(
          pointCount: const Value(2),
          points: Value(
            encodeNavTrackPoints(const [
              NavTrackPoint(timestamp: 0, north: 1, east: 2, depth: 3),
              NavTrackPoint(timestamp: 60, north: 4, east: 5, depth: 6),
            ]),
          ),
        ),
      );
      final doc = (await h.one(
        'nav_tracks',
        'nav-a',
        include: ['points'],
        profileLimit: 1,
      ))!;
      final points = doc['points'] as Map;
      expect(points['total'], 2);
      expect(points['limit'], 1);
      final sample = (points['samples'] as List).cast<Map>().single;
      expect(sample['sample_time'], '1970-01-01T00:00:00.000Z');
      expect(sample['north_m'], 1.0);
      expect(sample.keys, isNot(contains('time_s')));
    });

    test('GPS tracks read for every profile', () async {
      final doc = (await h.one(
        'gps_tracks',
        'gps',
        diverId: kDiverB,
        include: ['points'],
      ))!;
      expect(doc['name'], 'Boat day');
      expect((doc['points'] as Map)['total'], 0);
    });

    test('GPS points carry a wall clock and accuracy in metres', () async {
      await (db.update(db.gpsTracks)..where((g) => g.id.equals('gps'))).write(
        GpsTracksCompanion(
          pointCount: const Value(1),
          points: Value(
            encodeTrackPoints(const [
              GpsTrackPoint(
                timestamp: 0,
                latitude: 1,
                longitude: 2,
                accuracy: 5,
              ),
            ]),
          ),
        ),
      );
      final doc = (await h.one('gps_tracks', 'gps', include: ['points']))!;
      final sample = ((doc['points'] as Map)['samples'] as List)
          .cast<Map>()
          .single;
      expect(sample['sample_time'], '1970-01-01T00:00:00.000Z');
      expect(sample['accuracy_m'], 5.0);
    });

    test('nav tracks stop at the profile', () async {
      expect(await h.one('nav_tracks', 'nav-b'), isNull);
    });

    test('scope matches getAll for nav tracks', () async {
      final expected = {
        for (final x in await NavTrackRepository().getAll(diverId: kDiverA))
          x.id,
      };
      expect(await listed('nav_tracks'), expected);
    });
  });

  group('logged records', () {
    test('incidents read for owner and ownerless', () async {
      final expected = {
        for (final x in await IncidentRepository().getIncidents(
          diverId: kDiverA,
        ))
          x.id,
      };
      expect(await listed('incidents'), expected);
      expect(expected, {'inc-a', 'inc-none'});
    });

    test('an incident keeps its wall clock', () async {
      final doc = (await h.one('incidents', 'inc-a'))!;
      expect(doc['occurred_time'], endsWith('Z'));
      expect(doc['narrative'], 'Free flow');
    });

    test('an incident names its gear check-in', () async {
      final doc = (await h.one('incidents', 'inc-a'))!;
      expect(doc, contains('observation_id'));
      expect(doc['observation_id'], isNull);
    });

    test('an emergency chamber reads', () async {
      final expected = {
        for (final x in await EmergencyChamberRepository().getUserChambers(
          diverId: kDiverA,
        ))
          x.id,
      };
      expect(await listed('emergency_chambers'), expected);
      expect(
        (await h.one('emergency_chambers', 'chamber-a'))!['phone'],
        '+501',
      );
    });

    test('pre-dive session items arrive as a block', () async {
      final doc = (await h.one(
        'pre_dive_sessions',
        'pre-a',
        include: ['items'],
      ))!;
      final items = doc['items'] as Map;
      expect((items['items'] as List).cast<Map>().single['title'], 'Tank');
      expect(items['sections'], isEmpty);
    });

    test('a pre-dive session item reads on its own, under its run', () async {
      final ids = await h.list('pre_dive_session_items', parentId: 'pre-a');
      final item = (await h.one('pre_dive_session_items', ids.single))!;
      expect([item['session_id'], item['title']], ['pre-a', 'Tank']);
    });

    test('a pre-dive session item shows both re-check times (#6075)', () async {
      final id = (await h.list(
        'pre_dive_session_items',
        parentId: 'pre-a',
      )).single;
      Future<Map<String, Object?>> read() async =>
          (await h.one('pre_dive_session_items', id))!;
      expect((await read())['reconfirmed_at'], isNull);
      expect((await read())['recheck_failed_at'], isNull);

      await (db.update(
        db.preDiveSessionItems,
      )..where((x) => x.id.equals(id))).write(
        const PreDiveSessionItemsCompanion(
          state: Value('done'),
          completedAt: Value(t),
          reconfirmedAt: Value(t + 60000),
          recheckFailedAt: Value(t - 60000),
        ),
      );
      String at(int ms) => DateTime.fromMillisecondsSinceEpoch(
        ms,
        isUtc: true,
      ).toIso8601String();
      expect((await read())['reconfirmed_at'], at(t + 60000));
      expect((await read())['recheck_failed_at'], at(t - 60000));
    });

    test('a pre-dive session lists its sections', () async {
      await db
          .into(db.preDiveSessionSections)
          .insert(
            PreDiveSessionSectionsCompanion.insert(
              id: 'sess-sec',
              sessionId: 'pre-a',
              title: 'Gas',
              createdAt: t,
              updatedAt: t,
            ),
          );
      final doc = (await h.one(
        'pre_dive_sessions',
        'pre-a',
        include: ['items'],
      ))!;
      final section = ((doc['items'] as Map)['sections'] as List)
          .cast<Map>()
          .single;
      expect(section['title'], 'Gas');
    });

    test('scope matches getAllSessions', () async {
      final expected = {
        for (final x in await PreDiveSessionRepository().getAllSessions(
          diverId: kDiverA,
        ))
          x.id,
      };
      expect(await listed('pre_dive_sessions'), expected);
    });

    test('scope matches getEntriesForDiver', () async {
      final expected = {
        for (final x in await DiverWeightEntryRepository().getEntriesForDiver(
          kDiverA,
        ))
          x.id,
      };
      expect(await listed('weight_entries'), expected);
      expect((await h.one('weight_entries', 'kg-a'))!['weight_kg'], 80.0);
    });

    test('weights of one day come in the order the app shows', () async {
      final day = DateTime(2026, 6, 1);
      // (id, measured, changed): by id or by time alone the order differs.
      for (final (id, at, updated) in [
        ('a-first', day, t + 1),
        ('b-second', day, t + 2),
        ('c-released', day.add(const Duration(hours: 8)), t),
      ]) {
        await db
            .into(db.diverWeightEntries)
            .insert(
              DiverWeightEntriesCompanion.insert(
                id: id,
                diverId: kDiverA,
                measuredAt: at.millisecondsSinceEpoch,
                weightKg: 80,
                createdAt: t,
                updatedAt: updated,
              ),
            );
      }

      final inApp = await DiverWeightEntryRepository().getEntriesForDiver(
        kDiverA,
      );
      final listing = await h.list('weight_entries');
      expect(listing, ['b-second', 'a-first', 'c-released', 'kg-a']);
      expect(listing, [for (final e in inApp) e.id]);
    });
  });

  group('stored views', () {
    test('a smart album decodes its filter for every profile', () async {
      final album = await MediaSmartAlbumRepository().create(
        name: 'Reefs',
        filter: const MediaLibraryFilter(),
      );
      final doc = (await h.one('smart_albums', album.id, diverId: kDiverB))!;
      expect(doc['name'], 'Reefs');
      expect(doc['filter'], isA<Map>());
    });

    test('a smart album states its date bounds as calendar dates', () async {
      final album = await MediaSmartAlbumRepository().create(
        name: 'March',
        filter: MediaLibraryFilter(
          fromDate: DateTime(2025, 3, 1),
          toDate: DateTime(2025, 3, 31),
        ),
      );
      final filter = (await h.one('smart_albums', album.id))!['filter'] as Map;
      expect(filter['from_date'], '2025-03-01');
      expect(filter['to_date'], '2025-03-31');
      expect(filter.containsKey('fromDate'), isFalse);
      expect(filter.containsKey('toDate'), isFalse);
    });

    test('a smart album states what its pictures are attached to', () async {
      // Issue #4224: the facet reaches the agent through toJson, unchanged.
      final album = await MediaSmartAlbumRepository().create(
        name: 'Site pictures',
        filter: const MediaLibraryFilter(
          attachedTo: {MediaAttachmentKind.site},
        ),
      );
      final filter = (await h.one('smart_albums', album.id))!['filter'] as Map;
      expect(filter['attachedTo'], ['site']);
    });

    test('a connection map decodes its spec for its owner', () async {
      final map = await ConnectionMapRepository().create(
        diverId: kDiverA,
        name: 'Mine',
        spec: MapSpec.of(const {}, const {}),
      );
      expect(await listed('connection_maps'), {
        for (final x in await ConnectionMapRepository().getAll(kDiverA)) x.id,
      });
      final doc = (await h.one('connection_maps', map.id))!;
      expect(doc['spec'], isA<Map>());
      expect(await h.one('connection_maps', map.id, diverId: kDiverB), isNull);
    });

    test('a CSV preset reads for every profile', () async {
      await CsvPresetRepository().savePreset(
        const CsvPreset(id: 'csv', name: 'My CSV'),
      );
      final doc = (await h.one('csv_presets', 'csv', diverId: kDiverB))!;
      expect(doc['name'], 'My CSV');
      expect(doc['preset'], isA<Map>());
    });
  });
}
