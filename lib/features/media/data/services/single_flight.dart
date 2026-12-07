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
class SingleFlight<T> {
  /// Replaced whole on every change, never changed in place.
  var _running = Map<String, Future<T>>.unmodifiable({});

  Future<T> run(String key, Future<T> Function() call) {
    final running = _running[key];
    if (running != null) return running;
    final started = call();
    _running = Map.unmodifiable({..._running, key: started});
    // The callers handle the call's error; this only clears the key.
    unawaited(
      started
          .then<void>((_) {}, onError: (Object _) {})
          .whenComplete(() => _forget(key, started)),
    );
    return started;
  }

  void _forget(String key, Future<T> started) {
    if (!identical(_running[key], started)) return;
    _running = Map.unmodifiable({
      for (final MapEntry(:key, :value) in _running.entries)
        if (!identical(value, started)) key: value,
    });
  }
}
