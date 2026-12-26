import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/streaming/video_playback_plan.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';

/// Opens a player for a [VideoPlayback] and reopens it once when a
/// streamed link goes stale (issue #4162).
///
/// A stream tries its candidates in order, the original before the
/// rendition, so a browser that cannot decode the original plays the
/// rendition. A [watch]ed player that fails after it started is reopened
/// from a fresh link at the same position and play state, once: a second
/// failure before playback moves past the resume point moves on to the next
/// candidate, and with none left the caller is told there is nothing.
///
/// Every player it opens, a reopened one included, takes [volume] before it
/// can play, so a muted viewer never plays a moment of sound (issue #4817).
///
/// A file linked through a bookmark is opened through a lease held until
/// [dispose], and a file that does not open within [fileOpenTimeout] fails
/// rather than leaves the viewer waiting (issue #5492).
class VideoPlaybackOpener {
  VideoPlaybackOpener(
    this.playback, {
    required void Function(VideoPlayerController controller) release,
    VideoPlayerController Function(Uri url, Map<String, String> headers)?
    network,
    VideoPlayerController Function(String path)? file,
    double Function()? volume,
    VideoFileLeaser? lease,
    this.fileOpenTimeout = const Duration(seconds: 30),
  }) : _release = release,
       _volume = volume,
       _lease = lease,
       _network =
           network ??
           ((url, headers) => VideoPlayerController.networkUrl(
             url,
             httpHeaders: headers,
             videoPlayerOptions: _options,
           )),
       _file =
           file ??
           ((path) => VideoPlayerController.file(
             File(path),
             videoPlayerOptions: _options,
           ));

  /// Players mix with other audio rather than take it over: a dive video
  /// opens muted, and opening one must not stop the diver's music or podcast
  /// (issue #4817). An unmuted video plays over that audio too.
  static final _options = VideoPlayerOptions(mixWithOthers: true);

  final VideoPlayback playback;
  final void Function(VideoPlayerController controller) _release;
  final VideoPlayerController Function(Uri url, Map<String, String> headers)
  _network;
  final VideoPlayerController Function(String path) _file;

  /// The volume a player opens at, read at each open; null leaves the
  /// player's own default.
  final double Function()? _volume;

  /// Opens a bookmarked file for as long as its player plays; null plays
  /// every file from its plain path.
  final VideoFileLeaser? _lease;

  /// How long a file may take to open, its bookmark's resolve and its
  /// player's initialisation together. A file is on this device
  /// (or a mounted share), so a player that has not opened by then never
  /// will; a stream has no such limit, a slow network being no failure.
  final Duration fileOpenTimeout;

  /// The access the open file's player reads it through, let go on
  /// [dispose].
  VideoFileLease? _held;

  static const _log = LoggerService(
    'VideoPlaybackOpener',
    category: LogCategory.media,
  );

  /// The candidate playing now, its address, and every address still open.
  StreamCandidate? _candidate;
  Uri? _url;
  final List<(StreamCandidate, Uri)> _open = [];

  /// The version of a stream playing now; null for a file, and before one
  /// has opened.
  StreamCandidate? get playing => _candidate;

  /// Where the last reopen resumed; null when none is pending proof.
  Duration? _resumedAt;

  /// The player [watch] follows, and its listener.
  VideoPlayerController? _watched;
  VoidCallback? _onWatchedValue;

  /// Where the watched player last was, and whether it was playing, from
  /// its last value without an error. An error replaces a controller's
  /// whole value (`VideoPlayerValue.erroneous`: position zero, paused), so
  /// the failed player itself no longer knows. Null when none has been
  /// watched.
  ({Duration at, bool play})? get lastSeen => _lastSeen;
  ({Duration at, bool play})? _lastSeen;

  /// Completed by [dispose]: an address that arrives afterwards is let go at
  /// once, and a player still opening is waited for no longer.
  final _gone = Completer<void>();
  bool get _disposed => _gone.isCompleted;

