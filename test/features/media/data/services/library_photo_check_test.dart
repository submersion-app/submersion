import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/data/repositories/local_asset_cache_repository.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/library_photo_check.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';

import '../../../../helpers/fake_photo_picker_service.dart';

/// The question asked before a cloud copy is deleted: is this exact photo in
/// the library here (issue #5815)?
void main() {
  late LocalCacheDatabase cacheDb;
  late LocalAssetCacheRepository cache;
  late FakePhotoPickerService library;
  final taken = DateTime(2026, 7, 1, 10, 30);

  /// The hash of each asset's file as it is now, and the ones asked for.
  late Map<String, String> hashes;
  late List<String> hashed;
  Object? hashError;

  setUp(() {
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    cache = LocalAssetCacheRepository(database: cacheDb);
    library = FakePhotoPickerService();
    hashes = {};
    hashed = [];
    hashError = null;
  });

  tearDown(() async {
    expect(library.originBytesReads, 0, reason: 'never load an original');
    expect(library.prompts, 0, reason: 'never ask for access');
    await cacheDb.close();
  });

  LibraryPhotoCheck lookup() => LibraryPhotoCheck(
    resolution: AssetResolutionService(
      cacheRepository: cache,
      photoPickerService: library,
      cloudIdentifiers: library,
    ),
    reader: library,
    identifiers: library,
    permission: library.currentPermission,
    fileName: library.fileName,
    contentHash: (assetId) async {
      hashed.add(assetId);
      if (hashError case final error?) throw error;
      return hashes[assetId];
    },
  );

  Future<LibraryPresence> check(
    MediaItem item, {
    PhotoLibraryKind kind = PhotoLibraryKind.apple,
    String? deviceId = 'me',
  }) => lookup().check(
    item,
    LibraryThumbnailRule(
      apple: true,
      android: true,
      library: kind,
      deviceId: deviceId,
    ),
  );

  void add(String id, {String? cloudId, String filename = 'IMG_0001.JPG'}) {
    hashes[id] = 'uploaded';
    library.add(
      FakeGalleryAsset(
        id: id,
        bytes: Uint8List.fromList([1]),
        takenAt: taken,
        cloudId: cloudId,
        filename: filename,
      ),
    );
  }

  MediaItem row({
    String origin = 'me',
    String? cloudId,
    String? asset,
    String? filename = 'IMG_0001.JPG',
    String? hash = 'uploaded',
  }) => MediaItem(
    id: 'm1',
    platformAssetId: asset ?? 'A-1',
    cloudAssetId: cloudId,
    originDeviceId: origin,
    originalFilename: filename,
    contentHash: hash,
    width: 4032,
    height: 3024,
    mediaType: MediaType.photo,
    sourceType: MediaSourceType.platformGallery,
    takenAt: DateTime.utc(2026, 7, 1, 10, 30),
    createdAt: DateTime.utc(2026, 7, 1),
    updatedAt: DateTime.utc(2026, 7, 1),
  );

  test('a photo linked here is present while its asset is', () async {
    add('A-1');
    expect(await check(row()), LibraryPresence.present);
    library.remove('A-1');
    expect(await check(row()), LibraryPresence.notFound);
  });

  test('a look-alike never stands in for a photo linked here', () async {
    add('A-2');
    expect(await check(row()), LibraryPresence.notFound);
  });

  test('a photo linked here under a new id is found by identifier', () async {
    add('A-2', cloudId: 'C-1');
    expect(await check(row(cloudId: 'C-1')), LibraryPresence.present);
  });

  test('another device\'s photo is found by its identifier', () async {
    add('B-1', cloudId: 'C-1');
    expect(
      await check(row(origin: 'iphone', cloudId: 'C-1')),
      LibraryPresence.present,
    );
  });

  test('a cached look-alike with another identifier is not it', () async {
    add('B-1', cloudId: 'C-9');
    await cache.cacheResolution(
      mediaId: 'm1',
      localAssetId: 'B-1',
      method: 'metadata',
    );
    expect(
      await check(row(origin: 'iphone', cloudId: 'C-1')),
      LibraryPresence.notFound,
    );
  });

  test('a cached look-alike gives way to the right photo', () async {
    add('B-1', cloudId: 'C-9');
    add('B-2', cloudId: 'C-1');
    await cache.cacheResolution(
      mediaId: 'm1',
      localAssetId: 'B-1',
      method: 'metadata',
    );
    expect(
      await check(row(origin: 'iphone', cloudId: 'C-1')),
      LibraryPresence.present,
    );
  });

  test('another device\'s photo without an identifier is not found', () async {
    add('A-1');
    expect(await check(row(origin: 'iphone')), LibraryPresence.notFound);
  });

  test('an Android phone never vouches for another phone\'s photo', () async {
    library.supportsCloudIdentifiers = false;
    add('A-1');
    const android = PhotoLibraryKind.android;
    expect(await check(row(), kind: android), LibraryPresence.present);
    expect(
      await check(row(origin: 'other phone'), kind: android),
      LibraryPresence.notFound,
    );
  });

  // Android hands an id out again when it rebuilds its media index.
  test('on Android an id now naming another file is not the photo', () async {
    library.supportsCloudIdentifiers = false;
    const android = PhotoLibraryKind.android;
    add('A-1', filename: 'Screenshot_1.png');
    expect(await check(row(), kind: android), LibraryPresence.notFound);
    expect(
      await check(row(filename: null), kind: android),
      LibraryPresence.notFound,
    );
  });

  // An Android gallery may save an edit over the photo, and only its bytes
  // tell: an edit can come before any date this app has on record, between
  // the upload reading the photo and its first copy arriving.
  group('a file that is not the one uploaded', () {
    const android = PhotoLibraryKind.android;
    setUp(() => add('A-1'));

    test('is reported on Android, however old the edit', () async {
      expect(await check(row(), kind: android), LibraryPresence.present);
      hashes['A-1'] = 'edited';
      library.modifiedAtById['A-1'] = taken;
      expect(await check(row(), kind: android), LibraryPresence.changed);
    });

    test('is told by its bytes, not by a later date', () async {
      library.modifiedAtById['A-1'] = taken.add(const Duration(days: 900));
      expect(await check(row(), kind: android), LibraryPresence.present);
    });

    test('is assumed when the upload left no hash', () async {
      expect(
        await check(row(hash: null), kind: android),
        LibraryPresence.changed,
      );
    });

    // Not "unknown", which is told as missing access to the library and is
    // not tried again.
    test('fails the look when it cannot be read', () async {
      hashes.clear();
      await expectLater(check(row(), kind: android), throwsStateError);
      hashError = StateError('no space left');
      await expectLater(check(row(), kind: android), throwsA(hashError));
    });

    // Reading it could download it from iCloud, for no gain.
    test('is never read on Apple, which keeps the unedited one', () async {
      hashes['A-1'] = 'edited';
      expect(await check(row()), LibraryPresence.present);
      expect(hashed, isEmpty);
    });
  });

  test('an Apple id is never handed out again, whatever the name', () async {
    add('A-1', filename: 'Renamed.HEIC');
    expect(await check(row()), LibraryPresence.present);
  });

  test('an unknown device vouches for nothing', () async {
    add('A-1');
    expect(await check(row(), deviceId: null), LibraryPresence.notFound);
  });

  test('without full access a miss proves nothing', () async {
    for (final permission in [
      PhotoPermissionStatus.limited,
      PhotoPermissionStatus.denied,
      PhotoPermissionStatus.restricted,
      PhotoPermissionStatus.notDetermined,
    ]) {
      library.permission = permission;
      expect(
        await check(row()),
        LibraryPresence.unknown,
        reason: '$permission',
      );
      expect(
        await check(row(origin: 'iphone', cloudId: 'C-1')),
        LibraryPresence.unknown,
        reason: '$permission',
      );
    }
  });

  test('a photo in the allowed selection is present', () async {
    library.permission = PhotoPermissionStatus.limited;
    add('A-1');
    expect(await check(row()), LibraryPresence.present);
  });

  test('a library that throws proves nothing', () async {
    add('B-1', cloudId: 'C-1');
    await cache.cacheResolution(
      mediaId: 'm1',
      localAssetId: 'B-1',
      method: 'metadata',
    );
    library.cloudIdError = StateError('channel');
    expect(
      await check(row(origin: 'iphone', cloudId: 'C-1')),
      LibraryPresence.unknown,
    );
  });

  test('a search that throws proves nothing', () async {
    library.queryError = StateError('channel');
    expect(
      await check(row(origin: 'iphone', cloudId: 'C-1')),
      LibraryPresence.unknown,
    );
  });
}
