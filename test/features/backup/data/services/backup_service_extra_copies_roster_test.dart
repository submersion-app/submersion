// Issue #5675: an old backup's extra copies (issue #3782) are found through
// the roster when no current extra destination reaches them, so pruning
// deletes them rather than logging "cannot reach" and leaving them for good.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/deferred_write_provider.dart';
import 'package:submersion/core/services/sync/crypto/encryption_key_store.dart';
import 'package:submersion/core/services/sync/crypto/keyslots.dart';
import 'package:submersion/core/services/sync/sync_preferences.dart';
import 'package:submersion/features/backup/data/repositories/backup_preferences.dart';
import 'package:submersion/features/backup/data/services/backup_encryption_key_store.dart';
import 'package:submersion/features/backup/data/services/backup_encryption_service.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/data/services/extra_copy_destination.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/domain/entities/extra_cloud_copy.dart';

import '../../../../helpers/mock_channels.dart';
import '../../../../support/fake_cloud_storage_provider.dart';
import '../../../../support/fake_keychain_storage.dart';

const _folder = 'Submersion Backups';

/// An account that counts the pushes of its deferred deletes.
class _Account extends FakeCloudStorageProvider
    implements DeferredWriteProvider {
  int flushes = 0;

  List<String> get names => [for (final f in allStoredFiles()) f.name];

  @override
  Future<void> flush({Duration? timeout}) async => flushes++;
}

class _Adapter implements BackupDatabaseAdapter {
  @override
  Future<void> backup(String destinationPath, {String? note}) async {
    final file = File(destinationPath);
    await file.parent.create(recursive: true);
    await file.writeAsString('fake backup data');
  }

  @override
  Future<void> restore(
    String backupPath, {
    void Function(int, int)? onMigrationProgress,
  }) async {}

  @override
  Future<String> get databasePath async => '/fake/db/path';

  @override
  AppDatabase get database => throw UnimplementedError();

  @override
  String? get databaseKeyHex => null;
}

class _Sync extends Fake implements SyncRepository {
  @override
  Future<String?> getSyncAccountId() async => 'gd-row';

  @override
  Future<String> getDeviceId() async => 'device-under-test';
}

