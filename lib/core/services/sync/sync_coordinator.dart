import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:submersion/core/platform/cross_tab_lock.dart';

/// Serialises every sync that merges into the database (issue #2567): the
/// personal changeset sync and each shared site library sync wait for one another,
/// so two merges never touch the database at once. Bodies run in the order
/// they were queued; a throwing body releases the gate for the next.
///
/// Every swap of the open database (restore, reset, storage moves, the
/// encryption toggle, demo mode) is a turn as well, so no merge runs across
/// one, and work that writes outside a sync can take a turn to be sure the
/// database it began on is still the open one (issue #3798).
abstract final class SyncCoordinator {
  static Future<void> _tail = Future<void>.value();
  static int _depth = 0;
  static int _started = 0;

  /// Bumped by [reset]. A turn counts toward [busy] only while the
  /// generation it began in is still current, so a turn a test left running
  /// cannot take one off the next test's count when it ends (issue #4900).
  static int _generation = 0;

  /// Whether a body is running or queued.
  static bool get busy => _depth > 0;

  /// Completes once every turn running or queued now has ended; at once when
  /// there is none. It takes no turn of its own, so no [quietGuard] trips.
  static Future<void> whenQuiet() => busy ? _tail : Future<void>.value();

  /// A check that stays true only while no sync has run or started since
  /// this call, and is false from the start if one is running now. The
  /// storage cleanup asks it before every cloud delete: its reference set is
  /// read once, so a merge in the meantime may have added rows it lacks.
  static bool Function() quietGuard() {
    final startedAt = _started;
    final generation = _generation;
    final quietNow = !busy;
    return () =>
        quietNow && !busy && _generation == generation && _started == startedAt;
  }

  /// Marks the zone of the turn running now, for [join].
  static final _turnKey = Object();

  /// Runs [body] as part of the turn already running, when called from
  /// inside one (a database swap within demo mode's switch, say), since it
  /// cannot wait for the turn it is part of; otherwise as a turn of its own,
  /// like [run].
  ///
  /// Only for steps their caller awaits. A timer or unawaited future started
  /// inside a turn shares its zone, so a [join] from one would run beside the
  /// turn's own work; [run] queues it instead.
  static Future<T> join<T>(Future<T> Function() body) {
    final turn = Zone.current[_turnKey];
    if (turn is _Turn && turn.active) return body();
    return run(body);
  }

  /// [join], holding every tab's sync lock as well: for a step that swaps
  /// or wipes the library a browser's tabs share (a restore, Forget this
  /// device), so no tab's sync runs beside it. The turn comes first and the
  /// lock second, the order a sync takes them in, so the two never wait on
  /// each other. Not from inside a sync or another such step: Web Locks are
  /// not reentrant, and the lock it already holds would never come free.
  static Future<T> joinAcrossTabs<T>(Future<T> Function() body) =>
      join(() => withCrossTabLock(kSyncCrossTabLock, body));

  static Future<T> run<T>(Future<T> Function() body) {
    // With no turn running there is nothing to wait for. A fresh future says
    // so without depending on the zone the last turn ran in, which a future
    // schedules its listeners in, and which may have stopped running (a
    // widget test's fake zone, when many test files share an isolate).
    final previous = _depth == 0 ? Future<void>.value() : _tail;
    final generation = _generation;
    final done = Completer<void>();
    _tail = done.future;
    _depth++;
    _started++;
    return previous.then((_) async {
      final current = _Turn();
      try {
        return await runZoned(body, zoneValues: {_turnKey: current});
      } finally {
        // A callback the body scheduled keeps its zone after the turn ends,
        // and a join from it must then queue like any other run.
        current.active = false;
        if (generation == _generation) _depth--;
        done.complete();
      }
    });
  }

  /// Drops the queue. Only for tests, which restore it in `tearDown`. A turn
  /// still running carries on, but no longer counts toward [busy].
  @visibleForTesting
  static void reset() {
    _tail = Future<void>.value();
    _depth = 0;
    _started = 0;
    _generation++;
  }
}

class _Turn {
  bool active = true;
}
