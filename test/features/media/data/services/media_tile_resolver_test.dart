import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/data/resolvers/media_store_resolver.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/data/services/media_tile_resolver.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media_store/data/kept_copies_lookup.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';

import '../../../../helpers/in_memory_media_object_store.dart';
import '../../../media_store/support/fake_local_file_resolver.dart';

/// Remote resolver whose answer the test scripts. Extends the real class so
/// the type the tile resolver consumes is the production one.
class _ScriptedRemote extends MediaStoreResolver {
  _ScriptedRemote({required super.store, required super.cache});
  MediaSourceData? answer;
  Object? throwWith;
  int calls = 0;

  @override
  Future<MediaSourceData?> tryResolveRemote(
    MediaItem item, {
    required bool thumbnail,
  }) async {
    calls++;
    lastThumbnail = thumbnail;
    if (throwWith != null) throw throwWith!;
    return answer;
  }

  /// The tier the last [tryResolveRemote] asked for.
  bool? lastThumbnail;

  MediaSourceData? probeAnswer;
  Object? probeThrowWith;
  int probes = 0;

  @override
  Future<MediaSourceData?> tryResolveProbed(
    MediaItem item, {
    required bool thumbnail,
  }) async {
    probes++;
    if (probeThrowWith != null) throw probeThrowWith!;
    return probeAnswer;
  }
}

/// The native resolver registered for connector rows.
class _ConnectorNative extends FakeLocalFileResolver {
  @override
  MediaSourceType get sourceType => MediaSourceType.serviceConnector;
}

/// The native resolver registered for photo library rows.
class _GalleryNative extends FakeLocalFileResolver {
  @override
  MediaSourceType get sourceType => MediaSourceType.platformGallery;
}

MediaItem _item({
  String? contentHash,
  DateTime? remoteUploadedAt,
  DateTime? remoteThumbUploadedAt,
  DateTime? remoteCompressedUploadedAt,
  MediaType mediaType = MediaType.photo,
}) => MediaItem(
  id: 'm1',
  mediaType: mediaType,
  sourceType: MediaSourceType.localFile,
  localPath: '/nowhere/reef.jpg',
  takenAt: DateTime(2026, 7, 1),
  createdAt: DateTime(2026, 7, 1),
  updatedAt: DateTime(2026, 7, 1),
  contentHash: contentHash,
  remoteUploadedAt: remoteUploadedAt,
  remoteThumbUploadedAt: remoteThumbUploadedAt,
  remoteCompressedUploadedAt: remoteCompressedUploadedAt,
);

