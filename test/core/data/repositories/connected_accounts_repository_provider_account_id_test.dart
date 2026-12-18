import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/database_service.dart';

import '../../../helpers/test_database.dart';

/// The provider's own id for the account a roster row signed in to (v455): a
/// Dropbox `account_id`. It reaches every device, so a sign-in anywhere can
/// be checked against the account the row was made for, not its email.
void main() {
  late ConnectedAccountsRepository repo;
  late SyncRepository sync;

  setUp(() async {
    await setUpTestDatabase();
    sync = SyncRepository();
    repo = ConnectedAccountsRepository(syncRepository: sync);
  });

  tearDown(tearDownTestDatabase);

  Future<bool> isPending(String id) async => (await sync.getPendingRecords())
      .any((r) => r.entityType == 'connectedAccounts' && r.recordId == id);

  test('a new row holds none', () async {
    final a = await repo.create(kind: AccountKind.dropbox, label: 'Dropbox');

    expect((await repo.getById(a.id))!.providerAccountId, isNull);
  });

  test(
    'setProviderAccountId stores the id and marks the row pending',
    () async {
      final a = await repo.create(kind: AccountKind.dropbox, label: 'Dropbox');
      await sync.clearPendingRecords();

      await repo.setProviderAccountId(a.id, 'dbid:personal');

      expect((await repo.getById(a.id))!.providerAccountId, 'dbid:personal');
      expect(await isPending(a.id), isTrue);
    },
  );

  Future<String?> hlcOf(String id) async =>
      (await DatabaseService.instance.database
              .customSelect(
                'SELECT hlc FROM connected_accounts WHERE id = ?',
                variables: [Variable.withString(id)],
              )
              .getSingle())
          .read<String?>('hlc');

  // A device with no sync backend records the id at launch: no clock, so the
  // row cannot later out-rank a peer's newer copy of it in the first pull.
  test('stamp: false stores the id without a clock or pending mark', () async {
    final a = await repo.create(kind: AccountKind.dropbox, label: 'Dropbox');
    await sync.clearPendingRecords();
    final hlc = await hlcOf(a.id);
    final updatedAt = (await repo.getById(a.id))!.updatedAt;

    await repo.setProviderAccountId(a.id, 'dbid:personal', stamp: false);
    await repo.updateLabels(
      a.id,
      accountIdentifier: 'diver@example.com',
      stamp: false,
    );

    final row = (await repo.getById(a.id))!;
    expect(row.providerAccountId, 'dbid:personal');
    expect(row.accountIdentifier, 'diver@example.com');
    expect(row.updatedAt, updatedAt);
    expect(await hlcOf(a.id), hlc);
    expect(await isPending(a.id), isFalse);
  });

  test('another account replaces it', () async {
    final a = await repo.create(kind: AccountKind.dropbox, label: 'Dropbox');
    await repo.setProviderAccountId(a.id, 'dbid:personal');

    await repo.setProviderAccountId(a.id, 'dbid:work');

    expect((await repo.getById(a.id))!.providerAccountId, 'dbid:work');
  });

  test('an unchanged id writes nothing', () async {
    final a = await repo.create(kind: AccountKind.dropbox, label: 'Dropbox');
    await repo.setProviderAccountId(a.id, 'dbid:personal');
    final before = (await repo.getById(a.id))!.updatedAt;
    await sync.clearPendingRecords();

    await repo.setProviderAccountId(a.id, 'dbid:personal');

    expect((await repo.getById(a.id))!.updatedAt, before);
    expect(await isPending(a.id), isFalse);
  });

  test('a blank id is ignored, never stored or cleared', () async {
    final a = await repo.create(kind: AccountKind.dropbox, label: 'Dropbox');
    await repo.setProviderAccountId(a.id, 'dbid:personal');
    await sync.clearPendingRecords();

    await repo.setProviderAccountId(a.id, '  ');

    expect((await repo.getById(a.id))!.providerAccountId, 'dbid:personal');
    expect(await isPending(a.id), isFalse);
  });

  test('onlyIfUnset records an id where none is held', () async {
    final a = await repo.create(kind: AccountKind.dropbox, label: 'Dropbox');
    await sync.clearPendingRecords();

    final written = await repo.setProviderAccountId(
      a.id,
      'dbid:personal',
      onlyIfUnset: true,
    );

    expect(written, isTrue);
    expect((await repo.getById(a.id))!.providerAccountId, 'dbid:personal');
    expect(await isPending(a.id), isTrue);
  });

  test('onlyIfUnset never replaces an id already held', () async {
    final a = await repo.create(kind: AccountKind.dropbox, label: 'Dropbox');
    await repo.setProviderAccountId(a.id, 'dbid:recorded');
    await sync.clearPendingRecords();

    final written = await repo.setProviderAccountId(
      a.id,
      'dbid:stale',
      onlyIfUnset: true,
    );

    expect(written, isFalse);
    expect((await repo.getById(a.id))!.providerAccountId, 'dbid:recorded');
    expect(await isPending(a.id), isFalse);
  });

  test('a row that is gone is left alone', () async {
    await repo.setProviderAccountId('missing', 'dbid:personal');

    expect(await repo.getById('missing'), isNull);
  });
}
