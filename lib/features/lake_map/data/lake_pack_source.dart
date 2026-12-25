import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_source.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/data/tiles/pmtiles_reader.dart';
import 'package:submersion/features/lake_map/data/tiles/range_source.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';

const _log = LoggerService('lakePackSource');

/// The offline copy a grid was read from was updated or removed meanwhile.
/// Another read gets the archive now served; without one it is a failure for
/// now, never "no data".
class _CopyChangedException extends BathymetryFetchException {
  const _CopyChangedException()
    : super('the offline copy changed while it was read');
}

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
///
/// It answers from the coverage known on the device and never waits on the
/// pack host: without coverage it declines, as it does outside its lakes.
/// That is safe because the cache key of a point in a pack lake carries its
/// water and revision (BathymetryRepository.keyFor), so a fallback cached
/// before the coverage was known is never served for it afterwards.
class LakePackSource implements BathymetrySource {
  LakePackSource({
    required Future<LakeLocator?> Function() locator,
    required Future<LakeTileRepository?> Function() tiles,
    this.targetCells = 1024,
    this.maxCells = 2048,
    this.maxTiles = 64,
    this.reachMeters = 4000,
    this.goneAfter = const Duration(minutes: 10),
    DateTime Function()? clock,
  }) : _locator = locator,
       _tiles = tiles,
       _clock = clock ?? DateTime.now;

  /// At most this many tiles per grid: a coarser zoom is taken before more.
  final int maxTiles;

  /// Half the widest span requested (the 8 km base square): the probe claims
  /// a point whose square a pack lake may cross, and the fetch then decides
  /// with its own span.
  final double reachMeters;

  /// How long an archive has to stay missing (HTTP 404) before it counts as
  /// gone: the pack replaces a release's files in place, and for a few
  /// minutes the file is not there.
  final Duration goneAfter;

  /// The grid source id of [water]: origin source (for the caption), water
  /// and revision (archive and reference level, so grids of an old revision
  /// can be dropped; see [LakePackCoverage.revisionOf]). [archive] names the
  /// archive the tiles came from ([LakePackAsset.revision]) when it is not
  /// the current one: an outdated offline copy of the lake.
  static String gridSourceId(LakeWater water, {String? archive}) =>
      '$gridSourcePrefix${water.sourceId}:${water.id}:'
      '${archive == null ? LakePackCoverage.revisionOf(water) : '$archive-${water.waterLevelM}'}';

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
  final Future<LakeTileRepository?> Function() _tiles;

  final DateTime Function() _clock;

  /// When each archive now missing (by its URL) was first found missing.
  final Map<Uri, DateTime> _missingSince = {};

  /// Cells across the span the zoom level is chosen for.
  final int targetCells;

  /// Grids larger than this per side are downsampled.
  final int maxCells;

  /// Fetches started so far, numbering each one's tile reads.
  int _fetches = 0;

  /// Tiles dropped for not decoding (water revision and z/x/y), with the
  /// number of the next fetch then: one started from there read the tile
  /// afresh, so if it is still damaged the archive itself holds it so.
  final Map<String, int> _dropped = {};

  @override
  String get id => sourceId;

  @override
  bool get global => false;

  /// 0 for the same reason as swissBATHY3D: a request reaches this source
  /// only where a pack lake lies in its span, and a cell left unknown there
  /// is land around the lake, not a survey gap.
  @override
  double get minKnownFraction => 0.0;

  /// The coverage known on this device, or null. Never throws: a coverage
  /// that cannot be read counts as none, so the resolver goes on to the next
  /// source and caches its answer as usual (see the class doc for why that
  /// cannot outlive the coverage).
  Future<LakeLocator?> _knownLocator() async {
    try {
      return await _locator();
    } on Object catch (e) {
      _log.debug('Lake pack coverage unavailable', error: e);
      return null;
    }
  }

