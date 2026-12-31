// Issue #6088: scheduled backups on iOS prune with nobody watching. A file the
// run cannot see is not a file that is gone: the chosen folder may be out of
// reach from the background, and iOS moves the app's own folder on updates.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/backup_bookmark_service.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/features/backup/data/repositories/backup_preferences.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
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

final _tempRoot = Directory.systemTemp.createTempSync('prune_reach_');
final _defaultFolder = p.join(_tempRoot.path, 'Submersion', 'Backups');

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

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = BackupPreferences(await SharedPreferences.getInstance());
    await preferences.setRetentionCount(1);
    await Directory(_defaultFolder).create(recursive: true);
    addTearDown(() => Directory(_defaultFolder).delete(recursive: true));
  });

  BackupService service({CloudStorageProvider? cloud}) => BackupService(
    dbAdapter: _FileAdapter(),
    preferences: preferences,
    cloudProvider: cloud,
    syncRepository: _Device(),
    copyAccountId: 'acct',
    keepUnresolvedBookmark: true,
  );

  BackupRecord old(String id, String path, {String? cloudFileId}) =>
      BackupRecord(
        id: id,
        filename: p.basename(path),
        timestamp: DateTime.now().subtract(const Duration(days: 30)),
        sizeBytes: 3,
        location: cloudFileId == null
            ? BackupLocation.local
            : BackupLocation.both,
        localPath: path,
        cloudFileId: cloudFileId,
        cloudAccountId: cloudFileId == null ? null : 'acct',
        isAutomatic: true,
      );

  Future<String> fileInDefaultFolder(String name) async {
    final path = p.join(_defaultFolder, name);
    await File(path).writeAsString('old');
    return path;
  }

  Iterable<String> ids() => preferences.getHistory().map((r) => r.id);

  group('a run that cannot open the chosen folder', () {
    // No bookmark is stored, so the folder does not resolve, and the files
    // named in it do not exist here: what a locked phone shows the run.
    setUp(() async {
      BackupBookmarkService.debugSupportedOverride = true;
      addTearDown(() => BackupBookmarkService.debugSupportedOverride = null);
      await preferences.setBackupLocation('/icloud/dir');
    });

    test('keeps the backups in it', () async {
      await preferences.setHistory([
        old('a', '/icloud/dir/a.db'),
        old('b', '/icloud/dir/b.db'),
      ]);

      final made = await service().performBackup(isAutomatic: true);

      expect(ids(), [made.id, 'a', 'b']);
    });

    test('keeps the local copy of one that is also in the cloud', () async {
      final cloud = FakeCloudStorageProvider();
      await preferences.setCloudBackupEnabled(true);
      await preferences.setHistory([
        old('a', '/icloud/dir/a.db', cloudFileId: 'a.db'),
      ]);

      await service(cloud: cloud).performBackup(isAutomatic: true);

      final kept = preferences.getHistory().singleWhere((r) => r.id == 'a');
      expect(kept.localPath, '/icloud/dir/a.db');
      expect(kept.cloudFileId, 'a.db');
    });

    test('is not misled by a chosen folder named like its own', () async {
      await preferences.setHistory([
        old('a', '/icloud/Submersion/Backups/a.db'),
      ]);

      final made = await service().performBackup(isAutomatic: true);

      expect(ids(), [made.id, 'a']);
    });

    test('still prunes the backups in the default folder', () async {
      final path = await fileInDefaultFolder('fallback.db');
      await preferences.setHistory([
        old('fallback', path),
        old('a', '/icloud/dir/a.db'),
      ]);

      final made = await service().performBackup(isAutomatic: true);

      expect(ids(), [made.id, 'a']);
      expect(File(path).existsSync(), isFalse);
    });
  });

  group("after iOS moved the app's folder", () {
    const oldFolder = '/var/old-container/Documents/Submersion/Backups';

    test('a pruned backup takes its moved file along', () async {
      final moved = await fileInDefaultFolder('old.db');
      await preferences.setHistory([old('old', '$oldFolder/old.db')]);

      final made = await service().performBackup(isAutomatic: true);

      expect(ids(), [made.id]);
      expect(File(moved).existsSync(), isFalse);
    });

    test('a moved file another backup still uses stays', () async {
      final moved = await fileInDefaultFolder('same-second.db');
      final kept = old('kept', moved).copyWith(pinned: true);
      await preferences.setHistory([
        kept,
        old('pruned', '$oldFolder/same-second.db'),
      ]);

      final made = await service().performBackup(isAutomatic: true);

      expect(ids(), [made.id, 'kept']);
      expect(File(moved).existsSync(), isTrue);
    });
  });
}
