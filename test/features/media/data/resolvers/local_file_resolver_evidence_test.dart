import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/resolvers/local_file_resolver.dart';
import 'package:submersion/features/media/data/resolvers/media_fetch_gate.dart';
import 'package:submersion/features/media/data/services/local_bookmark_storage.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';
import 'package:submersion/features/media/data/services/missing_file_check.dart';
import 'package:submersion/features/media/data/services/volume_status.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';

const _share = '/share';
const _onShare = '/share/trip/reef.jpg';
const _onDisk = '/home/diver/reef.jpg';
final int _denied = Platform.isWindows ? 5 : 13;

class _Bookmarks extends LocalBookmarkStorage {
  _Bookmarks({this.lost = false}) : super(storage: null as dynamic);
  final bool lost;

  @override
  Future<Uint8List?> read(String ref) async => lost ? null : Uint8List(1);
}

/// A bookmark that reads, or fails with [error] however it is looked at.
class _Platform implements LocalMediaPlatform {
  Object? error;
  int reads = 0;

  @override
  Future<BookmarkedBytes> readBookmarkBytes(Uint8List bookmarkBlob) async {
    reads++;
    if (error case final error?) throw error;
    return BookmarkedBytes(Uint8List.fromList([7]));
  }

  @override
  Future<void> checkBookmark(Uint8List bookmarkBlob) async {
    if (error case final error?) throw error;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// Puts everything under [_share] on one volume, on any host.
class _Volumes extends VolumeStatus {
  _Volumes(bool Function() online)
    : super(directoryExists: (_) async => online());

  @override
  String? volumeRootOf(String path, {String? platformOverride}) =>
      path.startsWith('$_share/') ? _share : null;
}

PlatformException _posix(int code, {String? path, bool? mounted}) =>
    PlatformException(
      code: 'READ_FAILED',
      details: {
        'domain': 'NSCocoaErrorDomain',
        'code': 256,
        'posixCode': code,
        'path': ?path,
        if (path != null)
          'volumePath': path.startsWith('$_share/') ? _share : '/',
        'volumeIsMounted': ?mounted,
      },
    );

void main() {
  late _Platform platform;
  late bool online;

  /// The errno opening the path gives; null when it opens.
  late int? pathError;

  /// What looking up the file's folder does.
  late Future<void> Function(String dir) lookUpFolder;
  late int folderLookups;

  setUp(() {
    platform = _Platform();
    online = true;
    pathError = 2;
    folderLookups = 0;
    lookUpFolder = (_) async {};
  });

  LocalFileResolver build({
    bool lostBookmark = false,
    MediaFetchGate? gate,
    String? thisDevice,
  }) {
    final volumes = _Volumes(() => online);
    final resolver = LocalFileResolver(
      bookmarkStorage: _Bookmarks(lost: lostBookmark),
      platform: platform,
      volumeStatus: volumes,
      volumeProbeTtl: Duration.zero,
      gate: gate,
      usesSecurityScopedBookmarks: () => true,
      readsContentUris: () => false,
      localDeviceId: () async => thisDevice,
      deviceLabel: (_) async => 'Boat laptop',
      openFile: (path) async {
        if (pathError case final code?) {
          throw FileSystemException('open', path, OSError('', code));
        }
      },
      missingCheck: MissingFileCheck(
        volumeOnline: volumes.isVolumeOnline,
        lookUpFolder: (dir) {
          folderLookups++;
          return lookUpFolder(dir);
        },
        hasEntries: (_) async => false,
        isWindows: false,
      ),
    );
    addTearDown(resolver.dispose);
    return resolver;
  }

  MediaItem row({
    String? path,
    String? bookmark,
    String? origin,
    MediaType type = MediaType.photo,
  }) => MediaItem(
    id: 'm1',
    mediaType: type,
    sourceType: MediaSourceType.localFile,
    localPath: path,
    bookmarkRef: bookmark,
    originDeviceId: origin,
    takenAt: DateTime(2026),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Future<UnavailableKind?> kindOf(
    MediaItem item, {
    LocalFileResolver? on,
  }) async {
    final data = await (on ?? build()).resolve(item);
    return data is UnavailableData ? data.kind : null;
  }

  group('a bookmark that did not read', () {
    // Broken pipe, timed out, I/O error, and an error that does not say.
    for (final code in [32, 60, 5]) {
      test('with errno $code is a connection problem', () async {
        platform.error = _posix(code, path: _onShare);

        expect(await kindOf(row(bookmark: 'b')), UnavailableKind.networkError);
        expect(
          await build().verify(row(bookmark: 'b')),
          VerifyResult.transientError,
        );
      });
    }

    test('without saying why is a connection problem', () async {
      platform.error = StateError('returned no bytes');
      expect(await kindOf(row(bookmark: 'b')), UnavailableKind.networkError);
    });

    test('for want of access is said to be that', () async {
      platform.error = PlatformException(code: 'ACCESS_DENIED');

      final data = await build().resolve(row(bookmark: 'b'));

      expect((data as UnavailableData).kind, UnavailableKind.accessDenied);
      expect(data.deniedFile, isTrue);
      expect(
        await build().verify(row(bookmark: 'b')),
        VerifyResult.accessDenied,
      );
    });

    test('from the startup volume, where its file is gone, is '
        'missing', () async {
      platform.error = _posix(2, path: _onDisk);

      expect(await kindOf(row(bookmark: 'b')), UnavailableKind.notFound);
      expect(await build().verify(row(bookmark: 'b')), VerifyResult.notFound);
      expect(folderLookups, 0);
    });

    test('from a volume the system says is away is offline', () async {
      platform.error = _posix(2, path: _onShare, mounted: false);
      expect(await kindOf(row(bookmark: 'b')), UnavailableKind.volumeOffline);
    });

    test('and does not say where its file was is not missing', () async {
      platform.error = _posix(2);
      expect(await kindOf(row(bookmark: 'b')), UnavailableKind.networkError);
    });

    test('and names no volume is judged by the one in its path', () async {
      platform.error = PlatformException(
        code: 'READ_FAILED',
        details: {'domain': 'NSCocoaErrorDomain', 'code': 4, 'path': _onShare},
      );
      expect(await kindOf(row(bookmark: 'b')), UnavailableKind.notFound);
      expect(folderLookups, 1);
    });

    // The macOS sandbox cannot list the top folder of a drive.
    test('from the top folder of a drive the system says is mounted is '
        'missing', () async {
      platform.error = _posix(2, path: '$_share/reef.jpg', mounted: true);

      expect(
        await kindOf(row(path: '$_share/reef.jpg', bookmark: 'b')),
        UnavailableKind.notFound,
      );
    });
  });

  group('a path that did not open', () {
    test(
      'is missing on the system volume when there is no such file',
      () async {
        expect(await kindOf(row(path: _onDisk)), UnavailableKind.notFound);
        expect(await build().verify(row(path: _onDisk)), VerifyResult.notFound);
        expect(await build().probe(row(path: _onDisk)), VerifyResult.notFound);
      },
    );

    test('is missing on a share whose folder answers', () async {
      expect(await kindOf(row(path: _onShare)), UnavailableKind.notFound);
      expect(await build().probe(row(path: _onShare)), VerifyResult.notFound);
    });

    test('is a connection problem on a share whose folder does not '
        'answer', () async {
      lookUpFolder = (dir) async =>
          throw FileSystemException('realpath', dir, const OSError('', 60));

      expect(await kindOf(row(path: _onShare)), UnavailableKind.networkError);
      expect(
        await build().verify(row(path: _onShare)),
        VerifyResult.transientError,
      );
      expect(
        await build().probe(row(path: _onShare)),
        VerifyResult.transientError,
      );
    });

    test('is a connection problem when the open failed another way', () async {
      pathError = 60;

      expect(await kindOf(row(path: _onShare)), UnavailableKind.networkError);
      expect(
        await build().verify(row(path: _onShare)),
        VerifyResult.transientError,
      );
      expect(
        await build().probe(row(path: _onShare)),
        VerifyResult.transientError,
      );
    });

    test('for want of access says so, and is not missing', () async {
      pathError = _denied;

      final data = await build().resolve(row(path: _onDisk));

      expect((data as UnavailableData).kind, UnavailableKind.accessDenied);
      expect(data.deniedFile, isTrue);
      expect(
        await build().verify(row(path: _onDisk)),
        VerifyResult.transientError,
      );
      expect(
        await build().probe(row(path: _onDisk)),
        VerifyResult.transientError,
      );
    });

    test('is offline once its volume has gone away', () async {
      var probes = 0;
      final volumes = _Volumes(() => probes++ == 0);
      final going = LocalFileResolver(
        bookmarkStorage: _Bookmarks(),
        platform: platform,
        volumeStatus: volumes,
        volumeProbeTtl: Duration.zero,
        usesSecurityScopedBookmarks: () => true,
        readsContentUris: () => false,
        openFile: (path) async =>
            throw FileSystemException('open', path, const OSError('', 60)),
      );
      addTearDown(going.dispose);

      expect(
        await kindOf(
          row(path: _onShare, bookmark: 'b'),
          on: going,
        ),
        UnavailableKind.volumeOffline,
      );
      expect(platform.reads, 0, reason: 'a bookmark read could mount it');
    });
  });

  group('a path and a bookmark', () {
    test('that both have no such file on the share are missing', () async {
      platform.error = _posix(2, path: _onShare, mounted: true);
      expect(
        await kindOf(row(path: _onShare, bookmark: 'b')),
        UnavailableKind.notFound,
      );
    });

    test('that disagree are not missing', () async {
      platform.error = _posix(60, path: _onShare);
      expect(
        await kindOf(row(path: _onShare, bookmark: 'b')),
        UnavailableKind.networkError,
      );

      platform.error = _posix(2, path: _onDisk);
      pathError = _denied;
      expect(
        await kindOf(row(path: _onDisk, bookmark: 'b')),
        UnavailableKind.accessDenied,
      );
    });

    // A file moved on the share: the bookmark still finds it.
    test('serve the file the bookmark finds, with no look at the '
        'folder', () async {
      final data = await build().resolve(row(path: _onShare, bookmark: 'b'));

      expect(data, isA<BytesData>());
      expect(folderLookups, 0);
    });

    test('whose bookmark is lost go by the path', () async {
      expect(
        await kindOf(
          row(path: _onDisk, bookmark: 'b'),
          on: build(lostBookmark: true),
        ),
        UnavailableKind.notFound,
      );
      pathError = _denied;
      expect(
        await kindOf(
          row(path: _onDisk, bookmark: 'b'),
          on: build(lostBookmark: true),
        ),
        UnavailableKind.accessDenied,
      );
    });
  });

  test('a lost bookmark with no path is missing, to be relinked', () async {
    expect(
      await kindOf(row(bookmark: 'b'), on: build(lostBookmark: true)),
      UnavailableKind.notFound,
    );
  });

  test('a share that hangs in the folder check is still loading', () async {
    final never = Completer<void>();
    lookUpFolder = (_) => never.future;
    final resolver = build(
      gate: MediaFetchGate(
        slotBudget: const Duration(milliseconds: 10),
        totalBudget: const Duration(milliseconds: 40),
      ),
    );

    expect(
      await kindOf(row(path: _onShare), on: resolver),
      UnavailableKind.stillFetching,
    );
    expect(
      await resolver.verify(row(path: _onShare)),
      VerifyResult.transientError,
    );
  });

  group('a row linked on another device', () {
    for (final (name, code) in [
      ('has no such file', 2),
      ('is refused it', _denied),
      ('gets another error', 60),
    ]) {
      test('says so when this one $name', () async {
        pathError = code;

        final data = await build(
          thisDevice: 'me',
        ).resolve(row(path: _onDisk, origin: 'them'));

        expect((data as UnavailableData).kind, UnavailableKind.fromOtherDevice);
        expect(data.originDeviceLabel, 'Boat laptop');
      });
    }
  });

  group('a video tile agrees with the full look', () {
    for (final (code, path, kind) in [
      (2, _onDisk, UnavailableKind.notFound),
      (2, _onShare, UnavailableKind.notFound),
      (60, _onShare, UnavailableKind.networkError),
      (_denied, _onDisk, UnavailableKind.accessDenied),
    ]) {
      test('for errno $code at $path', () async {
        pathError = code;
        final item = row(path: path, type: MediaType.video);

        final tile = await build().resolveThumbnail(
          item,
          target: const Size(200, 200),
        );

        expect((tile as UnavailableData).kind, kind);
        expect(await kindOf(item), kind);
      });
    }
  });
}
