import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/account_provider_registry.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/core/services/immich/immich_models.dart';
import 'package:submersion/features/media/data/services/connector_relink_service.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/data/services/connector_scan_state.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';
import 'package:submersion/features/media/data/streaming/video_playback_plan.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_enqueue_provider.dart';

import '../../../../support/fake_keychain_storage.dart';

const _server = 'https://immich.example.test';
const _key = 'REPLACE_ME';

domain.ConnectedAccount _account(
  String id, {
  AccountKind kind = AccountKind.immich,
  String? url = _server,
  int createdAtMs = 0,
}) => domain.ConnectedAccount(
  id: id,
  kind: kind,
  label: 'immich.example.test',
  accountIdentifier: url,
  createdAt: DateTime.fromMillisecondsSinceEpoch(createdAtMs, isUtc: true),
  updatedAt: DateTime.fromMillisecondsSinceEpoch(createdAtMs, isUtc: true),
);

/// The roster in memory: no database needed.
class _FakeAccounts extends Fake implements ConnectedAccountsRepository {
  _FakeAccounts(this.rows);

  final List<domain.ConnectedAccount> rows;
  final changes = StreamController<void>.broadcast();

  @override
  Future<List<domain.ConnectedAccount>> getAll() async => [...rows];

  @override
  Future<domain.ConnectedAccount?> getById(String id) async {
    for (final row in rows) {
      if (row.id == id) return row;
    }
    return null;
  }

  @override
  Stream<void> watchAccountsChanges() => changes.stream;
}

/// Any adapter that is not the Immich one, registered for Immich.
class _WrongAdapter extends AccountProviderAdapter {
  @override
  AccountKind get kind => AccountKind.immich;

  @override
  Future<AccountStatus> status(domain.ConnectedAccount account) async =>
      AccountStatus.signedIn;

  @override
  Future<void> disconnect(domain.ConnectedAccount account) async {}
}

/// A scan service whose poll only counts, and fails with [error] if set,
/// or for [failing]'s account only.
class _PollCounter extends Fake implements ImmichScanService {
  int polls = 0;
  final polled = <String>[];
  Object? error;
  ({String accountId, Object error})? failing;

  @override
  Future<ConnectorScanSummary> poll({
    required domain.ConnectedAccount account,
    required ConnectorScanState state,
  }) async {
    polls++;
    polled.add(account.id);
    if (error case final error?) throw error;
    if (failing case (
      :final accountId,
      :final error,
    ) when accountId == account.id) {
      throw error;
    }
    return ConnectorScanSummary();
  }
}

/// Auto-poll on, never polled, errors kept in memory: no database needed.
class _PollState extends Fake implements ImmichConnectorState {
  final errors = <String?>[];

  @override
  Future<bool> autoPollEnabled() async => true;

  @override
  Future<DateTime?> lastPollAt() async => null;

  @override
  Future<void> setLastError(String? message) async => errors.add(message);
}

/// Gives [immichStreamPlayback] a [Ref] to read with.
final _videoProbe = FutureProvider.family<StreamPlayback?, MediaItem>(
  (ref, item) => immichStreamPlayback(ref, item, version: VideoVersion.smaller),
);
final _originalProbe = FutureProvider.family<StreamPlayback?, MediaItem>(
  (ref, item) =>
      immichStreamPlayback(ref, item, version: VideoVersion.original),
);

MediaItem _item({
  String? accountId = 'acc-1',
  String? assetId = 'asset-1',
  MediaType type = MediaType.photo,
  MediaSourceType source = MediaSourceType.serviceConnector,
}) => MediaItem(
  id: 'm1',
  diveId: 'd1',
  mediaType: type,
  sourceType: source,
  connectorAccountId: accountId,
  remoteAssetId: assetId,
  takenAt: DateTime.utc(2026, 7, 1, 10, 30),
  createdAt: DateTime.utc(2026, 7, 1),
  updatedAt: DateTime.utc(2026, 7, 1),
);

