import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/data/media_upload_pipeline.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/domain/media_upload_quality.dart';

import '../../helpers/in_memory_media_object_store.dart';
import '../../helpers/test_database.dart';

/// Serves every item's own bytes, and a poster for its thumbnail, which it
/// holds on to as the photo library's does.
class _Resolver implements MediaSourceResolver, HeldThumbnailsResolver {
  _Resolver(this.sourceType);

  @override
  final MediaSourceType sourceType;
  List<int> bytes = const [1, 2, 3];
  Uint8List poster = _png;
  Uint8List? _held;
  bool posterMissing = false;
  int fullReads = 0;

  @override
  bool canResolveOnThisDevice(MediaItem item) => true;

  @override
  Future<MediaSourceData> resolve(MediaItem item) async {
    fullReads++;
    return BytesData(bytes: Uint8List.fromList(bytes));
  }

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) async => posterMissing
      ? const UnavailableData(kind: UnavailableKind.notFound)
      : BytesData(bytes: _held ??= poster);

  @override
  void forgetThumbnails(MediaItem item) => _held = null;

  @override
  Future<VerifyResult> verify(MediaItem item) async => VerifyResult.available;
}

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpe'
  'qz8AAAAASUVORK5CYII=',
);

/// A photo library item that keeps only a thumbnail never sends anything
/// else, whatever queued it (issue #5815).
void main() {
  late MediaRepository media;
  late LocalCacheDatabase cacheDb;
  late Directory root;
  late InMemoryMediaObjectStore store;
  late MediaTransferQueueRepository queue;
  late _Resolver gallery;
  late _Resolver files;
  late MediaUploadPipeline pipeline;
  late LibraryThumbnailRule rule;
  late String me;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await setUpTestDatabase();
    media = MediaRepository();
    me = await SyncRepository().getDeviceId();
    rule = LibraryThumbnailRule(
      apple: true,
      deviceId: me,
      library: PhotoLibraryKind.apple,
    );
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    root = await Directory.systemTemp.createTemp('pipeline_rule_test');
    store = InMemoryMediaObjectStore();
    queue = MediaTransferQueueRepository(database: cacheDb);
    gallery = _Resolver(MediaSourceType.platformGallery);
    files = _Resolver(MediaSourceType.localFile);
    pipeline = MediaUploadPipeline(
      mediaRepository: media,
      queue: queue,
      store: store,
      registry: MediaSourceResolverRegistry({
        MediaSourceType.platformGallery: gallery,
        MediaSourceType.localFile: files,
      }),
      cache: MediaCacheStore(database: cacheDb, root: root),
      libraryRule: () async => rule,
    );
  });

  tearDown(() async {
    await cacheDb.close();
    await root.delete(recursive: true);
    await tearDownTestDatabase();
  });

  Future<String> add({
    MediaType type = MediaType.photo,
    MediaSourceType source = MediaSourceType.platformGallery,
  }) async => (await media.createMedia(
    MediaItem(
      id: '',
      mediaType: type,
      sourceType: source,
      platformAssetId: 'asset-1',
      filePath: p.join(root.path, 'reef.jpg'),
      originalFilename: type == MediaType.video ? 'reef.mp4' : 'reef.jpg',
      originDeviceId: me,
      takenAt: DateTime(2026),
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  )).id;

  Future<UploadOutcome> next() async =>
      pipeline.process((await queue.nextPending(DateTime.now()))!);

  Future<String> hashOf(String id) async =>
      (await media.getMediaById(id))!.contentHash!;

  for (final type in [MediaType.photo, MediaType.video]) {
    test('a ${type.name} sends only its thumbnail', () async {
      final id = await add(type: type);
      await queue.enqueueUpload(mediaId: id);

      expect(await next(), UploadOutcome.uploaded);

      expect(store.objects.keys, [StoreKeys.thumbKey(await hashOf(id))]);
      final row = (await media.getMediaById(id))!;
      expect(row.remoteThumbUploadedAt, isNotNull);
      expect(row.remoteUploadedAt, isNull);
      expect(row.remoteCompressedUploadedAt, isNull);
      expect((await queue.allForTesting()).single.state, 'done');
    });
  }

  test('a photo with its thumbnail copied is done without being read, even '
      'when a level is asked for', () async {
    final id = await add();
    await queue.enqueueUpload(mediaId: id);
    await next();
    final reads = gallery.fullReads;

    await queue.reenqueueForReupload(
      mediaId: id,
      overrideLevel: MediaUploadQuality.high.name,
    );
    expect(await next(), UploadOutcome.deduplicated);

    expect(gallery.fullReads, reads);
    expect(store.objects.keys, [StoreKeys.thumbKey(await hashOf(id))]);
  });

  test('an upload queued before the switch went on obeys it', () async {
    final on = rule;
    rule = LibraryThumbnailRule.off;
    final id = await add();
    await queue.enqueueUpload(mediaId: id);
    rule = on;

    await next();

    expect(store.objects.keys, [StoreKeys.thumbKey(await hashOf(id))]);
  });

  test('turned off again, the next upload sends the original', () async {
    final id = await add();
    await queue.enqueueUpload(mediaId: id);
    await next();

    rule = LibraryThumbnailRule.off;
    await queue.enqueueUpload(mediaId: id);
    expect(await next(), UploadOutcome.uploaded);

    final hash = await hashOf(id);
    expect(
      store.objects[StoreKeys.objectKey(hash, extension: 'jpg')],
      gallery.bytes,
    );
    expect((await media.getMediaById(id))!.remoteUploadedAt, isNotNull);
  });

  // The thumbnail it has on record is of the bytes before the edit.
  test('an edited photo sent in full brings its new thumbnail', () async {
    final id = await add();
    await queue.enqueueUpload(mediaId: id);
    await next();
    final before = await hashOf(id);

    rule = LibraryThumbnailRule.off;
    gallery
      ..bytes = const [9, 9]
      ..poster = Uint8List.fromList([..._png, 0]);
    await queue.enqueueUpload(mediaId: id);
    expect(await next(), UploadOutcome.uploaded);

    final after = await hashOf(id);
    expect(after, isNot(before));
    expect(
      store.objects[StoreKeys.objectKey(after, extension: 'jpg')],
      gallery.bytes,
    );
    expect(store.objects[StoreKeys.thumbKey(after)], gallery.poster);
  });

  // An Android gallery may save an edit over the photo. The full copy is then
  // the only one of what it was, and the record is all that names it.
  test('a full copy keeps its record when the photo has changed', () async {
    final on = rule;
    rule = LibraryThumbnailRule.off;
    final id = await add();
    await queue.enqueueUpload(mediaId: id);
    await next();
    final hash = await hashOf(id);
    store.objects.remove(StoreKeys.thumbKey(hash));
    await media.clearRemoteThumbUploaded(id);
    final copies = [...store.objects.keys];
    rule = on;

    gallery.bytes = const [9, 9];
    await queue.enqueueRepairUpload(mediaId: id);
    expect(await next(), UploadOutcome.deduplicated);

    final row = (await media.getMediaById(id))!;
    expect(row.contentHash, hash);
    expect(row.remoteUploadedAt, isNotNull);
    expect(store.objects.keys, copies);
    expect((await queue.allForTesting()).last.state, 'done');

    // Unchanged, it gets its thumbnail back.
    gallery.bytes = const [1, 2, 3];
    await queue.enqueueRepairUpload(mediaId: id);
    expect(await next(), UploadOutcome.uploaded);
    expect(store.objects.keys, contains(StoreKeys.thumbKey(hash)));
  });

  test('a linked file still uploads in full', () async {
    rule = LibraryThumbnailRule(
      apple: true,
      android: true,
      deviceId: me,
      library: PhotoLibraryKind.apple,
    );
    final id = await add(source: MediaSourceType.localFile);
    await queue.enqueueUpload(mediaId: id);

    await next();

    expect(
      store.objects.keys,
      contains(StoreKeys.objectKey(await hashOf(id), extension: 'jpg')),
    );
  });

  test('a thumbnail that could not be sent is tried again, not called '
      'done', () async {
    final id = await add();
    await queue.enqueueUpload(mediaId: id);
    store.failNextWith = const MediaStoreException(
      'offline',
      kind: MediaStoreErrorKind.transient,
    );

    expect(await next(), UploadOutcome.failed);

    final row = (await queue.allForTesting()).single;
    expect(row.state, 'pending');
    expect(row.errorMessage, contains('offline'));
    expect((await media.getMediaById(id))!.remoteThumbUploadedAt, isNull);
  });

  test('a photo no thumbnail can be made of says so', () async {
    gallery.posterMissing = true;
    final id = await add();
    await queue.enqueueUpload(mediaId: id);

    expect(await next(), UploadOutcome.failed);

    expect(store.objects, isEmpty);
    expect(
      (await queue.allForTesting()).single.errorMessage,
      contains('thumbnail'),
    );
  });
}
