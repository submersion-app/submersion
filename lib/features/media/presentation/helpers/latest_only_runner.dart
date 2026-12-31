import 'dart:async';

/// Runs one fetch at a time, with at most one waiting behind it.
///
/// A fetch asked for while another runs replaces any fetch already waiting,
/// and everyone who asked since the running one started gets the waiting
/// fetch's result: it starts last, so it sees everything they asked to see.
/// However long a burst of requests lasts, at most two fetches start.
class LatestOnlyRunner<T> {
  bool _running = false;
  Future<T> Function()? _waiting;
  Completer<T>? _waitingResult;

  Future<T> run(Future<T> Function() fetch) {
    if (!_running) return _start(fetch);
    _waiting = fetch;
    return (_waitingResult ??= Completer<T>()).future;
  }

  Future<T> _start(Future<T> Function() fetch) {
    _running = true;
    final result = Future<T>.sync(fetch);
    result.then<void>((_) => _next(), onError: (Object _) => _next());
    return result;
  }

  void _next() {
    _running = false;
    final fetch = _waiting;
    final waitingResult = _waitingResult;
    _waiting = null;
    _waitingResult = null;
    if (fetch == null || waitingResult == null) return;
    waitingResult.complete(_start(fetch));
  }
}
