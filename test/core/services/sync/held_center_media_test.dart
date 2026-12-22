import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart'
    show DiveCentersCompanion;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/held_media_export.dart';
import 'package:submersion/core/services/sync/held_media_store.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/core/services/sync/held_media_releaser.dart';

import '../../../helpers/changeset_test_helpers.dart';
import '../../../helpers/test_database.dart';
import '../../../support/fake_cloud_storage_provider.dart';

/// A photo linked only to a dive center (issue #1744) stays away from a
/// device whose build predates the center link: its orphan sweep sees no
/// dive, site or gear and would delete the row, then sync the delete.
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() => tearDownTestDatabase());

  SyncService service(FakeCloudStorageProvider cloud) => SyncService(
    syncRepository: SyncRepository(),
    serializer: SyncDataSerializer(),
    cloudProvider: cloud,
  );

  Future<void> sync(FakeCloudStorageProvider cloud) async {
    final result = await service(cloud).performSync();
    expect(result.isSuccess, isTrue);
  }

  /// A device in the library on [schema], a build before the center link.
  Future<FakeCloudStorageProvider> withDeviceAt(int schema) async {
    final cloud = FakeCloudStorageProvider();
    await SiteRepository().createSite(const DiveSite(id: 'old', name: 'Old'));
    await seedPeerLog(cloud, 'old');
    await restampPeerWriterSchemaVersion(
      cloud,
      'old',
      writerSchemaVersion: schema,
    );
    return cloud;
  }

  Future<void> centerPhoto(String id, {String? siteId}) async {
    final db = DatabaseService.instance.database;
    await db
        .into(db.diveCenters)
        .insertOnConflictUpdate(
          DiveCentersCompanion.insert(
            id: 'c1',
            name: 'Reef Divers',
            createdAt: 1000,
            updatedAt: 1000,
          ),
        );
    await MediaRepository().createMedia(
      MediaItem(
        id: id,
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.localFile,
        filePath: p.join(Directory.systemTemp.path, 'shop', '$id.jpg'),
        localPath: p.join(Directory.systemTemp.path, 'shop', '$id.jpg'),
        diveCenterId: 'c1',
        siteId: siteId,
        takenAt: DateTime.utc(2026, 11, 1),
        createdAt: DateTime.utc(2026, 11, 1),
        updatedAt: DateTime.utc(2026, 11, 1),
      ),
    );
  }

  Future<bool> freshDeviceHas(FakeCloudStorageProvider cloud, String id) async {
    await tearDownTestDatabase();
    await setUpTestDatabase();
    await sync(cloud);
    return await MediaRepository().getMediaById(id) != null;
  }

  test('the hold for center photos starts at v417', () {
    expect(centerMediaSchemaVersion, 417);
    expect(heldMediaSchemaVersion, 401);
  });

  test(
    'a center-only photo stays out of the export while a v416 peer is present',
    () async {
      final cloud = await withDeviceAt(centerMediaSchemaVersion - 1);
      await centerPhoto('shop');

      await sync(cloud);

      expect(await HeldMediaStore().heldIds(), {'shop'});
      expect(await freshDeviceHas(cloud, 'shop'), isFalse);
    },
  );

  // One hold covers every kind, so it lifts once every peer is on the
  // newest rung, the trip photos' (issue #1746).
  test('it goes out once every peer is past every held kind', () async {
    final cloud = await withDeviceAt(centerMediaSchemaVersion - 1);
    await centerPhoto('shop');
    await sync(cloud);
    await restampPeerWriterSchemaVersion(
      cloud,
      'old',
      writerSchemaVersion: heldTripMediaSchemaVersion,
    );

    await sync(cloud);

    expect(await HeldMediaStore().heldIds(), isEmpty);
    expect(await freshDeviceHas(cloud, 'shop'), isTrue);
  });

  test('a center photo with a site is never held', () async {
    final cloud = await withDeviceAt(centerMediaSchemaVersion - 1);
    await SiteRepository().createSite(const DiveSite(id: 's1', name: 'Reef'));
    await centerPhoto('shop', siteId: 's1');

    await sync(cloud);

    expect(await HeldMediaStore().heldIds(), isEmpty);
    expect(await freshDeviceHas(cloud, 'shop'), isTrue);
  });

  // Issue #5272: a photo's records are link rows, so they are held with it
  // and stamped again when it is released; else a peer gets the photo with
  // no record, and its orphan sweep deletes it.
  test('a held photo\'s links are held with it', () {
    expect(
      isHeldMediaRow('mediaOwnerLinks', {'mediaId': 'shop'}, {'shop'}),
      isTrue,
    );
  });

  test('releasing a held photo stamps its links again', () async {
    await centerPhoto('shop');
    final db = DatabaseService.instance.database;
    await HeldMediaStore().hold({'shop'}, at: DateTime(2026));
    await db.customStatement('DELETE FROM sync_records');

    await HeldMediaReleaser(
      db: db,
      sync: SyncRepository(),
    ).release(holding: false);

    final pending = await (db.select(
      db.syncRecords,
    )..where((t) => t.entityType.equals('mediaOwnerLinks'))).get();
    expect(pending.map((r) => r.recordId), ['shop:diveCenter:c1']);
  });

  test('a center photo is known by its own state as held', () {
    expect(isHeldCandidateMediaRow({'id': 'a', 'diveCenterId': 'c1'}), isTrue);
    expect(
      isHeldCandidateMediaRow({
        'id': 'b',
        'diveCenterId': 'c1',
        'diveId': 'd1',
      }),
      isFalse,
    );
    expect(isHeldCandidateMediaRow({'id': 'c'}), isFalse);
  });

  /// A payload from [deviceId] carrying only its delete of media [id].
  SyncPayload deleteFrom(String deviceId, String id) {
    final at = DateTime.now().millisecondsSinceEpoch + 60000;
    const data = SyncData();
    return SyncPayload(
      version: syncFormatVersion,
      exportedAt: at,
      deviceId: deviceId,
      checksum: sha256
          .convert(utf8.encode(jsonEncode(data.toJson())))
          .toString(),
      data: data,
      deletions: {
        'media': [
          SyncDeletion(
            id: id,
            deletedAt: at,
            hlc: Hlc(at, 0, deviceId).toString(),
          ),
        ],
      },
    );
  }

  test(
    'a delete of a held center photo from a v416 device is ignored',
    () async {
      final cloud = await withDeviceAt(centerMediaSchemaVersion - 1);
      await centerPhoto('shop');
      await sync(cloud);

      await service(cloud).applyNearbyPayload(
        deleteFrom('tablet', 'shop'),
        lastSync: null,
        peerDeviceId: 'tablet',
        peerSchemaVersion: centerMediaSchemaVersion - 1,
      );

      expect(await MediaRepository().getMediaById('shop'), isNotNull);
    },
  );

  test('a delete from a v416 device of a photo on a site and a center is '
      'ignored', () async {
    final cloud = await withDeviceAt(centerMediaSchemaVersion - 1);
    await SiteRepository().createSite(const DiveSite(id: 's1', name: 'Reef'));
    // Not held (it has a site), but an older build's cascade would still
    // delete it, center link and all.
    await centerPhoto('shop', siteId: 's1');
    await sync(cloud);

    await service(cloud).applyNearbyPayload(
      deleteFrom('tablet', 'shop'),
      lastSync: null,
      peerDeviceId: 'tablet',
      peerSchemaVersion: centerMediaSchemaVersion - 1,
    );

    expect(await MediaRepository().getMediaById('shop'), isNotNull);
  });

  test('a delete of a center photo from a v417 device is applied', () async {
    final cloud = await withDeviceAt(centerMediaSchemaVersion - 1);
    await centerPhoto('shop');
    await sync(cloud);

    await service(cloud).applyNearbyPayload(
      deleteFrom('tablet', 'shop'),
      lastSync: null,
      peerDeviceId: 'tablet',
      peerSchemaVersion: centerMediaSchemaVersion,
    );

    expect(await MediaRepository().getMediaById('shop'), isNull);
  });

  test('isDeliberateHeldMediaDelete takes a minimum schema', () {
    final hlc = const Hlc(1000, 0, 'mid').toString();
    final schemas = {'mid': centerMediaSchemaVersion - 1};
    expect(isDeliberateHeldMediaDelete(hlc, schemas), isTrue);
    expect(
      isDeliberateHeldMediaDelete(
        hlc,
        schemas,
        minimumSchema: centerMediaSchemaVersion,
      ),
      isFalse,
    );
  });

  test('a center photo arriving before its center is repaired, not lost', () {
    expect(
      SyncService.parentRefs['media'],
      contains((field: 'diveCenterId', parent: 'diveCenters', nullable: true)),
    );
  });
}
