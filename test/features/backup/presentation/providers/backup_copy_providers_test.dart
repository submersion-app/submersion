// Issue #3482 phase 3: the backup copy goes to the account the diver chose,
// built the way sync builds its provider, or follows sync when none is chosen.

import 'dart:async';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/services/accounts/account_group.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/account_provider_registry.dart';
import 'package:submersion/core/services/accounts/account_usage_service.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/encrypting_cloud_storage_provider.dart';
import 'package:submersion/core/services/sync/crypto/encryption_key_store.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/domain/entities/extra_cloud_copy.dart';
import 'package:submersion/features/backup/presentation/providers/backup_copy_providers.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/providers/extra_copy_providers.dart';
import 'package:submersion/features/settings/presentation/providers/account_group_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

final _t = DateTime.utc(2026);

ConnectedAccount _row(String id, AccountKind kind) => ConnectedAccount(
  id: id,
  kind: kind,
  label: id,
  createdAt: _t,
  updatedAt: _t,
);

/// The sync account ('acct-sync', iCloud) and another ('acct-b', S3).
List<AccountGroup> _groups() => groupAccounts(
  rows: [_row('acct-sync', AccountKind.icloud), _row('acct-b', AccountKind.s3)],
  statusById: const {
    'acct-sync': AccountStatus.signedIn,
    'acct-b': AccountStatus.signedIn,
  },
  localLocationById: const {},
  usagesOf: (a) => a.id == 'acct-sync'
      ? const [AccountUsage(AccountUsageKind.databaseSync)]
      : const [],
);

class _Provider extends Fake implements CloudStorageProvider {
  _Provider(this.name);
  final String name;

  @override
  String get providerName => name;
}

/// An S3 adapter that records which row it was asked to build.
class _RecordingSyncAdapter extends AccountProviderAdapter
    implements SyncCapable {
  final built = <String>[];

  @override
  AccountKind get kind => AccountKind.s3;

  @override
  Future<AccountStatus> status(ConnectedAccount account) async =>
      AccountStatus.signedIn;

  @override
  Future<void> disconnect(ConnectedAccount account) async {}

  @override
  CloudStorageProvider syncProvider(ConnectedAccount account) {
    built.add(account.id);
    return _Provider('copy:${account.id}');
  }
}

/// A roster holding [rows]; [failing] makes every lookup throw.
class _Roster extends Fake implements ConnectedAccountsRepository {
  _Roster(this.rows, {this.failing = false});
  final List<ConnectedAccount> rows;
  final bool failing;

  @override
  Future<ConnectedAccount?> getById(String id) async {
    if (failing) throw StateError('database closed (test)');
    return rows.where((r) => r.id == id).firstOrNull;
  }
}

class _SeededKeyNotifier extends EncryptionKeyNotifier {
  _SeededKeyNotifier(
    super.keyStore,
    super.preferences,
    EncryptionSessionState s,
  ) {
    state = s;
  }
}

