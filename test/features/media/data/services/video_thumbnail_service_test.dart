import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/media/data/services/local_bookmark_storage.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';
import 'package:submersion/features/media/data/services/video_thumbnail_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

class _FakePlatform implements LocalMediaPlatform {
  Uint8List? toReturn;
  int calls = 0;
  Map<String, Object?>? lastArgs;

  @override
  Future<Uint8List?> generateVideoThumbnail({
    String? path,
    Uint8List? bookmarkBlob,
    required int maxDimension,
  }) async {
    calls++;
    lastArgs = {'path': path, 'blob': bookmarkBlob, 'max': maxDimension};
    return toReturn;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBookmarkStorage implements LocalBookmarkStorage {
  Uint8List? blob;
  Object? throwOnRead;
  @override
  Future<Uint8List?> read(String ref) async {
    final err = throwOnRead;
    if (err != null) throw err;
    return blob;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaItem _videoItem({String? localPath, String? bookmarkRef}) => MediaItem(
  id: 'm1',
  filePath: localPath,
  mediaType: MediaType.video,
  takenAt: DateTime.utc(2025, 1, 1),
  createdAt: DateTime.utc(2025, 1, 1),
  updatedAt: DateTime.utc(2025, 1, 1),
  sourceType: MediaSourceType.localFile,
  localPath: localPath,
  bookmarkRef: bookmarkRef,
);

void main() {
  late Directory tmp;
  late _FakePlatform platform;
  late _FakeBookmarkStorage bookmarks;
  late VideoThumbnailService service;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('vts_test');
    platform = _FakePlatform();
    bookmarks = _FakeBookmarkStorage();
    service = VideoThumbnailService(
      platform: platform,
      bookmarkStorage: bookmarks,
      cacheDir: () async => Directory(p.join(tmp.path, 'cache')),
    );
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  Future<File> makeVideoFile() async {
    final f = File(p.join(tmp.path, 'clip.mp4'));
    await f.writeAsBytes(List<int>.filled(1024, 7));
    return f;
  }

  test('generates, caches, and returns bytes on a miss', () async {
    final f = await makeVideoFile();
    platform.toReturn = Uint8List.fromList([9, 9, 9]);

    final bytes = await service.generate(_videoItem(localPath: f.path));

    expect(bytes, isNotNull);
    expect(bytes!.toList(), [9, 9, 9]);
    expect(platform.calls, 1);
  });

  test(
    'a generated poster is found again without calling the platform',
    () async {
      final f = await makeVideoFile();
      platform.toReturn = Uint8List.fromList([9, 9, 9]);

      await service.generate(_videoItem(localPath: f.path));
      final hit = await service.cached(_videoItem(localPath: f.path));

      expect(platform.calls, 1);
      expect(hit, isNotNull);
      expect(await hit!.readAsBytes(), [9, 9, 9]);
    },
  );

  test('nothing is cached before a poster is generated', () async {
    final f = await makeVideoFile();
    expect(await service.cached(_videoItem(localPath: f.path)), isNull);
  });

  // Issue #5546: the lookup must not touch the source. A video on a network
  // share that is unmounted, or mounted but slow, still has its poster.
  test(
    'a cached poster is found while the source file is unreachable',
    () async {
      final f = await makeVideoFile();
      platform.toReturn = Uint8List.fromList([3, 1]);
      final item = _videoItem(localPath: f.path);
      await service.generate(item);

      await f.delete();

      final hit = await service.cached(item);
      expect(hit, isNotNull);
      expect(await hit!.readAsBytes(), [3, 1]);
    },
  );

  test('each size is cached apart', () async {
    final f = await makeVideoFile();
    platform.toReturn = Uint8List.fromList([5]);
    final item = _videoItem(localPath: f.path);
    await service.generate(item, maxDimension: 256);

    expect(await service.cached(item, maxDimension: 256), isNotNull);
    expect(await service.cached(item, maxDimension: 512), isNull);
  });

  test('remove drops every size of the item and no other item', () async {
    final f = await makeVideoFile();
    final other = File(p.join(tmp.path, 'other.mp4'))..writeAsBytesSync([1]);
    platform.toReturn = Uint8List.fromList([5]);
    final item = _videoItem(localPath: f.path);
    final otherItem = _videoItem(localPath: other.path);
    await service.generate(item, maxDimension: 256);
    await service.generate(item, maxDimension: 512);
    await service.generate(otherItem);

    await service.remove(item);

    expect(await service.cached(item, maxDimension: 256), isNull);
    expect(await service.cached(item, maxDimension: 512), isNull);
    expect(await service.cached(otherItem), isNotNull);
  });

  test('remove of an item with no poster is a no-op', () async {
    final f = await makeVideoFile();
    await service.remove(_videoItem(localPath: f.path));
    expect(await service.cached(_videoItem(localPath: f.path)), isNull);
  });

  test('an empty cache entry is not served', () async {
    // The debris of a write that did not finish: serving it would draw a
    // broken tile on every render.
    final f = await makeVideoFile();
    platform.toReturn = Uint8List.fromList([5]);
    final item = _videoItem(localPath: f.path);
    final made = await service.generate(item);
    expect(made, isNotNull);
    final hit = (await service.cached(item))!;
    await hit.writeAsBytes(const []);

    expect(await service.cached(item), isNull);
  });

  test(
    'returns null (no cache write) when the platform returns null',
    () async {
      final f = await makeVideoFile();
      platform.toReturn = null;

      final bytes = await service.generate(_videoItem(localPath: f.path));

      expect(bytes, isNull);
      expect(await service.cached(_videoItem(localPath: f.path)), isNull);
    },
  );

  test('passes the bookmark blob when the item has a bookmarkRef', () async {
    final f = await makeVideoFile();
    bookmarks.blob = Uint8List.fromList([5, 5]);
    platform.toReturn = Uint8List.fromList([9]);

    await service.generate(_videoItem(localPath: f.path, bookmarkRef: 'ref-1'));

    expect(platform.lastArgs!['blob'], isNotNull);
  });

  test('still generates when the bookmark read throws', () async {
    // LocalBookmarkStorage.read base64-decodes the stored value (FormatException
    // on a corrupt/legacy entry) after a secure-storage read that can raise a
    // PlatformException (e.g. a macOS keychain error). Neither may escape into
    // grid rendering; the null blob just lets native try the plain path.
    final f = await makeVideoFile();
    bookmarks.throwOnRead = const FormatException('bad base64');
    platform.toReturn = Uint8List.fromList([7, 7]);

    final bytes = await service.generate(
      _videoItem(localPath: f.path, bookmarkRef: 'ref-1'),
    );

    expect(bytes, isNotNull);
    expect(bytes!.toList(), [7, 7]);
    expect(platform.calls, 1);
    expect(platform.lastArgs!['blob'], isNull);
  });

  test(
    'propagates null when the bookmark read throws and native fails',
    () async {
      final f = await makeVideoFile();
      bookmarks.throwOnRead = Exception('keychain unavailable');
      platform.toReturn = null;

      final bytes = await service.generate(
        _videoItem(localPath: f.path, bookmarkRef: 'ref-1'),
      );

      expect(bytes, isNull);
    },
  );

  test('still generates when the cache directory cannot be resolved', () async {
    // getApplicationSupportDirectory() can throw (MissingPluginException on
    // a platform without path_provider, PlatformException otherwise). That
    // must not escape into grid rendering: caching degrades, posters do not.
    final f = await makeVideoFile();
    platform.toReturn = Uint8List.fromList([4, 2]);
    final failing = VideoThumbnailService(
      platform: platform,
      bookmarkStorage: bookmarks,
      cacheDir: () async => throw Exception('no support dir'),
    );

    final bytes = await failing.generate(_videoItem(localPath: f.path));

    expect(bytes, isNotNull);
    expect(bytes!.toList(), [4, 2]);
    expect(platform.calls, 1);
    expect(await failing.cached(_videoItem(localPath: f.path)), isNull);
  });

  test('returns null when the item has no readable path', () async {
    final bytes = await service.generate(_videoItem(localPath: null));
    expect(bytes, isNull);
    expect(platform.calls, 0);
    expect(await service.cached(_videoItem(localPath: null)), isNull);
  });

  group('sourceChanged', () {
    test('is false for the video the poster was made from', () async {
      final f = await makeVideoFile();
      platform.toReturn = Uint8List.fromList([5]);
      final item = _videoItem(localPath: f.path);
      await service.generate(item);

      expect(
        await service.sourceChanged(item, (await service.cached(item))!),
        isFalse,
      );
    });

    test('notices a replacement with an older date', () async {
      final f = await makeVideoFile();
      platform.toReturn = Uint8List.fromList([5]);
      final item = _videoItem(localPath: f.path);
      await service.generate(item);
      final poster = (await service.cached(item))!;
      f
        ..writeAsBytesSync([1, 2])
        ..setLastModifiedSync(DateTime(2020));

      expect(await service.sourceChanged(item, poster), isTrue);
    });

    test('without a record, falls back to a newer modification time', () async {
      final f = await makeVideoFile();
      platform.toReturn = Uint8List.fromList([5]);
      final item = _videoItem(localPath: f.path);
      await service.generate(item);
      final poster = (await service.cached(item))!;
      File(p.join(poster.parent.path, 'source')).deleteSync();

      expect(await service.sourceChanged(item, poster), isFalse);
      f.setLastModifiedSync(DateTime.now().add(const Duration(hours: 1)));
      expect(await service.sourceChanged(item, poster), isTrue);
    });

    test('is false when the video cannot be stat\'ed', () async {
      final f = await makeVideoFile();
      platform.toReturn = Uint8List.fromList([5]);
      final item = _videoItem(localPath: f.path);
      await service.generate(item);
      final poster = (await service.cached(item))!;
      await f.delete();

      expect(await service.sourceChanged(item, poster), isFalse);
    });
  });

  test(
    'a poster made from a changed video drops the sizes made before',
    () async {
      final f = await makeVideoFile();
      platform.toReturn = Uint8List.fromList([5]);
      final item = _videoItem(localPath: f.path);
      await service.generate(item, maxDimension: 256);
      f
        ..writeAsBytesSync([1, 2])
        ..setLastModifiedSync(DateTime(2020));

      await service.generate(item, maxDimension: 512);

      expect(await service.cached(item, maxDimension: 256), isNull);
      expect(await service.cached(item, maxDimension: 512), isNotNull);
    },
  );

  test('keyFor depends on where the file is, not on reading it', () {
    final base = VideoThumbnailService.keyFor(_videoItem(localPath: '/a.mp4'));
    expect(VideoThumbnailService.keyFor(_videoItem(localPath: '/a.mp4')), base);
    expect(
      VideoThumbnailService.keyFor(_videoItem(localPath: '/b.mp4')),
      isNot(base),
    );
    expect(
      VideoThumbnailService.keyFor(
        _videoItem(localPath: '/a.mp4', bookmarkRef: 'ref-1'),
      ),
      isNot(base),
    );
  });
}
