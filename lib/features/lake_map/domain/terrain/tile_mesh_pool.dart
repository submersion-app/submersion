import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

import 'package:submersion/features/lake_map/domain/terrain/tile_mesh.dart';

/// A fixed pool of long-lived worker isolates for tile builds. Spawning an
/// isolate per tile costs a few milliseconds each and lets a zoom burst start
/// dozens at once; a pool bounds CPU use to [size] cores and keeps the UI
/// isolate free.
///
/// A worker that dies (an error outside a job) fails its waiting calls and
/// is replaced, at most [maxRespawns] times over the pool's life: without
/// that, a one- or two-worker pool on a phone ran out of workers and
/// refused every later build. A job that arrives while every worker is
/// being replaced waits for one; when none is live or being replaced (a
/// replacement failed to start), it starts one more while respawns are
/// left.
class TileMeshPool {
  TileMeshPool._(List<_Worker> workers, this.maxRespawns) : _workers = workers {
    for (final w in workers) {
      _watch(w);
    }
  }

  /// Slots of the workers; a dead one is replaced in its slot.
  final List<_Worker> _workers;
  final int maxRespawns;
  var _next = 0;
  var _respawns = 0;
  var _closed = false;
  final Set<Future<void>> _replacing = {};

  /// Replacement workers end before their handshake, as one starting out
  /// of memory would (tests only).
  @visibleForTesting
  bool debugReplacementsDieAtStart = false;

  /// Starts [size] workers (at least one). If one fails to start, the ones
  /// already running are stopped and the error is rethrown.
  static Future<TileMeshPool> start(int size, {int maxRespawns = 8}) async {
    if (size < 1) {
      throw ArgumentError.value(size, 'size', 'needs at least one worker');
    }
    final workers = <_Worker>[];
    try {
      for (var i = 0; i < size; i++) {
        workers.add(await _Worker.spawn());
      }
    } on Object {
      for (final w in workers) {
        w.close();
      }
      rethrow;
    }
    return TileMeshPool._(workers, maxRespawns);
  }

  Future<TileMeshData> run(TileMeshJob job) async {
    if (_closed) throw StateError('tile mesh pool closed');
    var live = _live();
    // At most one fresh start per job: a start-up failure (out of memory)
    // may pass, and the next job tries again, but one job does not spend
    // every respawn left.
    var retried = false;
    while (live.isEmpty) {
      if (_replacing.isEmpty) {
        if (retried) break;
        retried = true;
        final dead = _workers.firstWhere((w) => w.closed);
        if (!_replace(dead)) break;
      }
      await Future.any(_replacing);
      if (_closed) throw StateError('tile mesh pool closed');
      live = _live();
    }
    if (live.isEmpty) {
      throw StateError('tile mesh pool has no worker left');
    }
    // Least busy live worker first, round robin on ties.
    var best = live[_next++ % live.length];
    for (final w in live) {
      if (w.pending < best.pending) best = w;
    }
    return best.run(job);
  }

  int get pending => _workers.fold(0, (sum, w) => sum + w.pending);

  /// Whether a worker still runs: once none does, every job would fail.
  bool get alive => _workers.any((w) => !w.closed);

  /// Stops the workers; jobs still running fail with a [StateError].
  void close() {
    _closed = true;
    for (final w in _workers) {
      w.close();
    }
  }

  /// Ends worker [index]'s isolate as a crash would, and waits until the
  /// pool has noticed (tests only).
  @visibleForTesting
  Future<void> debugKillWorker(int index) {
    final worker = _workers[index];
    worker.debugKill();
    return worker.died;
  }

  List<_Worker> _live() => [
    for (final w in _workers)
      if (!w.closed) w,
  ];

  void _watch(_Worker worker) {
    worker.died.then((_) => _replace(worker));
  }

  /// Starts a worker in [dead]'s slot; false when the pool is closed or no
  /// respawn is left.
  bool _replace(_Worker dead) {
    if (_closed || _respawns >= maxRespawns) return false;
    _respawns++;
    late final Future<void> replacing;
    replacing = _Worker.spawn(dieAtStart: debugReplacementsDieAtStart)
        .then((fresh) {
          if (_closed) {
            fresh.close();
            return;
          }
          final slot = _workers.indexOf(dead);
          _workers[slot] = fresh;
          _watch(fresh);
        })
        .catchError((Object _) {
          // Could not start one: the pool runs with the workers it has,
          // and a job finding none left starts another (see [run]).
        })
        .whenComplete(() => _replacing.remove(replacing));
    _replacing.add(replacing);
    return true;
  }
}

