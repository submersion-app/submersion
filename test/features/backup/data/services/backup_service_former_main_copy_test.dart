// Issue #5675 follow-up: a backup's main cloud copy left in an account the
// copy no longer goes to (the diver moved it to another account) is deleted
// through the roster with its record, as an extra copy is, rather than left
// there for good.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/deferred_write_provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/crypto/keyslots.dart';
import 'package:submersion/features/backup/data/repositories/backup_preferences.dart';
import 'package:submersion/features/backup/data/services/backup_copy_guard.dart';
import 'package:submersion/features/backup/data/services/backup_encryption_key_store.dart';
import 'package:submersion/features/backup/data/services/backup_encryption_service.dart';
import 'package:submersion/features/backup/data/services/backup_saf_port.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';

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

/// An account this device reaches whose downloads fail, as when offline.
class _Offline extends _Account {
  @override
  Future<void> downloadToFile(String fileId, String destinationPath) async =>
      throw const SocketException('offline (test)');
}

/// A folder grant revoked: the document cannot even be checked.
class _RevokedSaf implements BackupSafPort {
  @override
  Future<bool> exists(String documentUri) async =>
      throw PlatformException(code: 'PERMISSION_DENIED');

  @override
  Future<void> readBackup({
    required String documentUri,
    required String destPath,
  }) => throw UnimplementedError();

  @override
  Future<String> writeBackup({
    required String treeUri,
    required String fileName,
    required String sourcePath,
  }) => throw UnimplementedError();

  @override
  Future<bool> delete(String documentUri) async => true;

  @override
  Future<String?> resolveTree(String treeUri) async => null;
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
  _Sync(this.accountId);

  final String? accountId;

  @override
  Future<String?> getSyncAccountId() async => accountId;

  @override
  Future<String> getDeviceId() async => 'device-under-test';
}

