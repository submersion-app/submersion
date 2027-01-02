import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/media_store/media_streaming.dart';
import 'package:submersion/features/media/data/resolvers/local_file_resolver.dart'
    show kLocalResolveConcurrency;
import 'package:submersion/features/media/data/services/single_flight.dart';
import 'package:submersion/features/media/data/streaming/video_playback_plan.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_stream_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/features/media/presentation/providers/video_version_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

const _log = LoggerService('VideoPlayback', category: LogCategory.media);

/// The copies of each video that [videoPlaybackProvider] holds a playback
/// for now, by media id (issue #4958).
///
/// The playback is keyed by the whole item, and an item's copy changes
/// while it plays: the Media library's items arrive without their dive
/// enrichment, which the viewer fills in, and any write to the row moves
/// its update time. The fish scan asks with the copy on screen, so it
/// finds the player's playback here rather than under that exact key.
class LiveVideoPlaybacks {
  /// Replaced whole on every change, never changed in place.
  var _live = const <String, List<MediaItem>>{};

  void _add(MediaItem item) => _live = {
    ..._live,
    item.id: List.unmodifiable([...?_live[item.id], item]),
  };

  void _remove(MediaItem item) {
    final rest = [
      for (final copy in _live[item.id] ?? const <MediaItem>[])
        if (copy != item) copy,
    ];
    _live = {
      for (final MapEntry(:key, :value) in _live.entries)
        if (key != item.id) key: value,
      if (rest.isNotEmpty) item.id: List.unmodifiable(rest),
    };
  }

  /// The copies of the video [mediaId] with a playback held now, the most
  /// recently resolved last.
  List<MediaItem> of(String mediaId) => _live[mediaId] ?? const <MediaItem>[];
}

/// How long [videoPlaybackProvider] waits on a video's own file before it
/// plays another copy (issue #5492): resolving a bookmark and reading the
/// first byte share this one limit, since either can wait for good on a
/// share that dropped without unmounting.
final videoFileProbeTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 30),
);

/// Reads a video file's first byte, throwing a [FileSystemException] when
/// the file does not open: a sandbox may let the app stat a file it will
/// not open.
final videoFileProbeProvider = Provider<Future<void> Function(String)>(
  (ref) =>
      (path) => File(path).openRead(0, 1).drain<void>(),
);

/// One probe per video file at a time: dart:io cannot cancel an open
/// blocked on a share, so a probe that ran out of time keeps running, and
/// the next open of that file waits on it rather than adding another. At
/// most [kLocalResolveConcurrency] run at once, whatever the files, as in
/// `LocalFileResolver`.
final videoFileProbesProvider = Provider<SingleFlight<void>>(
  (ref) => SingleFlight<void>(maxRunning: kLocalResolveConcurrency),
);

final liveVideoPlaybacksProvider = Provider<LiveVideoPlaybacks>(
  (ref) => LiveVideoPlaybacks(),
);

/// How [MediaItem] plays here (issue #4162): from a file in the installed
/// apps, streamed from the media store in a browser.
///
/// Disposes once answered, as [resolvedFilePathProvider] does: a stream's
/// links are opened by the player, fresh each time, so nothing here goes
/// stale, but the next open should ask again all the same.
final videoPlaybackProvider = FutureProvider.family<VideoPlayback, MediaItem>(
  (ref, item) async {
    // Listed while it exists, for a reader asking with a later copy.
    final live = ref.read(liveVideoPlaybacksProvider).._add(item);
    ref.onDispose(() => live._remove(item));
    final resolving = ref.keepAlive();
    try {
      // Watches the diver's choice of version, so switching asks again.
      final version = await ref.watch(playVersionProvider(item).future);
      // An Immich video streams from its server; nothing is downloaded.
      final immich = await immichStreamPlayback(ref, item, version: version);
      if (immich != null) return immich;
      if (!ref.watch(deviceCapabilitiesProvider).isBrowser) {
        if (version == VideoVersion.original) {
          final original = await _originalFile(ref, item);
          if (original != null) return FilePlayback(original);
          // Switched back while it downloaded: this answer is dropped, and
          // the one that replaced it finds the smaller copy.
          if (!ref.mounted) return const NoPlayback(NoPlaybackReason.notFound);
        }
        return switch (await _bookmarkedPlayback(ref, item)) {
          _Opened(:final playback) => playback,
          // The share it is on: the plain path would wait on it again.
          _OutOfReach() => _fileOrNone(await offDeviceFilePath(ref, item)),
          _NotOpened() => await _plainFilePlayback(ref, item),
        };
      }
      final runtime = await ref.watch(mediaStoreRuntimeProvider.future);
      if (runtime == null) return const NoPlayback(NoPlaybackReason.notFound);
      final store = runtime.store;
      // Only a store read a range at a time streams through the worker; an
      // S3 or Dropbox video never waits on it starting.
      final relay = store is RangeReadStore && store is! DirectLinkStore
          ? await ref.watch(mediaStreamRelayProvider.future)
          : null;
      return planStoreVideo(
        await withProbedStamps(item, store: store),
        store: store,
        relay: relay,
      );
    } finally {
      resolving.close();
    }
  },
  isAutoDispose: true,
  retry: (_, _) => null,
);

