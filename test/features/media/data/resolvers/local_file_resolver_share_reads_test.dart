import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/data/resolvers/local_file_resolver.dart';
import 'package:submersion/features/media/data/resolvers/media_fetch_gate.dart';
import 'package:submersion/features/media/data/services/local_bookmark_storage.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';
import 'package:submersion/features/media/data/services/local_thumbnail_cache.dart';
import 'package:submersion/features/media/data/services/video_thumbnail_service.dart';
import 'package:submersion/features/media/data/services/volume_status.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/data/native_image_resize.dart';

import '../../../../helpers/wait_until.dart';

/// A platform whose poster requests answer when the test says so, and which
/// counts every read of a whole file.
class _SharePlatform implements LocalMediaPlatform {
  /// Per video path, what its poster request waits on. Absent: answers at
  /// once.
  final Map<String, Future<void>> holds = {};
  int postersRunning = 0;
  int postersPeak = 0;
  int postersMade = 0;
  int wholeFileReads = 0;

  @override
  Future<Uint8List?> generateVideoThumbnail({
    String? path,
    Uint8List? bookmarkBlob,
    required int maxDimension,
  }) async {
    // No file, no poster.
    if (path == null || !File(path).existsSync()) return null;
    postersRunning++;
    if (postersRunning > postersPeak) postersPeak = postersRunning;
    try {
      await holds[path];
      postersMade++;
      return Uint8List.fromList([7, 7, postersMade]);
    } finally {
      postersRunning--;
    }
  }

  @override
  Future<BookmarkedBytes> readBookmarkBytes(Uint8List bookmarkBlob) async {
    wholeFileReads++;
    return BookmarkedBytes(Uint8List.fromList([1, 2, 3]));
  }

  @override
  Future<Uint8List> readUriBytes(String uri) async {
    wholeFileReads++;
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} should not be called');
}

class _BlobBookmarkStorage extends LocalBookmarkStorage {
  _BlobBookmarkStorage() : super(storage: null as dynamic);

  @override
  Future<Uint8List?> read(String ref) async =>
      Uint8List.fromList(ref.codeUnits);
}

class _ThrowingBookmarkStorage extends LocalBookmarkStorage {
  _ThrowingBookmarkStorage() : super(storage: null as dynamic);

  @override
  Future<Uint8List?> read(String ref) async =>
      throw StateError('keychain locked');
}

/// Posters whose check for a changed video waits on [hold].
class _HeldChangeCheck extends VideoThumbnailService {
  _HeldChangeCheck({
    required super.platform,
    required super.bookmarkStorage,
    required super.cacheDir,
  });

  final hold = Completer<void>();
  var checking = false;

  @override
  Future<bool> sourceChanged(MediaItem item, File poster) async {
    checking = true;
    await hold.future;
    return false;
  }
}

/// Every path lives on one mount root whose presence the test controls.
class _OneMount extends VolumeStatus {
  _OneMount({required super.directoryExists});

  @override
  String? volumeRootOf(String path, {String? platformOverride}) =>
      '/fake-share';
}