  @override
  Future<SourceCapability?> probe(GeoPoint center) async {
    final locator = await _knownLocator();
    // On the water, or with a lake crossing the square around it (a map
    // square centred off a narrow lake, issue #1511).
    final water = locator?.waterFor(center, reachMeters);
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
    final locator = await _knownLocator();
    final water = locator?.waterFor(center, spanMeters / 2);
    if (water == null) {
      throw const BathymetryNoDataException('no lake pack lake in the span');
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
    // Failing at the first change would hand the site a coarser source, which
    // is kept for the session: the change itself already asked for the grid
    // again, and that request joined this one.
    for (var attempt = 1; ; attempt++) {
      try {
        return await _fetchFrom(repo, water, center, spanMeters: spanMeters);
      } on _CopyChangedException {
        if (attempt == _maxCopyReads) rethrow;
      }
    }
  }

  /// How often a grid is started over because the offline copy it was read
  /// from changed, the first read included.
  static const _maxCopyReads = 3;

  /// One read of the grid, from the archive serving [water] now.
  Future<BathymetryGrid> _fetchFrom(
    LakeTileRepository repo,
    LakeWater water,
    GeoPoint center, {
    required double spanMeters,
  }) async {
    final half = spanMeters / 2;
    // The span in degrees, and the tile range covering it.
    final dLat = half / _metresPerDegree;
    final dLon =
        half / (_metresPerDegree * math.cos(center.latitude * math.pi / 180));
    final south = center.latitude - dLat, north = center.latitude + dLat;
    final west = center.longitude - dLon, east = center.longitude + dLon;
    // The archive read may be an older offline copy, which lacks the zooms a
    // newer release added: what it has decides. The whole grid is read as
    // that copy, never mixed with tiles cached from the current archive: the
    // two may differ in water level and survey, a step along a tile's edge.
    final served = await repo.servedAs(water);
    var zoom = zoomFor(spanMeters, center.latitude, served);
    int count(int z) {
      final n = 1 << z;
      return (_tileX(east, n) - _tileX(west, n) + 1) *
          (_tileY(south, n) - _tileY(north, n) + 1);
    }

    while (zoom > served.minZoom && count(zoom) > maxTiles) {
      zoom--;
    }
    if (count(zoom) > maxTiles) {
      throw const BathymetryNoDataException('span too large for the pack');
    }
    final n = 1 << zoom;
    final x0 = _tileX(west, n), x1 = _tileX(east, n);
    final y0 = _tileY(north, n), y1 = _tileY(south, n);

    // Taken before the reads: a tile dropped from here on is read afresh.
    final started = _fetches++;
    final tiles = <int, Uint8List>{};
    // The revision that answered for each tile, those it does not have
    // included: an outdated offline copy of the lake serves older ones.
    final revisions = <String>{};
    try {
      await Future.wait([
        for (var y = y0; y <= y1; y++)
          for (var x = x0; x <= x1; x++)
            repo.tileWithRevision(served, zoom, x, y).then((read) {
              revisions.add(read.revision);
              final bytes = read.bytes;
              if (bytes != null) {
                tiles[(y - y0) * (x1 - x0 + 1) + (x - x0)] = bytes;
              }
            }),
      ]);
      await _expectStillServed(repo, water, served);
      _missingSince.remove(served.asset.url);
    } on RangeReadException catch (e) {
      await _expectStillServed(repo, water, served);
      // An archive that is gone (a moved release) stays so: falling through
      // without a failure lets the source behind it be cached, instead of
      // every lookup in the pack's lakes retrying for good. A refusal (403)
      // may be lifted, and one only just missing may be a file being
      // replaced, so these stay a failure and cache nothing: a fallback
      // cached for them would stay after the archive is back.
      if (!e.transient &&
          e.unreadable &&
          (e.status != 404 || _staysMissing(served.asset.url))) {
        _log.warning('Lake archive unreachable', error: e);
        throw BathymetryNoDataException('lake archive unreachable: $e');
      }
      throw BathymetryFetchException('lake tiles: $e');
    } on PmTilesException catch (e) {
      _log.warning('Lake archive unreadable', error: e);
      throw BathymetryNoDataException('lake archive unreadable: $e');
    }
    final current = water.asset.revision;
    final archive = revisions.firstWhere(
      (r) => r != current,
      orElse: () => current,
    );
    if (tiles.isEmpty) {
      if (archive != current) {
        // Only the current archive says for good that a place has no data: as
        // that, a coarser source would be cached here and outlast the update
        // of the copy.
        throw const BathymetryFetchException(
          'no tiles in the span in an outdated offline copy',
        );
      }
      throw const BathymetryNoDataException('no lake tiles in the span');
    }

    // The entry of the archive read, whose level its elevations go with.
    final credited = archive == served.asset.revision
        ? water.copyWith(
            sourceId: served.sourceId,
            waterLevelM: served.waterLevelM,
          )
        : water;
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
      waterLevelM: credited.waterLevelM,
      maxCells: maxCells,
    );
    final grid = await _decode(job);
    final across = x1 - x0 + 1;
    String keyOf(int i) =>
        '${water.id}@${served.asset.sha256}/$zoom/'
        '${x0 + i % across}/${y0 + i ~/ across}';
    if (_dropped.isNotEmpty) {
      // Decoded now: a later failure of these is news again.
      final bad = grid.undecodable.toSet();
      for (final i in tiles.keys) {
        if (!bad.contains(i)) _dropped.remove(keyOf(i));
      }
    }
    // A damaged tile is not "no data": its holes would be cached with the
    // grid as final, and its bytes kept in the tile cache. It is dropped
    // and the grid fails for now, so the next resolve fetches it again.
    // One still damaged when read afresh is bad in the archive itself (or
    // in an offline copy, which no drop reaches): asking again would fail
    // every resolve for good, so it is left out as no data.
    bool readAfresh(int i) {
      final droppedAt = _dropped[keyOf(i)];
      return droppedAt != null && started >= droppedAt;
    }

    final fresh = [
      for (final i in grid.undecodable)
        if (!readAfresh(i)) i,
    ];
    if (fresh.isNotEmpty) {
      for (final i in fresh) {
        _dropped[keyOf(i)] = _fetches;
        try {
          await repo.forget(served, zoom, x0 + i % across, y0 + i ~/ across);
        } on Object catch (e) {
          _log.warning('Could not drop a damaged lake tile', error: e);
        }
      }
      throw BathymetryFetchException(
        '${fresh.length} lake tiles would not decode',
      );
    }
    if (grid.undecodable.isNotEmpty) {
      _log.warning(
        '${grid.undecodable.length} lake tiles of ${water.id} do not decode '
        'in the archive; left out',
      );
    }
    // Labelled with the archive that supplied the tiles (review on #5739):
    // a grid that read an outdated offline copy, even in part, carries that
    // copy's revision, so the stale sweep drops it once the current archive
    // is read instead, rather than keeping it as current for good. The
    // survey it credits and the level it names are that copy's too.
    return BathymetryGrid(
      originLat: grid.originLat,
      originLon: grid.originLon,
      cellSizeLatDeg: grid.cellLat,
      cellSizeLonDeg: grid.cellLon,
      rows: grid.rows,
      cols: grid.cols,
      depthsMeters: grid.depths,
      sourceId: gridSourceId(
        credited,
        archive: archive == current ? null : archive,
      ),
      resolutionMeters: grid.cellLat * _metresPerDegree,
      fetchedAt: DateTime.now(),
    );
  }

  /// Throws [_CopyChangedException] when an older offline copy, [served],
  /// stopped serving [water] while its tiles were read: once the copy is
  /// removed they are asked of its URL, where the pack may have put the
  /// current archive.
  static Future<void> _expectStillServed(
    LakeTileRepository repo,
    LakeWater water,
    LakeWater served,
  ) async {
    if (served.asset.sha256 == water.asset.sha256) return;
    final now = await repo.servedAs(water);
    if (now.asset.sha256 != served.asset.sha256) {
      throw const _CopyChangedException();
    }
  }

  /// Notes that the archive at [url] is missing now, and tells whether it
  /// already was [goneAfter] ago, with no read of it since.
  bool _staysMissing(Uri url) {
    final now = _clock();
    final since = _missingSince.putIfAbsent(url, () => now);
    return now.difference(since) >= goneAfter;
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
