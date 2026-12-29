import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;

import '../../../../support/fake_keychain_storage.dart';

domain.ConnectedAccount _account({
  String? url = 'https://photos.example.com',
}) => domain.ConnectedAccount(
  id: 'acc-i',
  kind: AccountKind.immich,
  label: 'photos.example.com',
  accountIdentifier: url,
  createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
  updatedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
);

void main() {
  late InMemoryKeychain keychain;
  late AccountCredentialsStore credentials;
  late ImmichAccountAdapter adapter;
  late List<http.Request> requests;

  setUp(() {
    keychain = InMemoryKeychain();
    credentials = AccountCredentialsStore(storage: keychain);
    requests = [];
    adapter = ImmichAccountAdapter(
      credentials: credentials,
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(jsonEncode({'id': 'u1', 'name': 'Ada'}), 200);
      }),
    );
  });

  test('is the Immich media source', () {
    expect(adapter.kind, AccountKind.immich);
    expect(adapter, isA<MediaSourceCapable>());
  });

  test('needs sign-in without a key on this device', () async {
    expect(await adapter.status(_account()), AccountStatus.needsSignIn);
    expect(await adapter.clientFor(_account()), isNull);
  });

  test('saves the key as {"apiKey": ...} under the account key', () async {
    await adapter.saveApiKey('acc-i', 'REPLACE_ME');

    expect(
      jsonDecode(keychain.values[AccountCredentialsStore.keyFor('acc-i')]!),
      {'apiKey': 'REPLACE_ME'},
    );
    expect(await adapter.status(_account()), AccountStatus.signedIn);
  });

  test('a client talks to the row server with the stored key', () async {
    await adapter.saveApiKey('acc-i', 'REPLACE_ME');

    final client = (await adapter.clientFor(_account()))!;
    await client.me();

    expect(client.baseUrl, 'https://photos.example.com');
    expect(requests.single.url.host, 'photos.example.com');
    expect(requests.single.headers['x-api-key'], 'REPLACE_ME');
  });

  test('no client for a row without a usable server URL', () async {
    await adapter.saveApiKey('acc-i', 'REPLACE_ME');

    expect(await adapter.clientFor(_account(url: null)), isNull);
    expect(await adapter.clientFor(_account(url: 'not a url')), isNull);
  });

  test('a damaged credentials blob reads as no key', () async {
    await credentials.write('acc-i', 'not json');
    expect(await adapter.status(_account()), AccountStatus.needsSignIn);
  });

  test('disconnect deletes the key and nothing else', () async {
    await adapter.saveApiKey('acc-i', 'REPLACE_ME');
    keychain.values['other'] = 'kept';

    await adapter.disconnect(_account());

    expect(await adapter.status(_account()), AccountStatus.needsSignIn);
    expect(
      keychain.values,
      isNot(contains(AccountCredentialsStore.keyFor('acc-i'))),
    );
    expect(keychain.values['other'], 'kept');
  });
}