  /// An initialised player, or the last candidate's error. Throws as soon as
  /// this is disposed, with the player it was opening released.
  Future<VideoPlayerController> open() async {
    switch (playback) {
      case FilePlayback(:final path, :final bookmarkRef):
        final leaser = _lease;
        // One limit for the whole open, the bookmark's resolve included: it
        // touches the volume, which a share that dropped can leave waiting.
        final elapsed = clock.stopwatch()..start();
        final lease = bookmarkRef == null || leaser == null
            ? null
            : await leaseWithin(
                leaser(path: path, bookmarkRef: bookmarkRef),
                fileOpenTimeout,
              );
        final left = fileOpenTimeout - elapsed.elapsed;
        final controller = _file(lease?.path ?? path);
        try {
          await _initialize(
            controller,
            timeout: left.isNegative ? Duration.zero : left,
          );
        } on Object {
          _release(controller);
          if (lease != null) _letGo(lease);
          rethrow;
        }
        if (lease != null) {
          // After dispose the caller releases the player at once, so its
          // access goes with it.
          if (_disposed) {
            _letGo(lease);
          } else {
            _held = lease;
          }
        }
        return controller;
      case StreamPlayback(:final candidates):
        Object? lastError;
        StackTrace? lastStack;
        for (final candidate in candidates) {
          try {
            return await _openCandidate(candidate);
          } on Object catch (e, stack) {
            // Left: no other version is wanted either.
            if (_disposed) rethrow;
            lastError = e;
            lastStack = stack;
          }
        }
        if (lastError != null) {
          Error.throwWithStackTrace(lastError, lastStack!);
        }
        throw StateError('a stream with no candidates');
      case NoPlayback():
        throw StateError('nothing to open');
    }
  }

  /// Follows [controller], a streamed player, until [dispose]: when it
  /// fails, it is reopened as [reopenAfterError] says and [onReplaced] gets
  /// the new player, which is followed in turn, or null when none could be
  /// opened. The failed player is released once [onReplaced] returns; after
  /// [dispose], [onReplaced]'s own included, it is the caller's, and a
  /// player reopened too late is released here.
  ///
  /// A file has no link to go stale, so it is followed only when
  /// [followFile]: its failure then gives [onReplaced] null, for a caller
  /// with something else to play.
  void watch(
    VideoPlayerController controller, {
    required void Function(VideoPlayerController? next) onReplaced,
    bool followFile = false,
  }) {
    if (_disposed || !(followFile || playback is StreamPlayback)) return;
    _unwatch();
    void onValue() {
      final value = controller.value;
      if (!value.hasError) {
        _lastSeen = (at: value.position, play: value.isPlaying);
        return;
      }
      _unwatch();
      unawaited(_replace(controller, onReplaced));
    }

    _watched = controller;
    _onWatchedValue = onValue;
    controller.addListener(onValue);
    // A player can fail before anyone listens: during a reopen's seek or
    // play. Its value already says so, and no later change would.
    onValue();
  }

  /// A new player for what [failed] was playing, at its position and play
  /// state: the same candidate from a fresh address, or, when it failed
  /// again before playing past the last resume point (it will not decode),
  /// the next candidate, as it does when it no longer opens at all. Null
  /// when there is none left or the video is not streamed. The caller
  /// releases [failed].
  Future<VideoPlayerController?> reopenAfterError(
    VideoPlayerController failed,
  ) async {
    final current = _candidate;
    if (current == null) return null;
    final value = failed.value;
    final (at: position, play: wasPlaying) = value.hasError
        ? _lastSeen ?? (at: Duration.zero, play: false)
        : (at: value.position, play: value.isPlaying);
    final resumedAt = _resumedAt;
    StreamCandidate? candidate = resumedAt != null && position <= resumedAt
        ? _after(current)
        : current;
    if (candidate == null) return null;
    final stale = _url;
    // One that no longer opens leads to the next: a video that was playing
    // is not lost while another version of it plays.
    late final VideoPlayerController controller;
    while (true) {
      try {
        controller = await _openCandidate(candidate!);
        break;
      } on Object {
        final next = _disposed ? null : _after(candidate!);
        if (next == null) rethrow;
        candidate = next;
      }
    }
    if (stale != null) _close(current, stale);
    try {
      await controller.seekTo(position);
      if (wasPlaying) await controller.play();
    } on Object {
      // Never handed over, so nobody else would let it go.
      _release(controller);
      final opened = _url;
      if (opened != null) _close(candidate, opened);
      _url = null;
      rethrow;
    }
    _resumedAt = position;
    return controller;
  }

