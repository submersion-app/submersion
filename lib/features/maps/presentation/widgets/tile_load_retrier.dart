import 'dart:async';

import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_tile_caching/flutter_map_tile_caching.dart';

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

  // Per tile, so a tile's count goes with it when the layer drops it. The
  // count belongs to the image the tile was loading: a new map style hands
  // the same tile a new provider, which starts with every retry again.
  final _attempts = Expando<(ImageProvider, int)>('tile retry attempts');
  final _timers = <Timer>{};
  bool _disposed = false;

  /// The layer's error callback: schedules the failed [tile]'s next try.
  void onTileError(TileImage tile, Object error, StackTrace? stackTrace) {
    if (_disposed || !shouldRetry(error)) return;
    final image = tile.imageProvider;
    final last = _attempts[tile];
    final attempt = last != null && identical(last.$1, image) ? last.$2 : 0;
    if (attempt >= delays.length) return;
    _attempts[tile] = (image, attempt + 1);
    late final Timer timer;
    timer = Timer(delays[attempt], () {
      _timers.remove(timer);
      unawaited(_retry(tile, image));
    });
    _timers.add(timer);
  }

  /// Whether [error] may pass: a server that refused the tile (any 4xx but
  /// a request timeout) answers the same way again, and one that limits the
  /// client (429) would only be pressed harder. The status comes from the
  /// caching provider's error, or from flutter_map's network provider's
  /// where there is no cache (the web).
  static bool shouldRetry(Object error) {
    final status = switch (error) {
      FMTCBrowsingError(
        type: FMTCBrowsingErrorType.negativeFetchResponse,
        :final response,
      ) =>
        response?.statusCode,
      NetworkImageLoadException(:final statusCode) => statusCode,
      _ => null,
    };
    if (status == null) return true;
    return status < 400 || status >= 500 || status == 408;
  }

  Future<void> _retry(TileImage tile, ImageProvider image) async {
    if (_gone(tile, image)) return;
    // The ImageCache keeps the failed load under the tile's key and would
    // hand the same error straight back, so it goes first.
    try {
      await image.evict();
    } catch (_) {
      // Nothing cached to drop; the load below still asks again.
    }
    if (_gone(tile, image)) return;
    tile.load();
  }

  /// A tile the layer dropped (panned away, map closed) completes its
  /// cancel signal, and `load` would ignore it anyway. A tile that moved on
  /// to another image (a new map style) is loading that one already.
  bool _gone(TileImage tile, ImageProvider image) =>
      _disposed ||
      tile.cancelLoading.isCompleted ||
      !identical(tile.imageProvider, image);

  /// Cancels every pending retry.
  void dispose() {
    _disposed = true;
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
  }
}
