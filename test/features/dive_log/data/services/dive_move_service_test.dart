import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/services/dive_move_service.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DiveMoveService service;
  const now = 1700000000000;

  setUp(() async {
    db = await setUpTestDatabase();
    service = DiveMoveService(database: db);
    await db.batch((batch) {
      batch.insertAll(db.divers, [
        DiversCompanion.insert(
          id: 'from',
          name: 'From',
          createdAt: now,
          updatedAt: now,
        ),
        DiversCompanion.insert(
          id: 'to',
          name: 'To',
          createdAt: now,
          updatedAt: now,
        ),
      ]);
      batch.insert(
        db.dives,
        DivesCompanion.insert(
          id: 'dive',
          diverId: const Value('from'),
          diveDateTime: now,
          diveNumber: const Value(1),
          createdAt: now,
          updatedAt: now,
        ),
      );
      batch.insert(
        db.tags,
        TagsCompanion.insert(
          id: 'tag',
          diverId: const Value('from'),
          name: 'Private tag',
          createdAt: now,
          updatedAt: now,
        ),
      );
      batch.insert(
        db.diveTags,
        DiveTagsCompanion.insert(
          id: 'link',
          diveId: 'dive',
          tagId: 'tag',
          createdAt: now,
        ),
      );
    });
  });

  tearDown(tearDownTestDatabase);

  test(
    'preflight reports private links and remove resolution is atomic',
    () async {
      final assessment = await service.assess(
        diveIds: const ['dive'],
        toDiverId: 'to',
      );
      expect(assessment.fromDiverId, 'from');
      expect(assessment.conflicts.single.kind, DiveMoveConflictKind.tag);

      await service.move(
        assessment: assessment,
        resolutions: {
          assessment.conflicts.single.key: DiveMoveResolution.remove,
        },
      );

      expect(
        (await (db.select(
          db.dives,
        )..where((d) => d.id.equals('dive'))).getSingle()).diverId,
        'to',
      );
      expect(
        await (db.select(
          db.diveTags,
        )..where((l) => l.diveId.equals('dive'))).get(),
        isEmpty,
      );
    },
  );

  test(
    'missing resolution rolls the move back before changing the owner',
    () async {
      final assessment = await service.assess(
        diveIds: const ['dive'],
        toDiverId: 'to',
      );
      await expectLater(
        service.move(assessment: assessment, resolutions: const {}),
        throwsArgumentError,
      );
      expect(
        (await (db.select(
          db.dives,
        )..where((d) => d.id.equals('dive'))).getSingle()).diverId,
        'from',
      );
      expect(
        await (db.select(
          db.diveTags,
        )..where((l) => l.diveId.equals('dive'))).get(),
        hasLength(1),
      );
    },
  );
}