  /// Lets go of every address still open (relay tickets), stops following
  /// the watched player, and ends an [open] or a reopen under way.
  void dispose() {
    if (!_disposed) _gone.complete();
    _unwatch();
    final held = _held;
    _held = null;
    if (held != null) _letGo(held);
    for (final (candidate, url) in List.of(_open)) {
      _close(candidate, url);
    }
  }

  Future<void> _replace(
    VideoPlayerController failed,
    void Function(VideoPlayerController? next) onReplaced,
  ) async {
    VideoPlayerController? next;
    try {
      next = await reopenAfterError(failed);
    } on Object catch (e, stackTrace) {
      if (!_disposed) {
        _log.warning(
          'A streamed video could not be reopened',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }
    if (_disposed) {
      // The caller let go meanwhile and releases [failed] itself.
      if (next != null) _release(next);
      return;
    }
    onReplaced(next);
    if (_disposed) return;
    _release(failed);
    if (next != null) watch(next, onReplaced: onReplaced);
  }

  void _unwatch() {
    final watched = _watched;
    final onValue = _onWatchedValue;
    if (watched != null && onValue != null) watched.removeListener(onValue);
    _watched = null;
    _onWatchedValue = null;
  }

  Future<VideoPlayerController> _openCandidate(
    StreamCandidate candidate,
  ) async {
    final url = await candidate.open();
    if (_disposed) {
      candidate.close(url);
      throw StateError('the opener was disposed');
    }
    _open.add((candidate, url));
    final controller = _network(url, candidate.headers);
    try {
      await _initialize(controller);
    } on Object {
      _release(controller);
      _close(candidate, url);
      rethrow;
    }
    _candidate = candidate;
    _url = url;
    return controller;
  }

  /// Lets go of a file's access without waiting on it, logging a failure.
  void _letGo(VideoFileLease lease) {
    unawaited(
      lease.release().catchError((Object e, StackTrace stackTrace) {
        _log.warning(
          'A video file\'s access could not be released',
          error: e,
          stackTrace: stackTrace,
        );
      }),
    );
  }

  /// Initialises [controller] and gives it the opening volume, before
  /// anything can play it; a [timeout] bounds the initialisation. Throws at
  /// once when this is disposed meanwhile: a slow stream would go on loading
  /// until it was ready, and a player released before that never says so.
  Future<void> _initialize(
    VideoPlayerController controller, {
    Duration? timeout,
  }) async {
    final ready = Future.any<void>([
      controller.initialize(),
      _gone.future.then((_) => throw StateError('the opener was disposed')),
    ]);
    await (timeout == null ? ready : ready.timeout(timeout));
    final volume = _volume;
    if (volume != null) await controller.setVolume(volume());
  }

  /// The candidate after [candidate], or null when it is the last.
  StreamCandidate? _after(StreamCandidate candidate) {
    final playback = this.playback;
    if (playback is! StreamPlayback) return null;
    final index = playback.candidates.indexOf(candidate);
    return index >= 0 && index + 1 < playback.candidates.length
        ? playback.candidates[index + 1]
        : null;
  }

  /// Closes [url] unless it is closed already: [dispose] closes one whose
  /// player is still opening, and so does that player's failure after it.
  void _close(StreamCandidate candidate, Uri url) {
    final index = _open.indexWhere((entry) => entry.$2 == url);
    if (index < 0) return;
    _open.removeAt(index);
    candidate.close(url);
  }
}