class _Worker {
  _Worker(
    this._isolate,
    this._send,
    this._receive,
    this._exit,
    Stream<Object?> exits,
  ) {
    // A worker that dies (out of memory, an error outside a job) fails its
    // waiting calls instead of leaving them pending for good, and tells the
    // pool, which replaces it.
    exits.listen((_) {
      close();
      if (!_died.isCompleted) _died.complete();
    });
    _receive.listen((message) {
      final (id, result) = message as (int, Object);
      final call = _calls.remove(id);
      if (result is TileMeshData) {
        call?.complete(result);
      } else {
        call?.completeError(ArgumentError('tile mesh failed: $result'));
      }
    });
  }

  final Isolate _isolate;
  final SendPort _send;
  final ReceivePort _receive;
  final ReceivePort _exit;
  final Map<int, Completer<TileMeshData>> _calls = {};
  var _id = 0;
  var _closed = false;
  final Completer<void> _died = Completer<void>();

  bool get closed => _closed;

  /// Completes when the isolate ended on its own (not by [close]).
  Future<void> get died => _died.future;

  /// Kills the isolate without closing the ports, as a crash would.
  void debugKill() => _isolate.kill(priority: Isolate.immediate);

  int get pending => _calls.length;

  static Future<_Worker> spawn({bool dieAtStart = false}) async {
    final receive = ReceivePort();
    final results = ReceivePort();
    final exit = ReceivePort();
    // Broadcast, so the start-up watch below and the worker can both listen.
    final exits = exit.asBroadcastStream();
    final ready = Completer<SendPort>();
    receive.listen((m) {
      if (!ready.isCompleted) ready.complete(m as SendPort);
    });
    // An isolate that ends before its handshake (out of memory at start-up,
    // often why the worker it replaces died) fails the spawn: waiting for
    // the handshake kept the pool's replacement, and every job waiting for
    // it, pending for good.
    final startUp = exits.listen((_) {
      if (!ready.isCompleted) {
        ready.completeError(StateError('tile mesh worker ended at start-up'));
      }
    });
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn(
        _main,
        (receive.sendPort, results.sendPort, dieAtStart),
        onExit: exit.sendPort,
        onError: exit.sendPort,
      );
      final send = await ready.future;
      return _Worker(isolate, send, results, exit, exits);
    } on Object {
      isolate?.kill(priority: Isolate.immediate);
      results.close();
      exit.close();
      rethrow;
    } finally {
      await startUp.cancel();
      receive.close();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _isolate.kill(priority: Isolate.immediate);
    _receive.close();
    _exit.close();
    for (final call in _calls.values) {
      call.completeError(StateError('tile mesh pool closed'));
    }
    _calls.clear();
  }

  Future<TileMeshData> run(TileMeshJob job) {
    if (_closed) return Future.error(StateError('tile mesh pool closed'));
    final id = _id++;
    final completer = Completer<TileMeshData>();
    _calls[id] = completer;
    _send.send((id, job));
    return completer.future;
  }

  static void _main((SendPort, SendPort, bool) ports) {
    final (handshake, results, dieAtStart) = ports;
    if (dieAtStart) Isolate.exit();
    final inbox = ReceivePort();
    handshake.send(inbox.sendPort);
    inbox.listen((message) {
      final (id, TileMeshJob job) = message as (int, TileMeshJob);
      // A bad job must answer with an error, not end the worker silently and
      // leave every later call waiting.
      try {
        results.send((id, buildTileMesh(job)));
      } on Object catch (e) {
        results.send((id, e.toString()));
      }
    });
  }
}

Future<TileMeshData> runTileMeshJob(TileMeshJob job, [TileMeshPool? pool]) {
  // Future.sync: a bad job fails the returned future, as on native.
  if (kIsWeb) return Future.sync(() => buildTileMesh(job));
  // A pool whose workers have all exited would fail every job for the rest
  // of the session (it lives as long as the app): build on an isolate of
  // its own instead.
  if (pool != null && pool.alive) return pool.run(job);
  return Isolate.run(() => buildTileMesh(job));
}
