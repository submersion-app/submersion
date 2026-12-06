import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/data/repositories/sync_repository.dart';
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

import '../../../helpers/changeset_test_helpers.dart';
import '../../../helpers/test_database.dart';
import '../../../support/fake_cloud_storage_provider.dart';

/// Photos on a trip itself (issue #1746): a build before the trip rung reads
/// a trip row as unlinked and its orphan sweep would delete it, so trip rows
/// are held from such a device and its delete of one is not applied.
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

  Future<void> deviceAt(FakeCloudStorageProvider cloud, int schema) async {
    await SiteRepository().createSite(const DiveSite(id: 'old', name: 'Old'));
    await seedPeerLog(cloud, 'old');
    await restampPeerWriterSchemaVersion(
      cloud,
      'old',
      writerSchemaVersion: schema,
    );
  }

  Future<void> addMedia(
    String id, {
    String? tripId,
    String? siteId,
    bool retain = false,
  }) async {
    await DatabaseService.instance.database.customStatement(
      'INSERT OR IGNORE INTO trips (id, name, start_date, end_date, '
      "created_at, updated_at) VALUES ('t1', 'Bonaire', 0, 1, 0, 0)",
    );
    await MediaRepository().createMedia(
      MediaItem(
        id: id,
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.localFile,
        filePath: p.join(Directory.systemTemp.path, 'trip', '$id.jpg'),
        localPath: p.join(Directory.systemTemp.path, 'trip', '$id.jpg'),
        tripId: tripId,
        siteId: siteId,
        retainInLibrary: retain,
        takenAt: DateTime.utc(2026, 4, 12, 19),
        createdAt: DateTime.utc(2026, 4, 12),
        updatedAt: DateTime.utc(2026, 4, 12),
      ),
    );
  }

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

  Future<void> nearbyDelete(String id, int schema) =>
      service(FakeCloudStorageProvider()).applyNearbyPayload(
        deleteFrom('tablet', id),
        lastSync: null,
        peerDeviceId: 'tablet',
        peerSchemaVersion: schema,
      );

  group('the thresholds', () {
    test('the trip rung is 418, above the kept-media and center rungs', () {
      expect(heldTripMediaSchemaVersion, 418);
      expect(heldMediaSchemaVersion, lessThan(heldTripMediaSchemaVersion));
      expect(centerMediaSchemaVersion, lessThan(heldTripMediaSchemaVersion));
    });

    test('a trip row is held whatever else it is on, but a dive photo is '
        'not', () {
      // An older build sees a trip photo with a site or gear as theirs
      // alone: it shows the photo to profiles the trip is hidden from, and
      // its site or gear cascade deletes it.
      expect(isTripMediaRow({'tripId': 't1'}), isTrue);
      expect(isTripMediaRow({'tripId': 't1', 'siteId': 's1'}), isTrue);
      expect(isTripMediaRow({'tripId': 't1', 'equipmentId': 'g1'}), isTrue);
      expect(isTripMediaRow({'tripId': 't1', 'diveId': 'd1'}), isFalse);
      expect(isHeldCandidateMediaRow({'tripId': 't1', 'siteId': 's1'}), isTrue);
      expect(isHeldCandidateMediaRow({'retainInLibrary': false}), isFalse);
    });

    test('an export for an older device leaves out a trip photo with a '
        'site', () async {
      await SiteRepository().createSite(const DiveSite(id: 's1', name: 'Pier'));
      await addMedia('dinner', tripId: 't1');
      await addMedia('reef', tripId: 't1', siteId: 's1');
      await addMedia('plain', siteId: 's1');

      final held = await heldMediaIdsForExport(
        DatabaseService.instance.database,
        holding: true,
      );

      expect(held, {'dinner', 'reef'});
    });

    test('a delete of a trip row needs a writer on the trip rung', () {
      String hlc(String device) => Hlc(1, 0, device).toString();
      final schemas = {'a': 417, 'b': 418, 'c': 405};
      expect(
        isDeliberateHeldMediaDelete(
          hlc('a'),
          schemas,
          minimumSchema: heldTripMediaSchemaVersion,
        ),
        isFalse,
      );
      expect(
        isDeliberateHeldMediaDelete(
          hlc('b'),
          schemas,
          minimumSchema: heldTripMediaSchemaVersion,
        ),
        isTrue,
      );
      // A kept row with no trip keeps its own threshold.
      expect(isDeliberateHeldMediaDelete(hlc('c'), schemas), isTrue);
    });
  });

  test('the orphan sweep never takes a trip row', () async {
    await addMedia('dinner', tripId: 't1');
    final ids = await MediaRepository().getSweepableOrphanIds(
      olderThan: DateTime.now().add(const Duration(days: 1)),
    );
    expect(ids, isNot(contains('dinner')));
  });

  test('a trip row is held from a device below the trip rung', () async {
    final cloud = FakeCloudStorageProvider();
    await deviceAt(cloud, heldTripMediaSchemaVersion - 1);
    await addMedia('dinner', tripId: 't1');

    await sync(cloud);

    expect(await HeldMediaStore().heldIds(), {'dinner'});
  });

  test('a trip row goes out when every device is on the trip rung', () async {
    final cloud = FakeCloudStorageProvider();
    await deviceAt(cloud, heldTripMediaSchemaVersion);
    await addMedia('dinner', tripId: 't1');

    await sync(cloud);

    expect(await HeldMediaStore().heldIds(), isEmpty);
  });

  test('a delete of a trip row from a v417 device is not applied', () async {
    await addMedia('dinner', tripId: 't1');
    await SyncRepository().clearAllSyncRecords();

    await nearbyDelete('dinner', heldTripMediaSchemaVersion - 1);

    expect(await MediaRepository().getMediaById('dinner'), isNotNull);
  });

  test('a delete of a trip row from a v418 device is applied', () async {
    await addMedia('dinner', tripId: 't1');
    await SyncRepository().clearAllSyncRecords();

    await nearbyDelete('dinner', heldTripMediaSchemaVersion);

    expect(await MediaRepository().getMediaById('dinner'), isNull);
  });

  test('a delete of a trip photo with a site from an older device is not '
      'applied', () async {
    // An older build's site cascade dooms a row it reads as site-only.
    await SiteRepository().createSite(const DiveSite(id: 's1', name: 'Pier'));
    await addMedia('dinner', tripId: 't1', siteId: 's1');
    await SyncRepository().clearAllSyncRecords();

    await nearbyDelete('dinner', heldTripMediaSchemaVersion - 1);

    expect(await MediaRepository().getMediaById('dinner'), isNotNull);
  });

  test(
    "an older device's delete of a trip photo's tag is not applied",
    () async {
      final db = DatabaseService.instance.database;
      await SiteRepository().createSite(const DiveSite(id: 's1', name: 'Pier'));
      await addMedia('dinner', tripId: 't1', siteId: 's1');
      await db.customStatement(
        'INSERT INTO tags (id, name, created_at, updated_at) '
        "VALUES ('tag', 'Food', 0, 0)",
      );
      await db.customStatement(
        'INSERT INTO media_tags (id, media_id, tag_id, created_at) '
        "VALUES ('mt1', 'dinner', 'tag', 0)",
      );
      await SyncRepository().clearAllSyncRecords();

      final at = DateTime.now().millisecondsSinceEpoch + 60000;
      const data = SyncData();
      await service(FakeCloudStorageProvider()).applyNearbyPayload(
        SyncPayload(
          version: syncFormatVersion,
          exportedAt: at,
          deviceId: 'tablet',
          checksum: sha256
              .convert(utf8.encode(jsonEncode(data.toJson())))
              .toString(),
          data: data,
          deletions: {
            'mediaTags': [
              SyncDeletion(
                id: 'mt1',
                deletedAt: at,
                hlc: Hlc(at, 0, 'tablet').toString(),
              ),
            ],
          },
        ),
        lastSync: null,
        peerDeviceId: 'tablet',
        peerSchemaVersion: heldTripMediaSchemaVersion - 1,
      );

      final tags = await db
          .customSelect("SELECT 1 FROM media_tags WHERE id = 'mt1'")
          .get();
      expect(tags, hasLength(1));
    },
  );

  test('a kept row with no trip takes a delete from a v405 device', () async {
    await addMedia('clip', retain: true);
    await SyncRepository().clearAllSyncRecords();

    await nearbyDelete('clip', 405);

    expect(await MediaRepository().getMediaById('clip'), isNull);
  });
}
