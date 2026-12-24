import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/test_database.dart';

/// Sync of `courseInstructors` (issue #5728), a child of courses that syncs
/// on its own clock: it survives a round trip, goes out only when it changed,
/// and merges by the newer copy.
void main() {
  late SyncDataSerializer serializer;

  setUp(() async {
    await setUpTestDatabase();
    serializer = SyncDataSerializer();
  });

  tearDown(tearDownTestDatabase);

  Future<void> seedFixture() async {
    final db = DatabaseService.instance.database;
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('diver-1', 'Test Diver', 1000, 1000)",
    );
    await db.customStatement(
      "INSERT INTO buddies (id, name, created_at, updated_at) "
      "VALUES ('buddy-1', 'Anna Lee', 1000, 1000)",
    );
    await db.customStatement(
      "INSERT INTO courses (id, diver_id, name, agency, start_date, "
      "created_at, updated_at, hlc) VALUES ('course-1', 'diver-1', 'Deep', "
      "'padi', 1000, 1000, 1000, '0000000002000:0000:dev-1')",
    );
    await db.customStatement(
      "INSERT INTO course_instructors (id, course_id, buddy_id, name, "
      "number, role, sort_order, created_at, updated_at, hlc) VALUES "
      "('ci-1', 'course-1', 'buddy-1', 'Anna Lee', '123', 'instructor', 0, "
      "1000, 1000, '0000000002000:0000:dev-1'), "
      "('ci-2', 'course-1', NULL, 'Sam Okafor', NULL, "
      "'assistantInstructor', 1, 1000, 1000, '0000000002000:0000:dev-1')",
    );
  }

  test(
    'a full export carries every entry and a round trip keeps them',
    () async {
      await seedFixture();
      final db = DatabaseService.instance.database;

      final payload = await serializer.exportChangeset(
        deviceId: 'dev-1',
        hlcWatermark: null,
        deletions: const [],
      );
      expect(payload.data.courseInstructors, hasLength(2));

      await db.customStatement('DELETE FROM course_instructors');
      for (final row in payload.data.courseInstructors) {
        await serializer.upsertRecord('courseInstructors', row);
      }

      final rows = await db
          .customSelect(
            'SELECT id, buddy_id, name, number, role, sort_order '
            'FROM course_instructors ORDER BY sort_order',
          )
          .get();
      expect(rows.map((r) => r.data).toList(), [
        {
          'id': 'ci-1',
          'buddy_id': 'buddy-1',
          'name': 'Anna Lee',
          'number': '123',
          'role': 'instructor',
          'sort_order': 0,
        },
        {
          'id': 'ci-2',
          'buddy_id': null,
          'name': 'Sam Okafor',
          'number': null,
          'role': 'assistantInstructor',
          'sort_order': 1,
        },
      ]);
    },
  );

  // An entry goes out on its own clock, so a change to its course alone does
  // not send every entry again.
  test('an incremental export sends only the entries that changed', () async {
    await seedFixture();
    await DatabaseService.instance.database.customStatement(
      "UPDATE course_instructors SET hlc = '0000000004000:0000:dev-1' "
      "WHERE id = 'ci-2'",
    );
    final payload = await serializer.exportChangeset(
      deviceId: 'dev-1',
      hlcWatermark: '0000000003000:0000:dev-1',
      deletions: const [],
    );
    expect(payload.data.courseInstructors.map((r) => r['id']), ['ci-2']);
  });

  // The migration leaves its entries without a clock, so the watermark alone
  // would never send one, and a device that got the course after its own
  // upgrade would see only the instructors added since.
  test('a changed course brings along its entries with no clock', () async {
    await seedFixture();
    final db = DatabaseService.instance.database;
    await db.customStatement(
      "UPDATE course_instructors SET hlc = NULL WHERE id = 'ci-1'",
    );
    Future<List<Object?>> sentSince(String watermark) async => [
      for (final r in (await serializer.exportChangeset(
        deviceId: 'dev-1',
        hlcWatermark: watermark,
        deletions: const [],
      )).data.courseInstructors)
        r['id'],
    ];

    expect(await sentSince('0000000003000:0000:dev-1'), isEmpty);
    await db.customStatement(
      "UPDATE courses SET hlc = '0000000004000:0000:dev-1'",
    );
    expect(await sentSince('0000000003000:0000:dev-1'), ['ci-1']);
  });

  test('an upsert clears a name the remote copy cleared', () async {
    await seedFixture();
    final db = DatabaseService.instance.database;
    final remote = Map<String, dynamic>.of(
      (await serializer.fetchRecord('courseInstructors', 'ci-1'))!,
    )..['number'] = null;
    await serializer.upsertRecord('courseInstructors', remote);
    final row = await db
        .customSelect("SELECT number FROM course_instructors WHERE id = 'ci-1'")
        .getSingle();
    expect(row.data['number'], isNull);
  });

  test('fetchRecord reads an entry by id', () async {
    await seedFixture();
    final record = await serializer.fetchRecord('courseInstructors', 'ci-2');
    expect(record, containsPair('role', 'assistantInstructor'));
    expect(record, containsPair('courseId', 'course-1'));
  });

  test('entries survive the payload being written out and read back', () async {
    await seedFixture();
    final payload = await serializer.exportChangeset(
      deviceId: 'dev-1',
      hlcWatermark: null,
      deletions: const [],
    );
    final read = SyncData.fromJson(
      jsonDecode(jsonEncode(payload.data.toJson())) as Map<String, dynamic>,
    );
    expect(read.courseInstructors, payload.data.courseInstructors);
  });

  // A diver removing somebody on one device removes them on the others.
  test('a deletion from another device removes only that entry', () async {
    await seedFixture();
    expect(await serializer.recordIdsFor('courseInstructors'), {
      'ci-1',
      'ci-2',
    });

    final result =
        await SyncService(
          syncRepository: SyncRepository(),
          serializer: serializer,
        ).debugApplyPayload(
          const SyncPayload(
            version: syncFormatVersion,
            exportedAt: 9000,
            deviceId: 'peer',
            lastSyncTimestamp: null,
            checksum: '',
            data: SyncData(),
            deletions: {
              'courseInstructors': [
                SyncDeletion(
                  id: 'ci-1',
                  deletedAt: 5000,
                  hlc: '0000000005000:0000:peer',
                ),
              ],
            },
          ),
        );

    expect(result.recordsFailed, 0);
    expect(await serializer.recordIdsFor('courseInstructors'), {'ci-2'});
  });

  // The entry the old columns name has the same id on every device, and can be
  // put back and removed again. The newest removal is the one that counts, for
  // this row and for the devices that read this one's log.
  group('an entry removed, put back and removed again', () {
    Future<void> remove(String hlc) async {
      final result =
          await SyncService(
            syncRepository: SyncRepository(),
            serializer: serializer,
          ).debugApplyPayload(
            SyncPayload(
              version: syncFormatVersion,
              exportedAt: 9000,
              deviceId: 'peer',
              lastSyncTimestamp: null,
              checksum: '',
              data: const SyncData(),
              deletions: {
                'courseInstructors': [
                  SyncDeletion(id: 'ci-1', deletedAt: 5000, hlc: hlc),
                ],
              },
            ),
          );
      expect(result.recordsFailed, 0);
    }

    test('is relayed with its newest removal', () async {
      await seedFixture();
      final sync = SyncRepository();
      await sync.logDeletion(
        entityType: 'courseInstructors',
        recordId: 'ci-1',
        deletedAt: 1500,
        relayed: true,
        originHlc: '0000000001500:0000:peer',
      );

      await remove('0000000005000:0000:peer');

      final marks = [
        for (final d in await sync.getAllDeletions())
          if (d.entityType == 'courseInstructors') d.originHlc,
      ];
      expect(marks, ['0000000005000:0000:peer']);
    });

    test('goes though its last change here is still unsent', () async {
      await seedFixture();
      await SyncRepository().markRecordPending(
        entityType: 'courseInstructors',
        recordId: 'ci-1',
        localUpdatedAt: 1000,
      );
      await DatabaseService.instance.database.customStatement(
        "UPDATE course_instructors SET hlc = '0000000002000:0000:dev-1'",
      );

      await remove('0000000005000:0000:peer');

      expect(await serializer.recordIdsFor('courseInstructors'), {'ci-2'});
    });
  });

  test('it merges by its own clock, not through its course', () {
    expect(SyncService.entityHasUpdatedAt['courseInstructors'], isTrue);
    expect(
      SyncDataSerializer.parentGatedChildEntities,
      isNot(contains('courseInstructors')),
    );
    expect(
      SyncRepository.hlcTargets['courseInstructors']!.table,
      'course_instructors',
    );
  });

  // The migration makes the same entry on every device, with no clock. A
  // device that has only that copy must not undo an edit made on another.
  group('an entry the migration made', () {
    Future<Map<String, dynamic>> storedEntry() async =>
        (await serializer.fetchRecord('courseInstructors', 'ci-1'))!;

    Future<void> apply(Map<String, dynamic> row) async {
      final result =
          await SyncService(
            syncRepository: SyncRepository(),
            serializer: serializer,
          ).debugApplyPayload(
            SyncPayload(
              version: syncFormatVersion,
              exportedAt: 9000,
              deviceId: 'peer',
              lastSyncTimestamp: null,
              checksum: '',
              data: SyncData(courseInstructors: [row]),
              deletions: const {},
            ),
          );
      expect(result.recordsFailed, 0);
    }

    Future<void> setEntry(String assignments) =>
        DatabaseService.instance.database.customStatement(
          "UPDATE course_instructors SET $assignments WHERE id = 'ci-1'",
        );

    test('does not undo an edit made here', () async {
      await seedFixture();
      final untouched = {...await storedEntry(), 'hlc': null};
      await setEntry(
        "role = 'assistantInstructor', number = '999', updated_at = 5000, "
        "hlc = '0000000005000:0000:dev-1'",
      );

      await apply(untouched);

      final kept = await storedEntry();
      expect(kept['role'], 'assistantInstructor');
      expect(kept['number'], '999');
    });

    test('takes an edit made on another device, its clears included', () async {
      await seedFixture();
      await setEntry('hlc = NULL');
      final edited = {
        ...await storedEntry(),
        'role': 'diveMaster',
        'number': null,
        'updatedAt': 5000,
        'hlc': '0000000005000:0000:peer',
      };

      await apply(edited);

      final merged = await storedEntry();
      expect(merged['role'], 'diveMaster');
      expect(merged['number'], isNull);
    });
  });
}
