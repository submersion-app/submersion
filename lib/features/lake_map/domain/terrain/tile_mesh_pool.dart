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

  static Future<TileMeshPool> start(int size) async {
    final workers = <_Worker>[];
    for (var i = 0; i < size; i++) {
      workers.add(await _Worker.spawn());
    }
    return TileMeshPool._(workers);
  }

  Future<TileMeshData> run(TileMeshJob job) {
    // Least busy worker first, round robin on ties.
    var best = _workers[_next++ % _workers.length];
    for (final w in _workers) {
      if (w.pending < best.pending) best = w;
    }
    return best.run(job);
  }

  int get pending => _workers.fold(0, (sum, w) => sum + w.pending);

  /// Stops the workers; jobs still running fail with a [StateError].
  void close() {
    for (final w in _workers) {
      w.close();
    }
  }
}

class _Worker {
  _Worker(this._isolate, this._send, this._receive) {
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
  final Map<int, Completer<TileMeshData>> _calls = {};
  var _id = 0;
  var _closed = false;

  int get pending => _calls.length;

  static Future<_Worker> spawn() async {
    final receive = ReceivePort();
    final ready = Completer<SendPort>();
    late final ReceivePort results;
    results = ReceivePort();
    receive.listen((m) => ready.complete(m as SendPort));
    final isolate = await Isolate.spawn(_main, (
      receive.sendPort,
      results.sendPort,
    ));
    final send = await ready.future;
    receive.close();
    return _Worker(isolate, send, results);
  }

  void close() {
    _closed = true;
    _isolate.kill(priority: Isolate.immediate);
    _receive.close();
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
  if (kIsWeb) return Future.value(buildTileMesh(job));
  if (pool != null) return pool.run(job);
  return Isolate.run(() => buildTileMesh(job));
}
