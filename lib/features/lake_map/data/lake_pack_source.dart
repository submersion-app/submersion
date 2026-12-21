import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_source.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_captions.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/data/tiles/pmtiles_reader.dart';
import 'package:submersion/features/lake_map/data/tiles/range_source.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_water_to_read.dart';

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
    Future<LakeLocator?> Function()? keptLocator,
    Future<LakePackManifest?> Function()? offline,
    this.onLocator,
    this.targetCells = 1024,
    this.maxCells = 2048,
    this.maxTiles = 64,
    this.liveRecheck = const Duration(seconds: 30),
    DateTime Function()? clock,
  }) : _locator = locator,
       _keptLocator = keptLocator,
       _offline = offline,
       _tiles = tiles,
       _clock = clock ?? DateTime.now;

  /// Called once for every manifest this source decides with or is told of
  /// ([notice]), with its locator: to drop cached grids of revisions no
  /// longer published, and cells cached from another source before the
  /// pack was known.
  final Future<void> Function(LakeLocator locator)? onLocator;

  /// At most this many tiles per grid: a coarser zoom is taken before more.
  final int maxTiles;

  /// The last locator decided with, still used while the pack reloads.
  LakeLocator? _seen;

  /// How long the source waits before asking the published pack again. A
  /// pack that is not held (nothing published, an unusable file, the copy
  /// read offline) is fetched again by every ask, so asking at every lookup
  /// would download the manifest once per cell.
  final Duration liveRecheck;
  final DateTime Function() _clock;

  /// When the published pack was last asked.
  DateTime? _liveAskedAt;

  /// The published pack's last answer that landed (its locator, null for
  /// none); null itself while none has, or after the last ask failed.
  ({LakeLocator? locator})? _live;

  /// The last locator the published pack gave: newer than the kept copy,
  /// which was read at start.
  LakeLocator? _lastLive;

  /// Asks so far, and the latest one whose answer landed: an older answer
  /// that lands late does not replace a newer one.
  int _asks = 0;
  int _answered = 0;

  /// How far from a lake's shore a point still reaches it, metres: half the
  /// diagonal of a 0.02 degree base cell, so a cell whose centre falls on
  /// the land beside a lake (as the repository quantizes every lake outside
  /// Switzerland) is still drawn from the pack.
  static const double reachMeters = 1600;

  /// The water [point] reaches in [locator], or null. Only a point the
  /// repository quantizes stands for a cell around it and gets [reachMeters];
  /// a raw one (inside a swissBATHY3D lake, see
  /// [BathymetryRepository.quantumDegFor]) keeps the shore tolerance, so a
  /// neighbouring lake is not claimed for it.
  static LakeWater? waterFor(LakeLocator locator, GeoPoint point) =>
      locator.waterAt(
        point,
        toleranceMeters: BathymetryRepository.quantumDegFor(point) > 0
            ? math.max(reachMeters, locator.shoreToleranceMeters)
            : locator.shoreToleranceMeters,
      );

  /// Identifies what decides which cells [manifest] claims: its outlines and
  /// the archive revisions of its waters. A new key means the cells other
  /// sources answered inside its lakes are swept again.
  static String claimSweepKey(LakePackManifest manifest) {
    final ids = gridSourceIds(manifest).toList()..sort();
    final parts = [manifest.outlines?.sha256 ?? '', ...ids];
    return sha256.convert(utf8.encode(parts.join('\n'))).toString();
  }

  /// The grid source id of [water]: origin source (for the caption), water
  /// and archive revision (so grids of an old revision can be dropped).
  /// [revision] is the archive the tiles came from, when that is not the
  /// manifest's current one (an older offline copy).
  static String gridSourceId(LakeWater water, {String? revision}) =>
      '$gridSourcePrefix${water.sourceId}:${water.id}:'
      '${revision ?? lakeRevisionOf(water)}';

  /// Every grid source id the [manifest] can produce.
  static Set<String> gridSourceIds(LakePackManifest manifest) => {
    for (final w in manifest.waters) gridSourceId(w),
  };

  /// The resolver id; grids carry `lakepack:<origin source id>` so their
  /// caption names the survey and its licence.
  static const sourceId = 'lakepack';

  /// Grid id prefix; see [bathymetrySourceDisplayName].
  static const gridSourcePrefix = 'lakepack:';

  final Future<LakeLocator?> Function() _locator;

  /// The locator built from the copies kept on disk, read without the
  /// network; null keeps none.
  final Future<LakeLocator?> Function()? _keptLocator;
  final Future<LakeTileRepository?> Function() _tiles;

  /// The entries of the lakes downloaded for offline use (see
  /// [lakeWaterToRead]); null keeps none.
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

  /// The locator to decide with right now, or null when there is no usable
  /// pack (none published, a newer schema) or none is known yet.
  ///
  /// Never waits for the network and never fails: the resolver waits for
  /// every probe before it fetches from any source, and marks every answer
  /// provisional once one probe failed, so a slow or unreachable release
  /// endpoint would otherwise hold up or uncache every lookup in the world.
  /// The published pack's last answer; while it has none (still loading,
  /// or failing), the locator it last gave, else the copy kept on disk from
  /// the last fetch, else the locator this source last decided with. The
  /// pack is asked at most once per [liveRecheck]. With none known, the
  /// point counts as outside the pack: once a locator arrives, [onLocator]
  /// drops the cells cached meanwhile that the pack covers, so they are
  /// resolved again from it.
  Future<LakeLocator?> _safeLocator() async {
    final now = _clock();
    final askedAt = _liveAskedAt;
    if (askedAt == null || now.difference(askedAt) >= liveRecheck) {
      _liveAskedAt = now;
      await _askLive();
    }
    final live = _live;
    final published = live?.locator ?? _lastLive;
    final locator = live != null
        ? live.locator
        : published ?? await _keptSafely() ?? _seen;
    if (locator != null) {
      notice(locator, published: identical(locator, published));
      _seen = locator;
    }
    return locator;
  }

  /// The manifest [onLocator] last ran for.
  LakePackManifest? _noticed;

  /// Whether a locator of the published pack has been noticed.
  bool _publishedNoticed = false;

  /// Takes note of [locator], from the published pack or, without
  /// [published], the copy kept on disk: runs [onLocator] once for each new
  /// manifest and records its captions. Called by the source when it
  /// decides, and by its owner when the pack loads or changes elsewhere: a
  /// cached grid is served without asking the source, so a site whose
  /// lookups are all cache hits would otherwise keep a grid the pack
  /// outdates. A kept copy noticed after the published pack is ignored: it
  /// is older, and deciding with it would drop the newer grids.
  void notice(LakeLocator locator, {bool published = true}) {
    if (published) {
      _publishedNoticed = true;
    } else if (_publishedNoticed) {
      return;
    }
    if (identical(locator.manifest, _noticed)) return;
    _noticed = locator.manifest;
    rememberLakePackCaptions(locator.manifest);
    final callback = onLocator;
    if (callback == null) return;
    callback(locator).catchError((Object e) {
      _log.warning('Could not drop stale lake grids', error: e);
    }).ignore();
  }

  /// Asks the published pack, waiting only for an answer it already has: a
  /// future that has already completed (a provider that has loaded) lands
  /// in a microtask, before the zero timer fires; one still on its way goes
  /// on in the background and is taken when it lands.
  Future<void> _askLive() {
    final ask = ++_asks;
    final Future<LakeLocator?> future;
    try {
      future = _locator();
    } on Object catch (e) {
      _landed(ask, error: e);
      return Future.value();
    }
    final landed = future.then<void>(
      (locator) => _landed(ask, locator: locator),
      onError: (Object e) => _landed(ask, error: e),
    );
    return Future.any([landed, Future<void>.delayed(Duration.zero)]);
  }

  void _landed(int ask, {LakeLocator? locator, Object? error}) {
    if (ask < _answered) return;
    _answered = ask;
    if (error != null) {
      _log.debug('Lake pack unreachable', error: error);
      _live = null;
      return;
    }
    _live = (locator: locator);
    if (locator != null) _lastLive = locator;
  }

  /// The locator from the copies kept on disk, or null without one. Never
  /// throws: no kept copy is as good as an unreadable one.
  Future<LakeLocator?> _keptSafely() async {
    try {
      return await _keptLocator?.call();
    } on Object catch (e) {
      _log.debug('Kept lake pack unreadable', error: e);
      return null;
    }
  }

  @override
  Future<SourceCapability?> probe(GeoPoint center) async {
    final locator = await _safeLocator();
    final water = locator == null ? null : waterFor(locator, center);
    if (water == null) return null;
    final source = locator!.manifest.sourceById(water.sourceId);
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
    final locator = await _safeLocator();
    final water = locator == null ? null : waterFor(locator, center);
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

    // A revision downloaded for offline use still serves a lake whose
    // manifest has moved on.
    final read = lakeWaterToRead(water, await _offlineSafely());
    final tiles = <int, Uint8List>{};
    try {
      await Future.wait([
        for (var y = y0; y <= y1; y++)
          for (var x = x0; x <= x1; x++)
            repo.tile(read, zoom, x, y).then((bytes) {
              if (bytes != null) {
                tiles[(y - y0) * (x1 - x0 + 1) + (x - x0)] = bytes;
              }
            }),
      ]);
    } on RangeReadException catch (e) {
      // An archive that is gone (a moved release) stays so: falling through
      // without a failure lets the source behind it be cached, instead of
      // every lookup in the pack's lakes retrying for good. A refusal (403)
      // may be lifted, so it stays a failure and caches nothing: a
      // fallback cached for it would stay after the archive is back.
      if (!e.transient && e.unreadable) {
        _log.warning('Lake archive unreachable', error: e);
        throw BathymetryNoDataException('lake archive unreachable: $e');
      }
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
      waterLevelM: read.waterLevelM,
      maxCells: maxCells,
    );
    final grid = await _decode(job);
    // A grid read from an older archive is named after that revision and
    // kept provisional: it is drawn, but no row is written, so once the
    // current archive is there the next resolve reads it instead of a
    // cached grid from the old one.
    final older = read.asset.sha256 != water.asset.sha256;
    return BathymetryGrid(
      originLat: grid.originLat,
      originLon: grid.originLon,
      cellSizeLatDeg: grid.cellLat,
      cellSizeLonDeg: grid.cellLon,
      rows: grid.rows,
      cols: grid.cols,
      depthsMeters: grid.depths,
      sourceId: gridSourceId(
        water,
        revision: older ? lakeRevisionOf(read) : null,
      ),
      resolutionMeters: grid.cellLat * _metresPerDegree,
      fetchedAt: DateTime.now(),
      provisional: older,
    );
  }

  /// The entries of the lakes downloaded for offline use, or null. Never
  /// throws: a folder that cannot be listed offers no downloaded copy, and
  /// the lake is read over the network.
  Future<LakePackManifest?> _offlineSafely() async {
    try {
      return await _offline?.call();
    } on Object catch (e) {
      _log.debug('Offline lakes unreadable', error: e);
      return null;
    }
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
  );

  final double originLat, originLon, cellLat, cellLon;
  final int rows, cols;
  final List<double?> depths;
}

/// Decodes the tiles (Terrarium: elevation = R * 256 + G + B / 256 - 32768)
/// and samples them onto a regular latitude/longitude grid over the span,
/// row 0 at the south as [BathymetryGrid] expects.
_Grid _buildDepthGrid(_GridJob job) {
  const size = 256;
  final decoded = <int, img.Image>{};
  job.tiles.forEach((i, bytes) {
    final img.Image? image;
    try {
      image = img.decodeImage(bytes);
    } on Object {
      return; // a damaged tile is left out, not the whole grid
    }
    if (image != null && image.width == size && image.height == size) {
      decoded[i] = image;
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
  );
}