/// Issue #5587: thumbnails and posters made from files on a slow network
/// share share a bounded pool with time limits, are made once per item, and
/// a video tile never reads the whole video.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory videos;
  late Directory posterCache;
  late _SharePlatform platform;
  late VideoThumbnailService posters;
  late List<(String, VerifyResult)> verdicts;
  late Future<bool> Function() shareAnswers;

  const tile = Size(200, 200);

  LocalFileResolver build({
    MediaFetchGate? thumbnailGate,
    MediaFetchGate? originGate,
    LocalThumbnailCache? thumbnails,
    bool bookmarks = false,
    bool contentUris = false,
  }) {
    final built = LocalFileResolver(
      bookmarkStorage: _BlobBookmarkStorage(),
      platform: platform,
      videoThumbnails: posters,
      thumbnails: thumbnails,
      thumbnailGate: thumbnailGate,
      originGate: originGate,
      usesSecurityScopedBookmarks: () => bookmarks,
      readsContentUris: () => contentUris,
      volumeStatus: _OneMount(directoryExists: (_) => shareAnswers()),
      volumeProbeTtl: Duration.zero,
      onOriginChecked: (item, verdict) async =>
          verdicts.add((item.id, verdict)),
    );
    addTearDown(built.dispose);
    return built;
  }

  setUp(() async {
    videos = await Directory.systemTemp.createTemp('lfr_share_videos');
    posterCache = await Directory.systemTemp.createTemp('lfr_share_posters');
    platform = _SharePlatform();
    posters = VideoThumbnailService(
      platform: platform,
      bookmarkStorage: _BlobBookmarkStorage(),
      cacheDir: () async => posterCache,
    );
    verdicts = [];
    shareAnswers = () async => true;
  });

  tearDown(() async {
    await videos.delete(recursive: true);
    await posterCache.delete(recursive: true);
  });

  File writeVideo(String name) =>
      File(p.join(videos.path, name))..writeAsBytesSync([1, 2, 3]);

  MediaItem video(
    String id, {
    String? path,
    String? bookmarkRef,
    bool isOrphaned = false,
  }) => MediaItem(
    id: id,
    mediaType: MediaType.video,
    sourceType: MediaSourceType.localFile,
    localPath: path,
    bookmarkRef: bookmarkRef,
    isOrphaned: isOrphaned,
    takenAt: DateTime(2026),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Matcher stillFetching() => isA<UnavailableData>().having(
    (d) => d.kind,
    'kind',
    UnavailableKind.stillFetching,
  );

  group('video posters', () {
    test('no more than the shared cap are made at once', () async {
      final release = Completer<void>();
      final items = [
        for (var i = 0; i < 8; i++)
          video('v$i', path: writeVideo('clip$i.mp4').path),
      ];
      for (final item in items) {
        platform.holds[item.localPath!] = release.future;
      }
      final resolver = build();

      final all = Future.wait([
        for (final item in items) resolver.resolveThumbnail(item, target: tile),
      ]);
      await waitUntil(
        () async => platform.postersRunning == kLocalThumbnailConcurrency,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(platform.postersPeak, kLocalThumbnailConcurrency);

      release.complete();
      final made = await all;
      expect(made, everyElement(isA<BytesData>()));
      expect(platform.postersPeak, kLocalThumbnailConcurrency);
    });

    test('tiles showing one video share one request', () async {
      final release = Completer<void>();
      final path = writeVideo('clip.mp4').path;
      platform.holds[path] = release.future;
      final resolver = build();

      final first = resolver.resolveThumbnail(
        video('a', path: path),
        target: tile,
      );
      final second = resolver.resolveThumbnail(
        video('b', path: path),
        target: tile,
      );
      await waitUntil(() async => platform.postersRunning == 1);
      release.complete();

      expect(await first, isA<BytesData>());
      expect(await second, isA<BytesData>());
      expect(platform.postersMade, 1);
    });

    test(
      'a request that never finishes hands its slot to the next one',
      () async {
        final stuck = writeVideo('stuck.mp4').path;
        final next = writeVideo('next.mp4').path;
        platform.holds[stuck] = Completer<void>().future;
        final resolver = build(
          thumbnailGate: MediaFetchGate(
            maxConcurrent: 1,
            slotBudget: const Duration(milliseconds: 20),
            totalBudget: const Duration(seconds: 5),
            newestFirst: true,
          ),
        );

        unawaited(
          resolver.resolveThumbnail(video('s', path: stuck), target: tile),
        );
        await waitUntil(() async => platform.postersRunning == 1);

        expect(
          await resolver.resolveThumbnail(video('n', path: next), target: tile),
          isA<BytesData>(),
        );
      },
    );

    test('a tile kept waiting past the budget says it is still loading, and '
        'does not read the video instead', () async {
      final path = writeVideo('slow.mp4').path;
      platform.holds[path] = Completer<void>().future;
      final resolver = build(
        bookmarks: true,
        thumbnailGate: MediaFetchGate(
          maxConcurrent: 1,
          slotBudget: const Duration(milliseconds: 20),
          totalBudget: const Duration(milliseconds: 60),
          newestFirst: true,
        ),
      );

      final data = await resolver.resolveThumbnail(
        video('v', path: path, bookmarkRef: 'ref'),
        target: tile,
      );

      expect(data, stillFetching());
      expect(platform.wholeFileReads, 0);
    });
  });

  group('a video with no poster', () {
    test('linked by a bookmark is not read to draw its tile', () async {
      final resolver = build(bookmarks: true);

      final data = await resolver.resolveThumbnail(
        video('v', bookmarkRef: 'ref'),
        target: tile,
      );

      expect(platform.wholeFileReads, 0);
      expect(
        data,
        isA<FileData>()
            .having((d) => d.isPoster, 'isPoster', isFalse)
            // Nothing was read, so the tile learns nothing about the file.
            .having((d) => d.originUntouched, 'originUntouched', isTrue),
      );
    });

    test('linked by a content URI is not read to draw its tile', () async {
      final resolver = build(contentUris: true);

      final data = await resolver.resolveThumbnail(
        video('v', bookmarkRef: 'content://media/external/video/7'),
        target: tile,
      );

      expect(platform.wholeFileReads, 0);
      expect(
        data,
        isA<FileData>().having(
          (d) => d.originUntouched,
          'originUntouched',
          isTrue,
        ),
      );
    });

    test('whose file moved but whose bookmark remains is not read', () async {
      final resolver = build(bookmarks: true);
      final gone = p.join(videos.path, 'moved.mp4');

      final data = await resolver.resolveThumbnail(
        video('v', path: gone, bookmarkRef: 'ref', isOrphaned: true),
        target: tile,
      );

      expect(platform.wholeFileReads, 0);
      expect(data, isA<FileData>());
    });

    test(
      'whose file is there but will not open proves nothing either way',
      () async {
        final path = writeVideo('locked.mp4').path;
        await Process.run('chmod', ['000', path]);
        addTearDown(() => Process.run('chmod', ['644', path]));
        final noPosters = LocalFileResolver(
          bookmarkStorage: _BlobBookmarkStorage(),
          platform: platform,
          usesSecurityScopedBookmarks: () => false,
          readsContentUris: () => false,
        );
        addTearDown(noPosters.dispose);

        final data = await noPosters.resolveThumbnail(
          video('v', path: path, isOrphaned: true),
          target: tile,
        );

        expect(platform.wholeFileReads, 0);
        expect(
          data,
          isA<FileData>().having(
            (d) => d.originUntouched,
            'originUntouched',
            isTrue,
          ),
        );
      },
      // Mode bits do not stop Windows, or root, from opening the file.
      skip: Platform.isWindows || _runsAsRoot(),
    );

    test('whose file is there still proves it is there', () async {
      final path = writeVideo('here.mp4').path;
      // Built without a poster service, as on a phone.
      final noPosters = LocalFileResolver(
        bookmarkStorage: _BlobBookmarkStorage(),
        platform: platform,
        usesSecurityScopedBookmarks: () => true,
        readsContentUris: () => false,
      );
      addTearDown(noPosters.dispose);

      final data = await noPosters.resolveThumbnail(
        video('v', path: path, bookmarkRef: 'ref'),
        target: tile,
      );

      expect(platform.wholeFileReads, 0);
      expect(
        data,
        isA<FileData>()
            .having((d) => d.file.path, 'path', path)
            .having((d) => d.originUntouched, 'originUntouched', isFalse),
      );
    });
  });

  test('an orphaned video whose bookmark cannot be read still gets a '
      'tile, not an error', () async {
    final path = writeVideo('clip.mp4').path;
    // Its poster, made while the video was there.
    expect(
      await build().resolveThumbnail(video('v', path: path), target: tile),
      isA<BytesData>(),
    );
    File(path).deleteSync();
    final resolver = LocalFileResolver(
      bookmarkStorage: _ThrowingBookmarkStorage(),
      platform: platform,
      videoThumbnails: posters,
      usesSecurityScopedBookmarks: () => true,
      readsContentUris: () => false,
    );
    addTearDown(resolver.dispose);

    final data = await resolver.resolveThumbnail(
      video('v', path: path, bookmarkRef: 'ref', isOrphaned: true),
      target: tile,
    );

    expect(
      data,
      isA<FileData>().having(
        (d) => d.originUntouched,
        'originUntouched',
        isTrue,
      ),
    );
  });

  group('photo thumbnails', () {
    late LocalCacheDatabase db;
    late Directory root;
    late MediaCacheStore store;

    setUp(() async {
      db = LocalCacheDatabase(
        NativeDatabase.memory(setup: registerAppSqlFunctions),
      );
      root = await Directory.systemTemp.createTemp('lfr_share_thumbs');
      store = MediaCacheStore(database: db, root: root);
    });

    tearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });

    File writePng(String name) {
      final image = img.Image(width: 40, height: 30);
      img.fill(image, color: img.ColorRgb8(20, 80, 140));
      return File(p.join(videos.path, name))
        ..writeAsBytesSync(img.encodePng(image));
    }

    MediaItem photo(String id, File file) => MediaItem(
      id: id,
      mediaType: MediaType.photo,
      sourceType: MediaSourceType.localFile,
      originalFilename: p.basename(file.path),
      localPath: file.path,
      takenAt: DateTime(2026),
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    test('one whose making never finishes does not hold its place, and its '
        'tile is told it is still loading', () async {
      final stuck = writePng('stuck.png');
      final next = writePng('next.png');
      final thumbnails = LocalThumbnailCache(
        store: () async => store,
        write: (request) async {
          if (request.sourcePath == stuck.path) {
            await Completer<void>().future;
          }
          return resizeToJpegFileNative(request);
        },
      );
      final resolver = build(
        thumbnails: thumbnails,
        thumbnailGate: MediaFetchGate(
          maxConcurrent: 1,
          slotBudget: const Duration(milliseconds: 20),
          // Long enough for the other thumbnail on a loaded machine.
          totalBudget: const Duration(seconds: 3),
          newestFirst: true,
        ),
      );

      final first = resolver.resolveThumbnail(photo('a', stuck), target: tile);
      final second = await resolver.resolveThumbnail(
        photo('b', next),
        target: tile,
      );

      expect(
        second,
        isA<FileData>().having(
          (d) => d.servedTier,
          'servedTier',
          ServedTier.thumbnail,
        ),
      );
      expect(await first, stillFetching());
    });

    test('read no original while they wait, so a queue of them holds no '
        'file in memory', () async {
      final release = Completer<void>();
      final path = writeVideo('clip.mp4').path;
      platform.holds[path] = release.future;
      final resolver = build(
        bookmarks: true,
        thumbnails: LocalThumbnailCache(store: () async => store),
        thumbnailGate: MediaFetchGate(maxConcurrent: 1, newestFirst: true),
      );
      final linked = MediaItem(
        id: 'p',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.localFile,
        bookmarkRef: 'ref',
        takenAt: DateTime(2026),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      final poster = resolver.resolveThumbnail(
        video('v', path: path),
        target: tile,
      );
      await waitUntil(() async => platform.postersRunning == 1);
      final thumb = resolver.resolveThumbnail(linked, target: tile);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(platform.wholeFileReads, 0);

      release.complete();
      await poster;
      // Its turn came: the original was read, once.
      expect(await thumb, isA<BytesData>());
      expect(platform.wholeFileReads, 1);
    });

    test('rows on one cleared Android picker copy each search the library '
        'for themselves (issue #5400)', () async {
      final relinked = <String>[];
      final resolver = LocalFileResolver(
        bookmarkStorage: _BlobBookmarkStorage(),
        platform: platform,
        thumbnails: LocalThumbnailCache(store: () async => store),
        readsContentUris: () => true,
        localDeviceId: () async => 'me',
        relinkPickerCopy: (item) async {
          relinked.add(item.id);
          return null;
        },
      );
      addTearDown(resolver.dispose);
      final copy = p.join(videos.path, 'cache', 'file_picker', 'IMG_1.jpg');
      MediaItem row(String id) => MediaItem(
        id: id,
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.localFile,
        localPath: copy,
        originDeviceId: 'me',
        takenAt: DateTime(2026),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      await Future.wait([
        resolver.resolveThumbnail(row('a'), target: tile),
        resolver.resolveThumbnail(row('b'), target: tile),
      ]);

      expect(relinked, unorderedEquals(['a', 'b']));
    });

    test('wait behind posters for the same slots', () async {
      final release = Completer<void>();
      final path = writeVideo('clip.mp4').path;
      platform.holds[path] = release.future;
      var writes = 0;
      final thumbnails = LocalThumbnailCache(
        store: () async => store,
        write: (request) {
          writes++;
          return resizeToJpegFileNative(request);
        },
      );
      final resolver = build(
        thumbnails: thumbnails,
        thumbnailGate: MediaFetchGate(maxConcurrent: 1, newestFirst: true),
      );

      final poster = resolver.resolveThumbnail(
        video('v', path: path),
        target: tile,
      );
      await waitUntil(() async => platform.postersRunning == 1);
      final thumb = resolver.resolveThumbnail(
        photo('p', writePng('reef.png')),
        target: tile,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(writes, 0, reason: 'the photo waits for the poster slot');

      release.complete();
      expect(await poster, isA<BytesData>());
      expect(await thumb, isA<FileData>());
      expect(writes, 1);
    });
  });

  test('the look at the videos behind cached posters is bounded, so a slow '
      'share cannot take every file thread', () async {
    final items = [
      for (var i = 0; i < 6; i++)
        video('v$i', path: writeVideo('clip$i.mp4').path),
    ];
    // Make every poster first, with the share answering.
    final warm = build();
    for (final item in items) {
      expect(await warm.resolveThumbnail(item, target: tile), isA<BytesData>());
    }

    final share = Completer<bool>();
    shareAnswers = () => share.future;
    final originGate = MediaFetchGate(maxConcurrent: 2);
    final resolver = build(originGate: originGate);
    for (final item in items) {
      expect(
        await resolver.resolveThumbnail(item, target: tile),
        isA<FileData>().having((d) => d.isPoster, 'isPoster', isTrue),
      );
    }

    await waitUntil(
      () async => originGate.runningCount == 2 && originGate.waitingCount == 4,
    );
    share.complete(true);
    // Only a served cached poster looks at its video; making one does not.
    await waitUntil(() async => verdicts.length == items.length);
    expect(verdicts.map((v) => v.$2), everyElement(VerifyResult.available));
  });

  test('the check for a changed video counts against the same cap as the '
      'look at it, since it stats the video on the share too', () async {
    final item = video('v', path: writeVideo('clip.mp4').path);
    expect(
      await build().resolveThumbnail(item, target: tile),
      isA<BytesData>(),
    );

    final held = _HeldChangeCheck(
      platform: platform,
      bookmarkStorage: _BlobBookmarkStorage(),
      cacheDir: () async => posterCache,
    );
    final originGate = MediaFetchGate(maxConcurrent: 1);
    final resolver = LocalFileResolver(
      bookmarkStorage: _BlobBookmarkStorage(),
      platform: platform,
      videoThumbnails: held,
      originGate: originGate,
      usesSecurityScopedBookmarks: () => false,
      readsContentUris: () => false,
      onOriginChecked: (item, verdict) async =>
          verdicts.add((item.id, verdict)),
    );
    addTearDown(resolver.dispose);

    expect(
      await resolver.resolveThumbnail(item, target: tile),
      isA<FileData>().having((d) => d.isPoster, 'isPoster', isTrue),
    );
    await waitUntil(() async => held.checking);
    expect(originGate.runningCount, 1);

    held.hold.complete();
    await waitUntil(() async => verdicts.isNotEmpty);
    await waitUntil(() async => originGate.runningCount == 0);
  });

  test('a mount that stops answering leaves a poster tile still loading, '
      'not waiting for good', () async {
    final path = writeVideo('clip.mp4').path;
    shareAnswers = () => Completer<bool>().future;
    final resolver = build(
      thumbnailGate: MediaFetchGate(
        maxConcurrent: 1,
        slotBudget: const Duration(milliseconds: 20),
        totalBudget: const Duration(milliseconds: 60),
        newestFirst: true,
      ),
    );

    expect(
      await resolver.resolveThumbnail(video('v', path: path), target: tile),
      stillFetching(),
    );
  });

  test('an orphaned video whose comparison with its poster stops answering '
      'keeps the poster, not waiting for good', () async {
    final path = writeVideo('clip.mp4').path;
    expect(
      await build().resolveThumbnail(video('v', path: path), target: tile),
      isA<BytesData>(),
    );
    final held = _HeldChangeCheck(
      platform: platform,
      bookmarkStorage: _BlobBookmarkStorage(),
      cacheDir: () async => posterCache,
    );
    final resolver = LocalFileResolver(
      bookmarkStorage: _BlobBookmarkStorage(),
      platform: platform,
      videoThumbnails: held,
      originGate: MediaFetchGate(
        maxConcurrent: 1,
        slotBudget: const Duration(milliseconds: 20),
        totalBudget: const Duration(milliseconds: 60),
      ),
      usesSecurityScopedBookmarks: () => false,
      readsContentUris: () => false,
    );
    addTearDown(resolver.dispose);

    expect(
      await resolver.resolveThumbnail(
        video('v', path: path, isOrphaned: true),
        target: tile,
      ),
      isA<FileData>()
          .having((d) => d.isPoster, 'isPoster', isTrue)
          .having((d) => d.originUntouched, 'originUntouched', isTrue),
    );
    expect(held.checking, isTrue);
  });
}

bool _runsAsRoot() {
  if (Platform.isWindows) return false;
  final id = Process.runSync('id', ['-u']);
  return id.stdout.toString().trim() == '0';
}