void main() {
  late InMemoryKeychain keychain;
  late AccountCredentialsStore credentials;
  late ImmichAccountAdapter adapter;
  late List<http.Request> requests;
  late int meStatus;

  setUp(() {
    keychain = InMemoryKeychain();
    credentials = AccountCredentialsStore(storage: keychain);
    requests = [];
    meStatus = 200;
    adapter = ImmichAccountAdapter(
      credentials: credentials,
      httpClient: MockClient((request) async {
        requests.add(request);
        if (meStatus != 200) return http.Response('', meStatus);
        return http.Response(
          jsonEncode({'id': 'u1', 'name': 'Ada', 'email': 'a@example.test'}),
          200,
        );
      }),
    );
  });

  ProviderContainer container(
    List<domain.ConnectedAccount> rows, {
    AccountProviderAdapter? registered,
    bool browser = false,
  }) {
    final accounts = _FakeAccounts(rows);
    final c = ProviderContainer(
      // A failure must reach the future at once, not sit in retries.
      retry: (_, _) => null,
      overrides: [
        connectedAccountsRepositoryProvider.overrideWithValue(accounts),
        accountProviderRegistryProvider.overrideWithValue(
          AccountProviderRegistry([registered ?? adapter]),
        ),
        mediaStoreEnqueueProvider.overrideWithValue((_) {}),
        if (browser)
          deviceCapabilitiesProvider.overrideWithValue(DeviceCapabilities.web),
      ],
    );
    addTearDown(() async {
      c.dispose();
      await accounts.changes.close();
    });
    return c;
  }

  group('immichAccountAdapterProvider', () {
    test('returns the registered Immich adapter', () {
      final c = container(const []);
      expect(c.read(immichAccountAdapterProvider), same(adapter));
    });

    test('fails when the Immich kind has another adapter', () {
      final c = container(const [], registered: _WrongAdapter());
      // Riverpod may wrap the StateError; any throw is the contract here.
      expect(() => c.read(immichAccountAdapterProvider), throwsA(anything));
    });
  });

  group('accounts', () {
    test('immichAccountsProvider keeps only Immich rows', () async {
      final c = container([
        _account('acc-1'),
        _account('dbx', kind: AccountKind.dropbox),
      ]);

      final accounts = await c.read(immichAccountsProvider.future);

      expect(accounts.map((a) => a.id), ['acc-1']);
    });

    test(
      'immichAccountIdsProvider is empty while loading, then the ids',
      () async {
        final c = container([_account('acc-1'), _account('acc-2')]);

        expect(c.read(immichAccountIdsProvider), isEmpty);
        await c.read(immichAccountsProvider.future);

        expect(c.read(immichAccountIdsProvider), {'acc-1', 'acc-2'});
      },
    );

    test('immichSignedInIdsProvider lists the rows with a key here', () async {
      await adapter.saveApiKey('acc-2', _key);
      final c = container([_account('acc-1'), _account('acc-2')]);

      expect(await c.read(immichSignedInIdsProvider.future), {'acc-2'});
    });
  });

  group('immichPollProblemsProvider', () {
    test('names the first refused and the first failing account signed in '
        'here, and skips the rest', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      ImmichConnectorState state(String id) =>
          ImmichConnectorState(prefs: prefs, accountId: id);
      const refused = ImmichApiException(ImmichErrorKind.keyRejected);
      await state('refused').setLastError(refused.toString());
      await state('down').setLastError(
        const ImmichApiException(ImmichErrorKind.unreachable).toString(),
      );
      await state('no-key').setLastError(refused.toString());
      for (final id in ['refused', 'down', 'fine']) {
        await adapter.saveApiKey(id, _key);
      }
      final accounts = _FakeAccounts([
        _account('refused').copyWith(label: 'a.test'),
        _account('down').copyWith(label: 'b.test'),
        _account('fine'),
        // A refusal kept for an account with no key here is its sign-in's
        // business, reported as unfinished setup.
        _account('no-key'),
      ]);
      final c = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          connectedAccountsRepositoryProvider.overrideWithValue(accounts),
          accountProviderRegistryProvider.overrideWithValue(
            AccountProviderRegistry([adapter]),
          ),
          immichConnectorStateProvider.overrideWith((ref, id) => state(id)),
        ],
      );
      addTearDown(() async {
        c.dispose();
        await accounts.changes.close();
      });
      final sub = c.listen(immichPollProblemsProvider, (_, _) {});
      addTearDown(sub.close);

      expect(await c.read(immichPollProblemsProvider.future), (
        keyRejected: 'a.test',
        failing: 'b.test',
      ));
    });
  });

  group('immichPageAccountProvider', () {
    test('is null without an Immich account', () async {
      final c = container([_account('dbx', kind: AccountKind.dropbox)]);
      expect(await c.read(immichPageAccountProvider.future), isNull);
    });

    test('picks the newest signed-in account', () async {
      await adapter.saveApiKey('old', _key);
      await adapter.saveApiKey('mid', _key);
      final c = container([
        _account('old', createdAtMs: 1000),
        _account('mid', createdAtMs: 2000),
        _account('new', createdAtMs: 3000),
      ]);

      final state = await c.read(immichPageAccountProvider.future);

      expect(state!.account.id, 'mid');
      expect(state.signedIn, isTrue);
    });

    test('falls back to the newest account, not signed in', () async {
      final c = container([
        _account('old', createdAtMs: 1000),
        _account('new', createdAtMs: 3000),
      ]);

      final state = await c.read(immichPageAccountProvider.future);

      expect(state!.account.id, 'new');
      expect(state.signedIn, isFalse);
    });
  });

  group('immichAccountPageProvider', () {
    test('gives the account asked for, not the newest signed in', () async {
      await adapter.saveApiKey('old', _key);
      await adapter.saveApiKey('new', _key);
      final c = container([
        _account('old', createdAtMs: 1000),
        _account('new', createdAtMs: 3000),
      ]);

      final state = await c.read(immichAccountPageProvider('old').future);

      expect(state!.account.id, 'old');
      expect(state.signedIn, isTrue);
    });

    test(
      'says when its key is not here, and is null once it is gone',
      () async {
        final c = container([_account('old')]);

        expect(
          (await c.read(immichAccountPageProvider('old').future))!.signedIn,
          isFalse,
        );
        expect(await c.read(immichAccountPageProvider('gone').future), isNull);
      },
    );
  });

  group('refreshImmichState', () {
    test('invalidates the account, sign-in and page providers', () {
      final invalidated = <ProviderOrFamily>[];
      refreshImmichState(invalidated.add);

      expect(invalidated, [
        immichAccountsProvider,
        immichSignedInIdsProvider,
        immichPageAccountProvider,
        immichAccountPageProvider,
      ]);
    });

    test('a key saved after the first read shows after a refresh', () async {
      final c = container([_account('acc-1')]);
      expect(await c.read(immichSignedInIdsProvider.future), isEmpty);

      await adapter.saveApiKey('acc-1', _key);
      refreshImmichState(c.invalidate);

      expect(await c.read(immichSignedInIdsProvider.future), {'acc-1'});
      expect((await c.read(immichPageAccountProvider.future))!.signedIn, true);
    });
  });

  group('immichUserProvider', () {
    Future<ImmichUser?> readUser(ProviderContainer c, String id) {
      final sub = c.listen(immichUserProvider(id).future, (_, _) {});
      addTearDown(sub.close);
      return sub.read();
    }

    test('is null for an unknown account', () async {
      final c = container(const []);
      expect(await readUser(c, 'missing'), isNull);
    });

    test('is null without a key on this device', () async {
      final c = container([_account('acc-1')]);
      expect(await readUser(c, 'acc-1'), isNull);
      expect(requests, isEmpty);
    });

    test('asks the server with the stored key', () async {
      await adapter.saveApiKey('acc-1', _key);
      final c = container([_account('acc-1')]);

      final user = await readUser(c, 'acc-1');

      expect(user!.displayName, 'Ada');
      expect(requests.single.url.toString(), '$_server/api/users/me');
      expect(requests.single.headers['x-api-key'], _key);
    });

    test("fails with the server's error", () async {
      meStatus = 401;
      await adapter.saveApiKey('acc-1', _key);
      final c = container([_account('acc-1')]);

      await expectLater(
        readUser(c, 'acc-1'),
        throwsA(
          isA<ImmichApiException>().having(
            (e) => e.kind,
            'kind',
            ImmichErrorKind.keyRejected,
          ),
        ),
      );
    });
  });

  // A pair's server side on the review of photos to relink (issue #6293).
  group('immichThumbnailProvider', () {
    Future<List<int>?> read(ProviderContainer c, String accountId) {
      final sub = c.listen(
        immichThumbnailProvider((accountId: accountId, assetId: 'a1')).future,
        (_, _) {},
      );
      addTearDown(sub.close);
      return sub.read();
    }

    test('is null for an unknown account', () async {
      await adapter.saveApiKey('acc-1', _key);
      final c = container([_account('acc-1')]);
      expect(await read(c, 'missing'), isNull);
      expect(requests, isEmpty);
    });

    test('is null without a key on this device', () async {
      final c = container([_account('acc-1')]);
      expect(await read(c, 'acc-1'), isNull);
      expect(requests, isEmpty);
    });

    test('asks the named account for the small thumbnail', () async {
      await adapter.saveApiKey('acc-1', _key);
      final c = container([_account('acc-2'), _account('acc-1')]);

      expect(await read(c, 'acc-1'), isNotEmpty);

      final url = requests.single.url;
      expect(url.path, '/api/assets/a1/thumbnail');
      expect(url.queryParameters['size'], 'thumbnail');
    });

    test('is null when the server does not give it', () async {
      meStatus = 404;
      await adapter.saveApiKey('acc-1', _key);
      final c = container([_account('acc-1')]);
      expect(await read(c, 'acc-1'), isNull);
      expect(requests, hasLength(1));
    });
  });

  group('immichAccountOf and immichWebUrlOf', () {
    final accounts = [_account('acc-1')];

    test('finds the account a connector row names', () {
      expect(immichAccountOf(accounts, _item())?.id, 'acc-1');
    });

    test('is null for a row of another source, account or list', () {
      expect(
        immichAccountOf(
          accounts,
          _item(source: MediaSourceType.platformGallery),
        ),
        isNull,
      );
      expect(immichAccountOf(accounts, _item(accountId: null)), isNull);
      expect(immichAccountOf(accounts, _item(accountId: 'other')), isNull);
      expect(immichAccountOf(null, _item()), isNull);
    });

    test('builds the web address of the asset', () {
      expect(immichWebUrlOf(accounts, _item()), '$_server/photos/asset-1');
    });

    test('is null without a server or an asset id', () {
      expect(immichWebUrlOf(accounts, _item(assetId: null)), isNull);
      expect(immichWebUrlOf(accounts, _item(accountId: 'other')), isNull);
      expect(
        immichWebUrlOf([_account('acc-1', url: 'not a url')], _item()),
        isNull,
      );
    });
  });

  group('immichStreamPlayback', () {
    final video = _item(type: MediaType.video);

    test('is null for a photo', () async {
      await adapter.saveApiKey('acc-1', _key);
      final c = container([_account('acc-1')]);

      expect(await c.read(_videoProbe(_item()).future), isNull);
    });

    test('is null for an unknown account', () async {
      final c = container(const []);

      expect(await c.read(_videoProbe(video).future), isNull);
    });

    test('is null without a key on this device', () async {
      final c = container([_account('acc-1')]);

      expect(await c.read(_videoProbe(video).future), isNull);
    });

    test('streams the playback address with the key header', () async {
      await adapter.saveApiKey('acc-1', _key);
      final c = container([_account('acc-1')]);

      final playback = await c.read(_videoProbe(video).future);
      final candidate = playback!.candidates.single;

      expect(
        (await candidate.open()).toString(),
        '$_server/api/assets/asset-1/video/playback',
      );
      expect(candidate.headers, {'x-api-key': _key});
    });

    test('the original streams first, with the playback copy behind it '
        '(issue #6158)', () async {
      await adapter.saveApiKey('acc-1', _key);
      final c = container([_account('acc-1')]);

      final playback = await c.read(_originalProbe(video).future);
      final candidates = playback!.candidates;

      expect(candidates.map((c) => c.tier), [
        ServedTier.original,
        ServedTier.rendition,
      ]);
      expect(
        [for (final c in candidates) (await c.open()).toString()],
        [
          '$_server/api/assets/asset-1/original',
          '$_server/api/assets/asset-1/video/playback',
        ],
      );
      for (final candidate in candidates) {
        expect(candidate.headers, {'x-api-key': _key});
      }
    });

    test('the playback copy is told apart from the original', () async {
      await adapter.saveApiKey('acc-1', _key);
      final c = container([_account('acc-1')]);
      final playback = await c.read(_videoProbe(video).future);
      expect(playback!.candidates.single.tier, ServedTier.rendition);
    });

    test('is null in a browser, whose player sends no key', () async {
      await adapter.saveApiKey('acc-1', _key);
      final c = container([_account('acc-1')], browser: true);

      expect(await c.read(_videoProbe(video).future), isNull);
    });
  });

  test('immichScanServiceProvider builds a scan service', () {
    final c = container(const []);
    expect(c.read(immichScanServiceProvider), isA<ImmichScanService>());
  });

  test('connectorRelinkServiceProvider builds a relink service', () {
    final c = container(const []);
    expect(
      c.read(connectorRelinkServiceProvider),
      isA<ConnectorRelinkService>(),
    );
  });

  group('immichAutoPollProvider', () {
    test('polls once a launch, however often the accounts refresh', () async {
      // A failed poll stamps no poll time: were the accounts watched, every
      // refresh (a sync, a sign-in) would ask the server again.
      await adapter.saveApiKey('acc-1', _key);
      final service = _PollCounter()
        ..error = const ImmichApiException(ImmichErrorKind.unreachable);
      final state = _PollState();
      final accounts = _FakeAccounts([_account('acc-1')]);
      final c = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          connectedAccountsRepositoryProvider.overrideWithValue(accounts),
          accountProviderRegistryProvider.overrideWithValue(
            AccountProviderRegistry([adapter]),
          ),
          immichScanServiceProvider.overrideWithValue(service),
          immichConnectorStateProvider.overrideWith((ref, id) => state),
        ],
      );
      addTearDown(() async {
        c.dispose();
        await accounts.changes.close();
      });

      await c.read(immichAutoPollProvider.future);
      expect(service.polls, 1);
      expect(state.errors.single, contains('unreachable'));

      refreshImmichState(c.invalidate);
      accounts.changes.add(null);
      await Future<void>.delayed(Duration.zero);
      await c.read(immichAccountsProvider.future);
      await c.read(immichAutoPollProvider.future);

      expect(service.polls, 1);
    });

    test(
      'an account whose check throws an Error never stops the others',
      () async {
        // Not only an Exception: a StateError from odd server data must not
        // end the loop, or every account after it goes unchecked.
        await adapter.saveApiKey('acc-1', _key);
        await adapter.saveApiKey('acc-2', _key);
        final service = _PollCounter()
          ..failing = (accountId: 'acc-1', error: StateError('odd answer'));
        final states = {'acc-1': _PollState(), 'acc-2': _PollState()};
        final accounts = _FakeAccounts([_account('acc-1'), _account('acc-2')]);
        final c = ProviderContainer(
          retry: (_, _) => null,
          overrides: [
            connectedAccountsRepositoryProvider.overrideWithValue(accounts),
            accountProviderRegistryProvider.overrideWithValue(
              AccountProviderRegistry([adapter]),
            ),
            immichScanServiceProvider.overrideWithValue(service),
            immichConnectorStateProvider.overrideWith((ref, id) => states[id]!),
          ],
        );
        addTearDown(() async {
          c.dispose();
          await accounts.changes.close();
        });

        await c.read(immichAutoPollProvider.future);

        expect(service.polled, ['acc-1', 'acc-2']);
        expect(states['acc-1']!.errors.single, contains('odd answer'));
        expect(states['acc-2']!.errors, [null]);
      },
    );
  });
}
