import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/services/dive_species_run.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/species_batch_resume_store.dart';
import 'package:submersion/features/species_id/data/services/species_batch_run.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch_resume.dart';

/// Carrying on a run over many dives after an app restart (issue #5127).
void main() {
  const kept = SpeciesBatchResume(
    dives: [
      PlannedDive(diveId: 'd1', items: 1, toLookAt: 1),
      PlannedDive(diveId: 'd2', items: 1, toLookAt: 1),
    ],
    onDeviceOnly: true,
    fresh: false,
    database: '/logbook.db',
  );

  late SharedPreferences prefs;
  late SpeciesBatchResumeStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    store = SpeciesBatchResumeStore(prefs);
  });

  group('the store', () {
    test('keeps a batch and forgets it', () async {
      expect(store.read(), isNull);

      await store.write(kept);
      expect(store.read(), kept);

      await store.write(null);
      expect(store.read(), isNull);
      expect(prefs.containsKey(SpeciesBatchResumeStore.key), isFalse);
    });

    test('something unreadable is dropped', () async {
      await prefs.setString(SpeciesBatchResumeStore.key, '{broken');

      expect(store.read(), isNull);
      await pumpEventQueue();
      expect(prefs.containsKey(SpeciesBatchResumeStore.key), isFalse);
    });

    test('remembers what a batch hands it, with the logbook', () async {
      await store.remember((
        dives: kept.dives,
        done: 0,
        onDeviceOnly: true,
        fresh: false,
        discardDownloads: false,
      ), database: () async => '/logbook.db');
      expect(store.read(), kept);

      // Another batch: another list, written in full.
      await store.remember((
        dives: List.of(kept.dives),
        done: 0,
        onDeviceOnly: false,
        fresh: false,
        discardDownloads: true,
      ), database: () async => '/logbook.db');
      expect(store.read()!.discardDownloads, isTrue);
      expect(store.read()!.onDeviceOnly, isFalse);

      await store.remember(null, database: () async => '/logbook.db');
      expect(store.read(), isNull);
      expect(prefs.containsKey(SpeciesBatchResumeStore.doneKey), isFalse);
    });

    test('while one batch goes on, only its count is written', () async {
      var asked = 0;
      Future<String> database() async {
        asked++;
        return '/logbook.db';
      }

      final planned = kept.dives;
      await store.remember((
        dives: planned,
        done: 0,
        onDeviceOnly: true,
        fresh: false,
        discardDownloads: false,
      ), database: database);
      final written = prefs.getString(SpeciesBatchResumeStore.key);

      await store.remember((
        dives: planned,
        done: 1,
        onDeviceOnly: true,
        fresh: false,
        discardDownloads: false,
      ), database: database);

      // The list was not written again, nor the logbook asked again.
      expect(prefs.getString(SpeciesBatchResumeStore.key), same(written));
      expect(asked, 1);
      expect(store.read()!.dives.map((d) => d.diveId), ['d2']);
    });

    test('a count past the end leaves nothing to resume', () async {
      await store.write(kept);
      await prefs.setInt(SpeciesBatchResumeStore.doneKey, 2);

      expect(store.read(), isNull);
    });
  });

  group('resumeSpeciesBatch', () {
    late List<String> asked;
    late Completer<void> gate;
    late DiveSpeciesRun runs;
    late SpeciesBatchRun batch;

    setUp(() {
      asked = [];
      gate = Completer<void>();
      runs = DiveSpeciesRun(
        mediaForDive: (diveId) async => [
          MediaItem(
            id: 'p-$diveId',
            diveId: diveId,
            mediaType: MediaType.photo,
            localPath: '/here.jpg',
            takenAt: DateTime.utc(2026),
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
        ],
        diveLocation: (_) async => (exists: true, site: null, entry: null),
        request: (item, _) async {
          asked.add(item.id);
          await gate.future;
          return RunItemOutcome.done;
        },
        cancel: (_) {},
        applyAll: (_, _) async => 0,
        databaseGeneration: () => 0,
      );
      batch = SpeciesBatchRun(
        runs: () => runs,
        databaseGeneration: () => 0,
        isReverted: (_) async => false,
        newOperationId: () => 'op',
      );
    });
    tearDown(() {
      if (!gate.isCompleted) gate.complete();
      batch.dispose();
      runs.dispose();
    });

    Future<int?> resume({
      String database = '/logbook.db',
      bool available = true,
    }) => resumeSpeciesBatch(
      store: store,
      batch: batch,
      database: () async => database,
      available: () async => available,
    );

    test('carries on with the dives not finished and their choices', () async {
      await store.write(kept);

      expect(await resume(), 2);
      await pumpEventQueue();

      expect(batch.state!.isActive, isTrue);
      expect(batch.state!.diveCount, 2);
      expect(asked, ['p-d1']);
      expect(batch.isPending('d2'), isTrue);
    });

    test('nothing kept, nothing resumed', () async {
      expect(await resume(), isNull);
      expect(batch.state, isNull);
    });

    test('another logbook open drops what was kept', () async {
      await store.write(kept);

      expect(await resume(database: '/other.db'), isNull);
      expect(batch.state, isNull);
      expect(store.read(), isNull);
    });

    test('no model here yet keeps it for a later start', () async {
      await store.write(kept);

      expect(await resume(available: false), isNull);
      expect(batch.state, isNull);
      expect(store.read(), kept);
    });

    test('a batch already going is left as it is', () async {
      batch.start(
        const SpeciesBatchPlan(
          dives: [PlannedDive(diveId: 'd9', items: 1, toLookAt: 1)],
        ),
      );
      await store.write(kept);

      expect(await resume(), isNull);
      expect(batch.state!.diveCount, 1);
    });

    test('a logbook path that cannot be read resumes nothing', () async {
      await store.write(kept);

      final resumed = await resumeSpeciesBatch(
        store: store,
        batch: batch,
        database: () async => throw StateError('no database'),
        available: () async => true,
      );

      expect(resumed, isNull);
      expect(store.read(), kept);
    });
  });
}