/// The playback the player holds for [item], once it is known; null when the
/// player is downloading the video's original first, which can take as long
/// as several GB do (issue #6158). For a reader that must not wait for that:
/// it asks again once the player has opened.
Future<VideoPlayback?> playbackUnlessDownloading(Ref ref, MediaItem item) {
  final playback = ref.read(videoPlaybackProvider(item).future);
  if (!hasPlayableOriginal(item)) return playback;
  final original = networkVideoUrl(item, original: true)!;
  final cache = ref.read(networkVideoCacheProvider);
  final downloading = Completer<VideoPlayback?>();
  void look() {
    if (!downloading.isCompleted && cache.isDownloading(original)) {
      downloading.complete(null);
    }
  }

  final changes = cache.changes.listen((_) => look());
  look();
  return Future.any([
    playback,
    downloading.future,
  ]).whenComplete(() => unawaited(changes.cancel()));
}

/// The original of a shared album's video, downloaded to play from disk;
/// null when it could not be fetched, and the conversion plays instead.
Future<String?> _originalFile(Ref ref, MediaItem item) async {
  final url = networkVideoUrl(item, original: true);
  return url == null ? null : ref.read(networkVideoCacheProvider).fileFor(url);
}

/// What a row's security-scoped bookmark gave.
sealed class _Bookmarked {
  const _Bookmarked();
}

/// Its file opens, and plays through the bookmark.
class _Opened extends _Bookmarked {
  const _Opened(this.playback);

  final FilePlayback playback;
}

/// No bookmark here, or its file did not open.
class _NotOpened extends _Bookmarked {
  const _NotOpened();
}

/// The bookmark or its file did not answer in time: the volume it is on is
/// out of reach.
class _OutOfReach extends _Bookmarked {
  const _OutOfReach();
}

/// A row linked through a security-scoped bookmark (iOS, macOS) plays the
/// file its bookmark opens (issue #5492), ahead of any other copy: the
/// sandboxed macOS build may stat a linked file by its path after a relaunch
/// but not open it, and an iOS row keeps no path at all. The file is opened
/// here only to prove it reads; the player takes its own access to it for
/// as long as it plays, and the probe's is let go when it ends, a timeout
/// included.
Future<_Bookmarked> _bookmarkedPlayback(Ref ref, MediaItem item) async {
  final bookmark = item.bookmarkRef;
  if (bookmark == null ||
      bookmark.isEmpty ||
      !ref.watch(videoBookmarksApplyProvider)) {
    return const _NotOpened();
  }
  final timeout = ref.read(videoFileProbeTimeoutProvider);
  final elapsed = clock.stopwatch()..start();
  final VideoFileLease? lease;
  try {
    lease = await leaseWithin(
      ref.read(videoFileLeaseProvider)(bookmarkRef: bookmark),
      timeout,
    );
  } on TimeoutException {
    _log.warning('A bookmarked video did not resolve in time: ${item.id}');
    return const _OutOfReach();
  }
  if (lease == null) return const _NotOpened();
  try {
    return switch (await _reads(ref, lease.path, timeout - elapsed.elapsed)) {
      true => _Opened(FilePlayback(lease.path, bookmarkRef: bookmark)),
      false => const _NotOpened(),
      null => const _OutOfReach(),
    };
  } finally {
    try {
      await lease.release();
    } on Object catch (e, stackTrace) {
      // A failed release must not cost the diver the video.
      _log.warning(
        'A bookmarked video\'s probe access could not be released',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }
}

/// The file [resolvedFilePathProvider] finds. The row's own linked file
/// must also open within what is left of [videoFileProbeTimeoutProvider]'s
/// limit: a sandbox may stat a file it will not open (a row whose bookmark
/// is not on this device), and then the network or store copy plays rather
/// than a file the player cannot open (issue #5492).
Future<VideoPlayback> _plainFilePlayback(Ref ref, MediaItem item) async {
  final elapsed = clock.stopwatch()..start();
  final path = await ref.watch(resolvedFilePathProvider(item).future);
  if (path == null || path != item.localPath) return _fileOrNone(path);
  final left = ref.read(videoFileProbeTimeoutProvider) - elapsed.elapsed;
  final reads = await _reads(ref, path, left);
  if (reads == true) return FilePlayback(path);
  // A timeout is logged by _reads; false is a file the sandbox will not open.
  if (reads == false) {
    _log.warning('A linked video does not open here: ${item.id}');
  }
  return _fileOrNone(await offDeviceFilePath(ref, item));
}

/// Whether [path]'s first byte reads within [timeout]: false when the file
/// does not open, null when it did not answer in time.
Future<bool?> _reads(Ref ref, String path, Duration timeout) async {
  final probe = ref.read(videoFileProbeProvider);
  try {
    await ref
        .read(videoFileProbesProvider)
        .run(path, () => probe(path))
        .timeout(timeout.isNegative ? Duration.zero : timeout);
    return true;
  } on FileSystemException {
    return false;
  } on TimeoutException {
    _log.warning('A video file did not open in time: "$path"');
    return null;
  }
}

VideoPlayback _fileOrNone(String? path) => path == null
    ? const NoPlayback(NoPlaybackReason.notFound)
    : FilePlayback(path);