void main() {
  late Directory root;
  late LocalCacheDatabase cacheDb;
  late _ScriptedRemote remote;
  late FakeLocalFileResolver native;
  late MediaTileResolver resolver;
  const target = Size(200, 200);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tile_resolver');
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    remote = _ScriptedRemote(
      store: InMemoryMediaObjectStore(),
      cache: MediaCacheStore(database: cacheDb, root: root),
    );
    native = FakeLocalFileResolver();
    resolver = MediaTileResolver(
      registry: MediaSourceResolverRegistry({
        MediaSourceType.localFile: native,
      }),
      remote: () async => remote,
    );
  });

  tearDown(() async {
    await cacheDb.close();
    await root.delete(recursive: true);
  });

  group('storeConfirmed', () {
    test('false without a content hash even when stamped', () {
      expect(
        storeConfirmed(
          _item(remoteUploadedAt: DateTime(2026)),
          thumbnail: false,
        ),
        isFalse,
      );
    });

    test('thumb stamp alone confirms a thumbnail request only', () {
      final item = _item(
        contentHash: 'abc',
        remoteThumbUploadedAt: DateTime(2026),
      );
      expect(storeConfirmed(item, thumbnail: true), isTrue);
      expect(storeConfirmed(item, thumbnail: false), isFalse);
    });

    test('compressed stamp confirms a full request', () {
      final item = _item(
        contentHash: 'abc',
        remoteCompressedUploadedAt: DateTime(2026),
      );
      expect(storeConfirmed(item, thumbnail: false), isTrue);
    });
  });

  group('thumb-only rows', () {
    MediaItem connectorRow({DateTime? remoteUploadedAt}) => MediaItem(
      id: 'c1',
      mediaType: MediaType.photo,
      sourceType: MediaSourceType.serviceConnector,
      connectorAccountId: 'immich1',
      remoteAssetId: 'asset1',
      takenAt: DateTime(2026, 7, 1),
      createdAt: DateTime(2026, 7, 1),
      updatedAt: DateTime(2026, 7, 1),
      contentHash: 'abc',
      remoteThumbUploadedAt: DateTime(2026),
      remoteUploadedAt: remoteUploadedAt,
    );

    test('a full-size request asks the store for the thumbnail', () {
      expect(storeAsksThumbnail(connectorRow(), thumbnail: false), isTrue);
      // A row with its original stored reads the original.
      expect(
        storeAsksThumbnail(
          connectorRow(remoteUploadedAt: DateTime(2026)),
          thumbnail: false,
        ),
        isFalse,
      );
      // Not for other sources: a thumb there is only the first upload.
      expect(
        storeAsksThumbnail(
          _item(contentHash: 'abc', remoteThumbUploadedAt: DateTime(2026)),
          thumbnail: false,
        ),
        isFalse,
      );
    });

    test('offline, a full-size request falls back to the stored '
        'thumbnail', () async {
      final connector = _ConnectorNative()
        ..data = const UnavailableData(kind: UnavailableKind.signInRequired);
      final tiles = MediaTileResolver(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.serviceConnector: connector,
        }),
        remote: () async => remote,
      );
      remote.answer = BytesData(bytes: Uint8List.fromList([7]));

      final r = await tiles.resolve(
        connectorRow(),
        thumbnail: false,
        thumbnailTarget: target,
      );

      expect(r.data, isA<BytesData>());
      expect(remote.lastThumbnail, isTrue);
      expect(r.storeFallbackUsed, isTrue);
      expect(r.nativeFailure, UnavailableKind.signInRequired);
    });
  });

  group('resolve', () {
    test('native success never consults the store', () async {
      native.data = BytesData(bytes: Uint8List.fromList([1, 2, 3]));
      final r = await resolver.resolve(
        _item(contentHash: 'abc', remoteUploadedAt: DateTime(2026)),
        thumbnail: false,
        thumbnailTarget: target,
      );
      expect(r.data, isA<BytesData>());
      expect(r.storeFallbackUsed, isFalse);
      expect(r.nativeFailure, isNull);
      expect(remote.calls, 0);
    });

    test('unconfirmed row keeps the native placeholder untouched', () async {
      native.data = const UnavailableData(
        kind: UnavailableKind.fromOtherDevice,
      );
      final r = await resolver.resolve(
        _item(),
        thumbnail: false,
        thumbnailTarget: target,
      );
      expect((r.data as UnavailableData).kind, UnavailableKind.fromOtherDevice);
      expect(r.storeFallbackUsed, isFalse);
      expect(r.nativeFailure, UnavailableKind.fromOtherDevice);
      expect(remote.calls, 0);
    });

    test(
      'confirmed row served by the store keeps the native failure',
      () async {
        native.data = const UnavailableData(kind: UnavailableKind.notFound);
        remote.answer = BytesData(bytes: Uint8List.fromList([9]));
        final r = await resolver.resolve(
          _item(contentHash: 'abc', remoteUploadedAt: DateTime(2026)),
          thumbnail: false,
          thumbnailTarget: target,
        );
        expect(r.data, isA<BytesData>());
        expect(r.storeFallbackUsed, isTrue);
        expect(r.nativeFailure, UnavailableKind.notFound);
      },
    );

    test("a document's poster thumbnail served as bytes is renderable, as "
        'one served from a file is', () async {
      for (final served in [
        BytesData(bytes: Uint8List.fromList([9]), isPoster: true),
        FileData(file: File('/nowhere/thumb.jpg'), isPoster: true),
      ]) {
        native.data = const UnavailableData(kind: UnavailableKind.notFound);
        remote.answer = served;
        final r = await resolver.resolve(
          _item(
            contentHash: 'abc',
            remoteThumbUploadedAt: DateTime(2026),
            mediaType: MediaType.document,
          ),
          thumbnail: true,
          thumbnailTarget: target,
        );
        expect(r.documentRenderable, isTrue, reason: '$served');
      }
    });

    test('no store on this device reports the fallback as attempted', () async {
      native.data = const UnavailableData(kind: UnavailableKind.notFound);
      final noStore = MediaTileResolver(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.localFile: native,
        }),
        remote: () async => null,
      );
      final r = await noStore.resolve(
        _item(contentHash: 'abc', remoteUploadedAt: DateTime(2026)),
        thumbnail: false,
        thumbnailTarget: target,
      );
      expect(r.data, isA<UnavailableData>());
      expect(r.storeFallbackUsed, isTrue);
    });

    test('store throw keeps the native placeholder', () async {
      native.data = const UnavailableData(kind: UnavailableKind.notFound);
      remote.throwWith = StateError('boom');
      final r = await resolver.resolve(
        _item(contentHash: 'abc', remoteUploadedAt: DateTime(2026)),
        thumbnail: false,
        thumbnailTarget: target,
      );
      expect(r.data, isA<UnavailableData>());
      expect(r.storeFallbackUsed, isTrue);
      expect(r.nativeFailure, UnavailableKind.notFound);
    });

    test(
      'video thumbnail with no thumb stamp reports a missing poster',
      () async {
        native.data = const UnavailableData(kind: UnavailableKind.notFound);
        remote.answer = null;
        final r = await resolver.resolve(
          _item(
            contentHash: 'abc',
            remoteUploadedAt: DateTime(2026),
            mediaType: MediaType.video,
          ),
          thumbnail: true,
          thumbnailTarget: target,
        );
        expect(r.videoPosterMissing, isTrue);
        expect(r.storeFallbackUsed, isTrue);
      },
    );

    test(
      'a thumbnail request asks the native resolver for a thumbnail',
      () async {
        native.data = const UnavailableData(kind: UnavailableKind.notFound);
        native.thumbnailData = BytesData(bytes: Uint8List.fromList([4]));
        final r = await resolver.resolve(
          _item(),
          thumbnail: true,
          thumbnailTarget: target,
        );
        expect(r.data, isA<BytesData>());
        expect(native.resolvedThumbnailTargets, [target]);
        expect(native.resolvedFullSize, isEmpty);
      },
    );
  });

  // A foreign row's stamps can arrive late, or be lost in a merge, while the
  // store this device is attached to holds its bytes all along (media sync
  // program spec 7.2). The tile asks the store directly.
  group('store gate probe', () {
    const elsewhere = UnavailableData(kind: UnavailableKind.fromOtherDevice);
    final served = BytesData(bytes: Uint8List.fromList([9, 9]));

    test('an unstamped foreign row is served by the probe', () async {
      native.data = elsewhere;
      remote.probeAnswer = served;

      final r = await resolver.resolve(
        _item(contentHash: 'abc'),
        thumbnail: true,
        thumbnailTarget: target,
      );

      expect(r.data, served);
      expect(r.storeFallbackUsed, isTrue);
      expect(r.nativeFailure, UnavailableKind.fromOtherDevice);
      expect(remote.calls, 0, reason: 'the confirmed path is not taken');
    });

    // In production the confirmed path's lookup builds the store runtime,
    // which drains the queue and may run a verify sweep; a probe from a grid
    // render must write nothing, so it has a side-effect-free lookup.
    test('the probe asks its own lookup, never the runtime', () async {
      native.data = elsewhere;
      remote.probeAnswer = served;
      var runtimeBuilt = false;
      final probing = MediaTileResolver(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.localFile: native,
        }),
        remote: () async {
          runtimeBuilt = true;
          return remote;
        },
        probeRemote: () async => remote,
      );

      final r = await probing.resolve(
        _item(contentHash: 'abc'),
        thumbnail: true,
        thumbnailTarget: target,
      );

      expect(r.data, served);
      expect(runtimeBuilt, isFalse);
    });

    // notFound is the linking device's own verdict that the bytes are gone.
    test('a row this device linked and lost is not probed', () async {
      native.data = const UnavailableData(kind: UnavailableKind.notFound);
      remote.probeAnswer = served;

      final r = await resolver.resolve(
        _item(contentHash: 'abc'),
        thumbnail: true,
        thumbnailTarget: target,
      );

      expect(r.data, isA<UnavailableData>());
      expect(remote.probes, 0);
    });

    test('a row with no content hash is not probed', () async {
      native.data = elsewhere;
      var lookups = 0;
      final counted = MediaTileResolver(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.localFile: native,
        }),
        remote: () async {
          lookups++;
          return remote;
        },
      );

      final r = await counted.resolve(
        _item(),
        thumbnail: true,
        thumbnailTarget: target,
      );

      expect(r.data, isA<UnavailableData>());
      expect(lookups, 0, reason: 'nothing to probe, so no runtime is built');
    });

    test('no store attached keeps the native placeholder', () async {
      native.data = elsewhere;
      final detached = MediaTileResolver(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.localFile: native,
        }),
        remote: () async => null,
      );

      final r = await detached.resolve(
        _item(contentHash: 'abc'),
        thumbnail: true,
        thumbnailTarget: target,
      );

      expect(r.data, elsewhere);
      expect(r.nativeFailure, UnavailableKind.fromOtherDevice);
      expect(
        r.storeFallbackUsed,
        isTrue,
        reason: 'the fallback was attempted, with no store to answer',
      );
    });

    test('a probe that throws keeps the native placeholder', () async {
      native.data = elsewhere;
      remote.probeThrowWith = StateError('offline');

      final r = await resolver.resolve(
        _item(contentHash: 'abc'),
        thumbnail: true,
        thumbnailTarget: target,
      );

      expect(r.data, elsewhere);
    });

    test('a stamped foreign row still takes the confirmed path', () async {
      native.data = elsewhere;
      remote.answer = served;

      await resolver.resolve(
        _item(contentHash: 'abc', remoteUploadedAt: DateTime(2026)),
        thumbnail: false,
        thumbnailTarget: target,
      );

      expect(remote.calls, 1);
      expect(remote.probes, 0);
    });
  });

  // Issue #5332: a resolver that keeps its own tile thumbnails (the photo
  // library's, on disk) is asked for them by a tile, while the upload paths
  // keep calling resolveThumbnail.
  // Issue #6062: a photo the app picked itself is drawn without a look at
  // its original, whose finding would be written down and synced.
  // Issue #5815: a photo library item of which the store keeps a thumbnail.
  group('a library item with only a thumbnail in the store', () {
    late _GalleryNative gallery;
    MediaItem item({MediaType type = MediaType.photo, DateTime? original}) =>
        _item(
          contentHash: 'abc',
          remoteThumbUploadedAt: DateTime(2026),
          remoteUploadedAt: original,
          mediaType: type,
        ).copyWith(sourceType: MediaSourceType.platformGallery);
    final thumb = BytesData(bytes: Uint8List.fromList([5]));

    MediaTileResolver over({KeptFind? kept}) => MediaTileResolver(
      registry: MediaSourceResolverRegistry({
        MediaSourceType.platformGallery: gallery,
      }),
      remote: () async => remote,
      kept: kept,
    );

    Future<TileResolution> ask(
      UnavailableData native, {
      bool thumbnail = false,
      MediaItem? row,
      KeptFind? kept,
    }) {
      gallery = _GalleryNative()..data = native;
      return over(
        kept: kept,
      ).resolve(row ?? item(), thumbnail: thumbnail, thumbnailTarget: target);
    }

    for (final kind in [
      UnavailableKind.fromOtherDevice,
      UnavailableKind.notFound,
      UnavailableKind.keptAsThumbnail,
      UnavailableKind.accessDenied,
    ]) {
      test('shows it full size when the library says ${kind.name}', () async {
        remote.answer = thumb;
        final r = await ask(UnavailableData(kind: kind));
        expect(r.data, thumb);
        expect(remote.lastThumbnail, isTrue);
        expect(r.libraryThumbnail, isTrue);
        expect(r.nativeFailure, kind);
      });
    }

    test('a slow original is still waited for', () async {
      remote.answer = thumb;
      final r = await ask(
        const UnavailableData(kind: UnavailableKind.stillFetching),
      );
      expect(r.data, isA<UnavailableData>());
      expect(r.libraryThumbnail, isFalse);
      expect(remote.calls, 0);
    });

    test('a limited selection keeps its way back to the photo', () async {
      remote.answer = thumb;
      final r = await ask(
        const UnavailableData(
          kind: UnavailableKind.accessDenied,
          limitedAccess: true,
        ),
      );
      expect((r.data as UnavailableData).limitedAccess, isTrue);
      expect(r.libraryThumbnail, isFalse);
    });

    test('a full copy the row does not record yet comes first', () async {
      remote
        ..answer = thumb
        ..probeAnswer = BytesData(bytes: Uint8List.fromList([9, 9]));
      final r = await ask(
        const UnavailableData(kind: UnavailableKind.fromOtherDevice),
      );
      expect(r.data, remote.probeAnswer);
      expect(r.libraryThumbnail, isFalse);
    });

    test('an offline copy shows in full', () async {
      final kept = BytesData(bytes: Uint8List.fromList([7]));
      final r = await ask(
        const UnavailableData(kind: UnavailableKind.notFound),
        kept: (item, {required thumbnail}) async => thumbnail ? null : kept,
      );
      expect(r.data, kept);
      expect(r.libraryThumbnail, isFalse);
    });

    test('a thumbnail that cannot be had keeps the reason', () async {
      final r = await ask(
        const UnavailableData(kind: UnavailableKind.fromOtherDevice),
      );
      expect((r.data as UnavailableData).kind, UnavailableKind.fromOtherDevice);
      expect(r.libraryThumbnail, isFalse);
    });

    test(
      'a tile of it says so too, and one with a full copy does not',
      () async {
        remote.answer = thumb;
        const native = UnavailableData(kind: UnavailableKind.fromOtherDevice);
        expect((await ask(native, thumbnail: true)).libraryThumbnail, isTrue);
        final full = item(original: DateTime(2026));
        expect(
          (await ask(native, thumbnail: true, row: full)).libraryThumbnail,
          isFalse,
        );
        expect((await ask(native, row: full)).libraryThumbnail, isFalse);
      },
    );
  });

  group('a thumbnail asked for without a look at the original', () {
    Future<MediaSourceData> ask(
      FakeLocalFileResolver native, {
      required bool checksOrigin,
    }) async =>
        (await MediaTileResolver(
              registry: MediaSourceResolverRegistry({
                MediaSourceType.localFile: native,
              }),
              remote: () async => remote,
            ).resolve(
              _item(),
              thumbnail: true,
              thumbnailTarget: target,
              checksOrigin: checksOrigin,
            ))
            .data;

    test('comes from a resolver that can leave it out', () async {
      final native = _UncheckedThumbnailResolver();
      expect(
        await ask(native, checksOrigin: false),
        same(native.uncheckedData),
      );
      expect(await ask(native, checksOrigin: true), same(native.tileData));
    });

    test('comes as any other from a resolver that never looks', () async {
      final native = _TileThumbnailResolver();
      expect(await ask(native, checksOrigin: false), same(native.tileData));
    });
  });

  group('a resolver with tile thumbnails', () {
    test('serves a thumbnail tile through resolveTileThumbnail', () async {
      final tiles = _TileThumbnailResolver();
      final withTiles = MediaTileResolver(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.localFile: tiles,
        }),
        remote: () async => remote,
      );

      final result = await withTiles.resolve(
        _item(),
        thumbnail: true,
        thumbnailTarget: target,
      );

      expect(result.data, same(tiles.tileData));
      expect(tiles.tileTargets, [target]);
      expect(tiles.thumbnailCalls, 0);
    });

    test('a full-size request still resolves the original', () async {
      final tiles = _TileThumbnailResolver();
      final withTiles = MediaTileResolver(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.localFile: tiles,
        }),
        remote: () async => remote,
      );

      await withTiles.resolve(
        _item(),
        thumbnail: false,
        thumbnailTarget: target,
      );

      expect(tiles.tileTargets, isEmpty);
      expect(tiles.originals, 1);
    });
  });

  group('kept offline copies (issue #5443)', () {
    late File keptFile;
    late int keptCalls;

    MediaTileResolver withKept({RemoteResolverLookup? remote}) {
      keptCalls = 0;
      return MediaTileResolver(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.localFile: native,
        }),
        remote: remote ?? () async => null,
        kept: (item, {required thumbnail}) async {
          keptCalls++;
          return FileData(file: keptFile, servedFrom: ServedFrom.storeCache);
        },
      );
    }

    setUp(() {
      keptFile = File(p.join(root.path, 'kept.mov'))..writeAsStringSync('kept');
    });

    test('a kept copy plays with no store attached', () async {
      native.data = const UnavailableData(
        kind: UnavailableKind.fromOtherDevice,
      );

      final r = await withKept().resolve(
        _item(
          contentHash: 'abc',
          remoteUploadedAt: DateTime(2026),
          mediaType: MediaType.video,
        ),
        thumbnail: false,
        thumbnailTarget: target,
      );

      expect((r.data as FileData).file.path, keptFile.path);
      expect(r.nativeFailure, UnavailableKind.fromOtherDevice);
    });

    test('a kept copy is used before the store is asked', () async {
      native.data = const UnavailableData(kind: UnavailableKind.notFound);

      final r = await withKept(remote: () async => remote).resolve(
        _item(contentHash: 'abc', remoteUploadedAt: DateTime(2026)),
        thumbnail: false,
        thumbnailTarget: target,
      );

      expect((r.data as FileData).file.path, keptFile.path);
      expect(remote.calls, 0);
    });

    test('a file here wins over a kept copy', () async {
      final local = File(p.join(root.path, 'local.jpg'))
        ..writeAsStringSync('l');
      native.data = FileData(file: local, servedFrom: ServedFrom.localDisk);

      final r = await withKept().resolve(
        _item(contentHash: 'abc', remoteUploadedAt: DateTime(2026)),
        thumbnail: false,
        thumbnailTarget: target,
      );

      expect((r.data as FileData).file.path, local.path);
      expect(keptCalls, 0);
    });
  });
}

class _UncheckedThumbnailResolver extends _TileThumbnailResolver
    implements UncheckedThumbnailResolver {
  final uncheckedData = BytesData(bytes: Uint8List.fromList(const [3]));

  @override
  Future<MediaSourceData> resolveThumbnailUnchecked(
    MediaItem item, {
    required Size target,
  }) async => uncheckedData;
}

class _TileThumbnailResolver extends FakeLocalFileResolver
    implements TileThumbnailResolver {
  _TileThumbnailResolver()
    : super(BytesData(bytes: Uint8List.fromList(const [1])));

  final tileData = BytesData(bytes: Uint8List.fromList(const [2]));
  final List<Size> tileTargets = [];
  int thumbnailCalls = 0;
  int originals = 0;

  @override
  Future<MediaSourceData> resolveTileThumbnail(
    MediaItem item, {
    required Size target,
  }) async {
    tileTargets.add(target);
    return tileData;
  }

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) {
    thumbnailCalls++;
    return super.resolveThumbnail(item, target: target);
  }

  @override
  Future<MediaSourceData> resolve(MediaItem item) {
    originals++;
    return super.resolve(item);
  }
}
