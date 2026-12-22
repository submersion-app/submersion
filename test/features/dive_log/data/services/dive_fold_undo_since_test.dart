import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/courses/data/repositories/course_requirement_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// What a combine or consolidation Undo reads from the state the fold left
/// rather than from the state it finds: which course credits the fold moved
/// (decided by the courses the requirements had when it ran), and the
/// finding dismissals the diver changed on a consolidation's target since.
/// Foreign keys stay ON, as in the app, so the dive delete's cascades fire.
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

  test('combine Undo brings back a credit the fold dropped after the moved '
      "credit's requirement is deleted", () async {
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
    for (final (requirementId, diveId) in [('r1', 'a'), ('r2', 'b')]) {
      await dive(diveId, diveId == 'a' ? 9 : 10);
      await db
          .into(db.courseRequirementDives)
          .insert(
            CourseRequirementDivesCompanion.insert(
              id: CourseRequirementRepository.linkIdFor(requirementId, diveId),
              requirementId: requirementId,
              diveId: diveId,
              createdAt: 0,
            ),
          );
    }
    final service = DiveMergeService(diveRepo);
    // One course: a's r1 credit moves to the combined dive, b's r2 drops.
    final outcome = await service.apply(['a', 'b']);
    await (db.delete(
      db.courseRequirements,
    )..where((t) => t.id.equals('r1'))).go();

    await service.undo(outcome.snapshot);

    final credits = {
      for (final r in await db.select(db.courseRequirementDives).get())
        (r.diveId, r.requirementId),
    };
    expect(credits, {('b', 'r2')});
  });

  group('consolidation Undo and the target findings', () {
    Future<void> seedTargetFindings() async {
      await db
          .into(db.diveSafetyFindings)
          .insert(
            DiveSafetyFindingsCompanion.insert(
              id: 'ft',
              diveId: 't',
              ruleId: 'fastAscent',
              severity: 'warning',
              engineVersion: 1,
              createdAt: 0,
            ).copyWith(dismissedAt: const Value(5)),
          );
      for (final (id, status) in [('qt', 'dismissed'), ('qr', 'resolved')]) {
        await db
            .into(db.qualityFindings)
            .insert(
              QualityFindingsCompanion.insert(
                id: id,
                diveId: 't',
                detectorId: 'det',
                detectorVersion: 1,
                category: 'profile',
                severity: 'info',
                createdAt: 0,
                updatedAt: 0,
              ).copyWith(status: Value(status)),
            );
      }
    }

    Future<int?> dismissedAt(String id) async => (await (db.select(
      db.diveSafetyFindings,
    )..where((t) => t.id.equals(id))).getSingle()).dismissedAt;

    Future<String> status(String id) async => (await (db.select(
      db.qualityFindings,
    )..where((t) => t.id.equals(id))).getSingle()).status;

    Future<void> setStatus(String id, String value) =>
        (db.update(db.qualityFindings)..where((t) => t.id.equals(id))).write(
          QualityFindingsCompanion(status: Value(value)),
        );

    test('keeps a dismissal the diver took back since', () async {
      await dive('t', 9);
      await dive('s', 9);
      await seedTargetFindings();
      final service = DiveConsolidationService(diveRepo);
      final outcome = await service.apply(
        targetDiveId: 't',
        secondaryDiveIds: ['s'],
      );
      await (db.update(db.diveSafetyFindings)..where((t) => t.id.equals('ft')))
          .write(const DiveSafetyFindingsCompanion(dismissedAt: Value(null)));
      await setStatus('qt', 'open');

      await service.undo(outcome.snapshot);

      expect(await dismissedAt('ft'), isNull);
      expect(await status('qt'), 'open');
    });

    test('keeps a dismissal the diver made since', () async {
      await dive('t', 9);
      await dive('s', 9);
      await seedTargetFindings();
      await setStatus('qt', 'open');
      final service = DiveConsolidationService(diveRepo);
      final outcome = await service.apply(
        targetDiveId: 't',
        secondaryDiveIds: ['s'],
      );
      await setStatus('qt', 'dismissed');

      await service.undo(outcome.snapshot);

      expect(await status('qt'), 'dismissed');
    });

    test('puts back a resolved finding a rescan reopened, and a dismissal '
        'left alone', () async {
      await dive('t', 9);
      await dive('s', 9);
      await seedTargetFindings();
      final service = DiveConsolidationService(diveRepo);
      final outcome = await service.apply(
        targetDiveId: 't',
        secondaryDiveIds: ['s'],
      );
      // A rescan of the consolidated dive raises it again.
      await setStatus('qr', 'open');

      await service.undo(outcome.snapshot);

      expect(await status('qr'), 'resolved');
      expect(await dismissedAt('ft'), 5);
      expect(await status('qt'), 'dismissed');
    });
  });
}
