import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/resolvers/local_file_resolver.dart';
import 'package:submersion/features/media/data/services/local_bookmark_storage.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';
import 'package:submersion/features/media/data/services/local_thumbnail_cache.dart';
import 'package:submersion/features/media/data/services/video_thumbnail_service.dart';
import 'package:submersion/features/media/data/services/volume_status.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';

class _Bookmarks extends LocalBookmarkStorage {
  _Bookmarks() : super(storage: null as dynamic);

  @override
  Future<Uint8List?> read(String ref) async => Uint8List(1);
}

/// Counts whole-file reads, and checks a link as [error] says.
class _Platform implements LocalMediaPlatform {
  Object? error;
  int wholeFileReads = 0;

  Future<void> _check() async {
    if (error case final error?) throw error;
  }

  @override
  Future<void> checkBookmark(Uint8List bookmarkBlob) => _check();

  @override
  Future<void> checkUri(String uri) => _check();

  @override
  Future<BookmarkedBytes> readBookmarkBytes(Uint8List bookmarkBlob) async {
    wholeFileReads++;
    return BookmarkedBytes(Uint8List(1));
  }

  @override
  Future<Uint8List> readUriBytes(String uri) async {
    wholeFileReads++;
    return Uint8List(1);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

final _cached = File('cached.jpg');

class _Thumbnails implements LocalThumbnailCache {
  @override
  Future<File?> cached(MediaItem item) async => _cached;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _Posters implements VideoThumbnailService {
  bool changed = false;
  bool removed = false;

  @override
  Future<File?> cached(MediaItem item, {int maxDimension = 512}) async =>
      removed ? null : _cached;

  @override
  Future<bool> sourceChanged(MediaItem item, File poster) async => changed;

  @override
  Future<void> remove(MediaItem item) async => removed = true;

  @override
  Future<Uint8List?> generate(MediaItem item, {int maxDimension = 512}) async =>
      Uint8List.fromList([9]);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// A row marked missing that still has its cached thumbnail (issue #5589):
/// only a settled answer about the original changes what its tile shows.
void main() {
  late _Platform platform;
  late _Posters posters;
  late bool online;
  late Future<void> Function() openFile;
  late List<VerifyResult> verdicts;
  late List<String> dropped;

  const path = '/home/diver/reef';
  const gone = OSError('', 2);

  setUp(() {
    platform = _Platform();
    posters = _Posters();
    online = true;
    openFile = () async {};
    verdicts = [];
    dropped = [];
  });

  LocalFileResolver build({
    bool contentUris = false,
    Duration wait = const Duration(seconds: 20),
    Future<MediaSourceData?> Function(MediaItem item)? findInLibrary,
  }) {
    final resolver = LocalFileResolver(
      bookmarkStorage: _Bookmarks(),
      platform: platform,
      thumbnails: _Thumbnails(),
      videoThumbnails: posters,
      volumeStatus: _Volumes(() => online),
      volumeProbeTtl: Duration.zero,
      usesSecurityScopedBookmarks: () => !contentUris,
      readsContentUris: () => contentUris,
      localDeviceId: () async => 'me',
      findInLibrary: findInLibrary,
      openFile: (_) => openFile(),
      orphanCheckWait: wait,
      onOriginChecked: (item, verdict) async => verdicts.add(verdict),
      onThumbnailDropped: (item) async => dropped.add(item.id),
    );
    addTearDown(resolver.dispose);
    return resolver;
  }

  MediaItem row(
    MediaType type, {
    String? localPath = path,
    String? bookmark,
    String origin = 'me',
    bool isOrphaned = true,
  }) => MediaItem(
    id: 'm1',
    mediaType: type,
    sourceType: MediaSourceType.localFile,
    localPath: localPath,
    bookmarkRef: bookmark,
    originDeviceId: origin,
    isOrphaned: isOrphaned,
    takenAt: DateTime(2026),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Future<MediaSourceData> tileOf(MediaItem item, {LocalFileResolver? on}) =>
      (on ?? build()).resolveThumbnail(item, target: const Size(200, 200));

  /// The cached picture; [untouched] when it says nothing about the file.
  Matcher thumbnail({required bool untouched}) => isA<FileData>()
      .having((d) => d.file.path, 'path', _cached.path)
      .having((d) => d.originUntouched, 'originUntouched', untouched);

  Matcher unavailable(UnavailableKind kind) =>
      isA<UnavailableData>().having((d) => d.kind, 'kind', kind);

  for (final type in [MediaType.photo, MediaType.video]) {
    group('a ${type.name} marked missing', () {
      test('whose file is back shows its thumbnail as proof', () async {
        expect(await tileOf(row(type)), thumbnail(untouched: false));
      });

      test('whose file is gone says so', () async {
        openFile = () async => throw const FileSystemException('', path, gone);
        expect(await tileOf(row(type)), unavailable(UnavailableKind.notFound));
      });

      test('from another device says that', () async {
        openFile = () async => throw const FileSystemException('', path, gone);
        expect(
          await tileOf(row(type, origin: 'them')),
          unavailable(UnavailableKind.fromOtherDevice),
        );
      });

      for (final (name, code) in [
        ('is refused', Platform.isWindows ? 5 : 13),
        ('is on a share that dropped', Platform.isWindows ? 64 : 60),
      ]) {
        test('whose file $name keeps its thumbnail', () async {
          openFile = () async =>
              throw FileSystemException('', path, OSError('', code));
          expect(await tileOf(row(type)), thumbnail(untouched: true));
        });
      }

      test('on a volume that is away keeps its thumbnail', () async {
        online = false;
        expect(await tileOf(row(type)), thumbnail(untouched: true));
      });

      test('whose check breaks keeps its thumbnail', () async {
        openFile = () async => throw StateError('not a file error');
        expect(await tileOf(row(type)), thumbnail(untouched: true));
        expect(verdicts, isEmpty);
      });

      test('that cannot be checked in time keeps its thumbnail, and the '
          'answer still arrives', () async {
        final answer = Completer<void>();
        openFile = () => answer.future;
        final resolver = build(wait: const Duration(milliseconds: 10));

        expect(
          await tileOf(row(type), on: resolver),
          thumbnail(untouched: true),
        );
        expect(verdicts, isEmpty);

        answer.complete();
        await pumpEventQueue();
        expect(verdicts, [VerifyResult.available]);
      });

      // A header that picks its own photo changes nothing (issue #6062).
      test('that cannot be checked in time leaves the row alone for a caller '
          'that asks for no look', () async {
        final answer = Completer<void>();
        openFile = () => answer.future;
        final resolver = build(wait: const Duration(milliseconds: 10));

        expect(
          await resolver.resolveThumbnailUnchecked(
            row(type),
            target: const Size(200, 200),
          ),
          thumbnail(untouched: true),
        );
        answer.complete();
        await pumpEventQueue();
        expect(verdicts, isEmpty);
      });

      test('answered in time leaves the row to its tile', () async {
        await tileOf(row(type));
        await pumpEventQueue();
        expect(verdicts, isEmpty);
      });

      test('is shared by two tiles, which get one answer', () async {
        var opens = 0;
        final answer = Completer<void>();
        openFile = () {
          opens++;
          return answer.future;
        };
        final resolver = build();
        final tiles = Future.wait([
          tileOf(row(type), on: resolver),
          tileOf(row(type), on: resolver),
        ]);
        await pumpEventQueue();
        answer.complete();

        expect(await tiles, everyElement(thumbnail(untouched: false)));
        expect(opens, 1);
      });

      group('with only a bookmark is checked without reading it,', () {
        final item = row(type, localPath: null, bookmark: 'b');

        test('back', () async {
          expect(await tileOf(item), thumbnail(untouched: false));
          expect(platform.wholeFileReads, 0);
        });

        test('gone', () async {
          platform.error = PlatformException(
            code: 'READ_FAILED',
            details: {
              'domain': 'NSCocoaErrorDomain',
              'code': 4,
              'path': path,
              'volumePath': '/',
            },
          );
          expect(await tileOf(item), unavailable(UnavailableKind.notFound));
          expect(platform.wholeFileReads, 0);
        });

        test('or undecided', () async {
          platform.error = PlatformException(code: 'READ_FAILED');
          expect(await tileOf(item), thumbnail(untouched: true));
          expect(platform.wholeFileReads, 0);
        });
      });

      // The sandbox refuses the path and lets the bookmark through.
      test('whose path is refused is found by its bookmark', () async {
        openFile = () async => throw FileSystemException(
          '',
          path,
          OSError('', Platform.isWindows ? 5 : 1),
        );
        expect(
          await tileOf(row(type, bookmark: 'b')),
          thumbnail(untouched: false),
        );
      });

      test('on Android whose link opens again is back, unread', () async {
        expect(
          await tileOf(
            row(type, localPath: null, bookmark: 'content://media/1'),
            on: build(contentUris: true),
          ),
          thumbnail(untouched: false),
        );
        expect(platform.wholeFileReads, 0);
      });

      test('on Android whose link is dead is found in the library', () async {
        platform.error = PlatformException(
          code: 'NOT_FOUND',
          details: {'deviceStorage': true},
        );
        final item = row(type, localPath: null, bookmark: 'content://media/1');

        expect(
          await tileOf(item, on: build(contentUris: true)),
          unavailable(UnavailableKind.notFound),
        );
        expect(
          await tileOf(
            item,
            on: build(
              contentUris: true,
              findInLibrary: (_) async => BytesData(bytes: Uint8List(1)),
            ),
          ),
          thumbnail(untouched: false),
        );
        expect(platform.wholeFileReads, 0);
      });
    });
  }

  test('a video that came back changed gets a new poster', () async {
    posters.changed = true;

    expect(await tileOf(row(MediaType.video)), isA<BytesData>());
    expect(dropped, ['m1']);
  });

  group('a row not marked missing is looked at', () {
    late int opens;
    setUp(() => opens = 0);

    void failWith(int errno) => openFile = () async {
      opens++;
      throw FileSystemException('', path, OSError('', errno));
    };

    /// Until [done], for a look that runs off the tile's path and stats the
    /// real file system.
    Future<void> waitFor(Future<bool> Function() done) async {
      for (var i = 0; i < 500 && !await done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    test('again once its share has dropped the connection', () async {
      final item = row(MediaType.photo, isOrphaned: false);
      failWith(Platform.isWindows ? 64 : 60);
      final resolver = build();

      await waitFor(() async {
        await tileOf(item, on: resolver);
        return opens >= 2;
      });

      expect(opens, greaterThanOrEqualTo(2));
      expect(verdicts, isEmpty);
    });

    test('once when its file is there and refuses to open', () async {
      final dir = await Directory.systemTemp.createTemp('origin_check');
      addTearDown(() => dir.delete(recursive: true));
      final file = File.fromUri(dir.uri.resolve('reef.jpg'))
        ..writeAsStringSync('x');
      final item = row(
        MediaType.photo,
        localPath: file.path,
        isOrphaned: false,
      );
      failWith(Platform.isWindows ? 5 : 13);
      final resolver = build();

      await tileOf(item, on: resolver);
      await waitFor(() async => verdicts.isNotEmpty);
      await tileOf(item, on: resolver);
      await pumpEventQueue();

      expect(verdicts, [VerifyResult.transientError]);
      expect(opens, 1);
    });
  });
}

/// One volume, a mount of its own only while it is away: a file that is gone
/// from it needs no folder check then.
class _Volumes extends VolumeStatus {
  _Volumes(this._online) : super(directoryExists: (_) async => _online());
  final bool Function() _online;

  @override
  String? volumeRootOf(String path, {String? platformOverride}) =>
      _online() ? null : '/share';
}
