// Issue #5675 review: pruning deletes copies outside the main folder (extra
// copies, and a main copy left in a former account) through the roster. Such
// an account can be another device's own backup folder, so a copy that
// device has pinned there stays, as it does in the main folder.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/features/backup/data/repositories/backup_preferences.dart';
import 'package:submersion/features/backup/data/services/backup_pin_markers.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/data/services/extra_copy_destination.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/domain/entities/extra_cloud_copy.dart';

import '../../../../helpers/mock_channels.dart';
import '../../../../support/fake_cloud_storage_provider.dart';

const _folder = 'Submersion Backups';
const _name = 'submersion_backup_a.db';

/// An account that counts its listings, and can refuse them.
class _Account extends FakeCloudStorageProvider {
  int listings = 0;
  bool unreadable = false;

  List<String> get names => [for (final f in allStoredFiles()) f.name];

  @override
  Future<List<CloudFileInfo>> listFiles({
    String? folderId,
    String? namePattern,
  }) {
    listings++;
    if (unreadable) throw StateError('listing refused (test)');
    return super.listFiles(folderId: folderId, namePattern: namePattern);
  }
}

class _Adapter implements BackupDatabaseAdapter {
  @override
  Future<void> backup(String destinationPath, {String? note}) async {}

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
  Future<String?> getSyncAccountId() async => 'new-row';

  @override
  Future<String> getDeviceId() async => 'device-under-test';
}

