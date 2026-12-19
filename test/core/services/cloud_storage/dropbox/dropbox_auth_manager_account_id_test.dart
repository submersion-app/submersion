import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/dropbox/dropbox_auth_manager.dart';
import 'package:submersion/core/services/cloud_storage/dropbox/dropbox_auth_store.dart';

import '../../../../support/fake_keychain_storage.dart';

/// A Dropbox account is told apart by its `account_id`, never its email:
/// one address can now hold several Dropbox accounts (personal and work
/// workspaces), and an address can change while the account stays.
void main() {
  late InMemoryKeychain keychain;
  late DropboxAuthStore store;

  setUp(() {
    keychain = InMemoryKeychain();
    store = DropboxAuthStore(storage: keychain);
  });

  DropboxAuthManager manager(MockClient mock) => DropboxAuthManager(
    appKey: 'test-key',
    store: store,
    httpClient: mock,
    now: () => DateTime.utc(2026, 7, 2, 12),
    verifierGenerator: () => 'a' * 43,
  );

  http.Response json(Object body) => http.Response(
    jsonEncode(body),
    200,
    headers: {'content-type': 'application/json'},
  );

  http.Response tokenResponse() => json({
    'access_token': 'at-1',
    'refresh_token': 'rt-1',
    'expires_in': 14400,
  });

  Map<String, Object?> account({
    String accountId = 'dbid:personal',
    String email = 'diver@example.com',
    String? teamName,
  }) => {
    'account_id': accountId,
    'email': email,
    'name': {'display_name': 'Diver'},
    if (teamName != null) 'team': {'id': 'dbtid:1', 'name': teamName},
  };

  MockClient connects(Map<String, Object?> who, {List<String>? revoked}) =>
      MockClient((request) async {
        if (request.url.path == '/oauth2/token') return tokenResponse();
        if (request.url.path == '/2/auth/token/revoke') {
          revoked?.add(request.headers['Authorization'] ?? '');
          return http.Response('null', 200);
        }
        if (request.url.path == '/2/users/get_current_account') {
          return json(who);
        }
        return http.Response('unexpected', 500);
      });

  group('DropboxAuthData', () {
    test('keeps the account id through the keychain', () async {
      await store.save(
        DropboxAuthData(
          refreshToken: 'rt',
          email: 'diver@example.com',
          accountId: 'dbid:personal',
        ),
      );

      expect((await store.load())!.accountId, 'dbid:personal');
    });

    test('a blob saved before the account id loads without one', () async {
      await keychain.write(
        key: DropboxAuthStore.storageKey,
        value: jsonEncode({'refreshToken': 'rt', 'email': 'diver@example.com'}),
      );

      final loaded = (await store.load())!;
      expect(loaded.refreshToken, 'rt');
      expect(loaded.accountId, isNull);
    });
  });

  group('completeAuthorization', () {
    test('stores the account id it signed in to', () async {
      final m = manager(connects(account()));
      m.beginAuthorization();

      final auth = await m.completeAuthorization('the-code');

      expect(auth.accountId, 'dbid:personal');
      expect((await store.load())!.accountId, 'dbid:personal');
    });

    test('the same account id connects although the email changed', () async {
      final m = manager(connects(account(email: 'new-address@example.com')));
      m.beginAuthorization();

      final auth = await m.completeAuthorization(
        'the-code',
        expectedAccount: 'diver@example.com',
        expectedAccountId: 'dbid:personal',
      );

      expect(auth.accountId, 'dbid:personal');
    });

    test('another account under the same email is refused, named by its '
        'team', () async {
      final revoked = <String>[];
      await store.save(DropboxAuthData(refreshToken: 'rt-existing'));
      final m = manager(
        connects(
          account(accountId: 'dbid:work', teamName: 'Reef Divers Ltd'),
          revoked: revoked,
        ),
      );
      m.beginAuthorization();

      await expectLater(
        m.completeAuthorization(
          'the-code',
          expectedAccount: 'diver@example.com',
          expectedAccountId: 'dbid:personal',
        ),
        throwsA(
          isA<CloudAccountMismatchException>().having(
            (e) => e.signedInAs,
            'signedInAs',
            'diver@example.com (Reef Divers Ltd)',
          ),
        ),
      );
      expect((await store.load())!.refreshToken, 'rt-existing');
      expect(revoked, ['Bearer at-1']);
    });

    test('another account with no team is named by its email', () async {
      final m = manager(connects(account(accountId: 'dbid:other')));
      m.beginAuthorization();

      await expectLater(
        m.completeAuthorization(
          'the-code',
          expectedAccount: 'diver@example.com',
          expectedAccountId: 'dbid:personal',
        ),
        throwsA(
          isA<CloudAccountMismatchException>().having(
            (e) => e.signedInAs,
            'signedInAs',
            'diver@example.com',
          ),
        ),
      );
    });

    test('with no expected id, the email still decides', () async {
      final m = manager(connects(account(email: 'someone-else@example.com')));
      m.beginAuthorization();

      await expectLater(
        m.completeAuthorization(
          'the-code',
          expectedAccount: 'diver@example.com',
        ),
        throwsA(isA<CloudAccountMismatchException>()),
      );
    });

    // With an id on record, an account that cannot be confirmed is refused
    // rather than let through on its email: that is the very case the id
    // exists for. The old connection stays and the new token is ended.
    test(
      'an answer with no account id is refused when one is expected',
      () async {
        final revoked = <String>[];
        await store.save(DropboxAuthData(refreshToken: 'rt-existing'));
        final m = manager(
          connects({
            'email': 'diver@example.com',
            'name': {'display_name': 'Diver'},
          }, revoked: revoked),
        );
        m.beginAuthorization();

        await expectLater(
          m.completeAuthorization(
            'the-code',
            expectedAccount: 'DIVER@example.com',
            expectedAccountId: 'dbid:personal',
          ),
          throwsA(
            isA<CloudStorageException>().having(
              (e) => e,
              'kind',
              isNot(isA<CloudAccountMismatchException>()),
            ),
          ),
        );
        expect((await store.load())!.refreshToken, 'rt-existing');
        expect(revoked, ['Bearer at-1']);
      },
    );

    test('a failed lookup is refused when an id is expected', () async {
      final revoked = <String>[];
      await store.save(DropboxAuthData(refreshToken: 'rt-existing'));
      final m = manager(
        MockClient((request) async {
          if (request.url.path == '/oauth2/token') return tokenResponse();
          if (request.url.path == '/2/auth/token/revoke') {
            revoked.add(request.headers['Authorization'] ?? '');
            return http.Response('null', 200);
          }
          return http.Response('down', 503);
        }),
      );
      m.beginAuthorization();

      await expectLater(
        m.completeAuthorization(
          'the-code',
          expectedAccount: 'diver@example.com',
          expectedAccountId: 'dbid:personal',
        ),
        throwsA(isA<CloudStorageException>()),
      );
      expect((await store.load())!.refreshToken, 'rt-existing');
      expect(revoked, ['Bearer at-1']);
    });

    // The refusal keeps the dialog open and tells the diver to try again,
    // so a fresh code from the same authorize page must still exchange.
    test('after an unconfirmed account, a new code from the same page '
        'connects', () async {
      var lookupFails = true;
      final m = manager(
        MockClient((request) async {
          if (request.url.path == '/oauth2/token') return tokenResponse();
          if (request.url.path == '/2/auth/token/revoke') {
            return http.Response('null', 200);
          }
          if (lookupFails) return http.Response('down', 503);
          return json(account());
        }),
      );
      m.beginAuthorization();
      await expectLater(
        m.completeAuthorization(
          'first-code',
          expectedAccountId: 'dbid:personal',
        ),
        throwsA(isA<CloudStorageException>()),
      );

      lookupFails = false;
      final auth = await m.completeAuthorization(
        'second-code',
        expectedAccountId: 'dbid:personal',
      );

      expect(auth.accountId, 'dbid:personal');
    });

    test('a failed lookup with no id on record still connects', () async {
      final m = manager(
        MockClient((request) async {
          if (request.url.path == '/oauth2/token') return tokenResponse();
          return http.Response('down', 503);
        }),
      );
      m.beginAuthorization();

      final auth = await m.completeAuthorization(
        'the-code',
        expectedAccount: 'diver@example.com',
      );

      expect(auth.refreshToken, 'rt-1');
    });
  });

  group('currentAccountId', () {
    test('is null when Dropbox is not connected', () async {
      final m = manager(MockClient((_) async => http.Response('', 500)));

      expect(await m.currentAccountId(), isNull);
    });

    test('answers from the stored connection without a request', () async {
      await store.save(
        DropboxAuthData(refreshToken: 'rt', accountId: 'dbid:personal'),
      );
      final m = manager(MockClient((_) async => fail('no request expected')));

      expect(await m.currentAccountId(), 'dbid:personal');
    });

    // The answer is the caller's to keep (the roster row): a write back to
    // the credential blob could not be made atomic with a sign-in replacing
    // it, and a stale snapshot would then restore the old refresh token over
    // the new connection.
    test('asks Dropbox for a connection saved before the id, and writes '
        'nothing to it', () async {
      await store.save(
        DropboxAuthData(
          refreshToken: 'rt',
          email: 'diver@example.com',
          displayName: 'Diver',
        ),
      );
      var accountCalls = 0;
      final m = manager(
        MockClient((request) async {
          if (request.url.path == '/oauth2/token') return tokenResponse();
          if (request.url.path == '/2/users/get_current_account') {
            accountCalls++;
            expect(request.headers['Authorization'], 'Bearer at-1');
            return json(account());
          }
          return http.Response('unexpected', 500);
        }),
      );

      expect(await m.currentAccountId(), 'dbid:personal');

      expect(accountCalls, 1);
      final kept = (await store.load())!;
      expect(kept.accountId, isNull);
      expect(kept.refreshToken, 'rt');
      expect(kept.email, 'diver@example.com');
      expect(kept.displayName, 'Diver');
    });

    test('an answer with no account id is null and keeps nothing', () async {
      await store.save(DropboxAuthData(refreshToken: 'rt'));
      final m = manager(
        MockClient((request) async {
          if (request.url.path == '/oauth2/token') return tokenResponse();
          return json({'email': 'diver@example.com'});
        }),
      );

      expect(await m.currentAccountId(), isNull);
      expect((await store.load())!.accountId, isNull);
    });

    test('a connection replaced during the lookup keeps its own id', () async {
      await store.save(DropboxAuthData(refreshToken: 'rt-old'));
      final m = manager(
        MockClient((request) async {
          if (request.url.path == '/oauth2/token') return tokenResponse();
          // A sign-in to another account lands while Dropbox answers.
          await store.save(
            DropboxAuthData(refreshToken: 'rt-new', accountId: 'dbid:new'),
          );
          return json(account(accountId: 'dbid:old'));
        }),
      );

      expect(await m.currentAccountId(), 'dbid:new');
      final kept = (await store.load())!;
      expect(kept.refreshToken, 'rt-new');
      expect(kept.accountId, 'dbid:new');
    });

    // A manager outlives a sign-in that replaces its connection, and its
    // cached access token still belongs to the old account: the id must be
    // read with a token from the connection on record, or the old account's
    // id lands on the new connection.
    test('reads the id with a token from the stored connection, not an '
        'older cached one', () async {
      final mock = MockClient((request) async {
        if (request.url.path == '/oauth2/token') {
          final refresh = request.bodyFields['refresh_token'];
          return json({
            'access_token': refresh == 'rt-work' ? 'at-work' : 'at-personal',
            'expires_in': 14400,
          });
        }
        if (request.url.path == '/2/users/get_current_account') {
          final work = request.headers['Authorization'] == 'Bearer at-work';
          return json(account(accountId: work ? 'dbid:work' : 'dbid:personal'));
        }
        return http.Response('unexpected', 500);
      });
      await store.save(DropboxAuthData(refreshToken: 'rt-personal'));
      final auth = manager(mock);
      expect(await auth.getAccessToken(), 'at-personal');

      // Signed in again elsewhere, to the work account; its id unread.
      await store.save(DropboxAuthData(refreshToken: 'rt-work'));

      expect(await auth.currentAccountId(), 'dbid:work');
    });

    test('a refused token propagates and keeps the connection', () async {
      await store.save(DropboxAuthData(refreshToken: 'rt'));
      final m = manager(
        MockClient((_) async => http.Response('{"error":"invalid"}', 400)),
      );

      await expectLater(
        m.currentAccountId(),
        throwsA(isA<CloudStorageException>()),
      );
      expect((await store.load())!.refreshToken, 'rt');
    });
  });
}
