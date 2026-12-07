import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/media_streaming.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/features/media/data/resolvers/media_store_resolver.dart';
import 'package:submersion/features/media/data/streaming/media_stream_relay.dart';
import 'package:submersion/features/media/data/streaming/video_playback_plan.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/media_stream_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/features/media/presentation/providers/video_playback_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

final _video = MediaItem(
  id: 'm1',
  mediaType: MediaType.video,
  takenAt: DateTime.utc(2026, 6, 9),
  createdAt: DateTime.utc(2026, 6, 9),
  updatedAt: DateTime.utc(2026, 6, 9),
  originalFilename: 'clip.mp4',
  contentHash:
      'abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789',
  remoteUploadedAt: DateTime.utc(2026, 6, 9),
);

class _LinkStore implements MediaObjectStore, DirectLinkStore {
  /// Keys a HEAD finds; empty unless a test fills it.
  final Set<String> held = {};

  @override
  Future<StoreObjectInfo?> head(String key) async => held.contains(key)
      ? StoreObjectInfo(key: key, lastModified: DateTime.utc(2026, 7, 1))
      : null;

  @override
  Future<DirectLink> directLink(String key, {bool fresh = false}) async =>
      DirectLink(
        url: Uri.parse('https://s3.test/$key'),
        expiresAt: DateTime.utc(2026, 6, 9, 18),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  ProviderContainer containerWith(List overrides) {
    final container = ProviderContainer(overrides: [...overrides]);
    addTearDown(container.dispose);
    return container;
  }

  test('outside a browser a found file plays from its path', () async {
    final container = containerWith([
      resolvedFilePathProvider(_video).overrideWith((ref) async => '/v.mp4'),
    ]);
    final plan = await container.read(videoPlaybackProvider(_video).future);
    expect((plan as FilePlayback).path, '/v.mp4');
  });

  group('a row linked through a bookmark (issue #5492)', () {
    // The sandboxed macOS build may stat a linked file by its path after a
    // relaunch but not open it, and an iOS row keeps no path at all: the
    // player is given the file the bookmark opens.
    final linked = _video.copyWith(
      localPath: '/Users/diver/Desktop/clip.mp4',
      bookmarkRef: 'bm-1',
    );

    late String scoped;
    late List<String> released;

    setUp(() {
      final dir = Directory.systemTemp.createTempSync('bookmarked_video');
      addTearDown(() => dir.deleteSync(recursive: true));
      scoped = p.join(dir.path, 'clip.mp4');
      File(scoped).writeAsBytesSync([0, 0, 0, 24]);
      released = [];
    });

    /// A lease on [leaseTo] for the row's bookmark, recording its release;
    /// none when [leaseTo] is null (the bookmark did not resolve). No media
    /// store is attached, so a copy off this device is none.
    ProviderContainer linkedContainer({
      String? leaseTo,
      String? found,
      List extra = const [],
    }) {
      return containerWith([
        ...extra,
        mediaStoreRuntimeProvider.overrideWith((ref) async => null),
        videoBookmarksApplyProvider.overrideWithValue(true),
        videoFileLeaseProvider.overrideWithValue(({
          String? path,
          String? bookmarkRef,
        }) async {
          if (leaseTo == null || bookmarkRef != 'bm-1') return null;
          return VideoFileLease(
            leaseTo,
            release: () async => released.add(leaseTo),
          );
        }),
        resolvedFilePathProvider(linked).overrideWith((ref) async => found),
      ]);
    }

    test('plays the file its bookmark opens, and says so', () async {
      final container = linkedContainer(
        leaseTo: scoped,
        found: linked.localPath,
      );
      final plan = await container.read(videoPlaybackProvider(linked).future);
      final file = plan as FilePlayback;
      expect(file.path, scoped);
      expect(file.bookmarkRef, 'bm-1');
      // Only probed here: the player takes its own access for as long as
      // it holds the file.
      expect(released, [scoped]);
    });

    test('a bookmark that does not resolve plays as before', () async {
      final container = linkedContainer(leaseTo: null, found: '/found.mp4');
      final plan = await container.read(videoPlaybackProvider(linked).future);
      final file = plan as FilePlayback;
      expect(file.path, '/found.mp4');
      expect(file.bookmarkRef, isNull);
    });

    test('a bookmarked file that does not open plays as before', () async {
      final gone = p.join(p.dirname(scoped), 'gone.mp4');
      final container = linkedContainer(leaseTo: gone, found: '/store.mp4');
      final plan = await container.read(videoPlaybackProvider(linked).future);
      expect((plan as FilePlayback).path, '/store.mp4');
      expect(released, [gone]);
    });

    test('a bookmarked file that never answers skips its plain path', () async {
      // A share that dropped can leave an open waiting for good, and the
      // plain path is on the same share: only a copy off it is tried.
      final container = linkedContainer(
        leaseTo: scoped,
        found: '/store.mp4',
        extra: [
          videoFileProbeProvider.overrideWithValue(
            (_) => Completer<void>().future,
          ),
          videoFileProbeTimeoutProvider.overrideWithValue(
            const Duration(milliseconds: 20),
          ),
        ],
      );
      final plan = await container.read(videoPlaybackProvider(linked).future);
      expect((plan as NoPlayback).reason, NoPlaybackReason.notFound);
      // Let go at the timeout, not left to a read that may never answer.
      expect(released, [scoped]);
    });

    test('a probe still running is waited on by the next open', () async {
      var probes = 0;
      final container = linkedContainer(
        leaseTo: scoped,
        found: '/store.mp4',
        extra: [
          videoFileProbeProvider.overrideWithValue((_) {
            probes++;
            return Completer<void>().future;
          }),
          videoFileProbeTimeoutProvider.overrideWithValue(
            const Duration(milliseconds: 20),
          ),
        ],
      );
      await container.read(videoPlaybackProvider(linked).future);
      await pumpEventQueue();
      await container.read(videoPlaybackProvider(linked).future);
      expect(probes, 1);
      // Each open let go of its own access when it gave up.
      expect(released, [scoped, scoped]);
    });

    test('a bookmark that never resolves skips its plain path', () async {
      final container = containerWith([
        mediaStoreRuntimeProvider.overrideWith((ref) async => null),
        videoBookmarksApplyProvider.overrideWithValue(true),
        videoFileLeaseProvider.overrideWithValue(
          ({String? path, String? bookmarkRef}) =>
              Completer<VideoFileLease?>().future,
        ),
        videoFileProbeTimeoutProvider.overrideWithValue(
          const Duration(milliseconds: 20),
        ),
        resolvedFilePathProvider(
          linked,
        ).overrideWith((ref) async => linked.localPath),
      ]);
      final plan = await container.read(videoPlaybackProvider(linked).future);
      expect((plan as NoPlayback).reason, NoPlaybackReason.notFound);
    });

    test('a probe access that will not release still plays', () async {
      final container = containerWith([
        videoBookmarksApplyProvider.overrideWithValue(true),
        videoFileLeaseProvider.overrideWithValue(
          ({String? path, String? bookmarkRef}) async => VideoFileLease(
            scoped,
            release: () async => throw StateError('no session'),
          ),
        ),
        resolvedFilePathProvider(linked).overrideWith((ref) async => null),
      ]);
      final plan = await container.read(videoPlaybackProvider(linked).future);
      expect((plan as FilePlayback).path, scoped);
    });

    test('where bookmarks do not apply the path plays as before', () async {
      final here = linked.copyWith(localPath: scoped);
      final container = containerWith([
        videoBookmarksApplyProvider.overrideWithValue(false),
        videoFileLeaseProvider.overrideWithValue(
          ({String? path, String? bookmarkRef}) =>
              throw StateError('no bookmark here'),
        ),
        resolvedFilePathProvider(here).overrideWith((ref) async => scoped),
      ]);
      final plan = await container.read(videoPlaybackProvider(here).future);
      expect((plan as FilePlayback).path, scoped);
    });

    test('a linked file that stats but does not open is not played', () async {
      // A row whose bookmark is not on this device: the sandbox lets the
      // app stat its path but not open it, so another copy is looked for.
      final here = linked.copyWith(localPath: scoped);
      final container = containerWith([
        mediaStoreRuntimeProvider.overrideWith((ref) async => null),
        videoBookmarksApplyProvider.overrideWithValue(true),
        videoFileLeaseProvider.overrideWithValue(
          ({String? path, String? bookmarkRef}) async => null,
        ),
        videoFileProbeProvider.overrideWithValue(
          (path) async => throw FileSystemException('denied', path),
        ),
        resolvedFilePathProvider(here).overrideWith((ref) async => scoped),
      ]);
      await expectLater(
        container.read(videoPlaybackProvider(here).future),
        completion(
          isA<NoPlayback>().having(
            (p) => p.reason,
            'reason',
            NoPlaybackReason.notFound,
          ),
        ),
      );
    });
  });

  test('outside a browser no file is not found', () async {
    final container = containerWith([
      resolvedFilePathProvider(_video).overrideWith((ref) async => null),
    ]);
    final plan = await container.read(videoPlaybackProvider(_video).future);
    expect((plan as NoPlayback).reason, NoPlaybackReason.notFound);
  });

  test(
    'in a browser a row with no stamps plays what the store holds',
    () async {
      // Its upload facts have not reached this browser yet.
      final unstamped = _video.copyWith(remoteUploadedAt: null);
      final store = _LinkStore()
        ..held.add(StoreKeys.objectKey(_video.contentHash!, extension: 'mp4'));
      final container = containerWith([
        deviceCapabilitiesProvider.overrideWithValue(DeviceCapabilities.web),
        mediaStreamRelayProvider.overrideWith((ref) async => null),
        mediaStoreRuntimeProvider.overrideWith(
          (ref) async => MediaStoreRuntime(
            storeId: 's1',
            store: store,
            resolver: MediaStoreResolver.inMemory(store: store),
          ),
        ),
      ]);
      final plan = await container.read(
        videoPlaybackProvider(unstamped).future,
      );
      final candidates = (plan as StreamPlayback).candidates;
      expect(candidates.map((c) => c.tier), [ServedTier.original]);
    },
  );

  test('in a browser the store streams it', () async {
    final store = _LinkStore();
    final container = containerWith([
      deviceCapabilitiesProvider.overrideWithValue(DeviceCapabilities.web),
      mediaStreamRelayProvider.overrideWith((ref) async => null),
      mediaStoreRuntimeProvider.overrideWith(
        (ref) async => MediaStoreRuntime(
          storeId: 's1',
          store: store,
          resolver: MediaStoreResolver.inMemory(store: store),
        ),
      ),
    ]);
    final plan = await container.read(videoPlaybackProvider(_video).future);
    final url = await (plan as StreamPlayback).candidates.single.open();
    expect(url.host, 's3.test');
  });

  test('in a browser with no store attached it is not found', () async {
    final container = containerWith([
      deviceCapabilitiesProvider.overrideWithValue(DeviceCapabilities.web),
      mediaStreamRelayProvider.overrideWith((ref) async => null),
      mediaStoreRuntimeProvider.overrideWith((ref) async => null),
    ]);
    final plan = await container.read(videoPlaybackProvider(_video).future);
    expect((plan as NoPlayback).reason, NoPlaybackReason.notFound);
  });

  test(
    'in a browser an S3 video does not wait for the stream worker',
    () async {
      // A worker that never starts (an uncontrolled page) must not hold up
      // stores that never use it.
      final store = _LinkStore();
      final container = containerWith([
        deviceCapabilitiesProvider.overrideWithValue(DeviceCapabilities.web),
        mediaStreamRelayProvider.overrideWith(
          (ref) => Completer<MediaStreamRelay?>().future,
        ),
        mediaStoreRuntimeProvider.overrideWith(
          (ref) async => MediaStoreRuntime(
            storeId: 's1',
            store: store,
            resolver: MediaStoreResolver.inMemory(store: store),
          ),
        ),
      ]);
      final plan = await container
          .read(videoPlaybackProvider(_video).future)
          .timeout(const Duration(seconds: 5));
      expect(plan, isA<StreamPlayback>());
    },
  );
}
