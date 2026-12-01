import 'dart:async';

/// When the automatic save to Apple Health runs (issue #2931): a while after
/// dives stop changing, which covers a save, an edit, a delete and a sync
/// that pulled dives in, and whenever [poke]d (launch, resume).
///
/// One run at a time. A request while a run is going queues one more run
/// after it, so a change made mid-run is never missed and a burst of
/// requests costs at most one extra run.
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
  bool _running = false;
  bool _again = false;
  bool _disposed = false;

  /// Follows [diveChanges], replacing any stream followed before.
  void follow(Stream<void> diveChanges) {
    unawaited(_changes?.cancel());
    _changes = diveChanges.listen((_) => _schedule());
  }

  /// Runs as soon as no run is going.
  Future<void> poke() async {
    _timer?.cancel();
    await _start();
  }

  void _schedule() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(quietPeriod, () => unawaited(_start()));
  }

  Future<void> _start() async {
    if (_disposed) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        await _run();
      } while (_again && !_disposed);
    } finally {
      _running = false;
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_changes?.cancel());
  }
}
