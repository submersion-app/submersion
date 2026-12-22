import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:submersion/core/services/logger_service.dart';

/// Maps the three file passes of a peer base apply onto one 0.0 to 1.0
/// fraction (each pass is a third) and logs when each pass completes, so a
/// debug log of a large adoption shows steady progress instead of minutes of
/// silence (issue #1421).
///
/// Progress never moves backwards. If the worker-isolate apply fails part way
/// and the caller falls back to the inline apply, [restart] folds the three
/// inline passes into whatever share of the bar is still unspent.
class BaseApplyProgress {
  /// [elapsed] reads the time since the apply began; a test passes its own
  /// to make a table slow without waiting.
  BaseApplyProgress(
    this._totalBytes,
    this._onProgress, {
    @visibleForTesting Duration Function()? elapsed,
  }) : _elapsedOverride = elapsed;

  static const int _passes = 3;

  /// A pass 3 table that takes this long or longer to merge is logged.
  static const Duration slowTable = Duration(seconds: 10);

  final int _totalBytes;
  final void Function(double fraction)? _onProgress;
  final LoggerService _log = LoggerService.forClass(BaseApplyProgress);
  final Stopwatch _stopwatch = Stopwatch()..start();
  final Duration Function()? _elapsedOverride;
  Duration get _elapsed => _elapsedOverride?.call() ?? _stopwatch.elapsed;
  Duration _passStarted = Duration.zero;
  Duration _tableStarted = Duration.zero;
  int _pass = 0;
  double _floor = 0.0;
  double _last = 0.0;

  /// Marks the start of zero-based [pass]; the previous pass is complete.
  void beginPass(int pass) {
    _logPassDone();
    _pass = pass;
    _tableStarted = _elapsed;
    _emit(_pass / _passes);
  }

  /// Pass 3 starts on [table]. Logged before its first merge, so a debug log
  /// cut short by a stall, or by the app being killed in one, still names the
  /// table it stalled in (issue #5971). Debug level: a base has well over a
  /// hundred tables.
  void tableStarted(String table) {
    _tableStarted = _elapsed;
    _log.debug('Peer base merging $table');
  }

  /// Pass 3 has merged its [rows] rows of [table] and moves on. A table that
  /// took [slowTable] or longer is logged with its time (issue #5971).
  void tableMerged(String table, int rows) {
    final now = _elapsed;
    final took = now - _tableStarted;
    _tableStarted = now;
    if (took < slowTable) return;
    _log.info(
      'Peer base merged $rows $table rows in ${took.inSeconds}s '
      '(${now.inSeconds}s total)',
    );
  }

  /// Pass 3 has merged every row; the repairs and the commit remain. Logged
  /// so a debug log tells a slow merge from a slow finish (issue #5971).
  void rowsMerged() {
    final now = _elapsed;
    _log.info(
      'Peer base rows merged in ${(now - _passStarted).inSeconds}s '
      '(${now.inSeconds}s total); repairing',
    );
  }

  /// Bytes of the file consumed so far in the current pass (inline path).
  void consumed(int bytes) => this.bytes(bytes, _totalBytes);

  /// Bytes of the file consumed so far in the current pass (worker path).
  void bytes(int consumed, int total) {
    final within = total <= 0 ? 1.0 : (consumed / total).clamp(0.0, 1.0);
    _emit((_pass + within) / _passes);
  }

  /// The apply is starting over from pass 1 (worker failed, inline fallback).
  /// Everything reported so far becomes the floor; the restarted passes fill
  /// the remainder, so the bar keeps moving and never rewinds.
  void restart() {
    _log.info(
      'Peer base apply restarting from pass 1 after '
      '${_elapsed.inSeconds}s',
    );
    _floor = _last;
    _pass = 0;
    _passStarted = _elapsed;
    _tableStarted = _passStarted;
  }

  void done() {
    _logPassDone();
    _emit(1.0);
  }

  /// Logs the pass that just ended with its own duration and the running
  /// total, then starts timing the next one.
  void _logPassDone() {
    final now = _elapsed;
    _log.info(
      'Peer base pass ${_pass + 1}/$_passes done in '
      '${(now - _passStarted).inSeconds}s (${now.inSeconds}s total)',
    );
    _passStarted = now;
  }

  void _emit(double fraction) {
    final scaled = _floor + (1.0 - _floor) * fraction;
    if (scaled < _last) return;
    _last = scaled;
    _onProgress?.call(scaled);
  }
}