void main() {
  late _RecordingSyncAdapter adapter;
  final syncProvider = _Provider('sync');

  Future<ProviderContainer> container(
    Map<String, Object> prefs, {
    bool unlocked = false,
    bool onRoster = true,
    Future<bool> Function()? rosterLookup,
    bool customFolder = false,
    ConnectedAccountsRepository? roster,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final shared = await SharedPreferences.getInstance();
    adapter = _RecordingSyncAdapter();
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(shared),
        accountGroupsProvider.overrideWith((ref) async => _groups()),
        accountProviderRegistryProvider.overrideWithValue(
          AccountProviderRegistry([adapter]),
        ),
        cloudStorageProviderProvider.overrideWithValue(syncProvider),
        copyRowOnRosterProvider.overrideWith(
          (ref, id) => (rosterLookup ?? () async => onRoster)(),
        ),
        isCloudSyncDisabledByCustomFolderProvider.overrideWithValue(
          customFolder,
        ),
        if (roster != null)
          connectedAccountsRepositoryProvider.overrideWithValue(roster),
        if (unlocked)
          encryptionKeyNotifierProvider.overrideWith(
            (ref) => _SeededKeyNotifier(
              ref.watch(encryptionKeyStoreProvider),
              ref.watch(syncPreferencesProvider),
              EncryptionSessionState(
                key: UnlockedKey(
                  libraryKeyId: 'k',
                  mlk: SecretKey(List<int>.filled(32, 1)),
                ),
                dataKey: SecretKey(List<int>.filled(32, 2)),
              ),
            ),
          ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// Reads the copy provider once the roster lookup has settled, as the
  /// app sees it after its first rebuild.
  Future<CloudStorageProvider?> settledCopyProvider(ProviderContainer c) async {
    c.listen(backupCopyProviderProvider, (_, _) {});
    try {
      await c.read(copyRowOnRosterProvider('acct-b').future);
    } on Object {
      // An unreadable roster settles too.
    }
    return c.read(backupCopyProviderProvider);
  }

  const pinned = {
    'backup_cloud_enabled': true,
    'backup_copy_account_id': 'acct-b',
    'backup_copy_account_kind': 's3',
  };

  group('backupCopyTargetProvider', () {
    test('the copy off reads as no copy', () async {
      final c = await container({});
      expect(await c.read(backupCopyTargetProvider.future), isA<NoCopy>());
    });

    test('on with no account chosen follows the sync account', () async {
      final c = await container({'backup_cloud_enabled': true});
      final target = await c.read(backupCopyTargetProvider.future);
      expect(target, isA<CopyFollowsSync>());
      expect((target as CopyFollowsSync).group?.rows.single.id, 'acct-sync');
    });

    // Sync has no provider while the database is in a custom folder.
    test('following sync in custom-folder mode reads as no account', () async {
      final c = await container({
        'backup_cloud_enabled': true,
      }, customFolder: true);
      final target = await c.read(backupCopyTargetProvider.future);
      expect((target as CopyFollowsSync).group, isNull);
    });

    test('a chosen account names its group and row', () async {
      final c = await container(pinned);
      final target = await c.read(backupCopyTargetProvider.future);
      expect(target, isA<CopyToAccount>());
      expect((target as CopyToAccount).row.id, 'acct-b');
      expect(target.group.rows.single.id, 'acct-b');
    });

    test('a chosen account no longer on the roster reads as gone', () async {
      final c = await container({
        ...pinned,
        'backup_copy_account_id': 'acct-gone',
      });
      final target = await c.read(backupCopyTargetProvider.future);
      expect(target, isA<CopyAccountGone>());
      expect((target as CopyAccountGone).accountId, 'acct-gone');
    });
  });

  group('pinnedCopyAccountIdProvider', () {
    test('names the pinned row while the copy is on', () async {
      final c = await container(pinned);
      expect(c.read(pinnedCopyAccountIdProvider), 'acct-b');
    });

    test('ignores a pin left behind with the copy off', () async {
      final c = await container({
        'backup_copy_account_id': 'acct-b',
        'backup_copy_account_kind': 's3',
      });
      expect(c.read(pinnedCopyAccountIdProvider), isNull);
    });
  });

  group('backupCopyProviderProvider', () {
    test('following sync uses the sync provider', () async {
      final c = await container({'backup_cloud_enabled': true});
      expect(c.read(backupCopyProviderProvider), same(syncProvider));
      expect(adapter.built, isEmpty);
    });

    test('a chosen account builds from that row, not the sync one', () async {
      final c = await container(pinned);
      final provider = await settledCopyProvider(c);
      expect(adapter.built, ['acct-b']);
      expect(provider?.providerName, 'copy:acct-b');
    });

    test(
      'with sync encryption unlocked the chosen provider is sealed',
      () async {
        final c = await container(pinned, unlocked: true);
        expect(
          await settledCopyProvider(c),
          isA<EncryptingCloudStorageProvider>(),
        );
      },
    );

    // Removed on another device: its keys may still be here, but nothing
    // is copied to an account the diver removed.
    test('a chosen account gone from the roster copies nowhere', () async {
      final c = await container(pinned, onRoster: false);
      expect(await settledCopyProvider(c), isNull);
    });

    // Review of #3541: a removed account must not get a copy in the window
    // before the roster has answered.
    test('nothing is copied while the roster lookup is pending', () async {
      final c = await container(
        pinned,
        rosterLookup: () => Completer<bool>().future,
      );
      expect(c.read(backupCopyProviderProvider), isNull);
      expect(adapter.built, isEmpty);
    });

    // Review of #4328: a roster change reloads the lookup, and the row may
    // be the one just removed, so the last answer does not hold meanwhile.
    test('nothing is copied while a roster change is re-checked', () async {
      var lookups = 0;
      final c = await container(
        pinned,
        rosterLookup: () =>
            lookups++ == 0 ? Future.value(true) : Completer<bool>().future,
      );
      expect((await settledCopyProvider(c))?.providerName, 'copy:acct-b');
      c.invalidate(copyRowOnRosterProvider('acct-b'));
      expect(c.read(backupCopyProviderProvider), isNull);
    });

    // As in the background: a database hiccup costs a copy nothing.
    test('an unreadable roster still copies', () async {
      final c = await container(
        pinned,
        rosterLookup: () async => throw StateError('database closed'),
      );
      expect((await settledCopyProvider(c))?.providerName, 'copy:acct-b');
    });

    test('the copy off still lists the sync folder, as before', () async {
      final c = await container({
        'backup_copy_account_id': 'acct-b',
        'backup_copy_account_kind': 's3',
      });
      expect(c.read(backupCopyProviderProvider), same(syncProvider));
    });
  });

  group('extraCopyDestinationsProvider (#3782)', () {
    const extras = {
      'backup_cloud_enabled': true,
      'backup_extra_copy_accounts':
          '[{"id":"acct-b","kind":"s3"},{"id":"acct-c","kind":"s3"},'
          '{"id":"acct-git","kind":"git"}]',
    };

    /// The destinations once each row's roster lookup has settled.
    Future<List<(String, String?)>> settled(ProviderContainer c) async {
      c.listen(extraCopyDestinationsProvider, (_, _) {});
      for (final id in ['acct-b', 'acct-c', 'acct-git']) {
        try {
          await c.read(copyRowOnRosterProvider(id).future);
        } on Object {
          // An unreadable roster settles too.
        }
      }
      return [
        for (final d in c.read(extraCopyDestinationsProvider))
          (d.accountId, d.provider?.providerName),
      ];
    }

    // Review of #4328: nothing is sent while the copy is off, but pruning
    // still deletes the old copies, so each account is still built.
    test('still built while the copy is off', () async {
      final c = await container({...extras, 'backup_cloud_enabled': false});
      expect(await settled(c), [
        ('acct-b', 'copy:acct-b'),
        ('acct-c', 'copy:acct-c'),
        ('acct-git', null),
      ]);
    });

    test('one destination per extra account, in order', () async {
      final c = await container(extras);
      expect(await settled(c), [
        ('acct-b', 'copy:acct-b'),
        ('acct-c', 'copy:acct-c'),
        // No adapter for Git in this registry: that account is missed.
        ('acct-git', null),
      ]);
    });

    test('a row gone from the roster gets no provider', () async {
      final c = await container(extras, onRoster: false);
      expect(await settled(c), [
        ('acct-b', null),
        ('acct-c', null),
        ('acct-git', null),
      ]);
      expect(adapter.built, isEmpty);
    });

    test('nothing is copied while the roster lookup is pending', () async {
      final c = await container(
        extras,
        rosterLookup: () => Completer<bool>().future,
      );
      expect(
        c.read(extraCopyDestinationsProvider).map((d) => d.provider),
        everyElement(isNull),
      );
    });

    test('with sync encryption unlocked each provider is sealed', () async {
      final c = await container(extras, unlocked: true);
      await settled(c);
      expect(
        c.read(extraCopyDestinationsProvider).first.provider,
        isA<EncryptingCloudStorageProvider>(),
      );
    });
  });

  // Issue #5675: an old backup's extra copy is reached through any row the
  // roster still has, looked up when asked, not only through the extras.
  group('copyAccountResolverProvider', () {
    test('builds the provider for a row still on the roster', () async {
      final c = await container(
        const {},
        roster: _Roster([_row('acct-b', AccountKind.s3)]),
      );
      final provider = await c.read(copyAccountResolverProvider)('acct-b');
      expect(provider?.providerName, 'copy:acct-b');
    });

    test('a row gone from the roster resolves to nothing', () async {
      final c = await container(const {}, roster: _Roster(const []));
      expect(await c.read(copyAccountResolverProvider)('acct-b'), isNull);
      expect(adapter.built, isEmpty);
    });

    test('a kind with no adapter resolves to nothing', () async {
      final c = await container(
        const {},
        roster: _Roster([_row('acct-git', AccountKind.git)]),
      );
      expect(await c.read(copyAccountResolverProvider)('acct-git'), isNull);
    });

    test('an unreadable roster throws for the service to log', () async {
      final c = await container(
        const {},
        roster: _Roster(const [], failing: true),
      );
      await expectLater(
        c.read(copyAccountResolverProvider)('acct-b'),
        throwsStateError,
      );
    });

    test('with sync encryption unlocked the provider is sealed', () async {
      final c = await container(
        const {},
        unlocked: true,
        roster: _Roster([_row('acct-b', AccountKind.s3)]),
      );
      expect(
        await c.read(copyAccountResolverProvider)('acct-b'),
        isA<EncryptingCloudStorageProvider>(),
      );
    });
  });

  // Issue #5675: the backup service the app uses is handed the resolver, so
  // an old extra copy in an account no longer copied to is reached.
  test('backupServiceProvider reaches old extra copies by roster', () async {
    final c = await container(
      const {},
      roster: _Roster([_row('acct-b', AccountKind.s3)]),
    );
    final old = BackupRecord(
      id: 'old',
      filename: 'submersion_backup_old.db',
      timestamp: DateTime(2026),
      sizeBytes: 3,
      location: BackupLocation.local,
      extraCloudCopies: const [
        ExtraCloudCopy(accountId: 'acct-b', fileId: 'f'),
      ],
    );

    await c.read(backupServiceProvider).deleteBackup(old);

    expect(adapter.built, ['acct-b']);
  });
}
