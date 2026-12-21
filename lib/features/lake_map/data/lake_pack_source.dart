import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_source.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_captions.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/data/tiles/pmtiles_reader.dart';
import 'package:submersion/features/lake_map/data/tiles/range_source.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';

const _log = LoggerService('lakePackSource');

/// The lake pack (issue #1511) as a bathymetry source: depth grids for dive
/// sites in its lakes, from the same tiles the lake map reads.
///
/// It sits ahead of the direct swissBATHY3D source in the resolver, so the
/// 2D depth squares, the map's contour lines and the seascape use the pack
/// in its lakes. Grids are sampled from the zoom level whose pixel comes
/// closest to [targetCells] across the requested span (finer for the small
/// detail patches), decoded on a background isolate. Depth is the lake's
/// fixed reference level minus the elevation; shore cells (at or above the
/// level) are left unknown, as land.
class LakePackSource implements BathymetrySource {
  LakePackSource({
    required Future<LakeLocator?> Function() locator,
    required Future<LakeTileRepository?> Function() tiles,
    Future<LakePackManifest?> Function()? offline,
    this.onManifest,
    this.targetCells = 1024,
    this.maxCells = 2048,
    this.maxTiles = 64,
    this.farWait = const Duration(seconds: 3),
    this.nearWait = const Duration(seconds: 15),
  }) : _locator = locator,
       _tiles = tiles,
       _offline = offline;

  /// Called once for every manifest this source reads, e.g. to drop the
  /// answers cached under waters it newly covers.
  final Future<void> Function(LakePackManifest manifest)? onManifest;

  /// At most this many tiles per grid: a coarser zoom is taken before more.
  final int maxTiles;

  /// How long a point away from the pack's waters waits for the pack: it
  /// almost certainly declines there, and an unreachable pack must not
  /// hold up a site at sea (a failure being retried keeps it pending).
  final Duration farWait;

  /// How long a point near the pack's waters waits for the pack before the
  /// probe fails as transient (no grid is then cached as final). A first
  /// fetch of the manifest and outlines can take two request timeouts.
  final Duration nearWait;

  LakePackManifest? _seenManifest;

  /// The grid source id of [water]: origin source (for the caption), water,
  /// archive revision and reference water level, so a grid of an older
  /// archive, or of the same archive at a corrected level (every depth is
  /// the level minus the elevation), is no longer current.
  static String gridSourceId(LakeWater water) =>
      '$gridSourcePrefix${water.sourceId}:${water.id}:'
      '${water.asset.sha256.substring(0, 12)}:${water.waterLevelM}';

  /// Each water of [manifest] as its box and the grid source id of its
  /// published revision, for dropping the answers cached under waters the
  /// pack newly covers (see BathymetryRepository).
  static List<
    ({double south, double west, double north, double east, String sourceId})
  >
  waterAreas(LakePackManifest manifest) => [
    for (final w in manifest.waters)
      (
        south: w.bbox.south,
        west: w.bbox.west,
        north: w.bbox.north,
        east: w.bbox.east,
        sourceId: gridSourceId(w),
      ),
  ];

  /// Every grid source id the [manifest] can produce.
  static Set<String> gridSourceIds(LakePackManifest manifest) => {
    for (final w in manifest.waters) gridSourceId(w),
  };

  /// Whether a cached grid of [sourceId] may still be served: any grid not
  /// from the pack, and a pack grid of a revision the [manifest] still
  /// publishes. Cached grids are served before any resolve, so without this
  /// a lake corrected in the pack would keep its old grids. With no answer
  /// within [wait] (offline, slow, no usable pack) the cached grid stands:
  /// an older grid beats none.
  static Future<bool> isCurrentGrid(
    String sourceId,
    Future<LakePackManifest?> Function() manifest, {
    Duration wait = const Duration(seconds: 3),
  }) async {
    if (!sourceId.startsWith(gridSourcePrefix)) return true;
    try {
      final published = await manifest().timeout(wait);
      return published == null || gridSourceIds(published).contains(sourceId);
    } on Object {
      return true;
    }
  }

  /// The resolver id; grids carry `lakepack:<origin source id>` so their
  /// caption names the survey and its licence.
  static const sourceId = 'lakepack';

  /// Grid id prefix; see [bathymetrySourceDisplayName].
  static const gridSourcePrefix = 'lakepack:';

  final Future<LakeLocator?> Function() _locator;
  final Future<LakeTileRepository?> Function() _tiles;

  /// The lakes downloaded for offline use (their manifest entries, kept on
  /// disk), for when the published pack cannot be read.
  final Future<LakePackManifest?> Function()? _offline;

  /// Cells across the span the zoom level is chosen for.
  final int targetCells;

