// Issue #6088: scheduled backups now run in the background on iOS, which can
// end a run at any point of its upload and shares the app's process with it.
// The stored backup must be in the history before the upload starts, and
// neither isolate may write the history from an old snapshot of it.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/features/backup/data/repositories/backup_preferences.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/data/services/extra_copy_destination.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';

import '../../../../helpers/mock_channels.dart';
import '../../../../support/fake_cloud_storage_provider.dart';

class _Device extends SyncRepository {
  @override
  Future<String> getDeviceId() async => 'dev-A';

  @override
  Future<String?> getSyncAccountId() async => 'acct';
}

class _FileAdapter implements BackupDatabaseAdapter {
  /// Runs while a backup's file is being written.
  Future<void> Function()? duringWrite;

  @override
  Future<void> backup(String destinationPath, {String? note}) async {
    await duringWrite?.call();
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
  AppDatabase get database => throw UnimplementedError('no queries here');

  @override
  String? get databaseKeyHex => null;
}

/// Runs [duringUpload] while a backup's upload is under way.
class _WatchedCloud extends FakeCloudStorageProvider {
  Future<void> Function()? duringUpload;

  @override
  Future<UploadResult> uploadFileFromPath(
    String sourcePath,
    String filename, {
    String? folderId,
  }) async {
    await duringUpload?.call();
    return super.uploadFileFromPath(sourcePath, filename, folderId: folderId);
  }
}

final _tempRoot = Directory.systemTemp.createTempSync('interrupted_upload_');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => _tempRoot.path,
        );
  });
  tearDownAll(clearPathAndShareChannelMocks);
  tearDownAll(() {
    if (_tempRoot.existsSync()) _tempRoot.deleteSync(recursive: true);
  });

  late BackupPreferences preferences;
  late _WatchedCloud cloud;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = BackupPreferences(await SharedPreferences.getInstance());
    await preferences.setEnabled(true);
    await preferences.setCloudBackupEnabled(true);
    cloud = _WatchedCloud();
  });

  BackupService service({
    CloudStorageProvider? provider,
    List<ExtraCopyDestination> extraCopies = const [],
    _FileAdapter? adapter,
  }) => BackupService(
    dbAdapter: adapter ?? _FileAdapter(),
    preferences: preferences,
    cloudProvider: provider ?? cloud,
    syncRepository: _Device(),
    copyAccountId: 'acct',
    extraCopies: extraCopies,
  );

  /// Writes the history as another isolate does: into the store itself, past
  /// this isolate's snapshot of it.
  Future<void> writeFromAnotherIsolate(List<BackupRecord> history) =>
      SharedPreferencesStorePlatform.instance.setValue(
        'String',
        'flutter.backup_history',
        jsonEncode([for (final r in history) r.toJson()]),
      );

  Future<BackupRecord> oldBackup(String id, {required int daysAgo}) async {
    final file = File(p.join(_tempRoot.path, 'old-$id.db'));
    await file.writeAsString('old');
    return BackupRecord(
      id: id,
      filename: 'submersion_backup_$id.db',
      timestamp: DateTime.now().subtract(Duration(days: daysAgo)),
      sizeBytes: 3,
      location: BackupLocation.local,
      localPath: file.path,
      isAutomatic: true,
    );
  }

  /// Starts a backup and returns once its upload is under way, which then
  /// never ends: what a run the system stops leaves behind.
  Future<void> backUpAndStopDuringUpload(BackupService service) async {
    final uploading = Completer<void>();
    cloud.duringUpload = () {
      uploading.complete();
      return Completer<void>().future;
    };
    unawaited(service.performBackup(isAutomatic: true));
    await uploading.future;
  }

  group('a run stopped during its upload', () {
    test('leaves its backup in the history, and none is due', () async {
      await backUpAndStopDuringUpload(service());

      final record = preferences.getHistory().single;
      expect(record.location, BackupLocation.local);
      expect(record.isAutomatic, isTrue);
      expect(File(record.localPath!).existsSync(), isTrue);
      final settings = preferences.getSettings();
      expect(settings.isBackupDue, isFalse);
      expect(settings.lastBackupTime, isNotNull);
      expect(settings.lastCloudCopyMissing, isTrue);
    });

    test('names the extra accounts still without a copy, not the main '
        "copy's own", () async {
      await backUpAndStopDuringUpload(
        service(
          extraCopies: [
            const ExtraCopyDestination('acct', null),
            ExtraCopyDestination('acct-x', FakeCloudStorageProvider()),
          ],
        ),
      );

      expect(preferences.getSettings().lastExtraCopyMissingIds, ['acct-x']);
    });

    test('has already removed the local copies past the keep number', () async {
      final newer = await oldBackup('newer', daysAgo: 1);
      final older = await oldBackup('older', daysAgo: 2);
      await preferences.setHistory([newer, older]);
      await preferences.setRetentionCount(2);

      await backUpAndStopDuringUpload(service());

      expect(File(older.localPath!).existsSync(), isFalse);
      expect(File(newer.localPath!).existsSync(), isTrue);
      expect(preferences.getHistory(), hasLength(2));
    });
  });

  group('the copies of a backup stopped in its upload', () {
    /// A backup a run stored [ago] and was stopped uploading.
    Future<BackupRecord> stopped({
      Duration ago = const Duration(hours: 4),
    }) async {
      final record = (await oldBackup(
        'stopped',
        daysAgo: 0,
      )).copyWith(timestamp: DateTime.now().subtract(ago));
      await preferences.setHistory([record]);
      await preferences.setUnfinishedCopiesOf(record.id);
      await preferences.setLastBackupTime(record.timestamp);
      await preferences.setLastCloudCopyMissing(true);
      return record;
    }

    test('are noted as unfinished', () async {
      await backUpAndStopDuringUpload(service());

      expect(
        preferences.unfinishedCopiesOf,
        preferences.getHistory().single.id,
      );
    });

    test('are not once the upload has ended, even badly', () async {
      await service().performBackup(isAutomatic: true);
      expect(preferences.unfinishedCopiesOf, isNull);

      cloud.duringUpload = () => throw const SocketException('offline');
      await service().performBackup(isAutomatic: true);
      expect(preferences.unfinishedCopiesOf, isNull);
    });

    test('are made from the file it stored', () async {
      final record = await stopped();
      final extra = FakeCloudStorageProvider();

      final finished = await service(
        extraCopies: [ExtraCopyDestination('acct-x', extra)],
      ).finishCopies();

      final entry = preferences.getHistory().single;
      expect(finished?.id, record.id);
      expect(entry.id, record.id);
      expect(entry.location, BackupLocation.both);
      expect(entry.localPath, record.localPath);
      expect(entry.extraCloudCopies.single.accountId, 'acct-x');
      final uploaded = await cloud.downloadFile(entry.cloudFileId!);
      expect(utf8.decode(uploaded), 'old');
      expect(File(record.localPath!).existsSync(), isTrue);
      expect(preferences.unfinishedCopiesOf, isNull);
      expect(preferences.getSettings().lastCloudCopyMissing, isFalse);
    });

    test('are followed by the prune that run never reached', () async {
      final record = await stopped();
      await cloud.uploadFile(utf8.encode('old'), 'replaced.db');
      final replaced = (await cloud.listFiles()).single;
      await preferences.setRetentionCount(1);
      await preferences.setHistory([
        record,
        BackupRecord(
          id: 'replaced',
          filename: 'replaced.db',
          timestamp: DateTime.now().subtract(const Duration(days: 30)),
          sizeBytes: 3,
          location: BackupLocation.cloud,
          cloudFileId: replaced.id,
          cloudAccountId: 'acct',
        ),
      ]);

      await service().finishCopies();

      expect(preferences.getHistory().map((r) => r.id), [record.id]);
      expect(await cloud.fileExists(replaced.id), isFalse);
    });

    test('wait while their own run may still be uploading', () async {
      await stopped(ago: const Duration(minutes: 5));

      expect(await service().finishCopies(), isNull);

      expect(preferences.unfinishedCopiesOf, 'stopped');
      expect(preferences.getHistory().single.cloudFileId, isNull);
    });

    test('wait while the backup is out of reach', () async {
      final record = await stopped();
      await File(record.localPath!).delete();

      expect(await service().finishCopies(), isNull);

      expect(preferences.unfinishedCopiesOf, 'stopped');
      expect(preferences.getHistory(), hasLength(1));
    });

    test('wait while no cloud account is in reach', () async {
      await stopped();
      final signedOut = BackupService(
        dbAdapter: _FileAdapter(),
        preferences: preferences,
        syncRepository: _Device(),
      );

      expect(await signedOut.finishCopies(), isNull);

      expect(preferences.unfinishedCopiesOf, 'stopped');
    });

    test('are dropped with a deleted backup', () async {
      await stopped();
      await preferences.setHistory([]);

      expect(await service().finishCopies(), isNull);

      expect(preferences.unfinishedCopiesOf, isNull);
      expect(preferences.getHistory(), isEmpty);
    });

    test('are dropped once cloud backup is switched off', () async {
      await stopped();
      await preferences.setCloudBackupEnabled(false);

      expect(await service().finishCopies(), isNull);

      expect(preferences.unfinishedCopiesOf, isNull);
      expect(preferences.getHistory().single.cloudFileId, isNull);
    });
  });

  test('without unfinished copies there is nothing to finish', () async {
    await preferences.setHistory([await oldBackup('local', daysAgo: 1)]);

    expect(await service().finishCopies(), isNull);

    expect(preferences.getHistory().single.cloudFileId, isNull);
  });

  group('once the upload ends', () {
    test('the same entry says where the copy is', () async {
      late String idDuringUpload;
      cloud.duringUpload = () async {
        idDuringUpload = preferences.getHistory().single.id;
      };

      final returned = await service().performBackup(isAutomatic: true);

      final record = preferences.getHistory().single;
      expect(record.id, idDuringUpload);
      expect(returned.id, idDuringUpload);
      expect(record.location, BackupLocation.both);
      expect(record.cloudFileId, isNotNull);
      expect(record.cloudAccountId, 'acct');
      expect(preferences.getSettings().lastCloudCopyMissing, isFalse);
    });

    test('a change made to the entry meanwhile is kept', () async {
      cloud.duringUpload = () async {
        final stored = preferences.getHistory().single;
        await writeFromAnotherIsolate([stored.copyWith(pinned: true)]);
      };

      await service().performBackup(isAutomatic: true);

      final record = preferences.getHistory().single;
      expect(record.pinned, isTrue);
      expect(record.location, BackupLocation.both);
    });

    test('an entry dropped meanwhile is listed again', () async {
      final other = await oldBackup('other', daysAgo: 1);
      cloud.duringUpload = () => writeFromAnotherIsolate([other]);

      final returned = await service().performBackup(isAutomatic: true);

      expect(preferences.getHistory().map((r) => r.id), [returned.id, 'other']);
    });
  });

  group('a backup another isolate recorded stays in the history', () {
    test('after a backup in this one', () async {
      await writeFromAnotherIsolate([await oldBackup('night', daysAgo: 0)]);

      final made = await service().performBackup();

      expect(preferences.getHistory().map((r) => r.id), [made.id, 'night']);
    });

    test('after an export in this one', () async {
      await writeFromAnotherIsolate([await oldBackup('night', daysAgo: 0)]);

      final made = await service().exportBackupToPath(
        p.join(_tempRoot.path, 'export.db'),
      );

      expect(preferences.getHistory().map((r) => r.id), [made.id, 'night']);
    });

    test('while this one was still writing its file', () async {
      final night = await oldBackup('night', daysAgo: 0);
      final adapter = _FileAdapter()
        ..duringWrite = () => writeFromAnotherIsolate([night]);

      final made = await service(
        adapter: adapter,
      ).exportBackupToPath(p.join(_tempRoot.path, 'export.db'));

      expect(preferences.getHistory().map((r) => r.id), [made.id, 'night']);
    });

    test('after pinning an older one', () async {
      final night = await oldBackup('night', daysAgo: 0);
      final older = await oldBackup('older', daysAgo: 3);
      await preferences.setHistory([older]);
      await writeFromAnotherIsolate([night, older]);

      await service().pinBackup('older');

      final history = preferences.getHistory();
      expect(history.map((r) => r.id), ['night', 'older']);
      expect(history.last.pinned, isTrue);
    });

    test('after deleting an older one', () async {
      final night = await oldBackup('night', daysAgo: 0);
      final older = await oldBackup('older', daysAgo: 3);
      await preferences.setHistory([older]);
      await writeFromAnotherIsolate([night, older]);

      await service().deleteBackup(older);

      expect(preferences.getHistory().map((r) => r.id), ['night']);
    });

    test('and is listed when the history is checked for lost files', () async {
      final night = await oldBackup('night', daysAgo: 0);
      final lost = (await oldBackup(
        'lost',
        daysAgo: 3,
      )).copyWith(localPath: p.join(_tempRoot.path, 'no-such-file.db'));
      await preferences.setHistory([lost]);
      await writeFromAnotherIsolate([night, lost]);

      final listed = await service().getValidatedBackupHistory();

      expect(listed.map((r) => r.id), ['night']);
      expect(preferences.getHistory().map((r) => r.id), ['night']);
    });
  });

  test('pinning a backup keeps the cloud copy it got meanwhile', () async {
    final backup = await oldBackup('a', daysAgo: 0);
    await preferences.setHistory([backup]);
    await writeFromAnotherIsolate([
      backup.copyWith(location: BackupLocation.both, cloudFileId: 'file-1'),
    ]);

    await service().pinBackup('a');

    final record = preferences.getHistory().single;
    expect(record.pinned, isTrue);
    expect(record.cloudFileId, 'file-1');
  });
}
