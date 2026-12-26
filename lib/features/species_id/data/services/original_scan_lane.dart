import 'dart:async';

import 'package:flutter_riverpod/legacy.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/species_id/data/services/scan_video_downloads.dart';
import 'package:submersion/features/species_id/domain/entities/original_scan_state.dart';

/// The scan service, as [OriginalScanLane] uses it.
abstract interface class OriginalScanTarget {
  /// The original of [mediaId] was asked for: nothing scans its smaller
  /// copy meanwhile.
  void awaitOriginal(String mediaId);

  /// The original of [mediaId] is not coming.
  void originalAbandoned(String mediaId);

  /// Whether a scan of the original of [mediaId] runs or waits, one the
  /// lane did not ask for included.
  bool scansOriginal(String mediaId);

  /// Scans the original of [item], now on this device. Completes once
  /// nothing reads it any more, on screen or in the background; false when
  /// this device could not decode it.
  Future<bool> scan(
    MediaItem item, {
    GeoPoint? location,
    required bool again,
    required bool onScreen,
  });
}

/// One original asked for, in the logbook open then.
class _Ask {
  _Ask(this.item, this.location, this.logbook, {required this.again});

  final MediaItem item;
  final GeoPoint? location;
  final int logbook;
  final bool again;
  final done = Completer<void>();
}

/// Downloads the originals the diver asked to have scanned, one at a time
/// in the order asked for, and hands each to the scan service once it is
/// here (issue #6158). Outside that service's queue, so a download of
/// several GB holds up no other photo, video or run. It goes on when the
/// diver leaves the video, for as long as the app is open.
///
/// The state holds each video on its way, or whose original could not be
/// downloaded or read, by media id.
class OriginalScanLane extends StateNotifier<Map<String, OriginalScanState>> {
  OriginalScanLane({
    required OriginalScanTarget target,
    required ScanVideoDownloads downloads,
    required Future<bool> Function(MediaItem item) isHere,
    required Future<ScanVideoSource> Function(MediaItem item) open,
    required String Function(MediaItem item) extensionOf,
    required Future<bool> Function(String mediaId) stillHere,
    required int Function() databaseGeneration,
  }) : _target = target,
       _downloads = downloads,
       _isHere = isHere,
       _open = open,
       _extensionOf = extensionOf,
       _stillHere = stillHere,
       _databaseGeneration = databaseGeneration,
       super(const {}) {
    _downloads.inUse = (id) =>
        _asks.containsKey(id) ||
        _scanning.contains(id) ||
        _target.scansOriginal(id);
    _progress = _downloads.changes.listen((_) => _tellProgress());
  }

  final OriginalScanTarget _target;
  final ScanVideoDownloads _downloads;

  /// Whether the original is on this device already. One the player is
  /// downloading is waited for, so this can take long.
  final Future<bool> Function(MediaItem) _isHere;
  final Future<ScanVideoSource> Function(MediaItem) _open;
  final String Function(MediaItem) _extensionOf;

  /// Whether the open logbook still has the video.
  final Future<bool> Function(String mediaId) _stillHere;
  final int Function() _databaseGeneration;
  late final StreamSubscription<void> _progress;
  final _log = LoggerService.forClass(OriginalScanLane);

  /// Those not handed over yet, in the order asked for.
  final _asks = <String, _Ask>{};

  /// The one being fetched. Kept apart from [_asks], so one stopped and
  /// asked for again is not taken for the one before.
  _Ask? _fetching;

  /// Originals here whose scan is not over.
  final _scanning = <String>{};

  /// How many originals wait for their scans before no other is fetched:
  /// each can be several GB.
  static const _waitingAtMost = 2;

  final _onScreen = <String, int>{};

  /// The viewer shows the video [mediaId]: its scan runs there rather than
  /// in the background.
  void shown(String mediaId) =>
      _onScreen.update(mediaId, (n) => n + 1, ifAbsent: () => 1);

  /// A viewer that showed [mediaId] no longer does.
  void hidden(String mediaId) {
    final left = (_onScreen[mediaId] ?? 1) - 1;
    if (left > 0) {
      _onScreen[mediaId] = left;
    } else {
      _onScreen.remove(mediaId);
    }
  }

