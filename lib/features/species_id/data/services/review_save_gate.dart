import 'dart:async';

/// Holds Species to review's reloads back while its Save writes (issue
/// #5996).
///
/// Save writes each decision on its own, so every write ticks the review's
/// change stream, and the page read the whole review again on each tick
/// while the save was still running: hundreds of reloads queued between
/// the writes on one connection made a long save several times longer.
/// One transaction would tick once, but the identification service queues
/// each photo's writes in memory and an analysis runs its own transactions
/// while holding a photo's place in that queue, so Save waiting on the
/// queue inside a transaction could wait forever on a Find species run.
/// Holding the ticks back instead keeps every write as it was.
class ReviewSaveGate {
  var _running = 0;
  final _ended = StreamController<void>.broadcast(sync: true);

  /// Runs [body] with the review's ticks held back until the last save
  /// running is over, failed or not.
  Future<T> during<T>(Future<T> Function() body) async {
    _running++;
    try {
      return await body();
    } finally {
      _running--;
      if (_running == 0) _ended.add(null);
    }
  }

  /// [ticks] as they come while no save runs; during one, a single tick
  /// once it is over, and none if nothing ticked meanwhile.
  Stream<void> quiet(Stream<void> ticks) {
    late final StreamController<void> controller;
    StreamSubscription<void>? source;
    StreamSubscription<void>? ended;
    var held = false;
    controller = StreamController<void>(
      onListen: () {
        source = ticks.listen((_) {
          if (_running > 0) {
            held = true;
          } else {
            controller.add(null);
          }
        }, onError: controller.addError);
        ended = _ended.stream.listen((_) {
          if (!held) return;
          held = false;
          controller.add(null);
        });
      },
      onCancel: () async {
        await source?.cancel();
        await ended?.cancel();
      },
    );
    return controller.stream;
  }
}