final _isolatedTempDir = Directory.systemTemp.createTempSync('former_main_');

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

  /// The account the main copy goes to now.
  late _Account current;

  /// The account the main copy went to before the diver moved it.
  late _Account former;
  late Map<String, _Account> roster;
  late List<String> lookups;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = BackupPreferences(await SharedPreferences.getInstance());
    folder = await Directory.systemTemp.createTemp('former_main_');
    await preferences.setBackupLocation(folder.path);
    await preferences.setCloudBackupEnabled(true);
    current = _Account();
    former = _Account();
    roster = {'new-row': current, 'old-row': former};
    lookups = [];
  });
  tearDown(() => folder.delete(recursive: true));

  Future<CloudStorageProvider?> fromRoster(String accountId) async {
    lookups.add(accountId);
    return roster[accountId];
  }

  BackupService service({
    String? copyAccountId = 'new-row',
    String? syncAccountId = 'new-row',
    bool withResolver = true,
    bool withMain = true,
    BackupSafPort? safPort,
  }) => BackupService(
    dbAdapter: _Adapter(),
    preferences: preferences,
    cloudProvider: withMain ? current : null,
    safPort: safPort,
    syncRepository: _Sync(syncAccountId),
    copyAccountId: copyAccountId,
    copyAccountResolver: withResolver ? fromRoster : null,
  );

  Future<BackupRecord> seed(
    String name,
    DateTime at, {
    _Account? account,
    String? accountId = 'old-row',
  }) async {
    final local = File(p.join(folder.path, name));
    await local.writeAsString('old backup');
    final upload = await (account ?? former).uploadFile(
      Uint8List.fromList([1, 2, 3]),
      name,
      folderId: _folder,
    );
    final record = BackupRecord(
      id: name,
      filename: name,
      timestamp: at,
      sizeBytes: 10,
      location: BackupLocation.both,
      localPath: local.path,
      cloudFileId: upload.fileId,
      cloudAccountId: accountId,
    );
    await preferences.addRecord(record);
    return record;
  }

  Future<List<LogEntry>> logsOf(Future<void> Function() run) async {
    final seen = <LogEntry>[];
    final sub = LoggerService.logStream.listen(seen.add);
    addTearDown(sub.cancel);
    await run();
    await Future<void>.delayed(Duration.zero);
    return [
      for (final e in seen)
        if (e.message.contains('Old main backup copy')) e,
    ];
  }

  test('removing a backup deletes its copy in the former account', () async {
    final record = await seed('submersion_backup_a.db', DateTime(2026, 1));

    await service().deleteBackup(record);

    expect(former.names, isEmpty);
    expect(former.flushes, 1);
    expect(lookups, ['old-row']);
    expect(preferences.getHistory(), isEmpty);
  });

  test('pruning deletes old copies in the former account, one push', () async {
    await seed('submersion_backup_a.db', DateTime(2026, 1));
    await seed('submersion_backup_b.db', DateTime(2026, 2));
    await seed(
      'submersion_backup_c.db',
      DateTime(2026, 3),
      account: current,
      accountId: 'new-row',
    );

    await service().pruneOldBackups(1);

    expect(former.names, isEmpty);
    expect(former.flushes, 1);
    expect(current.names, ['submersion_backup_c.db']);
    expect(preferences.getHistory().map((r) => r.filename), [
      'submersion_backup_c.db',
    ]);
  });

  test('a copy in the current account is not looked up', () async {
    final record = await seed(
      'submersion_backup_a.db',
      DateTime(2026, 1),
      account: current,
      accountId: 'new-row',
    );

    await service().deleteBackup(record);

    expect(current.names, isEmpty);
    expect(lookups, isEmpty);
  });

  test('a former account gone from the roster leaves the copy', () async {
    final record = await seed('submersion_backup_a.db', DateTime(2026, 1));
    roster.remove('old-row');

    final logs = await logsOf(() => service().deleteBackup(record));

    expect(former.names, ['submersion_backup_a.db']);
    expect(preferences.getHistory(), isEmpty);
    expect(logs.map((e) => (e.level, e.message)), [
      (
        LogLevel.info,
        'Old main backup copy left in an account no longer connected on '
            'this device: "submersion_backup_a.db"',
      ),
    ]);
  });

  test('a failed lookup is a warning and leaves the copy', () async {
    final record = await seed('submersion_backup_a.db', DateTime(2026, 1));

    final logs = await logsOf(
      () => BackupService(
        dbAdapter: _Adapter(),
        preferences: preferences,
        cloudProvider: current,
        syncRepository: _Sync('new-row'),
        copyAccountId: 'new-row',
        copyAccountResolver: (_) async => throw StateError('closed (test)'),
      ).deleteBackup(record),
    );

    expect(former.names, ['submersion_backup_a.db']);
    expect(preferences.getHistory(), isEmpty);
    expect(logs.map((e) => e.level), [LogLevel.warning]);
  });

  test('a record that noted no account is left to the old rules', () async {
    // Before accounts were noted, a copy went to the sync account: with the
    // copy pinned elsewhere, which account holds it is unknown.
    final record = await seed(
      'submersion_backup_a.db',
      DateTime(2026, 1),
      accountId: null,
    );

    await service().deleteBackup(record);

    expect(former.names, ['submersion_backup_a.db']);
    expect(lookups, isEmpty);
  });

  test('with the current account unknown nothing is looked up', () async {
    final record = await seed('submersion_backup_a.db', DateTime(2026, 1));

    await service(
      copyAccountId: null,
      syncAccountId: null,
    ).deleteBackup(record);

    expect(former.names, ['submersion_backup_a.db']);
    expect(lookups, isEmpty);
  });

  test('with no resolver the copy is left, as before', () async {
    final record = await seed('submersion_backup_a.db', DateTime(2026, 1));

    await service(withResolver: false).deleteBackup(record);

    expect(former.names, ['submersion_backup_a.db']);
    expect(preferences.getHistory(), isEmpty);
  });

  // Review of #5681: with no main provider here (its account's roster check
  // still pending, or sync signed out), a copy in the current account is
  // reached through the roster too, not forgotten with its record.
  group('with no main provider', () {
    test('removing a backup deletes its copy in the current account', () async {
      final record = await seed(
        'submersion_backup_a.db',
        DateTime(2026, 1),
        account: current,
        accountId: 'new-row',
      );

      await service(withMain: false).deleteBackup(record);

      expect(current.names, isEmpty);
      expect(current.flushes, 1);
      expect(lookups, ['new-row']);
      expect(preferences.getHistory(), isEmpty);
    });

    test('pruning deletes old copies in the current account', () async {
      for (final (i, name) in [
        'submersion_backup_a.db',
        'submersion_backup_b.db',
      ].indexed) {
        await seed(
          name,
          DateTime(2026, i + 1),
          account: current,
          accountId: 'new-row',
        );
      }

      await service(withMain: false).pruneOldBackups(1);

      expect(current.names, ['submersion_backup_b.db']);
      expect(preferences.getHistory().map((r) => r.filename), [
        'submersion_backup_b.db',
      ]);
    });
  });

  // Review of #5681: a copy the roster reaches for deleting is reached for
  // reading, clearing and re-encrypting too.
  group('the rest of the copy in a former account', () {
    test('restore fetches it through the roster', () async {
      final record = await seed('submersion_backup_a.db', DateTime(2026, 1));
      File(record.localPath!).deleteSync();

      final copy = await service().prepareBackupCopy(
        record,
        purpose: BackupCopyPurpose.save,
      );
      addTearDown(copy.discard);

      expect(await File(copy.path).readAsBytes(), [1, 2, 3]);
      expect(lookups, contains('old-row'));
    });

    test('restore still names the account once it is gone', () async {
      final record = await seed('submersion_backup_a.db', DateTime(2026, 1));
      File(record.localPath!).deleteSync();
      roster.remove('old-row');

      await expectLater(
        service().prepareBackupCopy(record, purpose: BackupCopyPurpose.save),
        throwsA(isA<BackupCopyInOtherAccountException>()),
      );
    });

    // Review of #5681: the account is connected, so the download's own
    // failure is the cause; "choose that account" could not help.
    test('a failed download is that error, not another account', () async {
      final offline = _Offline();
      roster['old-row'] = offline;
      final record = await seed(
        'submersion_backup_a.db',
        DateTime(2026, 1),
        account: offline,
      );
      File(record.localPath!).deleteSync();

      await expectLater(
        service().prepareBackupCopy(record, purpose: BackupCopyPurpose.save),
        throwsA(isA<SocketException>()),
      );
    });

    test('a revoked folder grant falls back to it', () async {
      final record = await seed('submersion_backup_a.db', DateTime(2026, 1));
      final onSaf = record.copyWith(localPath: 'content://tree/document');
      await preferences.changeRecord(record.id, (_) => onSaf);

      final copy = await service(
        safPort: _RevokedSaf(),
      ).prepareBackupCopy(onSaf, purpose: BackupCopyPurpose.save);
      addTearDown(copy.discard);

      expect(await File(copy.path).readAsBytes(), [1, 2, 3]);
    });

    test('clearing plaintext reaches the former account', () async {
      await seed('submersion_backup_a.db', DateTime(2026, 1));

      final deleted = await service().deletePlaintextCloudBackups();

      expect(deleted, 1);
      expect(former.names, isEmpty);
    });

    test('re-encryption replaces the copy in the former account', () async {
      final before = await seed('submersion_backup_a.db', DateTime(2026, 1));
      final backupKeys = BackupEncryptionKeyStore(storage: InMemoryKeychain());
      await BackupEncryptionService(keyStore: backupKeys).enable(
        passphrase: 'backuppass1',
        kdf: const KdfParams(m: 1024, t: 3, p: 1),
      );
      await preferences.setBackupEncryptionEnabled(true);

      final result = await BackupService(
        dbAdapter: _Adapter(),
        preferences: preferences,
        cloudProvider: current,
        syncRepository: _Sync('new-row'),
        copyAccountId: 'new-row',
        backupEncryptionKeyStore: backupKeys,
        copyAccountResolver: fromRoster,
      ).reencryptExistingBackups();

      expect((result.reencrypted, result.failed), (1, 0));
      expect(former.names, ['submersion_backup_a.sbe']);
      expect(current.names, isEmpty);
      final after = preferences.getHistory().single;
      expect(after.cloudAccountId, 'old-row');
      expect(after.cloudFileId, isNot(before.cloudFileId));
      expect(former.flushes, 1);
    });
  });
}
