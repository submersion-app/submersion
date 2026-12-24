import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/media/data/resolvers/local_file_resolver.dart';
import 'package:submersion/features/media/data/services/local_bookmark_storage.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';
import 'package:submersion/features/media/data/services/video_thumbnail_service.dart';
import 'package:submersion/features/media/data/services/volume_status.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';

import '../../../../helpers/wait_until.dart';

class _PosterPlatform implements LocalMediaPlatform {
  int generated = 0;

  @override
  Future<Uint8List?> generateVideoThumbnail({
    String? path,
    Uint8List? bookmarkBlob,
    required int maxDimension,
  }) async {
    generated++;
    return Uint8List.fromList([7, 7, generated]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} should not be called');
}

class _NoBookmarks extends LocalBookmarkStorage {
  _NoBookmarks() : super(storage: null as dynamic);

  @override
  Future<Uint8List?> read(String ref) async => null;
}

/// Every path lives on one mount root whose presence the test controls, so
/// the network share case runs on any host.
class _OneMount extends VolumeStatus {
  _OneMount({required super.directoryExists});

  @override
  String? volumeRootOf(String path, {String? platformOverride}) =>
      '/fake-share';
}

/// Issue #5546: a video's poster, once made, is served without the video
/// (no stat, no bookmark, no mount), and a volume that is offline is not
/// asked to make one.
void main() {
  late Directory videos;
  late Directory cache;
  late _PosterPlatform platform;
  late VideoThumbnailService posters;
  late List<(String, VerifyResult)> verdicts;
  late List<String> dropped;
  late Future<bool> Function() shareAnswers;

  const tile = Size(200, 200);

  LocalFileResolver build() {
    final built = LocalFileResolver(
      bookmarkStorage: _NoBookmarks(),
      platform: platform,
      videoThumbnails: posters,
      usesSecurityScopedBookmarks: () => false,
      readsContentUris: () => false,
      volumeStatus: _OneMount(directoryExists: (_) => shareAnswers()),
      // Every request asks the share again, so a test can take it away.
      volumeProbeTtl: Duration.zero,
      onOriginChecked: (item, verdict) async =>
          verdicts.add((item.id, verdict)),
      onThumbnailDropped: (item) async => dropped.add(item.id),
    );
    addTearDown(built.dispose);
    return built;
  }

  setUp(() async {
    videos = await Directory.systemTemp.createTemp('lfr_poster_videos');
    cache = await Directory.systemTemp.createTemp('lfr_poster_cache');
    platform = _PosterPlatform();
    posters = VideoThumbnailService(
      platform: platform,
      bookmarkStorage: _NoBookmarks(),
      cacheDir: () async => cache,
    );
    verdicts = [];
    dropped = [];
    shareAnswers = () async => true;
  });

  tearDown(() async {
    await videos.delete(recursive: true);
    await cache.delete(recursive: true);
  });

  File writeVideo([String name = 'dive.mp4']) =>
      File(p.join(videos.path, name))..writeAsBytesSync([1, 2, 3]);

  MediaItem video(File file, {bool isOrphaned = false}) => MediaItem(
    id: 'v1',
    mediaType: MediaType.video,
    sourceType: MediaSourceType.localFile,
    localPath: file.path,
    isOrphaned: isOrphaned,
    takenAt: DateTime(2026),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  test('the first request makes the poster on a reachable volume', () async {
    final data = await build().resolveThumbnail(
      video(writeVideo()),
      target: tile,
    );

    expect(data, isA<BytesData>());
    expect(data.servedTier, ServedTier.thumbnail);
    expect(platform.generated, 1);
  });

  test('a made poster is served from the cache while the share is offline, '
      'without making another', () async {
    final file = writeVideo();
    final resolver = build();
    await resolver.resolveThumbnail(video(file), target: tile);

    shareAnswers = () async => false;
    final data = await resolver.resolveThumbnail(video(file), target: tile);

    expect(data, isA<FileData>());
    final poster = data as FileData;
    expect(poster.isPoster, isTrue);
    // The video itself was not consulted, so the tile must not take the
    // poster as proof that the file is still there.
    expect(poster.originUntouched, isTrue);
    expect(poster.servedTier, ServedTier.thumbnail);
    expect(await poster.file.readAsBytes(), [7, 7, 1]);
    expect(platform.generated, 1);
  });

  test(
    'a cached poster does not wait on a share that is mounted but slow',
    () async {
      final file = writeVideo();
      final item = video(file);
      await posters.generate(item, maxDimension: 200);
      // A hung mount: the probe never answers. Before #5546 the tile waited on
      // a stat of the video before it looked in the cache.
      shareAnswers = () => Completer<bool>().future;

      final data = await build()
          .resolveThumbnail(item, target: tile)
          .timeout(const Duration(seconds: 5));

      expect(data, isA<FileData>());
      expect(platform.generated, 1);
    },
  );

  test('a video with no poster on an offline share gets the offline '
      'placeholder, and nothing is asked to make one', () async {
    shareAnswers = () async => false;

    final data = await build().resolveThumbnail(
      video(writeVideo()),
      target: tile,
    );

    expect(data, isA<UnavailableData>());
    expect((data as UnavailableData).kind, UnavailableKind.volumeOffline);
    expect(platform.generated, 0);
  });

  group('the deferred check on the video', () {
    test('reports a video that has gone', () async {
      final file = writeVideo();
      final resolver = build();
      await resolver.resolveThumbnail(video(file), target: tile);
      file.deleteSync();

      final data = await resolver.resolveThumbnail(video(file), target: tile);
      await waitUntil(() async => verdicts.isNotEmpty);

      expect(data, isA<FileData>());
      expect(verdicts, [('v1', VerifyResult.notFound)]);
    });

    // A header that picks its own photo must not write one down as missing
    // (issue #6062), nor use up the look the next tile would take.
    test('is left to the next tile by a caller that asks for none', () async {
      final file = writeVideo();
      final resolver = build();
      await resolver.resolveThumbnail(video(file), target: tile);
      file.deleteSync();

      final data = await resolver.resolveThumbnailUnchecked(
        video(file),
        target: tile,
      );
      await pumpEventQueue();
      expect((data as FileData).isPoster, isTrue);
      expect(verdicts, isEmpty);

      await resolver.resolveThumbnail(video(file), target: tile);
      await waitUntil(() async => verdicts.isNotEmpty);
      expect(verdicts, [('v1', VerifyResult.notFound)]);
    });

    test(
      'drops every poster of a video changed since they were made',
      () async {
        final file = writeVideo();
        final item = video(file);
        final resolver = build();
        await posters.generate(item, maxDimension: 64);
        await resolver.resolveThumbnail(item, target: tile);
        file.setLastModifiedSync(DateTime.now().add(const Duration(hours: 1)));

        await resolver.resolveThumbnail(item, target: tile);
        await waitUntil(() async => dropped.isNotEmpty);

        expect(dropped, ['v1']);
        expect(await posters.cached(item, maxDimension: 200), isNull);
        expect(await posters.cached(item, maxDimension: 64), isNull);
      },
    );

    test('drops the poster of a changed video it cannot open', () async {
      // The sandboxed macOS build can stat a linked file by its path but not
      // open it, which the probe reports as a transient error. The
      // modification time still says whether the poster is stale.
      final file = writeVideo();
      final item = video(file);
      final resolver = build();
      await resolver.resolveThumbnail(item, target: tile);
      file.setLastModifiedSync(DateTime.now().add(const Duration(hours: 1)));
      Process.runSync('chmod', ['000', file.path]);
      addTearDown(() => Process.runSync('chmod', ['644', file.path]));

      await resolver.resolveThumbnail(item, target: tile);
      await waitUntil(() async => dropped.isNotEmpty);

      expect(await posters.cached(item, maxDimension: 200), isNull);
    }, skip: Platform.isWindows ? 'chmod is POSIX' : null);

    test('runs again once an offline share is back', () async {
      // An offline verdict says nothing about the video, and with no
      // modification time in the poster's key this check is the only thing
      // that notices a video replaced in place.
      final file = writeVideo();
      final item = video(file);
      final resolver = build();
      await resolver.resolveThumbnail(item, target: tile);
      var probes = 0;
      shareAnswers = () async {
        probes++;
        return false;
      };

      await resolver.resolveThumbnail(item, target: tile);
      // The check runs on microtasks alone here (the probe answers at once),
      // so draining the queue lets it give the id back before the next look.
      await pumpEventQueue();
      expect(probes, 1);

      shareAnswers = () async => true;
      file.setLastModifiedSync(DateTime.now().add(const Duration(hours: 1)));
      await resolver.resolveThumbnail(item, target: tile);
      await waitUntil(() async => dropped.isNotEmpty);

      expect(verdicts, [('v1', VerifyResult.available)]);
      expect(await posters.cached(item, maxDimension: 200), isNull);
    });

    test(
      'drops the poster of a video replaced by an older-dated copy',
      () async {
        // Finder and camera-card copies keep the clip's own date, so the
        // replacement is older than the poster.
        final file = writeVideo();
        final item = video(file);
        final resolver = build();
        await resolver.resolveThumbnail(item, target: tile);
        file
          ..writeAsBytesSync([9, 9, 9, 9, 9])
          ..setLastModifiedSync(DateTime(2020));

        await resolver.resolveThumbnail(item, target: tile);
        await waitUntil(() async => dropped.isNotEmpty);

        expect(await posters.cached(item, maxDimension: 200), isNull);
      },
    );

    test('keeps the poster of an unchanged video', () async {
      final file = writeVideo();
      final item = video(file);
      final resolver = build();
      await resolver.resolveThumbnail(item, target: tile);

      await resolver.resolveThumbnail(item, target: tile);
      await waitUntil(() async => verdicts.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(verdicts, [('v1', VerifyResult.available)]);
      expect(dropped, isEmpty);
      expect(await posters.cached(item, maxDimension: 200), isNotNull);
    });
  });

  group('an orphaned video', () {
    test(
      'whose file is back is served its poster as proof it is there',
      () async {
        final file = writeVideo();
        await posters.generate(video(file), maxDimension: 200);

        final data = await build().resolveThumbnail(
          video(file, isOrphaned: true),
          target: tile,
        );

        expect(data, isA<FileData>());
        expect((data as FileData).isPoster, isTrue);
        // The file was looked at, so the tile may clear the flag.
        expect(data.originUntouched, isFalse);
        expect(platform.generated, 1);
      },
    );

    test('whose file came back changed gets a new poster', () async {
      final file = writeVideo();
      await posters.generate(video(file), maxDimension: 200);
      file.setLastModifiedSync(DateTime.now().add(const Duration(hours: 1)));

      final data = await build().resolveThumbnail(
        video(file, isOrphaned: true),
        target: tile,
      );

      expect(data, isA<BytesData>());
      expect((data as BytesData).bytes.toList(), [7, 7, 2]);
      expect(dropped, ['v1']);
    });

    test('whose file is still gone gets the missing-file answer, not the '
        'cached poster', () async {
      final file = writeVideo();
      await posters.generate(video(file), maxDimension: 200);
      file.deleteSync();

      final data = await build().resolveThumbnail(
        video(file, isOrphaned: true),
        target: tile,
      );

      expect(data, isA<UnavailableData>());
      expect(platform.generated, 1);
    });
  });
}
