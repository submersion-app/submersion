import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/adapters/dropbox_account_adapter.dart';
import 'package:submersion/core/services/accounts/dropbox_account_id_backfill.dart';
import 'package:submersion/core/services/cloud_storage/dropbox/dropbox_auth_store.dart';

import '../../../helpers/test_database.dart';
import '../../../support/fake_keychain_storage.dart';

/// A Dropbox row signed in before v450 has no account id on record. The
/// startup pass records it while the token still works, because "Sign in
/// again" only runs once Dropbox has refused the token, too late to ask.
void main() {
  late InMemoryKeychain keychain;
  late ConnectedAccountsRepository accounts;
  late int accountCalls;
  late bool refuse;

  setUp(() async {
    await setUpTestDatabase();
    keychain = InMemoryKeychain();
    accounts = ConnectedAccountsRepository();
    accountCalls = 0;
    refuse = false;
  });

  tearDown(tearDownTestDatabase);

  http.Response json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  DropboxAccountIdBackfill backfill() => DropboxAccountIdBackfill(
    accounts: accounts,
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
          return json({
            'account_id': 'dbid:personal',
            'email': 'diver@example.com',
          });
        }
        return http.Response('unexpected', 500);
      }),
    ),
  );

  Future<String> signedInRow({String? storedId}) async {
    final row = await accounts.create(
      kind: AccountKind.dropbox,
      label: 'Dropbox',
      accountIdentifier: 'diver@example.com',
    );
    await DropboxAuthStore(
      storage: keychain,
      storageKey: AccountCredentialsStore.keyFor(row.id),
    ).save(DropboxAuthData(refreshToken: 'rt', accountId: storedId));
    return row.id;
  }

  test('records the id of a signed-in row that has none', () async {
    final id = await signedInRow();

    await backfill().run();

    expect((await accounts.getById(id))!.providerAccountId, 'dbid:personal');
  });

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

  test('another kind is never touched', () async {
    final row = await accounts.create(kind: AccountKind.s3, label: 'b @ h');

    await backfill().run();

    expect((await accounts.getById(row.id))!.providerAccountId, isNull);
    expect(accountCalls, 0);
  });
}
