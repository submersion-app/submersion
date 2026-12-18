import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';

import '../../../helpers/test_database.dart';

/// v453 connected_accounts.provider_account_id travels with the roster row,
/// so a device that never signed in to the account can still refuse a
/// different Dropbox account behind the same email.
void main() {
  late SyncDataSerializer serializer;
  late ConnectedAccountsRepository repo;

  setUp(() async {
    await setUpTestDatabase();
    serializer = SyncDataSerializer();
    repo = ConnectedAccountsRepository();
  });

  tearDown(tearDownTestDatabase);

  Future<String> dropboxRow() async {
    final a = await repo.create(kind: AccountKind.dropbox, label: 'Dropbox');
    await repo.setProviderAccountId(a.id, 'dbid:personal');
    return a.id;
  }

  test('the id travels with the row', () async {
    final id = await dropboxRow();
    final fetched = (await serializer.fetchRecord('connectedAccounts', id))!;
    expect(fetched['providerAccountId'], 'dbid:personal');

    await serializer.deleteRecord('connectedAccounts', id);
    await serializer.upsertRecord('connectedAccounts', fetched);

    expect((await repo.getById(id))!.providerAccountId, 'dbid:personal');
  });

  test(
    'a row from a peer that predates the column keeps the local id',
    () async {
      final id = await dropboxRow();
      final fetched = (await serializer.fetchRecord('connectedAccounts', id))!;
      final fromOlderPeer = {...fetched, 'label': 'Renamed'}
        ..remove('providerAccountId');

      await serializer.upsertRecord('connectedAccounts', fromOlderPeer);

      final account = (await repo.getById(id))!;
      expect(account.label, 'Renamed');
      expect(account.providerAccountId, 'dbid:personal');
    },
  );

  // A peer on this build that never recorded the id exports it as null:
  // "not seen yet", not a clear.
  test('a peer\'s null id keeps the local one', () async {
    final id = await dropboxRow();
    final fetched = (await serializer.fetchRecord('connectedAccounts', id))!;
    final fromPeer = {
      ...fetched,
      'nickname': 'Personal',
      'providerAccountId': null,
    };

    await serializer.upsertRecord('connectedAccounts', fromPeer);
    await serializer.upsertRecords('connectedAccounts', [fromPeer]);

    final account = (await repo.getById(id))!;
    expect(account.nickname, 'Personal');
    expect(account.providerAccountId, 'dbid:personal');
  });
}
