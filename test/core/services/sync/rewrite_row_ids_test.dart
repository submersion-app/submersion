import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/rewrite_row_ids.dart';

import '../../../helpers/test_database.dart';

/// Two devices that rewrite the same rows from the same synced state must
/// mint the same ids, and a device must never mint an id it tombstoned.
void main() {
  late AppDatabase db;

  setUp(() async => db = await setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  Future<String> mint(AppDatabase on, {String seed = 'd1:src-1'}) =>
      RewriteRowIds(
        on,
      ).next(entityType: 'gasSwitches', table: 'gas_switches', seed: seed);

  test('the same seed and state give the same id on two devices', () async {
    final phone = createTestDatabase();
    addTearDown(phone.close);

    expect(await mint(db), await mint(phone));
    expect(await mint(db), isNot(await mint(db, seed: 'd2:src-1')));
  });

  test('an id the device tombstoned is passed over, the same way on every '
      'device holding the tombstone', () async {
    final phone = createTestDatabase();
    addTearDown(phone.close);
    final first = await mint(db);
    for (final on in [db, phone]) {
      await SyncRepository(
        database: on,
      ).logDeletion(entityType: 'gasSwitches', recordId: first);
    }

    final next = await mint(db);

    expect(next, isNot(first));
    expect(await mint(phone), next);
  });

  test('a tombstone of another entity type does not move the id', () async {
    final first = await mint(db);
    await SyncRepository(
      database: db,
    ).logDeletion(entityType: 'diveTanks', recordId: first);

    expect(await mint(db), first);
  });

  test('one minter never hands out the same id twice', () async {
    final ids = RewriteRowIds(db);
    final a = await ids.next(
      entityType: 'gasSwitches',
      table: 'gas_switches',
      seed: 's',
    );
    final b = await ids.next(
      entityType: 'gasSwitches',
      table: 'gas_switches',
      seed: 's',
    );

    expect(a, isNot(b));
  });
}