  /// Grids larger than this per side are downsampled.
  final int maxCells;

  @override
  String get id => sourceId;

  @override
  bool get global => false;

  /// 0 for the same reason as swissBATHY3D: a point reaches this source
  /// only inside a pack lake's outline, and a cell left unknown in the span
  /// is land around it, not a survey gap.
  @override
  double get minKnownFraction => 0.0;

  /// Where the pack has waters, for telling without the network whether a
  /// point could lie in one of them: the extent of the published waters per
  /// country in release v0 (Swiss lakes; the Danube and Woerthersee),
  /// rounded outwards. The manifest last read in this session replaces it.
  /// Widen it when the pack adds a region.
  static const coverageHint = <LakeBbox>[
    LakeBbox(west: 6.1, south: 46.0, east: 9.9, north: 47.9),
    LakeBbox(west: 13.4, south: 46.5, east: 17.1, north: 48.7),
  ];

  /// Slack around a water's box, wider than the locator's shore tolerance.
  static const _coverageMarginDegrees = 0.01;

  /// The locator, or null when no pack is published. A pack that cannot
  /// be read right now (network), is not published right now, or is
  /// published but unusable (a newer schema, a broken manifest) throws
  /// [BathymetryFetchException] for a point near its waters: the resolver must not cache another source's
  /// grid as final for a lake the pack covers, after at most [nearWait].
  /// Anywhere else it declines, after at most [farWait], as
  /// [BathymetrySource.probe] asks: failing
  /// there would keep an unrelated site (at sea, say) from caching its grid
  /// for as long as the pack cannot be read.
  Future<LakeLocator?> _safeLocator(GeoPoint center) async {
    final near = _mayCover(center);
    final LakeLocator? locator;
    try {
      final pending = _locator();
      locator = await pending.timeout(near ? nearWait : farWait);
    } on Object catch (e) {
      if (!near) return null;
      _log.debug('Lake pack unavailable', error: e);
      throw BathymetryFetchException('lake pack unavailable: $e');
    }
    if (locator == null && near) {
      // Nothing published right now, which a release being re-uploaded also
      // answers for a moment: declined, another source's grid (or "empty")
      // would be cached as final for a lake the pack covers, and kept once
      // the pack is back.
      throw const BathymetryFetchException('no lake pack published');
    }
    if (locator != null && !identical(locator.manifest, _seenManifest)) {
      _seenManifest = locator.manifest;
      registerLakePackCaptions(locator.manifest);
      final callback = onManifest;
      if (callback != null) {
        callback(locator.manifest).catchError((Object e) {
          _log.warning('Could not drop stale lake grids', error: e);
        }).ignore();
      }
    }
    return locator;
  }

  /// Whether [point] lies near a water of the pack: of the manifest last
  /// read, or of [coverageHint] before any was.
  bool _mayCover(GeoPoint point) {
    final seen = _seenManifest;
    final boxes = seen == null
        ? coverageHint
        : [for (final w in seen.waters) w.bbox];
    return boxes.any(
      (b) => b.contains(
        point.latitude,
        point.longitude,
        marginDegrees: _coverageMarginDegrees,
      ),
    );
  }

  /// The water of the pack [center] lies in, with the manifest it is from;
  /// null where the pack has none. The published outlines decide when they
  /// can be read. When they cannot (a cold start offline, no pack published
  /// right now), a lake downloaded for offline use still answers from its
  /// own archive, by its box: the outlines are not on the device.
  Future<({LakeWater water, LakePackManifest manifest})?> _lookup(
    GeoPoint center,
  ) async {
    final LakeLocator? locator;
    try {
      locator = await _safeLocator(center);
    } on BathymetryFetchException {
      final downloaded = await _downloadedAt(center);
      if (downloaded != null) return downloaded;
      rethrow;
    }
    if (locator == null) return _downloadedAt(center);
    final water = locator.waterAt(center);
    return water == null ? null : (water: water, manifest: locator.manifest);
  }

  Future<({LakeWater water, LakePackManifest manifest})?> _downloadedAt(
    GeoPoint center,
  ) async {
    final LakePackManifest? downloaded;
    try {
      downloaded = await _offline?.call();
    } on Object catch (e) {
      _log.warning('Offline lakes unreadable', error: e);
      return null;
    }
    if (downloaded == null) return null;
    // Its entries keep the sources they credit, so a grid read offline
    // still names its survey.
    registerLakePackCaptions(downloaded);
    for (final water in downloaded.waters) {
      if (water.bbox.contains(center.latitude, center.longitude)) {
        return (water: water, manifest: downloaded);
      }
    }
    return null;
  }

