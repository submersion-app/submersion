import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/local_bookmark_storage.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';

class _Storage implements LocalBookmarkStorage {
  _Storage(this.blob);
  final Uint8List? blob;

  @override
  Future<Uint8List?> read(String bookmarkRef) async => blob;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Platform implements LocalMediaPlatform {
  _Platform({this.fails = false});
  final bool fails;
  final List<String> released = [];
  final List<bool> mayMount = [];

  @override
  Future<ResolvedBookmark> resolveBookmark(
    Uint8List blob, {
    bool mayMount = true,
  }) async {
    this.mayMount.add(mayMount);
    if (fails) throw StateError('stale bookmark');
    return const ResolvedBookmark(
      bookmarkRef: 'lease-1',
      filePath: '/scoped/dive.mp4',
      stale: false,
    );
  }

  @override
  Future<void> releaseBookmark(String bookmarkRef) async =>
      released.add(bookmarkRef);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Issue #3520: a bookmarked video's frames are read with the bookmark's
/// security-scoped access held only for the read.
void main() {
  VideoFileAccess access(_Platform platform, {Uint8List? blob}) {
    final c = ProviderContainer(
      overrides: [
        localBookmarkStorageProvider.overrideWithValue(
          _Storage(blob ?? Uint8List.fromList([1, 2, 3])),
        ),
        localMediaPlatformProvider.overrideWithValue(platform),
        // Bookmarks are an iOS and macOS matter; the suite runs anywhere.
        videoBookmarksApplyProvider.overrideWithValue(true),
      ],
    );
    addTearDown(c.dispose);
    return c.read(videoFileAccessProvider);
  }

  final read = <String>[];
  Future<List<Uint8List?>> reader(String path) async {
    read.add(path);
    return [Uint8List(1)];
  }

  setUp(read.clear);

  test('opens through the bookmark and releases it after the read', () async {
    final platform = _Platform();
    await access(platform)(
      path: '/plain/dive.mp4',
      bookmarkRef: 'bm-1',
      read: reader,
    );
    expect(read, ['/scoped/dive.mp4']);
    expect(platform.released, ['lease-1']);
  });

  test('a read that throws still releases the bookmark', () async {
    final platform = _Platform();
    await expectLater(
      access(platform)(
        path: null,
        bookmarkRef: 'bm-1',
        read: (_) async => throw StateError('decoder'),
      ),
      throwsStateError,
    );
    expect(platform.released, ['lease-1']);
  });

  test('an unreadable bookmark falls back to the plain path', () async {
    final platform = _Platform(fails: true);
    await access(platform)(
      path: '/plain/dive.mp4',
      bookmarkRef: 'bm-1',
      read: reader,
    );
    expect(read, ['/plain/dive.mp4']);
    expect(platform.released, isEmpty);
  });

  test('access returns a non-list result through the bookmark', () async {
    final platform = _Platform();
    final opened = await access(platform)<String>(
      path: null,
      bookmarkRef: 'bm-1',
      read: (path) async => 'opened:$path',
    );
    expect(opened, 'opened:/scoped/dive.mp4');
    expect(platform.released, ['lease-1']);
  });

  test('no bookmark reads the path; neither is nothing to read', () async {
    final platform = _Platform();
    await access(platform)(path: '/plain/dive.mp4', read: reader);
    expect(read, ['/plain/dive.mp4']);
    expect(await access(platform)(read: reader), isNull);
  });

  group('lease (issue #5492)', () {
    VideoFileLeaser leaser(_Platform platform, {bool bookmarksApply = true}) {
      final c = ProviderContainer(
        overrides: [
          localBookmarkStorageProvider.overrideWithValue(
            _Storage(Uint8List.fromList([1, 2, 3])),
          ),
          localMediaPlatformProvider.overrideWithValue(platform),
          videoBookmarksApplyProvider.overrideWithValue(bookmarksApply),
        ],
      );
      addTearDown(c.dispose);
      return c.read(videoFileLeaseProvider);
    }

    test('holds the bookmark until it is released', () async {
      final platform = _Platform();
      final lease = await leaser(platform)(
        path: '/plain/dive.mp4',
        bookmarkRef: 'bm-1',
      );
      expect(lease!.path, '/scoped/dive.mp4');
      expect(platform.released, isEmpty);
      await lease.release();
      expect(platform.released, ['lease-1']);
    });

    test('an unreadable bookmark leases the plain path', () async {
      final platform = _Platform(fails: true);
      final lease = await leaser(platform)(
        path: '/plain/dive.mp4',
        bookmarkRef: 'bm-1',
      );
      expect(lease!.path, '/plain/dive.mp4');
      await lease.release();
      expect(platform.released, isEmpty);
    });

    test('where bookmarks do not apply the plain path is leased', () async {
      final platform = _Platform();
      final lease = await leaser(platform, bookmarksApply: false)(
        path: '/plain/dive.mp4',
        bookmarkRef: 'bm-1',
      );
      expect(lease!.path, '/plain/dive.mp4');
      await lease.release();
      expect(platform.released, isEmpty);
    });

    test('an unreadable bookmark with no path is no lease', () async {
      final platform = _Platform(fails: true);
      expect(await leaser(platform)(bookmarkRef: 'bm-1'), isNull);
    });
  });

  // Issue #5546: reads nobody asked for (a grid tile's colour track, a
  // species scan carrying on) must not mount the share a bookmark points at.
  // Playing or sharing a video still may.
  group('mounting a share', () {
    ProviderContainer container(_Platform platform) {
      final c = ProviderContainer(
        overrides: [
          localBookmarkStorageProvider.overrideWithValue(
            _Storage(Uint8List.fromList([1, 2, 3])),
          ),
          localMediaPlatformProvider.overrideWithValue(platform),
          videoBookmarksApplyProvider.overrideWithValue(true),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('a lease the diver asked for may mount it', () async {
      final platform = _Platform();
      final lease = await container(platform).read(videoFileLeaseProvider)(
        bookmarkRef: 'bm-1',
      );
      await lease!.release();
      expect(platform.mayMount, [true]);
    });

    test('access the diver asked for may mount it', () async {
      final platform = _Platform();
      await container(platform).read(videoFileAccessProvider)(
        bookmarkRef: 'bm-1',
        read: reader,
      );
      expect(platform.mayMount, [true]);
    });

    test('a background lease never mounts it', () async {
      final platform = _Platform();
      final lease = await container(
        platform,
      ).read(backgroundVideoFileLeaseProvider)(bookmarkRef: 'bm-1');
      expect(lease!.path, '/scoped/dive.mp4');
      await lease.release();
      expect(platform.mayMount, [false]);
      expect(platform.released, ['lease-1']);
    });

    test(
      'background access never mounts it, and releases after the read',
      () async {
        final platform = _Platform();
        await container(platform).read(backgroundVideoFileAccessProvider)(
          path: '/plain/dive.mp4',
          bookmarkRef: 'bm-1',
          read: reader,
        );
        expect(platform.mayMount, [false]);
        expect(read, ['/scoped/dive.mp4']);
        expect(platform.released, ['lease-1']);
      },
    );

    test('a background bookmark that will not resolve unmounted falls back '
        'to the plain path', () async {
      final platform = _Platform(fails: true);
      await container(platform).read(backgroundVideoFileAccessProvider)(
        path: '/plain/dive.mp4',
        bookmarkRef: 'bm-1',
        read: reader,
      );
      expect(platform.mayMount, [false]);
      expect(read, ['/plain/dive.mp4']);
    });
  });

  group('leaseWithin (issue #5492)', () {
    test('a lease in time is handed over', () async {
      final lease = await leaseWithin(
        Future.value(const VideoFileLease('/scoped/dive.mp4')),
        const Duration(seconds: 1),
      );
      expect(lease!.path, '/scoped/dive.mp4');
    });

    test('a lease that fails after its timeout is only logged', () async {
      final arriving = Completer<VideoFileLease?>();
      await expectLater(
        leaseWithin(arriving.future, const Duration(milliseconds: 10)),
        throwsA(isA<TimeoutException>()),
      );
      // Unhandled, this would fail the test from the zone.
      arriving.completeError(StateError('resolve failed'));
      await pumpEventQueue();
    });

    test('a late lease whose release throws is only logged', () async {
      final arriving = Completer<VideoFileLease?>();
      await expectLater(
        leaseWithin(arriving.future, const Duration(milliseconds: 10)),
        throwsA(isA<TimeoutException>()),
      );
      arriving.complete(
        VideoFileLease(
          '/scoped/dive.mp4',
          release: () async => throw StateError('no session'),
        ),
      );
      await pumpEventQueue();
    });

    test('a lease that arrives late is let go at once', () async {
      final arriving = Completer<VideoFileLease?>();
      final released = <String>[];
      await expectLater(
        leaseWithin(arriving.future, const Duration(milliseconds: 10)),
        throwsA(isA<TimeoutException>()),
      );
      arriving.complete(
        VideoFileLease(
          '/scoped/dive.mp4',
          release: () async => released.add('/scoped/dive.mp4'),
        ),
      );
      await pumpEventQueue();
      expect(released, ['/scoped/dive.mp4']);
    });
  });

  group('a bookmark that never resolves (issue #5492)', () {
    test('reads the plain path once the limit runs out', () async {
      final c = ProviderContainer(
        overrides: [
          videoFileLeaseProvider.overrideWithValue(({
            String? path,
            String? bookmarkRef,
          }) {
            // The share the bookmark points at stopped answering.
            if (bookmarkRef != null) return Completer<VideoFileLease?>().future;
            return Future.value(path == null ? null : VideoFileLease(path));
          }),
          videoFileLeaseTimeoutProvider.overrideWithValue(
            const Duration(milliseconds: 20),
          ),
        ],
      );
      addTearDown(c.dispose);
      final opened = await c.read(videoFileAccessProvider)<String>(
        path: '/cache/copy.mp4',
        bookmarkRef: 'bm-1',
        read: (path) async => 'read:$path',
      );
      expect(opened, 'read:/cache/copy.mp4');
    });
  });
  // Issue #5502: a bookmark that resolves stale is replaced by the fresh one
  // the native resolve minted while it held access.
  group('a stale bookmark', () {
    VideoFileAccess staleAccess(_RecordingStorage storage) {
      final c = ProviderContainer(
        overrides: [
          localBookmarkStorageProvider.overrideWithValue(storage),
          localMediaPlatformProvider.overrideWithValue(_StalePlatform()),
          videoBookmarksApplyProvider.overrideWithValue(true),
        ],
      );
      addTearDown(c.dispose);
      return c.read(videoFileAccessProvider);
    }

    test('is replaced by the fresh one', () async {
      final storage = _RecordingStorage();
      await staleAccess(storage)(bookmarkRef: 'bm-1', read: reader);
      expect(read, ['/scoped/dive.mp4']);
      expect(storage.written, {
        'bm-1': [9, 9],
      });
    });

    test('that cannot be stored still reads the file', () async {
      final storage = _RecordingStorage(failWrites: true);
      await staleAccess(storage)(bookmarkRef: 'bm-1', read: reader);
      expect(read, ['/scoped/dive.mp4']);
    });
  });
}

class _RecordingStorage implements LocalBookmarkStorage {
  _RecordingStorage({this.failWrites = false});
  final bool failWrites;
  final Map<String, Uint8List> written = {};

  @override
  Future<Uint8List?> read(String bookmarkRef) async =>
      Uint8List.fromList([1, 2, 3]);

  @override
  Future<void> write(String bookmarkRef, Uint8List blob) async {
    if (failWrites) throw StateError('keychain locked');
    written[bookmarkRef] = blob;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StalePlatform implements LocalMediaPlatform {
  @override
  Future<ResolvedBookmark> resolveBookmark(
    Uint8List blob, {
    bool mayMount = true,
  }) async => ResolvedBookmark(
    bookmarkRef: 'lease-1',
    filePath: '/scoped/dive.mp4',
    stale: true,
    refreshedBookmark: Uint8List.fromList([9, 9]),
  );

  @override
  Future<void> releaseBookmark(String bookmarkRef) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