final _isolatedTempDir = Directory.systemTemp.createTempSync('copy_pins_');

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

  /// The account the main copy went to before, still on the roster.
  late _Account former;

  /// An account the backups are also copied to.
  late _Account extra;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = BackupPreferences(await SharedPreferences.getInstance());
    folder = await Directory.systemTemp.createTemp('copy_pins_');
    await preferences.setBackupLocation(folder.path);
    await preferences.setCloudBackupEnabled(true);
    current = _Account();
    former = _Account();
    extra = _Account();
  });
  tearDown(() => folder.delete(recursive: true));

  BackupService service() => BackupService(
    dbAdapter: _Adapter(),
    preferences: preferences,
    cloudProvider: current,
    syncRepository: _Sync(),
    copyAccountId: 'new-row',
    extraCopies: [ExtraCopyDestination('x-row', extra)],
    copyAccountResolver: (id) async => {'old-row': former}[id],
  );

  Future<String> stored(_Account account, String name) async =>
      (await account.uploadFile(
        Uint8List.fromList([1, 2, 3]),
        name,
        folderId: _folder,
      )).fileId;

  Future<void> pin(_Account account, String byDevice) => stored(
    account,
    pinMarkerName(backupFilename: _name, pinningDeviceId: byDevice),
  );

  Future<BackupRecord> seed({String name = _name, int month = 1}) async {
    final local = File(p.join(folder.path, name));
    await local.writeAsString('old backup');
    final record = BackupRecord(
      id: name,
      filename: name,
      timestamp: DateTime(2026, month),
      sizeBytes: 10,
      location: BackupLocation.both,
      localPath: local.path,
      cloudFileId: await stored(former, name),
      cloudAccountId: 'old-row',
      extraCloudCopies: [
        ExtraCloudCopy(accountId: 'x-row', fileId: await stored(extra, name)),
      ],
    );
    await preferences.addRecord(record);
    return record;
  }

  test('a copy in a former account another device pinned stays', () async {
    await seed();
    await pin(former, 'other-device');

    await service().pruneOldBackups(0);

    expect(former.names, contains(_name));
    expect(extra.names, isEmpty);
    expect(preferences.getHistory(), isEmpty);
  });

  test('an extra copy another device pinned stays', () async {
    await seed();
    await pin(extra, 'other-device');

    await service().pruneOldBackups(0);

    expect(extra.names, contains(_name));
    expect(former.names, isEmpty);
    expect(preferences.getHistory(), isEmpty);
  });

  test("this device's own marker does not keep a copy", () async {
    await seed();
    await pin(former, 'device-under-test');

    await service().pruneOldBackups(0);

    expect(former.names, isNot(contains(_name)));
  });

  // Review of #5681: a copy whose account's pins cannot be read is neither
  // deleted nor forgotten. Its record stays, cloud-only, for the next
  // prune, as one whose copy in the main folder cannot be checked does.
  test('an account whose pins cannot be read holds the backup', () async {
    await seed();
    former.unreadable = true;

    await service().pruneOldBackups(0);

    expect(former.names, [_name]);
    expect(extra.names, [_name]);
    final held = preferences.getHistory().single;
    expect(held.localPath, isNull);
    expect(File(p.join(folder.path, _name)).existsSync(), isFalse);

    former.unreadable = false;
    await service().pruneOldBackups(0);

    expect(former.names, isEmpty);
    expect(extra.names, isEmpty);
    expect(preferences.getHistory(), isEmpty);
  });

  test('a roster that cannot be read holds the backup', () async {
    await seed();

    await BackupService(
      dbAdapter: _Adapter(),
      preferences: preferences,
      cloudProvider: current,
      syncRepository: _Sync(),
      copyAccountId: 'new-row',
      extraCopies: [ExtraCopyDestination('x-row', extra)],
      copyAccountResolver: (_) async => throw StateError('closed (test)'),
    ).pruneOldBackups(0);

    expect(former.names, [_name]);
    expect(extra.names, [_name]);
    expect(preferences.getHistory(), hasLength(1));
  });

  test('an account gone from the roster does not hold the backup', () async {
    await seed();

    await BackupService(
      dbAdapter: _Adapter(),
      preferences: preferences,
      cloudProvider: current,
      syncRepository: _Sync(),
      copyAccountId: 'new-row',
      extraCopies: [ExtraCopyDestination('x-row', extra)],
      copyAccountResolver: (_) async => null,
    ).pruneOldBackups(0);

    expect(former.names, [_name]);
    expect(extra.names, isEmpty);
    expect(preferences.getHistory(), isEmpty);
  });

  test('each account is listed once for many records', () async {
    await seed(name: 'submersion_backup_a.db', month: 1);
    await seed(name: 'submersion_backup_b.db', month: 2);

    await service().pruneOldBackups(0);

    expect(former.listings, 1);
    expect(extra.listings, 1);
    expect(former.names, isEmpty);
    expect(extra.names, isEmpty);
  });

  // Review of #5681: the main copy now goes to a former extra account, so
  // an old backup's extra copy is in the main folder, which the prune has
  // listed already.
  test('the main folder is listed once for a copy in it', () async {
    Future<BackupRecord> add(BackupRecord record) async {
      await preferences.addRecord(record);
      return record;
    }

    await add(
      BackupRecord(
        id: 'a',
        filename: 'submersion_backup_a.db',
        timestamp: DateTime(2026, 1),
        sizeBytes: 10,
        location: BackupLocation.cloud,
        cloudFileId: await stored(current, 'submersion_backup_a.db'),
        cloudAccountId: 'new-row',
      ),
    );
    await add(
      BackupRecord(
        id: 'b',
        filename: 'submersion_backup_b.db',
        timestamp: DateTime(2026, 2),
        sizeBytes: 10,
        location: BackupLocation.cloud,
        cloudFileId: await stored(former, 'submersion_backup_b.db'),
        cloudAccountId: 'old-row',
        extraCloudCopies: [
          ExtraCloudCopy(
            accountId: 'new-row',
            fileId: await stored(current, 'submersion_backup_b.db'),
          ),
        ],
      ),
    );

    await service().pruneOldBackups(0);

    expect(current.listings, 1);
    expect(current.names, isEmpty);
    expect(former.names, isEmpty);
    expect(preferences.getHistory(), isEmpty);
  });

  test(
    'removing one backup by hand ignores pins, as the main folder does',
    () async {
      final record = await seed();
      await pin(former, 'other-device');

      await service().deleteBackup(record);

      expect(former.names, isNot(contains(_name)));
      expect(former.listings, 0);
    },
  );
}