  @override
  Future<SourceCapability?> probe(GeoPoint center) async {
    final found = await _lookup(center);
    if (found == null) return null;
    final (:water, :manifest) = found;
    final source = manifest.sourceById(water.sourceId);
    return SourceCapability(
      cellSizeMeters: _pixelMeters(water.maxZoom, center.latitude),
      detail: source?.name ?? water.name,
    );
  }

  @override
  Future<BathymetryGrid> fetch(
    GeoPoint center, {
    required double spanMeters,
  }) async {
    final water = (await _lookup(center))?.water;
    if (water == null) {
      throw const BathymetryNoDataException('not in a lake pack lake');
    }
    final LakeTileRepository? repo;
    try {
      repo = await _tiles();
    } on Object catch (e) {
      throw BathymetryFetchException('lake tiles unavailable: $e');
    }
    if (repo == null) {
      throw const BathymetryFetchException('lake tiles unavailable');
    }
    final half = spanMeters / 2;
    // The span in degrees, and the tile range covering it.
    final dLat = half / _metresPerDegree;
    final dLon =
        half / (_metresPerDegree * math.cos(center.latitude * math.pi / 180));
    final south = center.latitude - dLat, north = center.latitude + dLat;
    final west = center.longitude - dLon, east = center.longitude + dLon;
    var zoom = zoomFor(spanMeters, center.latitude, water);
    int count(int z) {
      final n = 1 << z;
      return (_tileX(east, n) - _tileX(west, n) + 1) *
          (_tileY(south, n) - _tileY(north, n) + 1);
    }

    while (zoom > water.minZoom && count(zoom) > maxTiles) {
      zoom--;
    }
    if (count(zoom) > maxTiles) {
      throw const BathymetryNoDataException('span too large for the pack');
    }
    final n = 1 << zoom;
    final x0 = _tileX(west, n), x1 = _tileX(east, n);
    final y0 = _tileY(north, n), y1 = _tileY(south, n);

    final tiles = <int, Uint8List>{};
    try {
      await Future.wait([
        for (var y = y0; y <= y1; y++)
          for (var x = x0; x <= x1; x++)
            repo.tile(water, zoom, x, y).then((bytes) {
              if (bytes != null) {
                tiles[(y - y0) * (x1 - x0 + 1) + (x - x0)] = bytes;
              }
            }),
      ]);
    } on RangeReadException catch (e) {
      throw BathymetryFetchException('lake tiles: $e');
    } on PmTilesException catch (e) {
      _log.warning('Lake archive unreadable', error: e);
      throw BathymetryNoDataException('lake archive unreadable: $e');
    }
    if (tiles.isEmpty) {
      throw const BathymetryNoDataException('no lake tiles in the span');
    }

    final job = _GridJob(
      tiles: tiles,
      zoom: zoom,
      x0: x0,
      y0: y0,
      tilesAcross: x1 - x0 + 1,
      tilesDown: y1 - y0 + 1,
      south: south,
      north: north,
      west: west,
      east: east,
      waterLevelM: water.waterLevelM,
      maxCells: maxCells,
    );
    final grid = await _decode(job);
    if (grid.undecodable.isNotEmpty) {
      // A damaged tile is not "no data": its holes would be cached with the
      // grid as final, and its bytes kept in the tile cache. Drop them, and
      // fail for now, so the next resolve fetches them again.
      final across = x1 - x0 + 1;
      for (final i in grid.undecodable) {
        try {
          await repo.forget(water, zoom, x0 + i % across, y0 + i ~/ across);
        } on Object catch (e) {
          _log.warning('Could not drop a damaged lake tile', error: e);
        }
      }
      throw BathymetryFetchException(
        '${grid.undecodable.length} lake tiles would not decode',
      );
    }
    return BathymetryGrid(
      originLat: grid.originLat,
      originLon: grid.originLon,
      cellSizeLatDeg: grid.cellLat,
      cellSizeLonDeg: grid.cellLon,
      rows: grid.rows,
      cols: grid.cols,
      depthsMeters: grid.depths,
      sourceId: gridSourceId(water),
      resolutionMeters: grid.cellLat * _metresPerDegree,
      fetchedAt: DateTime.now(),
    );
  }

  /// Decodes on a background isolate. Static, so the closure sent there
  /// holds nothing but the job (no client, no repository).
  static Future<_Grid> _decode(_GridJob job) =>
      Isolate.run(() => _buildDepthGrid(job));

  /// The coarsest zoom whose pixel is no larger than the span over
  /// [targetCells], within the archive's zoom range.
  int zoomFor(double spanMeters, double latitude, LakeWater water) {
    final want = spanMeters / targetCells;
    for (var z = water.minZoom; z <= water.maxZoom; z++) {
      if (_pixelMeters(z, latitude) <= want) return z;
    }
    return water.maxZoom;
  }
}

