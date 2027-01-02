import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart'
    show DiveComputersCompanion, DiveDataSourcesCompanion;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/dive_import/domain/services/dive_matcher.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/universal_import/data/services/import_duplicate_checker.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/services/import_guide_role_keeper.dart';
import 'package:submersion/features/universal_import/data/services/payload_merger.dart';
import 'package:submersion/features/universal_import/presentation/providers/import_consolidation_service.dart';

import '../../../../helpers/test_database.dart';

/// A keeper whose write after the fold fails.
class _FailingRestore extends ImportGuideRoleKeeper {
  const _FailingRestore(super.buddies, super.dives, super.payload);

  @override
  Future<void> restore(
    String targetDiveId,
    Map<String, List<String>> roles,
  ) async => throw StateError('no write');
}

/// A keeper whose read before the fold fails.
class _FailingRead extends ImportGuideRoleKeeper {
  const _FailingRead(super.buddies, super.dives, super.payload);

  @override
  Future<Map<String, List<String>>> rolesToKeep({
    required String targetDiveId,
    required String importedDiveId,
  }) async => throw StateError('no read');
}

/// A dive imported while Diving Log's Divemaster field still became Dive
/// Guide, imported again and folded into the stored one (issue #6231).
void main() {
  late BuddyRepository buddies;
  late DiveRepository dives;

  setUp(() async {
    await setUpTestDatabase();
    buddies = BuddyRepository();
    dives = DiveRepository();
  });

  tearDown(tearDownTestDatabase);

  Future<List<String>> rolesAfterFold({
    required List<String> stored,
    required List<String> imported,
    String source = 'divinglog_sqlite',
    String? storedFormat = 'divingLogSqlite',
    bool downloadedToo = false,
    ImportGuideRoleKeeper Function(
          BuddyRepository,
          DiveRepository,
          ImportPayload,
        )
        keeper =
        ImportGuideRoleKeeper.new,
  }) async {
    for (final id in ['stored', 'imported']) {
      await dives.createDive(
        Dive(
          id: id,
          dateTime: DateTime.utc(2024, 6, 1, 9),
          maxDepth: 18,
          runtime: const Duration(minutes: 40),
        ),
      );
    }
    // The same computer's recording, downloaded and read from the file: the
    // list shown folds the two into the download.
    final computerId = Value(downloadedToo ? 'computer' : null);
    if (downloadedToo) {
      final db = DatabaseService.instance.database;
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion.insert(
              id: 'computer',
              name: 'Computer',
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    }
    if (storedFormat != null) {
      final now = DateTime.utc(2024, 7);
      await dives.saveComputerReading(
        DiveDataSourcesCompanion(
          id: const Value('source'),
          diveId: const Value('stored'),
          computerId: computerId,
          isPrimary: Value(!downloadedToo),
          sourceFileFormat: Value(storedFormat),
          importedAt: Value(now),
          createdAt: Value(now),
        ),
      );
    }
    if (downloadedToo) {
      final now = DateTime.utc(2024, 6, 2);
      await dives.saveComputerReading(
        DiveDataSourcesCompanion(
          id: const Value('download'),
          diveId: const Value('stored'),
          computerId: computerId,
          isPrimary: const Value(true),
          importedAt: Value(now),
          createdAt: Value(now),
        ),
      );
    }
    final (:buddy, created: _) = await buddies.resolveByName('Carol');
    await buddies.addBuddyToDiveWithRoles('stored', buddy.id, stored);
    await buddies.addBuddyToDiveWithRoles('imported', buddy.id, imported);

    final payload = ImportPayload(
      entities: const {},
      metadata: {'source': source},
    );
    final summary = await performConsolidations(
      indices: {0},
      diveIdByIndex: {0: 'imported'},
      duplicateResult: const ImportDuplicateResult(
        diveMatches: {
          0: DiveMatchResult(diveId: 'stored', score: 1, timeDifferenceMs: 0),
        },
      ),
      consolidationService: DiveConsolidationService(dives),
      diveRepository: dives,
      guideRoles: keeper(buddies, dives, payload),
    );
    expect(summary.consolidated, 1);
    expect(summary.failed, 0);
    return (await buddies.getBuddiesForDive('stored')).single.roleIds;
  }

  test('a stored Dive Guide gains no second role', () async {
    expect(
      await rolesAfterFold(
        stored: [DiveRole.diveGuideId],
        imported: [DiveRole.diveMasterId],
      ),
      [DiveRole.diveGuideId],
    );
  });

  test('nor on a dive that was downloaded as well', () async {
    expect(
      await rolesAfterFold(
        stored: [DiveRole.diveGuideId],
        imported: [DiveRole.diveMasterId],
        downloadedToo: true,
      ),
      [DiveRole.diveGuideId],
    );
  });

  for (final (what, keeper) in [
    ('read', _FailingRead.new),
    ('put back', _FailingRestore.new),
  ]) {
    test('roles that cannot be $what do not undo the fold', () async {
      expect(
        await rolesAfterFold(
          stored: [DiveRole.diveGuideId],
          imported: [DiveRole.diveMasterId],
          keeper: keeper,
        ),
        unorderedEquals([DiveRole.diveGuideId, DiveRole.diveMasterId]),
      );
    });
  }

  for (final format in [null, 'uddf']) {
    test('a Dive Guide on a dive from ${format ?? 'no file'} was meant, so '
        'the Divemaster is added', () async {
      expect(
        await rolesAfterFold(
          stored: [DiveRole.diveGuideId],
          imported: [DiveRole.diveMasterId],
          storedFormat: format,
        ),
        unorderedEquals([DiveRole.diveGuideId, DiveRole.diveMasterId]),
      );
    });
  }

  test('a dive from a DiveMate file holds the same mistake', () async {
    expect(
      await rolesAfterFold(
        stored: [DiveRole.diveGuideId],
        imported: [DiveRole.diveMasterId],
        source: 'divemate_ddb',
        storedFormat: 'diveMateDdb',
      ),
      [DiveRole.diveGuideId],
    );
  });

  test('a stored Buddy still becomes the Divemaster', () async {
    expect(
      await rolesAfterFold(
        stored: [DiveRole.buddyId],
        imported: [DiveRole.diveMasterId],
      ),
      contains(DiveRole.diveMasterId),
    );
  });

  test('another imported role is still added', () async {
    expect(
      await rolesAfterFold(
        stored: [DiveRole.diveGuideId],
        imported: [DiveRole.instructorId],
      ),
      unorderedEquals([DiveRole.diveGuideId, DiveRole.instructorId]),
    );
  });

  test('is for the formats that used to import a Dive Guide', () {
    bool applies(String source) => ImportGuideRoleKeeper(
      buddies,
      dives,
      ImportPayload(entities: const {}, metadata: {'source': source}),
    ).appliesTo(0);
    expect(applies('divinglog_sqlite'), isTrue);
    expect(applies('divemate_ddb'), isTrue);
    expect(applies('uddf'), isFalse);
    expect(
      ImportGuideRoleKeeper(
        buddies,
        dives,
        const ImportPayload(entities: {}),
      ).appliesTo(0),
      isFalse,
    );
  });

  test('another format adds the Divemaster to a stored Dive Guide', () async {
    expect(
      await rolesAfterFold(
        stored: [DiveRole.diveGuideId],
        imported: [DiveRole.diveMasterId],
        source: 'uddf',
      ),
      unorderedEquals([DiveRole.diveGuideId, DiveRole.diveMasterId]),
    );
  });

  test('goes by the file of each dive when several are imported', () {
    FilePayload file(String id, String? source) => FilePayload(
      fileId: id,
      fileName: 'log',
      payload: ImportPayload(
        entities: {
          ImportEntityType.dives: [
            {'dateTime': DateTime.utc(2024, 6, 1, 9)},
          ],
        },
        metadata: {'source': ?source},
      ),
    );
    final keeper = ImportGuideRoleKeeper(
      buddies,
      dives,
      const PayloadMerger().merge([
        file('f0', 'uddf'),
        file('f1', 'divinglog_sqlite'),
        file('f2', null),
        file('f3', 'divemate_ddb'),
      ]),
    );
    expect(
      [for (var i = 0; i < 5; i++) keeper.appliesTo(i)],
      [false, true, false, true, false],
    );
  });
}
