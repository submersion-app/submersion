import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/map_tile_config.dart';

/// Map tiles of one [MapStyle] for the 3D lake map's imagery surface (issue
/// #5327), the same keyless servers the 3D seascape drapes.
///
/// Keeps the last [maxCached] tiles in memory, so flying back and forth asks
/// the server once per tile, and asks once for a tile wanted twice at the
/// same time. A tile that fails (offline, an HTTP error) is not kept: the
/// terrain shows its depth colours there and the next ask tries again.
class LakeImageryClient {
  LakeImageryClient(
    this._client,
    this.style, {
    this.maxCached = 256,
    this.timeout = const Duration(seconds: 15),
  });

  final http.Client _client;
  final MapStyle style;
  final int maxCached;

  /// A tile that has not arrived whole by then counts as failed, and its
  /// request is aborted: only giving up the wait would leave the transfer
  /// open beside the next ones.
  final Duration timeout;

  /// Insertion-ordered LRU; a running fetch is in it too.
  final Map<String, Future<Uint8List?>> _tiles = {};

  /// The finest zoom the server has real tiles for.
  int get maxZoom => MapTileConfig.nativeMaxZoom(style);

  /// The credit the imagery needs on screen.
  String get attribution => MapTileConfig.attribution(style);

  /// The bytes of map tile z/x/y, or null when there is none to have.
  Future<Uint8List?> tile(int z, int x, int y) {
    final key = '$z/$x/$y';
    final cached = _tiles.remove(key);
    if (cached != null) {
      _tiles[key] = cached; // most recently used
      return cached;
    }
    final future = _fetch(z, x, y);
    _tiles[key] = future;
    future.then((bytes) {
      if (bytes == null && identical(_tiles[key], future)) _tiles.remove(key);
    });
    while (_tiles.length > maxCached) {
      _tiles.remove(_tiles.keys.first);
    }
    return future;
  }

  Future<Uint8List?> _fetch(int z, int x, int y) async {
    final abort = Completer<void>();
    final request = http.AbortableRequest(
      'GET',
      Uri.parse(MapTileConfig.tileUrl(style, z, x, y)),
      abortTrigger: abort.future,
    )..headers['User-Agent'] = 'app.submersion';
    try {
      // One deadline for the answer and its body.
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return null;
      }
      return response.bodyBytes;
    } on TimeoutException {
      abort.complete();
      return null;
    } on Object {
      return null;
    }
  }
}
