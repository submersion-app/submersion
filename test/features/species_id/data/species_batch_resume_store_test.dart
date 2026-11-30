import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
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
    diverId: 'me',
  );

  late Directory dir;
  late SpeciesBatchResumeStore store;

  File file(String name) => File(p.join(dir.path, name));

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('species_batch_resume');
    store = SpeciesBatchResumeStore(() async => dir);
  });
  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  group('the store', () {
    test('keeps a batch and forgets it', () async {
      expect(await store.read(), isNull);

      await store.write(kept);
      expect(await store.read(), kept);

      await store.write(null);
      expect(await store.read(), isNull);
      expect(file(SpeciesBatchResumeStore.listFile).existsSync(), isFalse);
      expect(file(SpeciesBatchResumeStore.doneFile).existsSync(), isFalse);
    });

    test('a new list never runs with the last batch\'s count, and leaves no '
        'half-written file', () async {
      await store.write(kept);
      await file(SpeciesBatchResumeStore.doneFile).writeAsString('1');
      // Closed while the next list was being written: the count was already
      // back to 0, so the old list runs again from its start.
      await file(SpeciesBatchResumeStore.doneFile).writeAsString('0');
      expect((await store.read())!.dives, kept.dives);

      await store.write(
        const SpeciesBatchResume(
          dives: [PlannedDive(diveId: 'd3', items: 1, toLookAt: 1)],
          onDeviceOnly: false,
          fresh: false,
          database: '/logbook.db',
        ),
      );

      expect((await store.read())!.dives.single.diveId, 'd3');
      expect(
        file('${SpeciesBatchResumeStore.listFile}.part').existsSync(),
        isFalse,
      );
      expect(
        file(SpeciesBatchResumeStore.doneFile).readAsStringSync().trim(),
        '0',
      );
    });

    test('something unreadable is dropped', () async {
      await file(SpeciesBatchResumeStore.listFile).writeAsString('{broken');

      expect(await store.read(), isNull);
      expect(file(SpeciesBatchResumeStore.listFile).existsSync(), isFalse);
    });

    test('remembers what a batch hands it, with the logbook and the '
        'diver', () async {
      await store.remember(
        (
          dives: kept.dives,
          done: 0,
          onDeviceOnly: true,
          fresh: false,
          discardDownloads: false,
        ),
        database: () async => '/logbook.db',
        diverId: () async => 'me',
      );
      expect(await store.read(), kept);

      // Another batch: another list, written in full.
      await store.remember((
        dives: List.of(kept.dives),
        done: 0,
        onDeviceOnly: false,
        fresh: false,
        discardDownloads: true,
      ), database: () async => '/logbook.db');
      final again = await store.read();
      expect(again!.discardDownloads, isTrue);
      expect(again.onDeviceOnly, isFalse);
      expect(again.diverId, isNull);

      await store.remember(null, database: () async => '/logbook.db');
      expect(await store.read(), isNull);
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
      final list = file(SpeciesBatchResumeStore.listFile);
      final writtenAt = list.lastModifiedSync();
      final written = list.readAsStringSync();

      await store.remember((
        dives: planned,
        done: 1,
        onDeviceOnly: true,
        fresh: false,
        discardDownloads: false,
      ), database: database);

      // The list was not written again, nor the logbook asked again.
      expect(list.readAsStringSync(), written);
      expect(list.lastModifiedSync(), writtenAt);
      expect(asked, 1);
      expect(file(SpeciesBatchResumeStore.doneFile).readAsStringSync(), '1');
      expect((await store.read())!.dives.map((d) => d.diveId), ['d2']);
    });

    test('a count past the end leaves nothing, and drops it', () async {
      await store.write(kept);
      await file(SpeciesBatchResumeStore.doneFile).writeAsString('2');

      expect(await store.read(), isNull);
      expect(file(SpeciesBatchResumeStore.listFile).existsSync(), isFalse);
    });

    test('a count that is not a number reads as none done', () async {
      await store.write(kept);
      await file(SpeciesBatchResumeStore.doneFile).writeAsString('soon');

      expect((await store.read())!.dives, hasLength(2));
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
    tearDown(() async {
      if (!gate.isCompleted) gate.complete();
      await batch.done;
      batch.dispose();
      runs.dispose();
    });

    Future<int?> resume({
      String database = '/logbook.db',
      String? diver = 'me',
      bool available = true,
    }) => resumeSpeciesBatch(
      store: store,
      batch: batch,
      database: () async => database,
      diverId: () async => diver,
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
      expect(await store.read(), isNull);
    });

    test('another diver active keeps it for when they are back', () async {
      await store.write(kept);

      expect(await resume(diver: 'buddy'), isNull);
      expect(batch.state, isNull);
      expect(await store.read(), kept);
    });

    test('no diver active keeps it for when theirs is back', () async {
      await store.write(kept);

      expect(await resume(diver: null), isNull);
      expect(batch.state, isNull);
      expect(await store.read(), kept);
    });

    test('a start that cannot tell the diver keeps it as well', () async {
      await store.write(kept);

      final resumed = await resumeSpeciesBatch(
        store: store,
        batch: batch,
        database: () async => '/logbook.db',
        available: () async => true,
      );

      expect(resumed, isNull);
      expect(batch.state, isNull);
      expect(await store.read(), kept);
    });

    test('a batch kept before the diver was noted carries on', () async {
      await store.write(
        SpeciesBatchResume(
          dives: kept.dives,
          onDeviceOnly: false,
          fresh: false,
          database: '/logbook.db',
        ),
      );

      expect(await resume(diver: 'buddy'), 2);
    });

    test('no model here yet keeps it for a later start', () async {
      await store.write(kept);

      expect(await resume(available: false), isNull);
      expect(batch.state, isNull);
      expect(await store.read(), kept);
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
      expect(await store.read(), kept);
    });
  });

  group('speciesBatchLogbookKey', () {
    test('the same logbook in a container that moved reads the same', () {
      String key(String container) => speciesBatchLogbookKey(
        p.join(container, 'Documents', 'Submersion', 'submersion.db'),
        supportDir: p.join(container, 'Library', 'Application Support'),
      );
      final before = key(p.join(p.separator, 'containers', 'AAAA'));
      final after = key(p.join(p.separator, 'containers', 'BBBB'));

      expect(after, before);
      expect(p.isRelative(before), isTrue);
    });

    test('another logbook reads as another', () {
      final support = p.join(p.separator, 'app', 'support');
      expect(
        speciesBatchLogbookKey(
          p.join(p.separator, 'app', 'one.db'),
          supportDir: support,
        ),
        isNot(
          speciesBatchLogbookKey(
            p.join(p.separator, 'app', 'two.db'),
            supportDir: support,
          ),
        ),
      );
    });
  });
}
