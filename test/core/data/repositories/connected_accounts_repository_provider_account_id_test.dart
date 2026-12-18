import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';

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
