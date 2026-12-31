// Issue #5304: lowering "Keep last N backups" pruned nothing on this device
// until the next backup ran. The settings page previews this device's prune
// and applies exactly what the diver confirmed.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/features/backup/data/repositories/backup_preferences.dart';
import 'package:submersion/features/backup/data/services/backup_attribution.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/domain/entities/backup_type.dart';

import '../../../../helpers/fake_cloud_storage_provider.dart';
import '../../../../helpers/unused_backup_database_adapter.dart';

class _Device extends SyncRepository {
  @override
  Future<String> getDeviceId() async => 'dev-A';

  @override
  Future<String?> getSyncAccountId() async => 'acct';
}

void main() {
  late BackupPreferences preferences;
  late Directory dir;
  late FakeCloudStorageProvider cloud;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = BackupPreferences(await SharedPreferences.getInstance());
    dir = await Directory.systemTemp.createTemp('own_retention_');
    addTearDown(() => dir.delete(recursive: true));
    cloud = FakeCloudStorageProvider();
  });

  BackupService service() => BackupService(
    dbAdapter: UnusedBackupDatabaseAdapter(),
    preferences: preferences,
    cloudProvider: cloud,
    syncRepository: _Device(),
    copyAccountId: 'acct',
  );

  /// Seeds a backup [daysAgo] old with a local file, and a cloud copy when
  /// [inCloud].
  Future<BackupRecord> seed(
    int daysAgo, {
    bool inCloud = false,
    bool pinned = false,
    BackupType type = BackupType.manual,
  }) async {
    final name = 'submersion_backup_d$daysAgo.db';
    final local = p.join(dir.path, name);
    await File(local).writeAsString('backup $daysAgo');
    if (inCloud) cloud.seedFile(name, Uint8List.fromList([1, 2, 3]));
    final record = BackupRecord(
      id: 'r$daysAgo',
      filename: name,
      timestamp: DateTime.now().subtract(Duration(days: daysAgo)),
      sizeBytes: 3,
      location: inCloud ? BackupLocation.both : BackupLocation.local,
      diveCount: 1,
      siteCount: 1,
      cloudFileId: inCloud ? name : null,
      cloudAccountId: inCloud ? 'acct' : null,
      localPath: local,
      isAutomatic: true,
      pinned: pinned,
      type: type,
    );
    await preferences.addRecord(record);
    return record;
  }

  List<String> ids() => [for (final r in service().getBackupHistory()) r.id];

  group('previewOwnRetention', () {
    test('lists the regular unpinned backups past the newest N, newest '
        'first', () async {
      for (var d = 1; d <= 5; d++) {
        await seed(d);
      }

      final preview = service().previewOwnRetention(2);

      expect(preview.map((r) => r.id), ['r3', 'r4', 'r5']);
      expect(ids(), hasLength(5), reason: 'a preview deletes nothing');
    });

    test('skips pinned and pre-migration backups, which never count', () async {
      await seed(1);
      await seed(2, pinned: true);
      await seed(3, type: BackupType.preMigration);
      await seed(4);
      await seed(5);

      expect(service().previewOwnRetention(2).map((r) => r.id), ['r5']);
    });

    test('is empty when the history is within the number', () async {
      await seed(1);
      await seed(2);

      expect(service().previewOwnRetention(2), isEmpty);
      expect(service().previewOwnRetention(5), isEmpty);
    });
  });

  group('applyOwnRetention', () {
    test('removes the confirmed backups, their files and their cloud '
        'copies', () async {
      await seed(1, inCloud: true);
      await seed(2, inCloud: true);
      final old = await seed(3, inCloud: true);
      final older = await seed(4);
      final s = service();

      final removed = await s.applyOwnRetention(s.previewOwnRetention(2), 2);

      expect(removed, 2);
      expect(ids(), ['r1', 'r2']);
      expect(File(old.localPath!).existsSync(), isFalse);
      expect(File(older.localPath!).existsSync(), isFalse);
      expect(cloud.fileCount, 2, reason: 'the pruned cloud copy went too');
    });

    test('removes nothing that was not confirmed', () async {
      for (var d = 1; d <= 4; d++) {
        await seed(d);
      }
      final s = service();
      final planned = s.previewOwnRetention(2).take(1).toList();

      final removed = await s.applyOwnRetention(planned, 2);

      expect(removed, 1);
      expect(ids(), ['r1', 'r2', 'r4']);
    });

    test('keeps a confirmed backup that is back within the number', () async {
      for (var d = 2; d <= 4; d++) {
        await seed(d);
      }
      final s = service();
      final planned = s.previewOwnRetention(2); // r4
      // Pinned between the dialog and the confirm.
      final r4 = s.getBackupHistory().singleWhere((r) => r.id == 'r4');
      await preferences.changeRecord(r4.id, (r) => r.copyWith(pinned: true));

      final removed = await s.applyOwnRetention(planned, 2);

      expect(removed, 0);
      expect(ids(), ['r2', 'r3', 'r4']);
    });

    test('runs no cross-device prune, even with the switch on', () async {
      await seed(1, inCloud: true);
      await seed(2, inCloud: true);
      // Another device's backup in the shared folder, past any N.
      cloud.seedFile(
        'submersion_backup_2020-01-01_000000__d${deviceTag('dev-B')}.db',
        Uint8List.fromList([1]),
        modified: DateTime(2020),
      );
      final s = service();
      await preferences.setCrossDeviceRetentionAccount(
        await s.crossDeviceRetentionAccountKey(),
      );
      await preferences.setCloudBackupEnabled(true);

      await s.applyOwnRetention(s.previewOwnRetention(1), 1);

      expect(ids(), ['r1']);
      expect(
        cloud.fileCount,
        2,
        reason: 'only this device\'s own pruned copy left the folder',
      );
    });

    test('an empty list does nothing', () async {
      await seed(1);
      expect(await service().applyOwnRetention(const [], 0), 0);
      expect(ids(), ['r1']);
    });

    test("waits for a backup's prune in flight, and a backup's prune waits "
        'for it (PR #5305 review)', () async {
      final gated = _GatedCloud();
      cloud = gated;
      for (var d = 1; d <= 4; d++) {
        await seed(d, inCloud: true);
      }
      gated.hold();
      final first = service();
      // Removes r3 and r4, then waits on the cloud listing.
      final lowering = first.applyOwnRetention(first.previewOwnRetention(2), 2);
      await pumpEventQueue();
      // A backup ending now prunes to 1 through another service instance.
      final backup = service().pruneOldBackups(1);
      await pumpEventQueue();

      final r2 = File(p.join(dir.path, 'submersion_backup_d2.db'));
      expect(
        r2.existsSync(),
        isTrue,
        reason: "the backup's prune has not started while the other runs",
      );

      gated.release();
      await Future.wait([lowering, backup]);
      expect(ids(), ['r1']);
      expect(r2.existsSync(), isFalse);
    });

    test("a cross-device apply and a backup's prune run one at a time "
        '(PR #5305 review)', () async {
      final gated = _GatedCloud();
      cloud = gated;
      for (var d = 1; d <= 3; d++) {
        await seed(d);
      }
      // Another device's backups in the shared folder, one past the number.
      for (final day in [1, 2]) {
        cloud.seedFile(
          'submersion_backup_2020-01-0${day}_000000__d${deviceTag('dev-B')}.db',
          Uint8List.fromList([1]),
          modified: DateTime(2020, 1, day),
        );
      }
      final s = service();
      final plan = await s.previewCrossDeviceRetention(1);
      expect(plan!.toDelete, hasLength(1));

      gated.hold();
      // Waits on the cloud listing before it touches the history.
      final apply = s.applyCrossDeviceRetention(plan);
      await pumpEventQueue();
      // A backup ending now prunes to 1 through another service instance.
      final backup = service().pruneOldBackups(1);
      await pumpEventQueue();

      final r2 = File(p.join(dir.path, 'submersion_backup_d2.db'));
      expect(
        r2.existsSync(),
        isTrue,
        reason: "the backup's prune has not started while the apply runs",
      );

      gated.release();
      expect(await apply, 1);
      await backup;
      expect(ids(), ['r1']);
      expect(r2.existsSync(), isFalse);
    });
  });
}

/// A cloud whose listing waits, once [hold] is called, until [release].
class _GatedCloud extends FakeCloudStorageProvider {
  Completer<void>? _gate;

  void hold() => _gate = Completer<void>();

  void release() => _gate!.complete();

  @override
  Future<List<CloudFileInfo>> listFiles({
    String? folderId,
    String? namePattern,
  }) async {
    await _gate?.future;
    return super.listFiles(folderId: folderId, namePattern: namePattern);
  }
}