  /// Has the original of [item] scanned once it is here, from the start
  /// when [again]. One already on its way is not asked for twice.
  /// Completes once it has been scanned, has failed or was stopped.
  Future<void> ask(MediaItem item, {GeoPoint? location, required bool again}) {
    if (!mounted) return Future<void>.value();
    if (_asks[item.id] case final asked?) return asked.done.future;
    final ask = _asks[item.id] = _Ask(
      item,
      location,
      _databaseGeneration(),
      again: again,
    );
    _target.awaitOriginal(item.id);
    // The scan that stops for it may still be downloading the smaller copy,
    // and would hold the queue until that is here.
    _downloads.cancel(item.id, version: VideoVersion.smaller);
    _show(item.id, const OriginalScanQueued());
    unawaited(_pump());
    return ask.done.future;
  }

  /// The original of [mediaId] is not wanted any more: its download ends
  /// and leaves nothing behind. Dismisses a failure too.
  void stop(String mediaId) {
    if (!mounted) return;
    final ask = _asks.remove(mediaId);
    _show(mediaId, null);
    if (ask == null) return;
    ask.done.complete();
    if (identical(ask, _fetching)) {
      _downloads.cancel(mediaId, version: VideoVersion.original);
    }
    _target.originalAbandoned(mediaId);
  }

  /// Stops what the open logbook no longer has: a video deleted, or
  /// everything when another logbook was opened.
  Future<void> recheck() async {
    for (final ask in _asks.values.toList()) {
      if (await _wanted(ask)) continue;
      if (identical(_asks[ask.item.id], ask)) stop(ask.item.id);
    }
  }

  Future<bool> _wanted(_Ask ask) async =>
      ask.logbook == _databaseGeneration() && await _stillHere(ask.item.id);

  Future<void> _pump() async {
    if (_fetching != null ||
        _asks.isEmpty ||
        _scanning.length >= _waitingAtMost ||
        !mounted) {
      return;
    }
    final ask = _fetching = _asks.values.first;
    try {
      await _fetch(ask);
    } finally {
      _fetching = null;
      unawaited(_pump());
    }
  }

  Future<void> _fetch(_Ask ask) async {
    final item = ask.item;
    bool stopped() => !mounted || !identical(_asks[item.id], ask);
    var here = false;
    try {
      // Stopped, it is not waited for: the next one has its turn.
      here = await Future.any([
        _isHere(item),
        ask.done.future.then((_) => false),
      ]);
      if (stopped()) return;
      if (!here) {
        _show(item.id, const OriginalScanDownloading());
        here =
            await _downloads.fetchOriginal(
              item.id,
              () => _open(item),
              extension: _extensionOf(item),
            ) !=
            null;
      }
      if (stopped()) return;
      if (here && !await _wanted(ask)) {
        if (stopped()) return;
        stop(item.id);
        await _downloads.discardOriginal(item.id);
        return;
      }
    } on Object catch (e) {
      _log.debug('Could not get an original to scan', error: e);
      here = false;
    }
    if (stopped()) return;
    _asks.remove(item.id);
    if (!here) {
      _show(item.id, const OriginalScanFailed());
      _target.originalAbandoned(item.id);
      ask.done.complete();
      return;
    }
    _scanning.add(item.id);
    _show(item.id, null);
    unawaited(_scan(ask));
  }

  Future<void> _scan(_Ask ask) async {
    final id = ask.item.id;
    var readable = true;
    try {
      readable = await _target.scan(
        ask.item,
        location: ask.location,
        again: ask.again,
        onScreen: _onScreen.containsKey(id),
      );
    } on Object catch (e) {
      _log.debug('Could not scan an original', error: e);
    } finally {
      ask.done.complete();
      _scanning.remove(id);
      if (mounted) {
        // Unless it was asked for again meanwhile, or in another logbook.
        if (!readable &&
            !_asks.containsKey(id) &&
            ask.logbook == _databaseGeneration()) {
          _show(id, const OriginalScanFailed(unreadable: true));
        }
        await _downloads.trim();
        unawaited(_pump());
      }
    }
  }

  void _tellProgress() {
    final id = _fetching?.item.id;
    if (!mounted || id == null || state[id] is! OriginalScanDownloading) {
      return;
    }
    _show(id, OriginalScanDownloading(_downloads.originalProgressOf(id)));
  }

  void _show(String mediaId, OriginalScanState? now) {
    if (now == null && !state.containsKey(mediaId)) return;
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (key != mediaId) key: value,
      mediaId: ?now,
    };
  }

  @override
  void dispose() {
    _downloads.inUse = null;
    unawaited(_progress.cancel());
    super.dispose();
  }
}
