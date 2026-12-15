import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/courses/data/repositories/course_requirement_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_service.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// What a combine or a consolidation must keep of the dives it folds, and
/// what its Undo must put back: the removed-cylinder record, the course
/// requirement credits and plan links, the photo species tags' sightings and
/// the dismissed safety and quality findings. Foreign keys stay ON, as in
/// the app, so the cascades and SET NULLs of the dive delete fire.
void main() {
  late AppDatabase db;
  late DiveRepository diveRepo;

  setUp(() async {
    db = await setUpTestDatabase();
    diveRepo = DiveRepository();
    await db
        .into(db.divers)
        .insert(
          const DiversCompanion(
            id: Value('d'),
            name: Value('D'),
            createdAt: Value(0),
            updatedAt: Value(0),
          ),
        );
    for (final id in ['turtle', 'ray']) {
      await db
          .into(db.species)
          .insert(
            SpeciesCompanion.insert(id: id, commonName: id, category: 'fish'),
          );
    }
  });

  tearDown(tearDownTestDatabase);

  Future<void> dive(String id, int hour) => diveRepo.createDive(
    domain.Dive(
      id: id,
      diverId: 'd',
      dateTime: DateTime(2026, 9, 3, hour),
      entryTime: DateTime(2026, 9, 3, hour),
      runtime: const Duration(minutes: 30),
      maxDepth: 12,
    ),
  );

  Future<Dive> row(String id) =>
      (db.select(db.dives)..where((t) => t.id.equals(id))).getSingle();

  Future<int> pendingCount(String entityType, String recordId) async =>
      (await (db.select(db.syncRecords)..where(
                (t) =>
                    t.entityType.equals(entityType) &
                    t.recordId.equals(recordId),
              ))
              .get())
          .length;

  Future<bool> tombstoned(String entityType, String recordId) async =>
      (await (db.select(db.deletionLog)..where(
                (t) =>
                    t.entityType.equals(entityType) &
                    t.recordId.equals(recordId),
              ))
              .get())
          .isNotEmpty;

  group('removed-cylinder record (bug 1)', () {
    test('combine unions every segment record onto the combined dive and '
        'carries the accounted sources to their copies', () async {
      await dive('a', 9);
      await dive('b', 10);
      for (final id in ['a', 'b']) {
        await db
            .into(db.diveDataSources)
            .insert(
              DiveDataSourcesCompanion.insert(
                id: 'src-$id',
                diveId: id,
                importedAt: DateTime.utc(2026, 9, 3),
                createdAt: DateTime.utc(2026, 9, 3),
              ).copyWith(isPrimary: const Value(true)),
            );
      }
      for (final id in ['a', 'b']) {
        await db.customStatement(
          'INSERT INTO dive_computers (id, name, created_at, updated_at) '
          'VALUES (?, ?, 1, 1)',
          ['comp-$id', 'comp-$id'],
        );
        await (db.update(db.dives)..where((t) => t.id.equals(id))).write(
          DivesCompanion(computerId: Value('comp-$id')),
        );
      }
      await (db.update(db.dives)..where((t) => t.id.equals('a'))).write(
        DivesCompanion(
          removedCylinders: Value(
            const RemovedCylinders(
              reconciled: {'src-a'},
              removed: [RemovedCylinder(tankOrder: 1, o2Percent: 50)],
            ).encode(),
          ),
        ),
      );
      await (db.update(db.dives)..where((t) => t.id.equals('b'))).write(
        DivesCompanion(
          removedCylinders: Value(
            const RemovedCylinders(
              reconciled: {'src-b'},
              removed: [RemovedCylinder(tankOrder: 2, o2Percent: 32)],
            ).encode(),
          ),
        ),
      );

      final outcome = await DiveMergeService(diveRepo).apply(['a', 'b']);
      final mergedId = outcome.mergedDive.id;

      final record = RemovedCylinders.decode(
        (await row(mergedId)).removedCylinders,
      );
      // An entry naming no computer takes its own segment's, or it would
      // hide the other computer's cylinder at that order.
      expect([
        for (final c in record.removed) (c.o2Percent, c.computerId),
      ], unorderedEquals([(50.0, 'comp-a'), (32.0, 'comp-b')]));
      final mergedSources = await (db.select(
        db.diveDataSources,
      )..where((t) => t.diveId.equals(mergedId))).get();
      expect(record.reconciled, {for (final s in mergedSources) s.id});
    });

    test("consolidation adds each folded dive's record to the target's, its "
        'accounted sources renamed to their copies', () async {
      await dive('t', 9);
      await dive('s', 9);
      for (final id in ['t', 's']) {
        await db.customStatement(
          'INSERT INTO dive_computers (id, name, created_at, updated_at) '
          'VALUES (?, ?, 1, 1)',
          ['comp-$id', 'comp-$id'],
        );
        await db
            .into(db.diveDataSources)
            .insert(
              DiveDataSourcesCompanion.insert(
                id: 'src-$id',
                diveId: id,
                importedAt: DateTime.utc(2026, 9, 3),
                createdAt: DateTime.utc(2026, 9, 3),
              ).copyWith(
                isPrimary: const Value(true),
                computerId: Value('comp-$id'),
              ),
            );
        await (db.update(db.dives)..where((t) => t.id.equals(id))).write(
          DivesCompanion(computerId: Value('comp-$id')),
        );
      }
      await (db.update(db.dives)..where((t) => t.id.equals('t'))).write(
        DivesCompanion(
          removedCylinders: Value(
            const RemovedCylinders(
              reconciled: {'src-t'},
              removed: [
                RemovedCylinder(
                  tankOrder: 1,
                  o2Percent: 50,
                  computerId: 'comp-t',
                ),
              ],
            ).encode(),
          ),
        ),
      );
      await (db.update(db.dives)..where((t) => t.id.equals('s'))).write(
        DivesCompanion(
          removedCylinders: Value(
            const RemovedCylinders(
              reconciled: {'src-s'},
              removed: [RemovedCylinder(tankOrder: 2, o2Percent: 32)],
            ).encode(),
          ),
        ),
      );

      await DiveConsolidationService(
        diveRepo,
      ).apply(targetDiveId: 't', secondaryDiveIds: ['s']);

      final record = RemovedCylinders.decode((await row('t')).removedCylinders);
      // The folded entry naming no computer takes its dive's, or it would
      // hide the target computer's cylinder at that order.
      expect([
        for (final c in record.removed) (c.o2Percent, c.computerId),
      ], unorderedEquals([(50.0, 'comp-t'), (32.0, 'comp-s')]));
      final sources = await (db.select(
        db.diveDataSources,
      )..where((t) => t.diveId.equals('t'))).get();
      expect(sources, hasLength(2));
      expect(record.reconciled, {for (final s in sources) s.id});
    });
  });

  test('combine drops a computer-less removal of a segment with no '
      'computer, which would hide every other computer\'s cylinder at its '
      'order', () async {
    await dive('a', 9);
    await dive('b', 10);
    await (db.update(db.dives)..where((t) => t.id.equals('b'))).write(
      DivesCompanion(
        removedCylinders: Value(
          const RemovedCylinders(
            removed: [RemovedCylinder(tankOrder: 1, o2Percent: 50)],
          ).encode(),
        ),
      ),
    );

    final outcome = await DiveMergeService(diveRepo).apply(['a', 'b']);

    final record = RemovedCylinders.decode(
      (await row(outcome.mergedDive.id)).removedCylinders,
    );
    expect(record.removed, isEmpty);
  });

  group('consolidation source row (bug 2)', () {
    test("a sourceless secondary's source row keeps its OTU", () async {
      await dive('t', 9);
      await dive('s', 9);
      await (db.update(db.dives)..where((t) => t.id.equals('s'))).write(
        const DivesCompanion(otu: Value(42.5), cnsEnd: Value(12)),
      );

      await DiveConsolidationService(
        diveRepo,
      ).apply(targetDiveId: 't', secondaryDiveIds: ['s']);

      final sources = await (db.select(
        db.diveDataSources,
      )..where((t) => t.diveId.equals('t') & t.isPrimary.equals(false))).get();
      expect(sources, hasLength(1));
      expect(sources.single.otu, 42.5);
      expect(sources.single.cns, 12);
    });
  });

  group('course credits and plan links (bug 3)', () {
    Future<void> seedCourse() async {
      await db
          .into(db.courses)
          .insert(
            const CoursesCompanion(
              id: Value('c1'),
              diverId: Value('d'),
              name: Value('c1'),
              agency: Value('tdi'),
              startDate: Value(1),
              createdAt: Value(0),
              updatedAt: Value(0),
            ),
          );
      for (final id in ['r1', 'r2']) {
        await db
            .into(db.courseRequirements)
            .insert(
              CourseRequirementsCompanion.insert(
                id: id,
                courseId: 'c1',
                name: id,
                kind: 'dives',
                createdAt: 0,
                updatedAt: 0,
              ),
            );
      }
      await db
          .into(db.courses)
          .insert(
            const CoursesCompanion(
              id: Value('c2'),
              diverId: Value('d'),
              name: Value('c2'),
              agency: Value('tdi'),
              startDate: Value(2),
              createdAt: Value(0),
              updatedAt: Value(0),
            ),
          );
      await db
          .into(db.courseRequirements)
          .insert(
            CourseRequirementsCompanion.insert(
              id: 'r3',
              courseId: 'c2',
              name: 'r3',
              kind: 'dives',
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    }

    Future<void> credit(String requirementId, String diveId) => db
        .into(db.courseRequirementDives)
        .insert(
          CourseRequirementDivesCompanion.insert(
            id: CourseRequirementRepository.linkIdFor(requirementId, diveId),
            requirementId: requirementId,
            diveId: diveId,
            createdAt: 0,
          ),
        );

    Future<Map<String, Set<String>>> credits() async {
      final out = <String, Set<String>>{};
      for (final r in await db.select(db.courseRequirementDives).get()) {
        (out[r.diveId] ??= {}).add(r.requirementId);
      }
      return out;
    }

    Future<void> plan(
      String id, {
      String? sourceDiveId,
      String? linkedDiveId,
    }) => db
        .into(db.divePlans)
        .insert(
          DivePlansCompanion.insert(
            id: id,
            name: id,
            createdAt: 0,
            updatedAt: 0,
          ).copyWith(
            diverId: const Value('d'),
            sourceDiveId: Value(sourceDiveId),
            linkedDiveId: Value(linkedDiveId),
          ),
        );

    Future<DivePlan> planRow(String id) =>
        (db.select(db.divePlans)..where((t) => t.id.equals(id))).getSingle();

    Future<void> series(String id, String followedDiveId) => db
        .into(db.divePlanSeries)
        .insert(
          DivePlanSeriesCompanion.insert(
            id: id,
            name: id,
            createdAt: 0,
            updatedAt: 0,
          ).copyWith(
            diverId: const Value('d'),
            followedDiveId: Value(followedDiveId),
          ),
        );

    Future<String?> followed(String id) async => (await (db.select(
      db.divePlanSeries,
    )..where((t) => t.id.equals(id))).getSingle()).followedDiveId;

    test(
      'combine moves the credits and plan links; Undo restores them',
      () async {
        await seedCourse();
        await dive('a', 9);
        await dive('b', 10);
        await credit('r1', 'a');
        // The same course twice: a dive credits one requirement of a course.
        await credit('r2', 'b');
        await credit('r3', 'b');
        await plan('p1', linkedDiveId: 'a', sourceDiveId: 'b');
        await series('s1', 'b');
        final service = DiveMergeService(diveRepo);

        final outcome = await service.apply(['a', 'b']);
        final mergedId = outcome.mergedDive.id;

        expect(await credits(), {
          mergedId: {'r1', 'r3'},
        });
        expect(
          await pendingCount(
            'courseRequirementDives',
            CourseRequirementRepository.linkIdFor('r1', mergedId),
          ),
          1,
        );
        expect(
          await tombstoned(
            'courseRequirementDives',
            CourseRequirementRepository.linkIdFor('r2', 'b'),
          ),
          isTrue,
        );
        final p1 = await planRow('p1');
        expect(p1.linkedDiveId, mergedId);
        expect(p1.sourceDiveId, mergedId);
        expect(await followed('s1'), mergedId);

        await service.undo(outcome.snapshot);

        expect(await credits(), {
          'a': {'r1'},
          'b': {'r2', 'r3'},
        });
        expect(
          await tombstoned(
            'courseRequirementDives',
            CourseRequirementRepository.linkIdFor('r2', 'b'),
          ),
          isFalse,
        );
        final restored = await planRow('p1');
        expect(restored.linkedDiveId, 'a');
        expect(restored.sourceDiveId, 'b');
        expect(await followed('s1'), 'b');
      },
    );

    test('consolidation moves the credits and plan links, keeping the '
        "target's own; Undo restores them", () async {
      await seedCourse();
      await dive('t', 9);
      await dive('s', 9);
      await credit('r1', 't');
      await credit('r2', 's');
      await credit('r3', 's');
      await plan('p1', linkedDiveId: 's');
      await plan('p2', linkedDiveId: 't');
      final service = DiveConsolidationService(diveRepo);

      final outcome = await service.apply(
        targetDiveId: 't',
        secondaryDiveIds: ['s'],
      );

      expect(await credits(), {
        't': {'r1', 'r3'},
      });
      expect((await planRow('p1')).linkedDiveId, 't');

      await service.undo(outcome.snapshot);

      expect(await credits(), {
        't': {'r1'},
        's': {'r2', 'r3'},
      });
      expect((await planRow('p1')).linkedDiveId, 's');
      expect((await planRow('p2')).linkedDiveId, 't');
    });

    Future<void> uncredit(String requirementId, String diveId) =>
        (db.delete(db.courseRequirementDives)..where(
              (t) => t.id.equals(
                CourseRequirementRepository.linkIdFor(requirementId, diveId),
              ),
            ))
            .go();

    test('combine Undo keeps a credit the diver pointed at another dive '
        'since', () async {
      await seedCourse();
      await dive('a', 9);
      await dive('b', 10);
      await dive('c', 14);
      await credit('r1', 'a');
      await credit('r3', 'b');
      final service = DiveMergeService(diveRepo);
      final outcome = await service.apply(['a', 'b']);
      final mergedId = outcome.mergedDive.id;
      // The diver moves the combined dive's r3 credit to dive c.
      await uncredit('r3', mergedId);
      await credit('r3', 'c');

      await service.undo(outcome.snapshot);

      expect(await credits(), {
        'a': {'r1'},
        'c': {'r3'},
      });
    });

    test('consolidation Undo keeps what the diver changed on the target '
        'since, and moves back what the fold moved', () async {
      await seedCourse();
      await dive('t', 9);
      await dive('s', 9);
      await credit('r1', 't');
      await credit('r3', 's');
      final service = DiveConsolidationService(diveRepo);
      final outcome = await service.apply(
        targetDiveId: 't',
        secondaryDiveIds: ['s'],
      );
      // The diver takes the target's own r1 credit off it.
      await uncredit('r1', 't');

      await service.undo(outcome.snapshot);

      expect(await credits(), {
        's': {'r3'},
      });
    });
  });

  group('photo species tags (bug 4)', () {
    Future<void> sighting(String id, String diveId, String speciesId) => db
        .into(db.sightings)
        .insert(
          SightingsCompanion.insert(
            id: id,
            diveId: diveId,
            speciesId: speciesId,
          ),
        );

    Future<void> photo(String id, String diveId) => db
        .into(db.media)
        .insert(
          MediaCompanion.insert(
            id: id,
            filePath: '/photos/$id.jpg',
            createdAt: 0,
            updatedAt: 0,
          ).copyWith(legacyDiveId: Value(diveId)),
        );

    Future<void> tag(String id, String mediaId, String speciesId, String s) =>
        db
            .into(db.mediaSpecies)
            .insert(
              MediaSpeciesCompanion.insert(
                id: id,
                mediaId: mediaId,
                speciesId: speciesId,
                createdAt: 0,
              ).copyWith(sightingId: Value(s), createdSighting: const Value(1)),
            );

    Future<MediaSpecy> tagRow(String id) =>
        (db.select(db.mediaSpecies)..where((t) => t.id.equals(id))).getSingle();

    Future<String> sightingOf(String diveId, String speciesId) async =>
        (await (db.select(db.sightings)..where(
                  (t) =>
                      t.diveId.equals(diveId) & t.speciesId.equals(speciesId),
                ))
                .getSingle())
            .id;

    test('combine points each tag at the combined sighting; Undo puts it '
        'back', () async {
      await dive('a', 9);
      await dive('b', 10);
      await sighting('sa', 'a', 'turtle');
      await sighting('sb', 'b', 'ray');
      await photo('ma', 'a');
      await photo('mb', 'b');
      await tag('ta', 'ma', 'turtle', 'sa');
      await tag('tb', 'mb', 'ray', 'sb');
      final service = DiveMergeService(diveRepo);

      final outcome = await service.apply(['a', 'b']);
      final mergedId = outcome.mergedDive.id;

      expect(
        (await tagRow('ta')).sightingId,
        await sightingOf(mergedId, 'turtle'),
      );
      expect(
        (await tagRow('tb')).sightingId,
        await sightingOf(mergedId, 'ray'),
      );
      expect(await pendingCount('mediaSpecies', 'ta'), 1);

      await service.undo(outcome.snapshot);

      final ta = await tagRow('ta');
      expect(ta.sightingId, 'sa');
      expect(ta.createdSighting, 1);
      expect((await tagRow('tb')).sightingId, 'sb');
    });

    test('consolidation points each secondary tag at the target sighting; '
        'Undo puts every tag back', () async {
      await dive('t', 9);
      await dive('s', 9);
      await sighting('st', 't', 'turtle');
      await sighting('ss-turtle', 's', 'turtle');
      await sighting('ss-ray', 's', 'ray');
      await photo('mt', 't');
      await photo('ms', 's');
      await tag('tt', 'mt', 'turtle', 'st');
      await tag('ts-turtle', 'ms', 'turtle', 'ss-turtle');
      await tag('ts-ray', 'ms', 'ray', 'ss-ray');
      final service = DiveConsolidationService(diveRepo);

      final outcome = await service.apply(
        targetDiveId: 't',
        secondaryDiveIds: ['s'],
      );

      expect((await tagRow('tt')).sightingId, 'st');
      expect((await tagRow('ts-turtle')).sightingId, 'st');
      expect((await tagRow('ts-ray')).sightingId, await sightingOf('t', 'ray'));

      await service.undo(outcome.snapshot);

      expect((await tagRow('tt')).sightingId, 'st');
      expect((await tagRow('ts-turtle')).sightingId, 'ss-turtle');
      expect((await tagRow('ts-ray')).sightingId, 'ss-ray');
    });

    test('consolidation Undo keeps a tag the diver moved to another sighting '
        'of the target since', () async {
      await dive('t', 9);
      await dive('s', 9);
      // Two turtle sightings on the target; the fold points at the first.
      await sighting('st', 't', 'turtle');
      await sighting('su', 't', 'turtle');
      await sighting('ss-turtle', 's', 'turtle');
      await photo('mt', 't');
      await photo('ms', 's');
      await tag('tt', 'mt', 'turtle', 'st');
      await tag('ts-turtle', 'ms', 'turtle', 'ss-turtle');
      final service = DiveConsolidationService(diveRepo);
      final outcome = await service.apply(
        targetDiveId: 't',
        secondaryDiveIds: ['s'],
      );
      expect((await tagRow('ts-turtle')).sightingId, 'st');
      // The diver moves both tags to the target's other turtle sighting.
      for (final id in ['tt', 'ts-turtle']) {
        await (db.update(db.mediaSpecies)..where((t) => t.id.equals(id))).write(
          const MediaSpeciesCompanion(sightingId: Value('su')),
        );
      }

      await service.undo(outcome.snapshot);

      expect((await tagRow('tt')).sightingId, 'su');
      expect((await tagRow('ts-turtle')).sightingId, 'su');
    });
  });

  group('finding dismissals (bug 5)', () {
    Future<void> safetyFinding(String id, String diveId) async {
      await db
          .into(db.diveSafetyFindings)
          .insert(
            DiveSafetyFindingsCompanion.insert(
              id: id,
              diveId: diveId,
              ruleId: 'fastAscent',
              severity: 'warning',
              engineVersion: 1,
              createdAt: 0,
            ).copyWith(dismissedAt: const Value(5)),
          );
      await db
          .into(db.diveSafetyReviews)
          .insert(
            DiveSafetyReviewsCompanion.insert(
              diveId: diveId,
              engineVersion: 1,
              reviewedAt: 1,
            ),
            mode: InsertMode.insertOrReplace,
          );
    }

    Future<void> qualityFinding(
      String id,
      String diveId, {
      String? relatedDiveId,
    }) => db
        .into(db.qualityFindings)
        .insert(
          QualityFindingsCompanion.insert(
            id: id,
            diveId: diveId,
            detectorId: 'det',
            detectorVersion: 1,
            category: 'profile',
            severity: 'info',
            createdAt: 0,
            updatedAt: 0,
          ).copyWith(
            status: const Value('dismissed'),
            relatedDiveId: Value(relatedDiveId),
          ),
        );

    Future<int?> dismissedAt(String id) async => (await (db.select(
      db.diveSafetyFindings,
    )..where((t) => t.id.equals(id))).getSingleOrNull())?.dismissedAt;

    Future<QualityFindingRow?> quality(String id) => (db.select(
      db.qualityFindings,
    )..where((t) => t.id.equals(id))).getSingleOrNull();

    test('combine Undo brings the dismissed findings back', () async {
      await dive('a', 9);
      await dive('b', 10);
      await dive('x', 14);
      await safetyFinding('fa', 'a');
      await safetyFinding('fb', 'b');
      await qualityFinding('qa', 'a');
      await qualityFinding('qx', 'x', relatedDiveId: 'b');
      final service = DiveMergeService(diveRepo);

      final outcome = await service.apply(['a', 'b']);
      await service.undo(outcome.snapshot);

      expect(await dismissedAt('fa'), 5);
      expect(await dismissedAt('fb'), 5);
      expect((await quality('qa'))?.status, 'dismissed');
      expect((await quality('qx'))?.relatedDiveId, 'b');
      expect(await pendingCount('diveSafetyFindings', 'fa'), 1);
      expect(await pendingCount('qualityFindings', 'qa'), 1);
      final reviews = await db.select(db.diveSafetyReviews).get();
      expect({for (final r in reviews) r.diveId}, {'a', 'b'});
    });

    test('combine Undo gives another dive\'s finding back only its link, '
        'keeping what the diver did to it since', () async {
      await dive('a', 9);
      await dive('b', 10);
      await dive('x', 14);
      await qualityFinding('qx', 'x', relatedDiveId: 'b');
      final service = DiveMergeService(diveRepo);

      final outcome = await service.apply(['a', 'b']);
      expect((await quality('qx'))?.relatedDiveId, isNull);
      // The diver reopens it while the dives are combined.
      await (db.update(db.qualityFindings)..where((t) => t.id.equals('qx')))
          .write(const QualityFindingsCompanion(status: Value('open')));
      await service.undo(outcome.snapshot);

      final qx = await quality('qx');
      expect(qx?.status, 'open');
      expect(qx?.relatedDiveId, 'b');
    });

    test('consolidation Undo brings back the secondary and target '
        'dismissed findings', () async {
      await dive('t', 9);
      await dive('s', 9);
      await safetyFinding('ft', 't');
      await safetyFinding('fs', 's');
      await qualityFinding('qt', 't');
      await qualityFinding('qs', 's');
      final service = DiveConsolidationService(diveRepo);

      final outcome = await service.apply(
        targetDiveId: 't',
        secondaryDiveIds: ['s'],
      );
      await service.undo(outcome.snapshot);

      expect(await dismissedAt('ft'), 5);
      expect(await dismissedAt('fs'), 5);
      expect((await quality('qt'))?.status, 'dismissed');
      expect((await quality('qs'))?.status, 'dismissed');
    });
  });
}
