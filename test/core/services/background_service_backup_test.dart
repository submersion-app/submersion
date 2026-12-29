import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/background_service.dart';
import 'package:submersion/core/services/backup_bookmark_service.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/backup/data/repositories/backup_preferences.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/domain/entities/backup_copy_account.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/domain/entities/backup_settings.dart';
import 'package:submersion/features/backup/domain/entities/extra_cloud_copy.dart';

import '../../helpers/mock_channels.dart';
import '../../helpers/test_database.dart';
import '../../support/fake_cloud_storage_provider.dart';

/// Writes a stand-in backup file so the service has real bytes to upload.
class _FakeBackupDatabaseAdapter implements BackupDatabaseAdapter {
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
  AppDatabase get database =>
      throw UnimplementedError('Fake database does not support queries');

  @override
  String? get databaseKeyHex => null;
}

/// An adapter whose backup always fails, modelling a full disk or an
/// unreadable database.
class _FailingBackupDatabaseAdapter extends _FakeBackupDatabaseAdapter {
  @override
  Future<void> backup(String destinationPath, {String? note}) async =>
      throw const FileSystemException('no space left on device');
}

/// A connected provider whose uploads fail: offline, expired token, or a
/// revoked scope. The local artifact still lands, so the backup "succeeds".
class _UploadFailingCloud extends FakeCloudStorageProvider {
  _UploadFailingCloud() : super(providerId: 'dropbox');

  @override
  Future<UploadResult> uploadFileFromPath(
    String sourcePath,
    String filename, {
    String? folderId,
  }) async => throw const CloudStorageException('network unreachable');
}

class _UploadRefusedCloud extends FakeCloudStorageProvider {
  _UploadRefusedCloud() : super(providerId: 'dropbox');

  @override
  Future<UploadResult> uploadFileFromPath(
    String sourcePath,
    String filename, {
    String? folderId,
  }) async => throw const CloudAccessRefusedException('refused');
}

/// The folder lookup is a backup's first cloud request, so a refusal usually
/// lands here rather than on the upload.
class _FolderFailingCloud extends FakeCloudStorageProvider {
  _FolderFailingCloud(this.failure) : super(providerId: 'dropbox');

  final CloudStorageException failure;

  @override
  Future<String> createFolder(
    String folderName, {
    String? parentFolderId,
  }) async => throw failure;
}

/// One recorded call to the notification seam.
typedef _Notification = ({
  bool success,
  String? error,
  bool cloudCopyMissing,
  bool extraCopyMissing,
});

/// Per-file temp root, so the backup service's fixed `Submersion/Backups`
/// subtree does not collide with the other suites that mock path_provider the
/// same way. `flutter test` runs files in parallel isolates against one real
/// $TMPDIR, so sharing it let one suite truncate or encrypt another's artifact
/// mid-assert.
final _isolatedTempDir = Directory.systemTemp.createTempSync(
  'bg_svc_backup_test_',
);

