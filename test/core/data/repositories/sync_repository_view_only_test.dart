import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/view_only/trusted_writes.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../helpers/global_test_defaults.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';
import '../../../helpers/view_only_database.dart';

/// Issue #4165: what a view-only browser saves for itself never counts as
/// newer than the store's copy, and leaves nothing waiting to sync.
void main() {
  late SyncRepository repo;

  setUp(() async {
    await setUpViewOnlyTestDatabase();
    repo = SyncRepository();
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
    );
    await repo.clearAllSyncRecords();
  });

  tearDown(() async {
    applyGlobalTestDefaults();
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  Future<String?> clockOf(String id) async =>
      (await DatabaseService.instance.database
              .customSelect("SELECT hlc FROM dives WHERE id = '$id'")
              .getSingle())
          .readNullable<String>('hlc');

  Future<void> save(Future<void> Function() body) {
    ViewOnlyMode.instance.debugActive = true;
    return trustedWrites(TrustedWriter.computedResult, body);
  }

  test('a row from the store keeps its clock and is not pending', () async {
    final before = await clockOf('d1');
    expect(before, isNotNull);

    await save(
      () => repo.markRecordPending(
        entityType: 'dives',
        recordId: 'd1',
        localUpdatedAt: 5,
      ),
    );

    expect(await clockOf('d1'), before);
    expect(await repo.getPendingCount(), 0);
  });

  test('a row with no clock gets one older than any other', () async {
    await DatabaseService.instance.database.customStatement(
      'UPDATE dives SET hlc = NULL',
    );

    await save(
      () => repo.markRecordsPending(
        entityType: 'dives',
        recordIds: ['d1'],
        localUpdatedAt: 5,
      ),
    );

    final clock = Hlc.parse((await clockOf('d1'))!);
    expect(clock.compareTo(const Hlc(1, 0, '')), lessThan(0));
    expect(await repo.getPendingCount(), 0);
  });

  test('a clock issued for a batch insert is the oldest one too', () async {
    late String clock;
    await save(() async => clock = await repo.issueRowClock());
    expect(Hlc.parse(clock).physicalTime, 0);
  });

  test('its own deletes leave no record, and a peer\'s delete does', () async {
    await save(() async {
      await repo.logDeletion(entityType: 'diveSafetyFindings', recordId: 'a');
      await repo.logDeletions(
        entityType: 'diveSafetyFindings',
        recordIds: ['b', 'c'],
      );
      await repo.logDeletionIfMissing(
        entityType: 'dives',
        recordId: 'gone',
        deletedAt: 1,
        originHlc: '000000000000005:000000:phone',
      );
    });

    expect(
      [for (final d in await repo.getAllDeletions()) d.recordId],
      ['gone'],
    );
  });

  test('without view only, everything is stamped as before', () async {
    final before = await clockOf('d1');
    await repo.markRecordPending(
      entityType: 'dives',
      recordId: 'd1',
      localUpdatedAt: 5,
    );
    expect((await clockOf('d1'))!.compareTo(before!), greaterThan(0));
    expect(await repo.getPendingCount(), 1);
  });
}
