import 'dart:async';

/// When the automatic save to Apple Health runs (issue #2931): a while after
/// dives stop changing, which covers a save, an edit, a delete and a sync
/// that pulled dives in, and whenever [poke]d (launch, resume).
///
/// One sweep at a time, scheduled or [runExclusive]: two sweeps at once
/// could save the same dive twice. A request while a sweep is going queues
/// one more run after it, so a change made mid-run is never missed and a
/// burst of requests costs at most one extra run.
class HealthExportScheduler {
  HealthExportScheduler({
    required Future<void> Function() run,
    this.quietPeriod = const Duration(seconds: 10),
  }) : _run = run;

  final Future<void> Function() _run;

  /// How long dives must stay unchanged before a run starts.
  final Duration quietPeriod;

  StreamSubscription<void>? _changes;
  Timer? _timer;

  /// Completes once every sweep handed out so far has finished.
  Future<void> _tail = Future<void>.value();

  /// The scheduled run waiting its turn, which later requests join.
  Future<void>? _queued;
  bool _disposed = false;

  /// Follows [diveChanges], replacing any stream followed before.
  void follow(Stream<void> diveChanges) {
    unawaited(_changes?.cancel());
    _changes = diveChanges.listen((_) => _schedule());
  }

  /// Stops following the stream given to [follow].
  void unfollow() {
    unawaited(_changes?.cancel());
    _changes = null;
  }

  /// Runs as soon as no sweep is going.
  Future<void> poke() {
    _timer?.cancel();
    return _request();
  }

  /// Runs [task] once no sweep is going, holding off every other sweep
  /// until it ends, and answers what it answers.
  Future<T> runExclusive<T>(Future<T> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  void _schedule() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(quietPeriod, () => unawaited(_request()));
  }

  Future<void> _request() {
    if (_disposed) return Future<void>.value();
    return _queued ??= runExclusive(() async {
      _queued = null;
      if (!_disposed) await _run();
    });
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unfollow();
  }
}