void main() {
  tearDownAll(() {
    if (_isolatedTempDir.existsSync()) {
      _isolatedTempDir.deleteSync(recursive: true);
    }
  });
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall methodCall) async {
            if (methodCall.method == 'getTemporaryDirectory' ||
                methodCall.method == 'getApplicationDocumentsDirectory') {
              return _isolatedTempDir.path;
            }
            return null;
          },
        );
  });
  tearDownAll(clearPathAndShareChannelMocks);

  const log = LoggerService('BackgroundServiceTest');
  late FakeCloudStorageProvider cloud;
  late List<_Notification> notifications;

  setUp(() {
    cloud = FakeCloudStorageProvider(providerId: 'dropbox');
    notifications = [];
  });

  Future<void> record({
    required bool success,
    String? error,
    bool cloudCopyMissing = false,
    bool extraCopyMissing = false,
  }) async {
    notifications.add((
      success: success,
      error: error,
      cloudCopyMissing: cloudCopyMissing,
      extraCopyMissing: extraCopyMissing,
    ));
  }

  /// Seeds an enabled, due backup configuration. `lastBackupTime` is left
  /// unset, which BackupSettings.isBackupDue treats as due.
  Future<SharedPreferences> seedPrefs({
    bool enabled = true,
    bool cloudBackupEnabled = true,
    String? lastProvider = 'dropbox',
    DateTime? lastBackupTime,
  }) async {
    SharedPreferences.setMockInitialValues(
      lastProvider == null ? {} : {'sync_last_provider': lastProvider},
    );
    final prefs = await SharedPreferences.getInstance();
    final preferences = BackupPreferences(prefs);
    await preferences.setEnabled(enabled);
    await preferences.setCloudBackupEnabled(cloudBackupEnabled);
    if (lastBackupTime != null) {
      await preferences.setLastBackupTime(lastBackupTime);
    }
    return prefs;
  }

  // The support fake's createFolder returns the folder name as its id.
  Future<List<CloudFileInfo>> uploadedBackups() => cloud.listFiles(
    folderId: 'Submersion Backups',
    namePattern: 'submersion_backup_',
  );

  Future<void> run(
    SharedPreferences prefs, {
    BackupDatabaseAdapter? dbAdapter,
  }) => runScheduledBackup(
    prefs: prefs,
    dbAdapter: dbAdapter ?? _FakeBackupDatabaseAdapter(),
    log: log,
    notify: record,
    instanceFor: (CloudProviderType type) => cloud,
  );

  group('backgroundTaskLogger (#5462)', () {
    test('files the backup task under Backup', () {
      expect(backgroundTaskLogger(kBackupTask).category, LogCategory.backup);
    });

    test('leaves the notification task under App', () {
      expect(
        backgroundTaskLogger(kNotificationRefreshTask).category,
        LogCategory.app,
      );
    });
  });

  group('when a backup runs', () {
    test(
      'it uploads to the cloud when the user turned cloud backup on',
      () async {
        final prefs = await seedPrefs();

        await run(prefs);

        expect(
          await uploadedBackups(),
          hasLength(1),
          reason:
              'issue #969: the background isolate built a BackupService with no '
              'cloud provider, so automatic backups never left the device',
        );
        final history = BackupPreferences(prefs).getHistory();
        expect(history.single.location, BackupLocation.both);
        expect(history.single.isAutomatic, isTrue);
        expect(notifications.single.success, isTrue);
        expect(notifications.single.cloudCopyMissing, isFalse);
      },
    );

    test('its progress is logged under Backup (#5462)', () async {
      final prefs = await seedPrefs(cloudBackupEnabled: false);
      final seen = <LogEntry>[];
      final sub = LoggerService.logStream.listen(seen.add);
      addTearDown(sub.cancel);

      await run(prefs);
      await Future<void>.delayed(Duration.zero);

      final categories = {
        for (final e in seen.where(
          (e) => e.message.contains('utomatic backup'),
        ))
          e.message: e.category,
      };
      expect(categories, isNotEmpty);
      expect(categories.values.toSet(), {LogCategory.backup});
    });

    test('it stays local when the user has not enabled cloud backup', () async {
      final prefs = await seedPrefs(cloudBackupEnabled: false);

      await run(prefs);

      expect(await uploadedBackups(), isEmpty);
      expect(
        BackupPreferences(prefs).getHistory().single.location,
        BackupLocation.local,
      );
      expect(
        notifications.single.cloudCopyMissing,
        isFalse,
        reason: 'no cloud copy was ever asked for, so none is missing',
      );
    });

    // Issue #6088: the background engine may be unable to reach the folder
    // while the phone is locked, which does not make the folder dead.
    test('a backup folder it cannot reach stays the chosen one', () async {
      BackupBookmarkService.debugSupportedOverride = true;
      addTearDown(() => BackupBookmarkService.debugSupportedOverride = null);
      final prefs = await seedPrefs(cloudBackupEnabled: false);
      final preferences = BackupPreferences(prefs);
      await preferences.setBackupLocation('/icloud/dir');
      await preferences.setBackupLocationBookmark([1, 2, 3]);

      await run(prefs);

      final settings = preferences.getSettings();
      expect(settings.backupLocation, '/icloud/dir');
      expect(preferences.getBackupLocationBookmark(), [1, 2, 3]);
      expect(settings.lastBackupDestination, LastBackupDestination.device);
      expect(
        p.isWithin(
          _isolatedTempDir.path,
          preferences.getHistory().single.localPath!,
        ),
        isTrue,
      );
    });

    test('it stays local when no cloud provider is connected', () async {
      final prefs = await seedPrefs(lastProvider: null);

      await run(prefs);

      expect(await uploadedBackups(), isEmpty);
      expect(
        BackupPreferences(prefs).getHistory().single.location,
        BackupLocation.local,
      );
    });
  });

  group('what the user is told', () {
    test('a cloud copy the user asked for but did not get is reported, not '
        'hidden behind a plain success', () async {
      cloud = _UploadFailingCloud();
      final prefs = await seedPrefs();

      await run(prefs);

      expect(await uploadedBackups(), isEmpty);
      expect(notifications.single.success, isTrue);
      expect(
        notifications.single.cloudCopyMissing,
        isTrue,
        reason:
            'the local backup succeeded, but claiming plain success would tell '
            'the user their off-device copy is safe when it is not',
      );
    });

    // Issue #3782: an extra account the backup did not reach is a missing
    // copy too. Lightroom holds no files, so no provider can be built for it
    // here, deterministically.
    test('a missed extra copy is reported apart from the main copy', () async {
      final prefs = await seedPrefs();
      await BackupPreferences(prefs).setExtraCopyAccounts(const [
        BackupCopyAccount(
          accountId: 'acct-x',
          kind: AccountKind.adobeLightroom,
        ),
      ]);

      await run(prefs);

      expect(await uploadedBackups(), hasLength(1));
      expect(notifications.single.success, isTrue);
      // The main copy uploaded: saying "device only" would be false.
      expect(notifications.single.cloudCopyMissing, isFalse);
      expect(notifications.single.extraCopyMissing, isTrue);
      expect(BackupPreferences(prefs).getSettings().lastExtraCopyMissingIds, [
        'acct-x',
      ]);
    });

    // Review of #4328: which gap the notification names, decided from the
    // record the backup wrote.
    group('scheduledBackupCopyGaps', () {
      BackupRecord made({
        required BackupLocation location,
        List<ExtraCloudCopy> extras = const [],
      }) => BackupRecord(
        id: 'r',
        filename: 'submersion_backup_x.db',
        timestamp: DateTime.utc(2026, 11, 8),
        sizeBytes: 1,
        location: location,
        extraCloudCopies: extras,
      );
      const dropbox = [ExtraCloudCopy(accountId: 'db-row', fileId: 'f')];

      test('only extra copies arrived: not every account, not device only', () {
        final gaps = scheduledBackupCopyGaps(
          cloudBackupEnabled: true,
          record: made(location: BackupLocation.local, extras: dropbox),
          missedExtraIds: const [],
        );
        expect(gaps, (cloudCopyMissing: false, extraCopyMissing: true));
      });

      test('nothing left the device: device only', () {
        final gaps = scheduledBackupCopyGaps(
          cloudBackupEnabled: true,
          record: made(location: BackupLocation.local),
          missedExtraIds: const ['db-row'],
        );
        expect(gaps.cloudCopyMissing, isTrue);
      });

      test('every copy arrived: no gap', () {
        final gaps = scheduledBackupCopyGaps(
          cloudBackupEnabled: true,
          record: made(location: BackupLocation.both, extras: dropbox),
          missedExtraIds: const [],
        );
        expect(gaps, (cloudCopyMissing: false, extraCopyMissing: false));
      });

      test('no copy asked for: no gap', () {
        final gaps = scheduledBackupCopyGaps(
          cloudBackupEnabled: false,
          record: made(location: BackupLocation.local),
          missedExtraIds: const [],
        );
        expect(gaps, (cloudCopyMissing: false, extraCopyMissing: false));
      });
    });

    test('a failed backup reports the reason', () async {
      final prefs = await seedPrefs();

      await run(prefs, dbAdapter: _FailingBackupDatabaseAdapter());

      expect(notifications.single.success, isFalse);
      expect(notifications.single.error, contains('no space left on device'));
      expect(BackupPreferences(prefs).getHistory(), isEmpty);
    });
  });

  // Settings > Data health (issues #3390, #3394) reads these after the
  // background isolate is gone, so they must be persisted, not just notified.
  group('what Settings > Data remembers', () {
    test('a failed scheduled backup stores when and why', () async {
      final prefs = await seedPrefs();

      await run(prefs, dbAdapter: _FailingBackupDatabaseAdapter());

      final settings = BackupPreferences(prefs).getSettings();
      expect(settings.lastScheduledFailureAt, isNotNull);
      expect(
        settings.lastScheduledFailureMessage,
        contains('no space left on device'),
      );
    });

    test('a successful scheduled backup stores no failure', () async {
      final prefs = await seedPrefs();

      await run(prefs);

      expect(
        BackupPreferences(prefs).getSettings().lastScheduledFailureAt,
        isNull,
      );
    });

    test('a cloud copy that failed to upload is remembered', () async {
      cloud = _UploadFailingCloud();
      final prefs = await seedPrefs();

      await run(prefs);

      expect(
        BackupPreferences(prefs).getSettings().lastCloudCopyMissing,
        isTrue,
      );
    });

    test('a refused upload remembers that sign-in is needed', () async {
      cloud = _UploadRefusedCloud();
      final prefs = await seedPrefs();

      await run(prefs);

      expect(
        BackupPreferences(prefs).getSettings().lastCloudCopyNeedsSignIn,
        isTrue,
      );
    });

    test('a refused folder lookup remembers that sign-in is needed', () async {
      cloud = _FolderFailingCloud(const CloudAccessRefusedException('refused'));
      final prefs = await seedPrefs();

      await run(prefs);

      expect(
        BackupPreferences(prefs).getSettings().lastCloudCopyNeedsSignIn,
        isTrue,
      );
    });

    test('an outage does not ask for a sign-in', () async {
      cloud = _UploadFailingCloud();
      final prefs = await seedPrefs();

      await run(prefs);

      expect(
        BackupPreferences(prefs).getSettings().lastCloudCopyNeedsSignIn,
        isFalse,
      );
    });

    // Google Drive has no session in this isolate on a healthy account, so
    // every scheduled backup fails this way: asking the diver to sign in
    // again would be a false alarm each time (issue #3811).
    test('having no session here does not ask for a sign-in', () async {
      cloud = _FolderFailingCloud(
        const CloudStorageException('Not authenticated with Google Drive'),
      );
      final prefs = await seedPrefs();

      await run(prefs);

      final settings = BackupPreferences(prefs).getSettings();
      expect(settings.lastCloudCopyMissing, isTrue);
      expect(settings.lastCloudCopyNeedsSignIn, isFalse);
    });

    test('a later backup that uploads clears the sign-in need', () async {
      final prefs = await seedPrefs();
      await BackupPreferences(prefs).setLastCloudCopyNeedsSignIn(true);

      await run(prefs);

      expect(
        BackupPreferences(prefs).getSettings().lastCloudCopyNeedsSignIn,
        isFalse,
      );
    });

    test('a later backup that uploads clears the missing cloud copy', () async {
      final prefs = await seedPrefs();
      await BackupPreferences(prefs).setLastCloudCopyMissing(true);

      await run(prefs);

      expect(
        BackupPreferences(prefs).getSettings().lastCloudCopyMissing,
        isFalse,
      );
    });

    test('with cloud backup off no cloud copy is missing', () async {
      final prefs = await seedPrefs(cloudBackupEnabled: false);
      await BackupPreferences(prefs).setLastCloudCopyMissing(true);

      await run(prefs);

      expect(
        BackupPreferences(prefs).getSettings().lastCloudCopyMissing,
        isFalse,
      );
    });
  });

  group('retention (issue #4572)', () {
    test('a scheduled backup cuts the history to the retention count and '
        'deletes the pruned files', () async {
      final prefs = await seedPrefs(cloudBackupEnabled: false);
      final preferences = BackupPreferences(prefs);
      await preferences.setRetentionCount(3);
      final old = <BackupRecord>[];
      for (var d = 1; d <= 4; d++) {
        final path = p.join(_isolatedTempDir.path, 'old_automatic_$d.db');
        await File(path).writeAsString('old $d');
        final r = BackupRecord(
          id: 'old$d',
          filename: 'old_automatic_$d.db',
          timestamp: DateTime.now().subtract(Duration(days: d)),
          sizeBytes: 5,
          location: BackupLocation.local,
          diveCount: 1,
          siteCount: 1,
          localPath: path,
          isAutomatic: true,
        );
        await preferences.addRecord(r);
        old.add(r);
      }

      await run(prefs);

      final history = preferences.getHistory();
      expect(history, hasLength(3));
      expect(history.first.isAutomatic, isTrue);
      expect(
        history.map((r) => r.id),
        containsAll(['old1', 'old2']),
        reason: 'the new backup and the two newest older ones are kept',
      );
      expect(File(old[0].localPath!).existsSync(), isTrue);
      expect(File(old[1].localPath!).existsSync(), isTrue);
      expect(File(old[2].localPath!).existsSync(), isFalse);
      expect(File(old[3].localPath!).existsSync(), isFalse);
      expect(notifications.single.success, isTrue);
    });
  });

  group('when no backup should run', () {
    test('automatic backups switched off: nothing happens at all', () async {
      final prefs = await seedPrefs(enabled: false);

      await run(prefs);

      expect(await uploadedBackups(), isEmpty);
      expect(BackupPreferences(prefs).getHistory(), isEmpty);
      expect(
        notifications,
        isEmpty,
        reason: 'a skipped run must not notify -- there is nothing to report',
      );
    });

    test('not yet due: the previous backup still stands', () async {
      final prefs = await seedPrefs(
        lastBackupTime: DateTime.now().subtract(const Duration(hours: 2)),
      );

      await run(prefs);

      expect(await uploadedBackups(), isEmpty);
      expect(BackupPreferences(prefs).getHistory(), isEmpty);
      expect(notifications, isEmpty);
    });

    // Issue #6088: iOS or Android stopped the run that made the backup while
    // it uploaded, so nothing is due, but its cloud copy was never made.
    group('but the last one was stopped in its upload', () {
      Future<SharedPreferences> seedStopped({required Duration ago}) async {
        final madeAt = DateTime.now().subtract(ago);
        final prefs = await seedPrefs(lastBackupTime: madeAt);
        final file = File(p.join(_isolatedTempDir.path, 'stopped.db'));
        await file.writeAsString('fake backup data');
        final preferences = BackupPreferences(prefs);
        await preferences.addRecord(
          BackupRecord(
            id: 'stopped',
            filename: 'submersion_backup_stopped.db',
            timestamp: madeAt,
            sizeBytes: 16,
            location: BackupLocation.local,
            localPath: file.path,
            isAutomatic: true,
          ),
        );
        await preferences.setUnfinishedCopiesOf('stopped');
        return prefs;
      }

      test('its cloud copy is made, and no new backup', () async {
        final prefs = await seedStopped(ago: const Duration(hours: 4));

        await run(prefs, dbAdapter: _FailingBackupDatabaseAdapter());

        expect(await uploadedBackups(), hasLength(1));
        final record = BackupPreferences(prefs).getHistory().single;
        expect(record.id, 'stopped');
        expect(record.location, BackupLocation.both);
        expect(notifications.single.success, isTrue);
        expect(notifications.single.cloudCopyMissing, isFalse);
      });

      test('a copy that fails again is reported', () async {
        final prefs = await seedStopped(ago: const Duration(hours: 4));
        cloud = _UploadFailingCloud();

        await run(prefs);

        expect(notifications.single.success, isTrue);
        expect(notifications.single.cloudCopyMissing, isTrue);
      });

      test('nothing is reported while there is nothing to do yet', () async {
        final prefs = await seedStopped(ago: const Duration(minutes: 5));

        await run(prefs);

        expect(await uploadedBackups(), isEmpty);
        expect(notifications, isEmpty);
      });
    });

    test('due again once the frequency window has passed', () async {
      final prefs = await seedPrefs(
        lastBackupTime: DateTime.now().subtract(const Duration(days: 8)),
      );

      await run(prefs);

      expect(await uploadedBackups(), hasLength(1));
    });
  });

  test('with no notifier injected it falls back to the real notification '
      'service, which production relies on', () async {
    final prefs = await seedPrefs();

    // No `notify:` -- the default tear-off runs. On a desktop test host
    // showBackupNotification returns before touching the platform channel,
    // so this exercises the production wiring without mocking the plugin.
    await runScheduledBackup(
      prefs: prefs,
      dbAdapter: _FakeBackupDatabaseAdapter(),
      log: log,
      instanceFor: (CloudProviderType type) => cloud,
    );

    expect(await uploadedBackups(), hasLength(1));
    expect(notifications, isEmpty, reason: 'the fake was not wired in');
  });

  group('buildScheduledBackupService', () {
    test('injects the resolved cloud provider so the shared upload gate can '
        'see it', () async {
      final prefs = await seedPrefs();

      final service = await buildScheduledBackupService(
        prefs: prefs,
        dbAdapter: _FakeBackupDatabaseAdapter(),
        instanceFor: (CloudProviderType type) => cloud,
      );
      final backup = await service.performBackup(isAutomatic: true);

      expect(backup.location, BackupLocation.both);
      expect(backup.cloudFileId, isNotNull);
    });

    // Issue #5675: an old extra copy in an account no longer copied to is
    // reached through the roster, so the scheduled prune deletes it too.
    test('deletes an old extra copy through the roster', () async {
      await setUpTestDatabase();
      addTearDown(tearDownTestDatabase);
      await ConnectedAccountsRepository().create(
        kind: AccountKind.googledrive,
        label: 'old',
        id: 'gd-old',
      );
      final prefs = await seedPrefs();
      const name = 'submersion_backup_old.db';
      final stored = await cloud.uploadFile(
        Uint8List.fromList([1, 2, 3]),
        name,
        folderId: 'Submersion Backups',
      );
      final old = BackupRecord(
        id: 'old',
        filename: name,
        timestamp: DateTime(2026),
        sizeBytes: 3,
        location: BackupLocation.local,
        extraCloudCopies: [
          ExtraCloudCopy(accountId: 'gd-old', fileId: stored.fileId),
        ],
      );
      await BackupPreferences(prefs).addRecord(old);

      final service = await buildScheduledBackupService(
        prefs: prefs,
        dbAdapter: _FakeBackupDatabaseAdapter(),
        instanceFor: (CloudProviderType type) => cloud,
      );
      await service.deleteBackup(old);

      expect(await uploadedBackups(), isEmpty);
    });
  });
}
