import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:submersion/features/lake_map/domain/terrain/tile_mesh.dart';

/// A fixed pool of long-lived worker isolates for tile builds. Spawning an
/// isolate per tile costs a few milliseconds each and lets a zoom burst start
/// dozens at once; a pool bounds CPU use to [size] cores and keeps the UI
/// isolate free.
class TileMeshPool {
  TileMeshPool._(this._workers);

  final List<_Worker> _workers;
  var _next = 0;

  /// Starts [size] workers (at least one). If one fails to start, the ones
  /// already running are stopped and the error is rethrown.
  static Future<TileMeshPool> start(int size) async {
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
    return TileMeshPool._(workers);
  }

  Future<TileMeshData> run(TileMeshJob job) {
    // Least busy live worker first, round robin on ties.
    final live = [
      for (final w in _workers)
        if (!w.closed) w,
    ];
    if (live.isEmpty) {
      return Future.error(StateError('tile mesh pool closed'));
    }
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
    for (final w in _workers) {
      w.close();
    }
  }
}

class _Worker {
  _Worker(this._isolate, this._send, this._receive, this._exit) {
    // A worker that dies (out of memory, an error outside a job) fails its
    // waiting calls instead of leaving them pending for good.
    _exit.listen((_) => close());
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

  bool get closed => _closed;

  int get pending => _calls.length;

  static Future<_Worker> spawn() async {
    final receive = ReceivePort();
    final results = ReceivePort();
    final exit = ReceivePort();
    final ready = Completer<SendPort>();
    receive.listen((m) => ready.complete(m as SendPort));
    try {
      final isolate = await Isolate.spawn(
        _main,
        (receive.sendPort, results.sendPort),
        onExit: exit.sendPort,
        onError: exit.sendPort,
      );
      final send = await ready.future;
      return _Worker(isolate, send, results, exit);
    } on Object {
      results.close();
      exit.close();
      rethrow;
    } finally {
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

  static void _main((SendPort, SendPort) ports) {
    final (handshake, results) = ports;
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
