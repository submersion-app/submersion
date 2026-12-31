import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/safety_findings_repository.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_uncombine_service.dart';
import 'package:submersion/features/dive_log/domain/entities/computer_tissue_snapshot.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/domain/services/safety_review_service.dart';

import '../../../../helpers/test_database.dart';

/// Separate gives each dive back what its own segment recorded: the OTU
/// dose a Combine summed, the start CNS only the first segment reported,
/// a safety review that graded the whole combined profile, and the Dive Lab
/// scenarios and timed sightings the diver placed on a later segment.
void main() {
  late AppDatabase db;
  late DiveRepository diveRepo;
  late DiveMergeService merge;
  late DiveUncombineService service;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement('PRAGMA foreign_keys = OFF');
    diveRepo = DiveRepository();
    merge = DiveMergeService(diveRepo);
    service = DiveUncombineService(diveRepo);
  });

  tearDown(tearDownTestDatabase);

  /// One imported dive: a three-sample profile and the source row an import
  /// writes, with [otu] on both the dive and the row ([sourceOtu] overrides
  /// the row's).
  Future<void> seedDive(
    String id, {
    required DateTime entry,
    int runtimeMin = 30,
    double depth = 10,
    double? otu,
    double? sourceOtu,
    bool sourceHasOtu = true,
    double cnsStart = 0,
  }) async {
    await diveRepo.createDive(
      domain.Dive(
        id: id,
        diverId: 'diver1',
        dateTime: entry,
        entryTime: entry,
        runtime: Duration(minutes: runtimeMin),
        maxDepth: depth,
        profile: [
          const domain.DiveProfilePoint(timestamp: 0, depth: 0),
          domain.DiveProfilePoint(timestamp: runtimeMin * 30, depth: depth),
          domain.DiveProfilePoint(timestamp: runtimeMin * 60, depth: 0),
        ],
      ),
    );
    await (db.update(db.dives)..where((t) => t.id.equals(id))).write(
      DivesCompanion(otu: Value(otu), cnsStart: Value(cnsStart)),
    );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-$id',
            diveId: id,
            importedAt: DateTime.utc(2026, 7, 1),
            createdAt: DateTime.utc(2026, 7, 1),
          ).copyWith(
            isPrimary: const Value(true),
            maxDepth: Value(depth),
            otu: Value(sourceHasOtu ? sourceOtu ?? otu : null),
            sourceFileName: Value('$id.uddf'),
          ),
        );
  }

  Future<Dive> row(String id) =>
      (db.select(db.dives)..where((t) => t.id.equals(id))).getSingle();

  Future<String> combine() async =>
      (await merge.apply(['a', 'b'])).mergedDive.id;

  group('OTU', () {
    test(
      'each dive takes its own segment\'s dose, not the summed one',
      () async {
        await seedDive('a', entry: DateTime.utc(2026, 7, 1, 9), otu: 10);
        await seedDive(
          'b',
          entry: DateTime.utc(2026, 7, 1, 10),
          runtimeMin: 20,
          otu: 6,
        );
        final mergedId = await combine();
        expect((await row(mergedId)).otu, 16, reason: 'Combine sums the doses');

        final restoredId = (await service.separate(diveId: mergedId)).single;

        expect((await row(mergedId)).otu, 10);
        expect((await row(restoredId)).otu, 6);
      },
    );

    test('a kept segment whose row has no dose keeps what the departing '
        'segments did not add', () async {
      await seedDive(
        'a',
        entry: DateTime.utc(2026, 7, 1, 9),
        otu: 10,
        sourceHasOtu: false,
      );
      await seedDive(
        'b',
        entry: DateTime.utc(2026, 7, 1, 10),
        runtimeMin: 20,
        otu: 6,
      );
      final mergedId = await combine();

      final restoredId = (await service.separate(diveId: mergedId)).single;

      expect((await row(mergedId)).otu, 10);
      expect((await row(restoredId)).otu, 6);
    });

    test('a restored segment whose row has no dose never takes the summed '
        'one', () async {
      await seedDive('a', entry: DateTime.utc(2026, 7, 1, 9), otu: 10);
      await seedDive(
        'b',
        entry: DateTime.utc(2026, 7, 1, 10),
        runtimeMin: 20,
        sourceHasOtu: false,
      );
      final mergedId = await combine();

      final restoredId = (await service.separate(diveId: mergedId)).single;

      expect((await row(mergedId)).otu, 10);
      expect((await row(restoredId)).otu, isNull);
    });
  });

  test(
    'a restored dive does not keep the first segment\'s start CNS',
    () async {
      await seedDive('a', entry: DateTime.utc(2026, 7, 1, 9), cnsStart: 12);
      await seedDive('b', entry: DateTime.utc(2026, 7, 1, 10), runtimeMin: 20);
      final mergedId = await combine();
      expect((await row(mergedId)).cnsStart, 12);

      final restoredId = (await service.separate(diveId: mergedId)).single;

      expect((await row(mergedId)).cnsStart, 12, reason: "the first segment's");
      expect(
        (await row(restoredId)).cnsStart,
        0,
        reason: 'no row reports it, so it is the column default',
      );
    },
  );

  test('the computer tissue snapshot goes back to the segments it came '
      'from: the start to the kept dive, the end to the last', () async {
    String tissue(double start, double end) => ComputerTissueSnapshot(
      start: ComputerTissueState(gf99Percent: start),
      end: ComputerTissueState(gf99Percent: end),
    ).encode();
    await seedDive('a', entry: DateTime.utc(2026, 7, 1, 9));
    await seedDive('b', entry: DateTime.utc(2026, 7, 1, 10), runtimeMin: 20);
    for (final (id, json) in [('a', tissue(10, 20)), ('b', tissue(30, 40))]) {
      await (db.update(db.dives)..where((t) => t.id.equals(id))).write(
        DivesCompanion(computerTissueJson: Value(json)),
      );
    }
    final mergedId = await combine();

    final restoredId = (await service.separate(diveId: mergedId)).single;

    final kept = ComputerTissueSnapshot.decode(
      (await row(mergedId)).computerTissueJson,
    );
    expect(kept?.start?.gf99Percent, 10);
    expect(kept?.end, isNull, reason: 'the end state was the last segment\'s');
    final restored = ComputerTissueSnapshot.decode(
      (await row(restoredId)).computerTissueJson,
    );
    expect(restored?.start, isNull, reason: 'Combine kept no later start');
    expect(restored?.end?.gf99Percent, 40);
  });

  test('clears the kept dive\'s safety review, which graded the whole '
      'combined profile', () async {
    await seedDive('a', entry: DateTime.utc(2026, 7, 1, 9));
    await seedDive('b', entry: DateTime.utc(2026, 7, 1, 10), runtimeMin: 20);
    final mergedId = await combine();
    final findings = SafetyFindingsRepository(
      db: db,
      syncRepository: SyncRepository(),
    );
    await findings.saveReview(
      SafetyReview(
        diveId: mergedId,
        engineVersion: SafetyReviewService.engineVersion,
        reviewedAt: DateTime(2026, 9, 14),
        inputsHash: 'settings',
        findings: const [],
      ),
    );
    expect(await findings.getReview(mergedId), isNotNull);

    await service.separate(diveId: mergedId);

    expect(await findings.getReview(mergedId), isNull);
  });

  group('timeline items', () {
    Future<void> scenario(String id, String diveId, int branchSeconds) => db
        .into(db.diveScenarios)
        .insert(
          DiveScenariosCompanion.insert(
            id: id,
            diveId: diveId,
            name: id,
            branchSeconds: branchSeconds,
            interventionsJson: '{"formatVersion":1,"interventions":[]}',
            createdAt: 0,
            updatedAt: 0,
          ),
        );

    Future<void> sighting(String id, String diveId, int? seenAt) => db
        .into(db.sightings)
        .insert(
          SightingsCompanion.insert(
            id: id,
            diveId: diveId,
            speciesId: 'species-$id',
          ).copyWith(seenAtSeconds: Value(seenAt)),
        );

    Future<DiveScenario> scenarioRow(String id) => (db.select(
      db.diveScenarios,
    )..where((t) => t.id.equals(id))).getSingle();

    // The merge's copy: with foreign keys off, the deleted dives' own rows
    // are not cascaded away.
    Future<Sighting> sightingOf(String speciesId) =>
        (db.select(db.sightings)..where(
              (t) =>
                  t.speciesId.equals(speciesId) & t.diveId.isNotIn(['a', 'b']),
            ))
            .getSingle();

    test('scenarios and timed sightings of a later segment go back to its '
        'dive at their own moment', () async {
      await seedDive('a', entry: DateTime.utc(2026, 7, 1, 9));
      await seedDive('b', entry: DateTime.utc(2026, 7, 1, 10), runtimeMin: 20);
      await scenario('lab-a', 'a', 600);
      await scenario('lab-b', 'b', 300);
      await sighting('a-timed', 'a', 30);
      await sighting('b-timed', 'b', 120);
      await sighting('b-untimed', 'b', null);
      final mergedId = await combine();
      // b starts an hour into the combined dive.
      expect((await scenarioRow('lab-b')).branchSeconds, 3900);
      expect((await sightingOf('species-b-timed')).seenAtSeconds, 3720);
      await db.delete(db.syncRecords).go();

      final restoredId = (await service.separate(diveId: mergedId)).single;

      final keptLab = await scenarioRow('lab-a');
      expect(keptLab.diveId, mergedId);
      expect(keptLab.branchSeconds, 600);
      final movedLab = await scenarioRow('lab-b');
      expect(movedLab.diveId, restoredId);
      expect(movedLab.branchSeconds, 300);

      final keptSighting = await sightingOf('species-a-timed');
      expect(keptSighting.diveId, mergedId);
      expect(keptSighting.seenAtSeconds, 30);
      final movedSighting = await sightingOf('species-b-timed');
      expect(movedSighting.diveId, restoredId);
      expect(movedSighting.seenAtSeconds, 120);
      // With no time there is no telling which segment it came from, so it
      // stays with the logbook entry.
      expect((await sightingOf('species-b-untimed')).diveId, mergedId);

      final pending = {
        for (final r in await db.select(db.syncRecords).get())
          (r.entityType, r.recordId),
      };
      expect(pending, contains(('diveScenarios', 'lab-b')));
      expect(pending, contains(('sightings', movedSighting.id)));
      expect(pending, isNot(contains(('diveScenarios', 'lab-a'))));
    });
  });
}
