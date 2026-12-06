import 'dart:async';

import 'package:flutter_map/flutter_map.dart';

/// Loads a failed map tile again, a few times, after growing pauses
/// (issue #5442).
///
/// flutter_map leaves a tile that failed blank and asks for it again only
/// when the camera moves it out of view and back, and then only under an
/// evicting [EvictErrorTileStrategy]. A map that never moves, such as an
/// outing postcard on Home or a dive's header map, keeps the hole for good,
/// showing the map's background colour where the tile should be. A tile
/// lost to a passing network fault is worth a second request.
///
/// Hand [onTileError] to `TileLayer.errorTileCallback`, and [dispose] with
/// the widget that owns this.
class TileLoadRetrier {
  TileLoadRetrier({this.delays = defaultDelays});

  /// The pause before each retry of one tile; their count caps the retries,
  /// so a tile that cannot load (offline, a tile the server lacks) is given
  /// up on instead of asked for forever.
  static const List<Duration> defaultDelays = [
    Duration(seconds: 2),
    Duration(seconds: 6),
    Duration(seconds: 15),
  ];

  final List<Duration> delays;

  // Per tile, so a tile's count goes with it when the layer drops it.
  final _attempts = Expando<int>('tile retry attempts');
  final _timers = <Timer>{};
  bool _disposed = false;

  /// The layer's error callback: schedules the failed [tile]'s next try.
  void onTileError(TileImage tile, Object error, StackTrace? stackTrace) {
    if (_disposed) return;
    final attempt = _attempts[tile] ?? 0;
    if (attempt >= delays.length) return;
    _attempts[tile] = attempt + 1;
    late final Timer timer;
    timer = Timer(delays[attempt], () {
      _timers.remove(timer);
      unawaited(_retry(tile));
    });
    _timers.add(timer);
  }

  Future<void> _retry(TileImage tile) async {
    if (_gone(tile)) return;
    // The ImageCache keeps the failed load under the tile's key and would
    // hand the same error straight back, so it goes first.
    try {
      await tile.imageProvider.evict();
    } catch (_) {
      // Nothing cached to drop; the load below still asks again.
    }
    if (_gone(tile)) return;
    tile.load();
  }

  /// A tile the layer dropped (panned away, map closed) completes its
  /// cancel signal, and `load` would ignore it anyway.
  bool _gone(TileImage tile) => _disposed || tile.cancelLoading.isCompleted;

  /// Cancels every pending retry.
  void dispose() {
    _disposed = true;
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
  }
}
