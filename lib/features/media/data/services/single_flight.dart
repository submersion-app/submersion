import 'dart:async';

/// Shares one call per key while it runs: a caller that asks while a call
/// for its key is still running gets that call's answer rather than starting
/// another (issue #5492).
///
/// For filesystem calls on a share that may stop answering. dart:io cannot
/// cancel a call that is blocked in the OS, so each one a caller gives up on
/// still holds a pool thread; without this, every open of the same file
/// would add another. A call that has answered, or failed, is run afresh by
/// the next caller.
///
/// With [maxRunning], at most that many calls run at once, whatever their
/// keys: distinct files on a share that stopped answering would otherwise
/// each hold a pool thread, and enough of them starve the pool that SQLite
/// shares (#1182). A call past the cap waits, unstarted, for a running one
/// to finish; callers bound their own wait with a timeout. Waiting calls are
/// at most one per key, so the queue never outgrows the files asked for.
class SingleFlight<T> {
  SingleFlight({this.maxRunning})
    : assert(maxRunning == null || maxRunning > 0);

  /// The most calls running at once; null runs every call at once.
  final int? maxRunning;

  /// Replaced whole on every change, never changed in place.
  var _running = Map<String, Future<T>>.unmodifiable({});

  /// Calls started and not yet finished.
  var _started = 0;

  /// Starts for calls past the cap, oldest first. Replaced whole.
  var _waiting = List<void Function()>.unmodifiable(const []);

  Future<T> run(String key, Future<T> Function() call) {
    final running = _running[key];
    if (running != null) return running;
    final cap = maxRunning;
    final Future<T> shared;
    if (cap == null || _started < cap) {
      shared = _start(call);
    } else {
      final turn = Completer<T>();
      _waiting = List.unmodifiable([
        ..._waiting,
        () => turn.complete(_start(call)),
      ]);
      shared = turn.future;
    }
    _running = Map.unmodifiable({..._running, key: shared});
    // The callers handle the call's error; this only clears the key.
    unawaited(
      shared
          .then<void>((_) {}, onError: (Object _) {})
          .whenComplete(() => _forget(key, shared)),
    );
    return shared;
  }

  Future<T> _start(Future<T> Function() call) {
    _started++;
    final Future<T> started;
    try {
      started = call();
    } on Object catch (e, stackTrace) {
      _finished();
      return Future.error(e, stackTrace);
    }
    unawaited(
      started
          .then<void>((_) {}, onError: (Object _) {})
          .whenComplete(_finished),
    );
    return started;
  }

  /// A call finished: its slot goes to the oldest waiting call.
  void _finished() {
    _started--;
    if (_waiting.isEmpty) return;
    final next = _waiting.first;
    _waiting = List.unmodifiable(_waiting.skip(1));
    next();
  }

  void _forget(String key, Future<T> shared) {
    if (!identical(_running[key], shared)) return;
    _running = Map.unmodifiable({
      for (final MapEntry(:key, :value) in _running.entries)
        if (!identical(value, shared)) key: value,
    });
  }
}
