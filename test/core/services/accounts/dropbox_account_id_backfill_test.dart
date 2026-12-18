import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/adapters/dropbox_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/accounts/dropbox_account_id_backfill.dart';
import 'package:submersion/core/services/cloud_storage/dropbox/dropbox_auth_store.dart';

import '../../../helpers/test_database.dart';
import '../../../support/fake_keychain_storage.dart';

/// A Dropbox row signed in before v455 has no account id on record. The pass
/// run after a completed sync records it while the token still works,
/// because "Sign in again" only runs once Dropbox has refused the token, too
/// late to ask.
void main() {
  late InMemoryKeychain keychain;
  late ConnectedAccountsRepository accounts;
  late int accountCalls;
  late bool refuse;
  late Future<void> Function()? duringLookup;

  setUp(() async {
    await setUpTestDatabase();
    keychain = InMemoryKeychain();
    accounts = ConnectedAccountsRepository();
    accountCalls = 0;
    refuse = false;
    duringLookup = null;
  });

  tearDown(tearDownTestDatabase);

  http.Response json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  DropboxAccountIdBackfill backfill({Duration? lookupTimeout}) =>
      DropboxAccountIdBackfill(
        accounts: accounts,
        lookupTimeout: lookupTimeout,
        adapter: DropboxAccountAdapter(
          authStoreFactory: (key) =>
              DropboxAuthStore(storage: keychain, storageKey: key),
          httpClient: MockClient((request) async {
            if (refuse) return json({'error': 'invalid_grant'}, 400);
            if (request.url.path == '/oauth2/token') {
              return json({'access_token': 'at', 'expires_in': 14400});
            }
            if (request.url.path == '/2/users/get_current_account') {
              accountCalls++;
              await duringLookup?.call();
              return json({
                'account_id': 'dbid:personal',
                'email': 'diver@example.com',
              });
            }
            return http.Response('unexpected', 500);
          }),
        ),
      );

  Future<String> signedInRow({
    String? storedId,
    String? identifier = 'diver@example.com',
  }) async {
    final row = await accounts.create(
      kind: AccountKind.dropbox,
      label: 'Dropbox',
      accountIdentifier: identifier,
    );
    await DropboxAuthStore(
      storage: keychain,
      storageKey: AccountCredentialsStore.keyFor(row.id),
    ).save(
      DropboxAuthData(
        refreshToken: 'rt',
        email: 'diver@example.com',
        accountId: storedId,
      ),
    );
    return row.id;
  }

  test('records the id of a signed-in row that has none', () async {
    final id = await signedInRow();

    await backfill().run();

    expect((await accounts.getById(id))!.providerAccountId, 'dbid:personal');
  });

  // A row seeded from the pre-account config has no email: one is recorded
  // with the id, so a refused sign-in can name the account on record.
  test('records the email of a row that has none', () async {
    final id = await signedInRow(identifier: null);

    await backfill().run();

    final row = (await accounts.getById(id))!;
    expect(row.providerAccountId, 'dbid:personal');
    expect(row.accountIdentifier, 'diver@example.com');
  });

  test('keeps the email a row already has', () async {
    final id = await signedInRow(identifier: 'other@example.com');

    await backfill().run();

    expect(
      (await accounts.getById(id))!.accountIdentifier,
      'other@example.com',
    );
  });

  test('an id recorded while it asks Dropbox is not replaced', () async {
    final id = await signedInRow();
    duringLookup = () => accounts.setProviderAccountId(id, 'dbid:signed-in');

    await backfill().run();

    expect((await accounts.getById(id))!.providerAccountId, 'dbid:signed-in');
  });

  // The after-sync pass holds the sync lock, so a Dropbox that never answers
  // must not hold it: the lookup gives up, and its late answer writes nothing
  // to the roster, where it could land in the middle of a later pull.
  test(
    'a lookup Dropbox never answers ends the pass and writes nothing',
    () async {
      final id = await signedInRow();
      final answer = Completer<void>();
      duringLookup = () => answer.future;

      await backfill(lookupTimeout: const Duration(milliseconds: 50)).run();
      expect((await accounts.getById(id))!.providerAccountId, isNull);

      answer.complete();
      await pumpEventQueue();
      expect((await accounts.getById(id))!.providerAccountId, isNull);
    },
  );

  test('takes a stored id without asking Dropbox', () async {
    final id = await signedInRow(storedId: 'dbid:stored');

    await backfill().run();

    expect((await accounts.getById(id))!.providerAccountId, 'dbid:stored');
    expect(accountCalls, 0);
  });

  test('leaves a row that already has one alone', () async {
    final id = await signedInRow();
    await accounts.setProviderAccountId(id, 'dbid:recorded');

    await backfill().run();

    expect((await accounts.getById(id))!.providerAccountId, 'dbid:recorded');
    expect(accountCalls, 0);
  });

  test('skips a row signed out on this device', () async {
    final row = await accounts.create(
      kind: AccountKind.dropbox,
      label: 'Dropbox',
    );

    await backfill().run();

    expect((await accounts.getById(row.id))!.providerAccountId, isNull);
    expect(accountCalls, 0);
  });

  test('a refused token records nothing and does not throw', () async {
    final id = await signedInRow();
    refuse = true;

    await backfill().run();

    expect((await accounts.getById(id))!.providerAccountId, isNull);
  });

  test('a roster that cannot be read ends quietly', () async {
    await expectLater(
      DropboxAccountIdBackfill(accounts: _UnreadableAccounts()).run(),
      completes,
    );
  });

  group('runWhenNotSyncing', () {
    test('records the id on a device with no sync backend', () async {
      final id = await signedInRow();

      await backfill().runWhenNotSyncing();

      expect((await accounts.getById(id))!.providerAccountId, 'dbid:personal');
    });

    // A syncing device waits for its first completed sync, so the row it
    // stamps already holds the peers' edits.
    test('leaves a syncing device to the after-sync pass', () async {
      final id = await signedInRow();
      // setSyncAccount updates the metadata row, which the app always has.
      await SyncRepository().getOrCreateMetadata();
      await SyncRepository().setSyncAccount(
        accountId: id,
        providerType: CloudProviderType.dropbox,
      );

      await backfill().runWhenNotSyncing();

      expect((await accounts.getById(id))!.providerAccountId, isNull);
      expect(accountCalls, 0);
    });
  });

  test('another kind is never touched', () async {
    final row = await accounts.create(kind: AccountKind.s3, label: 'b @ h');

    await backfill().run();

    expect((await accounts.getById(row.id))!.providerAccountId, isNull);
    expect(accountCalls, 0);
  });
}

class _UnreadableAccounts extends ConnectedAccountsRepository {
  @override
  Future<List<ConnectedAccount>> getAll() => Future.error(StateError('locked'));
}