final _isolatedTempDir = Directory.systemTemp.createTempSync('extra_roster_');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => _isolatedTempDir.path,
        );
  });
  tearDownAll(() {
    clearPathAndShareChannelMocks();
    if (_isolatedTempDir.existsSync()) {
      _isolatedTempDir.deleteSync(recursive: true);
    }
  });

  late BackupPreferences preferences;
  late Directory folder;
  late _Account git;
  late _Account dropbox;

  /// The roster rows this device still has, and the accounts each reaches.
  late Map<String, _Account> roster;
  late List<String> lookups;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = BackupPreferences(await SharedPreferences.getInstance());
    folder = await Directory.systemTemp.createTemp('extra_roster_');
    await preferences.setBackupLocation(folder.path);
    await preferences.setCloudBackupEnabled(true);
    git = _Account();
    dropbox = _Account();
    roster = {'git-row': git, 'db-row': dropbox};
    lookups = [];
  });
  tearDown(() => folder.delete(recursive: true));

  Future<CloudStorageProvider?> fromRoster(String accountId) async {
    lookups.add(accountId);
    final account = roster[accountId];
    // A new provider per lookup, as the real resolvers build one.
    return account == null ? null : _Handle(account);
  }

  BackupService service({
    List<ExtraCopyDestination> extras = const [],
    CopyAccountResolver? resolver,
  }) => BackupService(
    dbAdapter: _Adapter(),
    preferences: preferences,
    syncRepository: _Sync(),
    extraCopies: extras,
    copyAccountResolver: resolver ?? fromRoster,
  );

  Future<String> stored(_Account account, String name) async =>
      (await account.uploadFile(
        Uint8List.fromList([1, 2, 3]),
        name,
        folderId: _folder,
      )).fileId;

  Future<BackupRecord> seed(String name, DateTime at) async {
    final local = File(p.join(folder.path, name));
    await local.writeAsString('old backup');
    final record = BackupRecord(
      id: name,
      filename: name,
      timestamp: at,
      sizeBytes: 10,
      location: BackupLocation.local,
      localPath: local.path,
      extraCloudCopies: [
        ExtraCloudCopy(accountId: 'git-row', fileId: await stored(git, name)),
        ExtraCloudCopy(
          accountId: 'db-row',
          fileId: await stored(dropbox, name),
        ),
      ],
    );
    await preferences.addRecord(record);
    return record;
  }

  // Review of #5681: a destination whose row was still being looked up
  // when the service was built is confirmed by the roster at upload time,
  // rather than missed.
  group('writing a backup', () {
    test('copies to a destination still being looked up', () async {
      final record = await service(
        extras: const [
          ExtraCopyDestination('git-row', null),
          ExtraCopyDestination('db-row', null),
        ],
        // The accounts themselves, which take uploads, not handles.
        resolver: (id) async => roster[id],
      ).performBackup();

      expect(record.extraCloudCopies.map((c) => c.accountId), [
        'git-row',
        'db-row',
      ]);
      expect(git.names, [record.filename]);
      expect(dropbox.names, [record.filename]);
      expect(preferences.getSettings().lastExtraCopyMissingIds, isEmpty);
    });

    // Review of #5681: such a destination is copied to, and that upload
    // fails closed while sync encryption is locked, so it says why.
    test('a pending destination counts for the encryption lock', () async {
      final syncPreferences = SyncPreferences(
        await SharedPreferences.getInstance(),
      );
      await syncPreferences.setSyncEncryptionEnabled(true);

      final locked = BackupService(
        dbAdapter: _Adapter(),
        preferences: preferences,
        syncRepository: _Sync(),
        extraCopies: const [ExtraCopyDestination('git-row', null)],
        copyAccountResolver: fromRoster,
        syncPreferences: syncPreferences,
        encryptionKeyStore: EncryptionKeyStore(storage: InMemoryKeychain()),
      );

      expect(await locked.isCloudBackupBlockedByEncryptionLock(), isTrue);
    });

    // Review of #5681: a row the roster no longer has gets no copy, so the
    // backup stays on the device for that reason, not the lock.
    test('a destination the roster no longer has is not locked', () async {
      final syncPreferences = SyncPreferences(
        await SharedPreferences.getInstance(),
      );
      await syncPreferences.setSyncEncryptionEnabled(true);
      roster.remove('git-row');

      final locked = BackupService(
        dbAdapter: _Adapter(),
        preferences: preferences,
        syncRepository: _Sync(),
        extraCopies: const [ExtraCopyDestination('git-row', null)],
        copyAccountResolver: (id) async => roster[id],
        syncPreferences: syncPreferences,
        encryptionKeyStore: EncryptionKeyStore(storage: InMemoryKeychain()),
      );

      expect(await locked.isCloudBackupBlockedByEncryptionLock(), isFalse);
    });

    test('a destination whose lookup fails is not locked', () async {
      final syncPreferences = SyncPreferences(
        await SharedPreferences.getInstance(),
      );
      await syncPreferences.setSyncEncryptionEnabled(true);

      final locked = BackupService(
        dbAdapter: _Adapter(),
        preferences: preferences,
        syncRepository: _Sync(),
        extraCopies: const [ExtraCopyDestination('git-row', null)],
        copyAccountResolver: (_) async => throw StateError('closed (test)'),
        syncPreferences: syncPreferences,
        encryptionKeyStore: EncryptionKeyStore(storage: InMemoryKeychain()),
      );

      expect(await locked.isCloudBackupBlockedByEncryptionLock(), isFalse);
    });

    test('a destination the roster no longer has is still missed', () async {
      roster.remove('git-row');

      final record = await service(
        extras: const [
          ExtraCopyDestination('git-row', null),
          ExtraCopyDestination('db-row', null),
        ],
        resolver: (id) async => roster[id],
      ).performBackup();

      expect(record.extraCloudCopies.map((c) => c.accountId), ['db-row']);
      expect(git.names, isEmpty);
      expect(preferences.getSettings().lastExtraCopyMissingIds, ['git-row']);
    });
  });

  group('removing a backup', () {
    test('a copy in an account no longer copied to is deleted', () async {
      final record = await seed('submersion_backup_a.db', DateTime(2026, 1));

      // Neither account is an extra destination any more.
      await service().deleteBackup(record);

      expect(git.names, isEmpty);
      expect(dropbox.names, isEmpty);
      expect(preferences.getHistory(), isEmpty);
    });

    test(
      'a copy whose destination is still being looked up is deleted',
      () async {
        final record = await seed('submersion_backup_a.db', DateTime(2026, 1));

        // Both are extras, but the roster had not confirmed them when the
        // service was built, so neither came with a provider.
        await service(
          extras: const [
            ExtraCopyDestination('git-row', null),
            ExtraCopyDestination('db-row', null),
          ],
        ).deleteBackup(record);

        expect(git.names, isEmpty);
        expect(dropbox.names, isEmpty);
      },
    );

    test('pruning removes them and pushes each account once', () async {
      await seed('submersion_backup_1.db', DateTime(2026, 1));
      await seed('submersion_backup_2.db', DateTime(2026, 2));
      await seed('submersion_backup_3.db', DateTime(2026, 3));

      await service().pruneOldBackups(1);

      expect(git.names, ['submersion_backup_3.db']);
      expect(dropbox.names, ['submersion_backup_3.db']);
      expect(git.flushes, 1);
      expect(dropbox.flushes, 1);
    });

    test('a row removed while the service lives is not used', () async {
      final first = await seed('submersion_backup_1.db', DateTime(2026, 1));
      final second = await seed('submersion_backup_2.db', DateTime(2026, 2));
      final backups = service();
      await backups.deleteBackup(first);
      roster.remove('git-row');

      await backups.deleteBackup(second);

      expect(git.names, ['submersion_backup_2.db']);
      expect(dropbox.names, isEmpty);
    });

    test('a reachable extra destination is used without a lookup', () async {
      final record = await seed('submersion_backup_a.db', DateTime(2026, 1));

      await service(
        extras: [
          ExtraCopyDestination('git-row', git),
          ExtraCopyDestination('db-row', dropbox),
        ],
      ).deleteBackup(record);

      expect(git.names, isEmpty);
      expect(lookups, isEmpty);
    });

    test('a copy in an account gone from the roster is left', () async {
      final record = await seed('submersion_backup_a.db', DateTime(2026, 1));
      roster.remove('git-row');

      await service().deleteBackup(record);

      expect(git.names, ['submersion_backup_a.db']);
      expect(dropbox.names, isEmpty);
      expect(preferences.getHistory(), isEmpty);
    });

    test(
      'an unreadable roster leaves the copy and removes the record',
      () async {
        final record = await seed('submersion_backup_a.db', DateTime(2026, 1));

        await service(
          resolver: (_) async => throw StateError('database closed (test)'),
        ).deleteBackup(record);

        expect(git.names, ['submersion_backup_a.db']);
        expect(preferences.getHistory(), isEmpty);
      },
    );

    // Copilot review of #5681: "no longer connected" only for a row the
    // roster confirms gone; a failed lookup says so, as a warning.
    Future<List<LogEntry>> logsOf(Future<void> Function() run) async {
      final seen = <LogEntry>[];
      final sub = LoggerService.logStream.listen(seen.add);
      addTearDown(sub.cancel);
      await run();
      await Future<void>.delayed(Duration.zero);
      return [
        for (final e in seen)
          if (e.message.contains('Extra backup')) e,
      ];
    }

    test('a row gone from the roster is logged as info', () async {
      final record = await seed('submersion_backup_a.db', DateTime(2026, 1));
      roster.remove('git-row');

      final logs = await logsOf(() => service().deleteBackup(record));

      expect(logs.map((e) => (e.level, e.message)), [
        (
          LogLevel.info,
          'Extra backup copy left in an account no longer connected on this '
              'device: "submersion_backup_a.db"',
        ),
      ]);
    });

    test('a failed lookup is a warning, not "no longer connected"', () async {
      final record = await seed('submersion_backup_a.db', DateTime(2026, 1));

      final logs = await logsOf(
        () => service(
          resolver: (_) async => throw StateError('database closed (test)'),
        ).deleteBackup(record),
      );

      expect(logs, hasLength(2));
      expect(logs.map((e) => e.level), everyElement(LogLevel.warning));
      expect(
        logs.map((e) => e.message),
        everyElement(contains('its account could not be looked up')),
      );
    });

    test('with no resolver an unreached copy is left, as before', () async {
      final record = await seed('submersion_backup_a.db', DateTime(2026, 1));

      final logs = await logsOf(
        () => BackupService(
          dbAdapter: _Adapter(),
          preferences: preferences,
          syncRepository: _Sync(),
        ).deleteBackup(record),
      );

      expect(git.names, ['submersion_backup_a.db']);
      expect(preferences.getHistory(), isEmpty);
      // Copilot review of #5681: with no roster to ask, nothing confirms the
      // account is gone, so the copy is reported unreachable, as a warning.
      expect(logs, isNotEmpty);
      expect(
        logs.map((e) => (e.level, e.message)),
        everyElement((
          LogLevel.warning,
          'Extra backup copy left in an account this device cannot reach: '
              '"submersion_backup_a.db"',
        )),
      );
    });
  });

  // Review of #5681: the roster is asked again for each step, so a row
  // removed between the upload and the delete must not stop the run.
  test('re-encryption survives a row removed partway through', () async {
    await seed('submersion_backup_a.db', DateTime(2026, 1));
    final backupKeys = BackupEncryptionKeyStore(storage: InMemoryKeychain());
    await BackupEncryptionService(keyStore: backupKeys).enable(
      passphrase: 'backuppass1',
      kdf: const KdfParams(m: 1024, t: 3, p: 1),
    );
    await preferences.setBackupEncryptionEnabled(true);
    var gitLookups = 0;

    final result = await BackupService(
      dbAdapter: _Adapter(),
      preferences: preferences,
      syncRepository: _Sync(),
      backupEncryptionKeyStore: backupKeys,
      copyAccountResolver: (id) async {
        if (id != 'git-row') return roster[id];
        // Found for the upload, gone by the delete.
        return ++gitLookups == 1 ? git : null;
      },
    ).reencryptExistingBackups();

    // Disclosed as a failure: the old plaintext copy stays in the account
    // it could no longer reach. The rest of the cleanup still runs.
    expect(result.failed, 1);
    expect(git.names, contains('submersion_backup_a.db'));
    expect(dropbox.names, isNot(contains('submersion_backup_a.db')));
    expect(
      File(p.join(folder.path, 'submersion_backup_a.db')).existsSync(),
      isFalse,
    );
  });

  // Copilot review of #5681: clearing unencrypted backups reaches the
  // accounts old copies went to, not only today's extra destinations.
  test('clearing plaintext reaches an account no longer copied to', () async {
    await seed('submersion_backup_a.db', DateTime(2026, 1));
    await stored(git, 'submersion_backup_b.sbe');

    // Git is still an extra destination, Dropbox only on the roster.
    final deleted = await service(
      extras: [ExtraCopyDestination('git-row', git)],
      // The account itself, which lists its folder, rather than a handle.
      resolver: (id) async => roster[id],
    ).deletePlaintextCloudBackups();

    expect(deleted, 2);
    expect(git.names, ['submersion_backup_b.sbe']);
    expect(dropbox.names, isEmpty);
  });

  test('an unreadable history still clears the extra destinations', () async {
    await stored(git, 'submersion_backup_x.db');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('backup_history', '[{"truncated');

    final deleted = await service(
      extras: [ExtraCopyDestination('git-row', git)],
    ).deletePlaintextCloudBackups();

    expect(deleted, 1);
    expect(git.names, isEmpty);
  });

  test('restore fetches a copy from an account no longer copied to', () async {
    const name = 'submersion_backup_c.db';
    final result = await git.uploadFile(
      Uint8List.fromList('copy in git-row'.codeUnits),
      name,
      folderId: _folder,
    );
    final record = BackupRecord(
      id: 'c',
      filename: name,
      timestamp: DateTime(2026, 3),
      sizeBytes: 10,
      location: BackupLocation.local,
      extraCloudCopies: [
        ExtraCloudCopy(accountId: 'git-row', fileId: result.fileId),
      ],
    );

    final copy = await service().prepareBackupCopy(
      record,
      purpose: BackupCopyPurpose.save,
    );
    addTearDown(copy.discard);

    expect(await File(copy.path).readAsString(), 'copy in git-row');
  });
}

/// Another provider over [account]'s storage, as each roster lookup builds.
class _Handle extends Fake
    implements CloudStorageProvider, DeferredWriteProvider {
  _Handle(this.account);

  final _Account account;

  @override
  Future<void> deleteFile(String fileId) => account.deleteFile(fileId);

  @override
  Future<void> downloadToFile(String fileId, String destinationPath) =>
      account.downloadToFile(fileId, destinationPath);

  @override
  Future<void> flush({Duration? timeout}) => account.flush(timeout: timeout);

  // Pruning reads the account's pin markers before deleting a copy there.
  @override
  Future<bool> isAuthenticated() => account.isAuthenticated();

  @override
  Future<String> createFolder(String folderName, {String? parentFolderId}) =>
      account.createFolder(folderName, parentFolderId: parentFolderId);

  @override
  Future<List<CloudFileInfo>> listFiles({
    String? folderId,
    String? namePattern,
  }) => account.listFiles(folderId: folderId, namePattern: namePattern);
}
