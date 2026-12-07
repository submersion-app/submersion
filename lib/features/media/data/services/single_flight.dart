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
/// With [maxRunning], at most that many calls hold a slot at once, whatever
/// their keys: distinct files on a share that stopped answering would
/// otherwise each hold a pool thread, and enough of them starve the pool
/// that SQLite shares (#1182). A call past the cap waits, unstarted, for a
/// slot; callers bound their own wait with a timeout. Waiting calls are at
/// most one per key, so the queue never outgrows the files asked for.
///
/// A slot is not held for good, as in `MediaFetchGate`: a call that has held
/// one for [slotBudget] hands it to the next waiter and keeps running,
/// detached, so calls that will never answer cannot starve every later one.
/// At most [maxDetached] run detached; past that a call keeps its slot and
/// asks again each [slotBudget], so outstanding work is never more than
/// [maxRunning] + [maxDetached], whatever the share does.
class SingleFlight<T> {
  SingleFlight({
    this.maxRunning,
    this.slotBudget = const Duration(seconds: 5),
    int? maxDetached,
  }) : assert(maxRunning == null || maxRunning > 0),
       maxDetached = maxDetached ?? (maxRunning ?? 0) * 3;

  /// The most calls holding a slot at once; null runs every call at once.
  final int? maxRunning;

  /// How long a call may hold a slot before it hands it on, as long as
  /// fewer than [maxDetached] calls run detached.
  final Duration slotBudget;

  /// The most calls running after handing their slot on.
  final int maxDetached;

  /// Replaced whole on every change, never changed in place.
  var _running = Map<String, Future<T>>.unmodifiable({});

  /// Calls holding a slot.
  var _holding = 0;

  /// Calls still running after handing their slot on.
  var _detached = 0;

  /// Starts for calls past the cap, oldest first. Replaced whole.
  var _waiting = List<void Function()>.unmodifiable(const []);

  Future<T> run(String key, Future<T> Function() call) {
    final running = _running[key];
    if (running != null) return running;
    final cap = maxRunning;
    final Future<T> shared;
    if (cap == null || _holding < cap) {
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
    _holding++;
    final Future<T> started;
    try {
      started = call();
    } on Object catch (e, stackTrace) {
      _releaseSlot();
      return Future.error(e, stackTrace);
    }
    var holdsSlot = true;
    var detached = false;
    Timer? budget;
    void handOn() {
      if (!holdsSlot) return;
      if (_detached >= maxDetached) {
        // Detaching now would let work grow without bound: keep the slot
        // and ask again once another budget has gone by.
        budget = Timer(slotBudget, handOn);
        return;
      }
      holdsSlot = false;
      detached = true;
      _detached++;
      _releaseSlot();
    }

    if (maxRunning != null) budget = Timer(slotBudget, handOn);
    unawaited(
      started.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
        budget?.cancel();
        if (holdsSlot) {
          holdsSlot = false;
          _releaseSlot();
        }
        if (detached) _detached--;
      }),
    );
    return started;
  }

  /// A slot came free: it goes to the oldest waiting call.
  void _releaseSlot() {
    _holding--;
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
