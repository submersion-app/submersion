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
  }) => BackupService(
    dbAdapter: _FileAdapter(),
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
  });
}
