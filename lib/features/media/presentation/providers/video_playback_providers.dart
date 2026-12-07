import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/media_store/media_streaming.dart';
import 'package:submersion/features/media/data/services/single_flight.dart';
import 'package:submersion/features/media/data/streaming/video_playback_plan.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/media_stream_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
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

/// How long [videoPlaybackProvider] waits for a bookmarked video's first
/// byte before it plays the row from wherever it did before (issue #5492).
final bookmarkedVideoProbeTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 30),
);

/// Reads a bookmarked video's first byte, throwing a [FileSystemException]
/// when the file does not open.
/// One probe per bookmarked file at a time: dart:io cannot cancel an open
/// blocked on a share, so a probe that ran out of time keeps running, and
/// the next open of that file waits on it rather than adding another.
final bookmarkedVideoProbesProvider = Provider<SingleFlight<void>>(
  (ref) => SingleFlight<void>(),
);

final bookmarkedVideoProbeProvider = Provider<Future<void> Function(String)>(
  (ref) =>
      (path) => File(path).openRead(0, 1).drain<void>(),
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
      if (!ref.watch(deviceCapabilitiesProvider).isBrowser) {
        final bookmarked = await _bookmarkedPlayback(ref, item);
        if (bookmarked != null) return bookmarked;
        final path = await ref.watch(resolvedFilePathProvider(item).future);
        return path == null
            ? const NoPlayback(NoPlaybackReason.notFound)
            : FilePlayback(path);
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

/// A row linked through a security-scoped bookmark (iOS, macOS) plays the
/// file its bookmark opens (issue #5492), ahead of any other copy: the
/// sandboxed macOS build may stat a linked file by its path after a relaunch
/// but not open it, and an iOS row keeps no path at all. The file is opened
/// here only to prove it reads; the player takes its own access to it for
/// as long as it plays.
///
/// Null when there is no bookmark, or its file does not open, so the row
/// plays from wherever it did before. Resolving the bookmark and reading its
/// first byte share one time limit, since either can wait on a share that
/// dropped; the probe's access is let go when it ends, a timeout included.
Future<FilePlayback?> _bookmarkedPlayback(Ref ref, MediaItem item) async {
  final bookmark = item.bookmarkRef;
  if (bookmark == null ||
      bookmark.isEmpty ||
      !ref.watch(videoBookmarksApplyProvider)) {
    return null;
  }
  final timeout = ref.read(bookmarkedVideoProbeTimeoutProvider);
  final probe = ref.read(bookmarkedVideoProbeProvider);
  final elapsed = clock.stopwatch()..start();
  final VideoFileLease? lease;
  try {
    lease = await leaseWithin(
      ref.read(videoFileLeaseProvider)(bookmarkRef: bookmark),
      timeout,
    );
  } on TimeoutException {
    _log.warning('A bookmarked video did not resolve in time: ${item.id}');
    return null;
  }
  if (lease == null) return null;
  try {
    final left = timeout - elapsed.elapsed;
    final path = lease.path;
    await ref
        .read(bookmarkedVideoProbesProvider)
        .run(path, () => probe(path))
        .timeout(left.isNegative ? Duration.zero : left);
    return FilePlayback(lease.path, bookmarkRef: bookmark);
  } on FileSystemException {
    return null;
  } on TimeoutException {
    _log.warning('A bookmarked video did not open in time: ${item.id}');
    return null;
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