const _metresPerDegree = 111195.0;

/// Ground size of a 256 px Web Mercator pixel at [zoom] and [latitude].
double _pixelMeters(int zoom, double latitude) =>
    40075016.686 * math.cos(latitude * math.pi / 180) / (256 * (1 << zoom));

int _tileX(double lon, int n) =>
    ((lon + 180) / 360 * n).floor().clamp(0, n - 1);

int _tileY(double lat, int n) {
  final r = lat * math.pi / 180;
  final y = (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n;
  return y.floor().clamp(0, n - 1);
}

/// Everything the isolate needs; plain data only.
class _GridJob {
  const _GridJob({
    required this.tiles,
    required this.zoom,
    required this.x0,
    required this.y0,
    required this.tilesAcross,
    required this.tilesDown,
    required this.south,
    required this.north,
    required this.west,
    required this.east,
    required this.waterLevelM,
    required this.maxCells,
  });

  /// Encoded tiles by index (row-major in the tile range).
  final Map<int, Uint8List> tiles;
  final int zoom, x0, y0, tilesAcross, tilesDown;
  final double south, north, west, east, waterLevelM;
  final int maxCells;
}

class _Grid {
  const _Grid(
    this.originLat,
    this.originLon,
    this.cellLat,
    this.cellLon,
    this.rows,
    this.cols,
    this.depths,
    this.undecodable,
  );

  final double originLat, originLon, cellLat, cellLon;
  final int rows, cols;
  final List<double?> depths;

  /// Indexes (as in [_GridJob.tiles]) of the tiles that would not decode.
  final List<int> undecodable;
}

/// Decodes the tiles (Terrarium: elevation = R * 256 + G + B / 256 - 32768)
/// and samples them onto a regular latitude/longitude grid over the span,
/// row 0 at the south as [BathymetryGrid] expects.
_Grid _buildDepthGrid(_GridJob job) {
  const size = 256;
  final decoded = <int, img.Image>{};
  final undecodable = <int>[];
  job.tiles.forEach((i, bytes) {
    img.Image? image;
    try {
      image = img.decodeImage(bytes);
    } on Object {
      // The decoder throws on some broken data instead of returning null.
      image = null;
    }
    if (image != null && image.width == size && image.height == size) {
      decoded[i] = image;
    } else {
      // Damaged, unlike a tile the archive does not have (no bytes at all)
      // or a transparent pixel, which are no data.
      undecodable.add(i);
    }
  });
  final n = 1 << job.zoom;
  // Cells as fine as one pixel at the centre latitude, capped.
  final pixelLatDeg =
      360.0 /
      (size * n) *
      math.cos(((job.south + job.north) / 2) * math.pi / 180);
  final pixelLonDeg = 360.0 / (size * n);
  var rows = ((job.north - job.south) / pixelLatDeg).ceil();
  var cols = ((job.east - job.west) / pixelLonDeg).ceil();
  rows = rows.clamp(1, job.maxCells);
  cols = cols.clamp(1, job.maxCells);
  final cellLat = (job.north - job.south) / rows;
  final cellLon = (job.east - job.west) / cols;
  final depths = List<double?>.filled(rows * cols, null);
  for (var r = 0; r < rows; r++) {
    final lat = job.south + (r + 0.5) * cellLat;
    final latR = lat * math.pi / 180;
    final py =
        (1 - math.log(math.tan(latR) + 1 / math.cos(latR)) / math.pi) /
        2 *
        n *
        size;
    final ty = py ~/ size - job.y0;
    if (ty < 0 || ty >= job.tilesDown) continue;
    final iy = (py % size).floor();
    for (var c = 0; c < cols; c++) {
      final lon = job.west + (c + 0.5) * cellLon;
      final px = (lon + 180) / 360 * n * size;
      final tx = px ~/ size - job.x0;
      if (tx < 0 || tx >= job.tilesAcross) continue;
      final tile = decoded[ty * job.tilesAcross + tx];
      if (tile == null) continue;
      final p = tile.getPixel((px % size).floor(), iy);
      if (p.a == 0) continue;
      final elevation = p.r * 256 + p.g + p.b / 256 - 32768;
      if (elevation <= -30000) continue; // no data
      final depth = job.waterLevelM - elevation;
      if (depth > 0) depths[r * cols + c] = depth;
    }
  }
  return _Grid(
    job.south + cellLat / 2,
    job.west + cellLon / 2,
    cellLat,
    cellLon,
    rows,
    cols,
    depths,
    undecodable,
  );
}
