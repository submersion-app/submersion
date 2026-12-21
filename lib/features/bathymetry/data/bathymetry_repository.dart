import 'dart:math' as math;

import 'package:drift/drift.dart';

import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_cache_budget.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_grid_codec.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_region_pins.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_resolver.dart';
import 'package:submersion/features/bathymetry/data/sources/swiss_lake_levels.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';

const _log = LoggerService('BathymetryRepository');

/// Cache-first bathymetry access. Grids cache per quantized 0.02 degree
/// coordinate cell (nearby sites, re-pinned sites, and site-less GPS dives
/// share one fetch) -- EXCEPT inside a swissBATHY3D lake, where that cell
/// (~2.2 km x 1.5 km at Swiss latitudes) is coarser than the 1 km tiles the
/// source actually serves, so two real dive sites in the same cell but
/// different tiles would wrongly share one grid. There, [quantumDegFor]
/// returns 0 and the raw coordinate is used as-is: no false coalescing,
/// while [SwissBathyTileCacheRepository] still dedupes the actual tile
/// downloads (see swissbathy3d_source.dart), so this never multiplies
/// network requests. Definitive negatives cache as 'empty'; transient
/// failures write NO row so the next visit retries, and so does a grid the
/// resolver only reached because a better source failed transiently (a
/// provisional [BathymetryResolution]). Never throws: null simply means
/// "no real terrain available right now".
///
/// Known trade-off, deliberately deferred to issue #1511: keying Swiss
/// coordinates raw also gives up the outer cache's coalescing for them, so
/// two points a few metres apart (a re-pinned site, a site-less GPS dive)
/// each pay their own resolve and stitch even though they land on the same
/// 1 km tiles. That cost is CPU, not network, because the tile downloads
/// underneath are still deduped. Keying by LV95 tile (or by the tile range
/// the span covers) would buy the coalescing back without reintroducing the
/// false sharing this branch exists to prevent, but it belongs with the
/// pre-processed-data work in #1511 rather than in the correctness fixes
/// here: that issue may replace the live STAC fetch outright, which would
/// change what the right key even is.
class BathymetryRepository {
  static const int maxGridDim = 120;

  /// Bumped whenever source SELECTION changes, not just the span. Cached
  /// rows never expire, so without this every already-visited site would
  /// keep serving the grid its old resolver chose. Old rows go inert, the
  /// same way the 4 km rows did when the span went to 8 km.
  ///
  /// v3: the swissBATHY3D lake whitelist changed (Greifensee/Lago di
  /// Lugano/Pfäffikersee removed, Lac de Joux/Lungernsee/Silsersee/
  /// Silvaplanersee/Rotsee added) -- without bumping this, a coordinate at
  /// one of the five newly-covered lakes that had already cached a
  /// fallback grid from a coarser regional/global source would keep
  /// serving that stale grid forever instead of re-resolving through
  /// swissBATHY3D now that it covers it (Copilot review).
  ///
  /// v4 (#1763, already merged): forces a fresh outer read for an install
  /// that already visited this v3 whitelist fix, so it also reaches
  /// #1763's inner swiss_bathy_tile_cache reference-level fix instead of
  /// the outer cache masking it forever.
  ///
  /// v5 here: this branch's own cross-lake fix (resolving each tile's
  /// lake independently instead of the fetch center's lake for all of
  /// them) changes what some ALREADY-v4-cached Rotsee/Vierwaldstättersee-
  /// area coordinates should have resolved to, so those rows need one
  /// more forced re-resolution too.
  ///
  /// v6 (#1770): before that fix, a grid won only because a better source
  /// failed transiently was cached as a final answer. Those rows look
  /// exactly like legitimate ones and `_load` serves them before the
  /// resolver runs, so without this bump a site already downgraded by one
  /// network hiccup would stay downgraded forever.
  ///
  /// The lake pack (#1511) needs no bump: a point in a pack lake gets a key
  /// of its own that names its water and revision (see [keyFor]), so the
  /// fallback grids cached for it before are never served again, and every
  /// other point resolves as before.
  static const String selectionGeneration = 'v6';
  static const double quantumDeg = 0.02;

  final LocalCacheDatabase _db;
  final BathymetryResolver _resolver;
  final int _byteBudget;
  final DateTime Function() _now;
  final void Function()? _onRead;
  final Map<String, Future<BathymetryGrid?>> _inFlight = {};

  /// [byteBudget] caps the stored grid bytes (see
  /// [evictBathymetryCacheOverBudget]); [now] is the clock rows are stamped
  /// with. Both are overridable for tests. [onRead] runs at every grid
  /// request, cache hits included, so the lake pack can check for a newer
  /// release even when no grid is missing (issue #1511).
  BathymetryRepository({
    required LocalCacheDatabase db,
    required BathymetryResolver resolver,
    int byteBudget = kBathymetryCacheByteBudget,
    DateTime Function()? now,
    void Function()? onRead,
  }) : _db = db,
       _resolver = resolver,
       _byteBudget = byteBudget,
       _now = now ?? DateTime.now,
       _onRead = onRead;

  /// The cache granularity that applies to [c]: 0 (no quantization, use the
  /// raw coordinate) inside a swissBATHY3D lake or a lake pack lake,
  /// [quantumDeg] everywhere else. Mirrors [SwissBathy3dSource.covers] and
  /// the lake pack's coverage check (LakePackSource.probe) -- the same "is
  /// this lake coverage" checks the resolver itself uses to pick those
  /// sources -- so this stays in lockstep even though it runs ahead of the
  /// resolver, at every call site that builds a cache/provider key from a
  /// raw coordinate. A pack lake point must keep its own coordinate: the
  /// pack decides coverage there with a shore tolerance of 150 m, and a
  /// 0.02 degree cell centre can lie over a kilometre away (issue #1511).
  static double quantumDegFor(GeoPoint c) =>
      findSwissLake(c) != null || LakePackCoverage.waterAt(c) != null
      ? 0
      : quantumDeg;

  /// Marks the key part that names a lake pack water and revision.
  static const String lakeKeyTag = 'lake:';

  /// A point inside [cell] that [quantize] maps back to [cell] itself.
  ///
  /// A cell's corner does not always do that: 0.06 / 0.02 is 2.9999999999999996
  /// in floating point, so flooring a corner again can land on the cell below
  /// and fetch a square centred 2.2 km away. The cell's centre floors back
  /// cleanly. A Swiss lake coordinate is not quantized and is returned as is.
  static GeoPoint cellPoint(({double lat, double lon}) cell) {
    final corner = GeoPoint(cell.lat, cell.lon);
    final quantum = quantumDegFor(corner);
    if (quantum <= 0) return corner;
    return GeoPoint(cell.lat + quantum / 2, cell.lon + quantum / 2);
  }

  static ({double lat, double lon}) quantize(GeoPoint c) {
    final quantum = quantumDegFor(c);
    if (quantum <= 0) return (lat: c.latitude, lon: c.longitude);
    double q(double v) => (v / quantum).floorToDouble() * quantum;
    return (lat: q(c.latitude), lon: q(c.longitude));
  }

  /// Whether [spanMeters] asks for a narrower-than-base-square LOD patch
  /// (the `medium`/`fine` stages in `bathymetry_lod.dart`), as opposed to
  /// the always-loaded 8 km base square. A patch is requested for one
  /// specific site's zoomed-in view, so it must resolve at the site's EXACT
  /// coordinate: the quantized 0.02 degree cell center used for the base
  /// square can sit ~1.1-1.5 km away, which dwarfs a patch's own half-width
  /// (e.g. 250 m for `fine`) and can point the patch nowhere near the real
  /// site.
  static bool _isPatchSpan(double? spanMeters) =>
      spanMeters != null && spanMeters < BathymetryResolver.defaultSpanMeters;

  static String keyFor(GeoPoint c, {double? spanMeters}) {
    // The span AND the selection generation are part of the key: cached
    // rows never expire, so any change that would resolve a coordinate
    // differently must miss the old rows and refetch. Stale rows are inert
    // leftovers in this local-only cache.
    //
    // Defaulting to [BathymetryResolver.defaultSpanMeters] when [spanMeters]
    // is omitted keeps every existing base-square cache key byte-for-byte
    // unchanged; only an explicit (smaller) LOD-patch span produces a
    // different, additional key.
    final span = (spanMeters ?? BathymetryResolver.defaultSpanMeters).round();
    final water = LakePackCoverage.waterAt(c);
    if (water != null) {
      // A lake pack lake (issue #1511): the raw coordinate, like the Swiss
      // branch below, so a shore site and an inland site in one cell never
      // share a row; and the water and its revision (archive and reference
      // level), so a corrected release misses the old rows instead of
      // serving them, whether or not anything else is missing.
      return '${c.latitude.toStringAsFixed(6)},'
          '${c.longitude.toStringAsFixed(6)}@$span$selectionGeneration'
          '@$lakeKeyTag${water.id}:${LakePackCoverage.revisionOf(water)}';
    }
    final lake = findSwissLake(c);
    if (lake != null) {
      // The lake's OWN mean level rides along in the key, not just
      // selectionGeneration: _load returns a matching outer row before the
      // resolver -- and so before SwissBathyTileCacheRepository.read's own
      // reference-level check -- ever runs again, so a FUTURE correction
      // to this lake's documented level (independent of any code change,
      // and so not covered by any one-time generation bump) would
      // otherwise keep serving the outer cache's stale depths forever
      // (Copilot review). Folding the level in here means only the
      // coordinates of the ACTUALLY corrected lake miss, not the whole
      // cache, and needs no manual bump at all going forward.
      //
      // Raw coordinate, not a quantized cell corner: needs enough decimals
      // to actually distinguish nearby sites (2 decimals is ~1 km at these
      // latitudes -- exactly the coalescing this branch exists to avoid).
      // See the class doc for the cache-coalescing this gives up, and why
      // that is deferred to issue #1511.
      return '${c.latitude.toStringAsFixed(6)},'
          '${c.longitude.toStringAsFixed(6)}@$span$selectionGeneration'
          '@${lake.meanLevelMeters}'
          // A pack lake that reaches the square (the same lake, when the
          // site lies past the pack's shore tolerance): the pack serves it,
          // so a row cached before the pack could must be missed.
          '${_nearSuffix(c, span)}';
    }
    if (_isPatchSpan(spanMeters)) {
      // Same reasoning as the lake branch above, for a different reason: a
      // patch is resolved at the exact site coordinate (see _isPatchSpan),
      // so two real sites a few hundred metres apart -- well within one
      // quantized cell -- must not collide on the same cache row.
      return '${c.latitude.toStringAsFixed(6)},'
          '${c.longitude.toStringAsFixed(6)}@$span$selectionGeneration'
          '${_nearSuffix(c, span)}';
    }
    final q = quantize(c);
    return _cellKey(q.lat, q.lon, span);
  }

  /// Marks the key part that names the lake pack water crossing a request's
  /// square (issue #1511).
  static const String nearKeyTag = 'near:';

  /// The key of the quantized cell with corner [lat], [lon]. A cell whose
  /// square a pack lake crosses names that water and its revision, so the
  /// fallback cached for it before the pack could serve it, or under an
  /// older release, is missed and resolved again (issue #1511). Built from
  /// the cell alone, so [isCurrentKey] can rebuild it from the key.
  static String _cellKey(double lat, double lon, int span) =>
      '${lat.toStringAsFixed(2)},${lon.toStringAsFixed(2)}'
      '@$span$selectionGeneration'
      '${_nearSuffix(GeoPoint(lat + quantumDeg / 2, lon + quantumDeg / 2), span)}';

  /// `@near:<water>:<revision>` when a pack lake crosses the [span] square
  /// around [center], else empty.
  static String _nearSuffix(GeoPoint center, int span) {
    // The same choice the pack's fetch makes, so the key names the water
    // the grid is read from.
    final water = LakePackCoverage.waterFor(center, span / 2);
    if (water == null) return '';
    return '@$nearKeyTag${water.id}:${LakePackCoverage.revisionOf(water)}';
  }

  /// Whether [key] is one [keyFor] could still build, so a lookup can still
  /// reach its row. Anything else is one of the inert leftovers [keyFor]
  /// describes, and the local cache sweep deletes it (issue #1929).
  ///
  /// The generation has to match exactly: a generation 1 key ends in a bare
  /// `@8000`, so a prefix or substring test would keep every generation.
  ///
  /// A quantized base-square key stores its cell corner rather than the site,
  /// and flooring can put that corner inside a lake box while the site itself
  /// is outside every lake, so it cannot be rebuilt from the key alone. It is
  /// current at any span the base square uses. Every other key carries the raw
  /// coordinate it was built from, so it is current exactly when [keyFor]
  /// rebuilds it byte for byte. That catches a lake key under a level the lake
  /// no longer documents, a lake coordinate keyed without its level, and a
  /// raw-coordinate key at a span that never keys by the raw coordinate.
  static bool isCurrentKey(String key) {
    final parts = key.split('@');
    // A Swiss lake key can carry a fourth part, the pack water near it.
    if (parts.length < 2 || parts.length > 4) return false;
    if (parts.length == 4 && !parts[3].startsWith(nearKeyTag)) return false;
    final spanGeneration = _currentSpanGeneration.firstMatch(parts[1]);
    if (spanGeneration == null) return false;
    final span = double.parse(spanGeneration.group(1)!);
    // A long enough digit run parses to infinity, which keyFor's round()
    // throws on. The sweep checks every cached key and must not abort on one.
    if (!span.isFinite || span <= 0) return false;

    final coordinate = parts[0].split(',');
    if (coordinate.length != 2) return false;
    final lat = double.tryParse(coordinate[0]);
    final lon = double.tryParse(coordinate[1]);
    // tryParse accepts NaN and Infinity, which keyFor would format back into
    // an identical key; no real coordinate produces either.
    if (lat == null || !lat.isFinite || lat.abs() > 90) return false;
    if (lon == null || !lon.isFinite || lon.abs() > 180) return false;

    // A lake pack key can only be judged against the coverage that built it.
    // The sweep may run before any coverage is read; such a key stays.
    final names =
        parts.length == 4 ||
        (parts.length == 3 &&
            (parts[2].startsWith(lakeKeyTag) ||
                parts[2].startsWith(nearKeyTag)));
    if (names && LakePackCoverage.locator == null) return true;
    if (coordinate.every(_hasTwoDecimals) &&
        (parts.length == 2 || (names && parts[2].startsWith(nearKeyTag)))) {
      // A cell key, rebuilt from its cell: current while no pack lake
      // crosses its square, or under the water and revision now crossing it.
      return !_isPatchSpan(span) && _cellKey(lat, lon, span.round()) == key;
    }
    return keyFor(GeoPoint(lat, lon), spanMeters: span) == key;
  }

  static final RegExp _currentSpanGeneration = RegExp(
    '^([0-9]+)${RegExp.escape(selectionGeneration)}\$',
  );

  /// The shape `toStringAsFixed(2)` gives a quantized cell corner.
  static bool _hasTwoDecimals(String value) {
    final dot = value.indexOf('.');
    return dot >= 0 && value.length - dot - 1 == 2;
  }

  /// Whether the cache holds a DEFINITIVE answer (grid or empty) for this
  /// coordinate's cell (or, with [spanMeters], for its LOD patch cell --
  /// see [getGridForSpan]). False means a null from [getGrid]/
  /// [getGridForSpan] was transient (network failure, broken cache) and
  /// worth retrying later.
  Future<bool> hasCachedAnswer(GeoPoint center, {double? spanMeters}) =>
      _hasRow(keyFor(center, spanMeters: spanMeters));

  Future<bool> _hasRow(String key) async {
    try {
      final row = await (_db.select(
        _db.bathymetryCache,
      )..where((t) => t.cacheKey.equals(key))).getSingleOrNull();
      return row != null;
    } catch (_) {
      return false;
    }
  }

  /// The base square's grid around [center]. [key], when given, is the row
  /// read and written in place of [keyFor]'s: a region download pins its
  /// keys before it fetches, and the lake pack's coverage can change in
  /// between (issue #1511), so the grid must land under the key it pinned.
  Future<BathymetryGrid?> getGrid(GeoPoint center, {String? key}) {
    _onRead?.call();
    key ??= keyFor(center);
    return _inFlight[key] ??= _guardedLoad(
      key,
      center,
      BathymetryResolver.defaultSpanMeters,
      maxGridDim,
    )..whenComplete(() => _inFlight.remove(key));
  }

  /// A smaller, additional LOD patch grid around [center] -- e.g. the
  /// `medium`/`fine`/`superFine` stages in `bathymetry_lod.dart` -- fetched
  /// and cached independently of the always-loaded [defaultSpanMeters] base
  /// square. Shares every cache/dedup/quantization rule with [getGrid]; the
  /// span (and so the cache key) differs, and [maxDim] lets a stage ask for
  /// a finer downsample cap than the base square's (see
  /// [BathymetryLodStage.maxGridDim]'s doc) -- defaults to this
  /// repository's own [maxGridDim] when omitted. Not folded into the cache
  /// key: every stage that calls this today has its own, unique span, so
  /// [spanMeters] alone already disambiguates the row.
  Future<BathymetryGrid?> getGridForSpan(
    GeoPoint center,
    double spanMeters, {
    int? maxDim,
  }) {
    _onRead?.call();
    final key = keyFor(center, spanMeters: spanMeters);
    return _inFlight[key] ??= _guardedLoad(
      key,
      center,
      spanMeters,
      maxDim ?? maxGridDim,
    )..whenComplete(() => _inFlight.remove(key));
  }

  /// The scene must survive ANY cache/fetch failure (a broken table, an
  /// unexpected parser error) by degrading to synthesized terrain — so
  /// every failure becomes a null grid, treated as transient (no caching).
  ///
  /// Logged via [LoggerService] rather than a debug-only `assert`/`print` —
  /// the previous debug-only logging meant a release build (including a
  /// TestFlight/Play Store beta) had no way to tell "no data because
  /// nothing covers this coordinate" apart from "swissBATHY3D itself is
  /// failing for a diagnosable reason", both of which render identically as
  /// "keine Daten verfügbar" in the UI.
  ///
  /// [LoggerService]'s persistent file backend and the in-app debug log
  /// viewer are still gated behind the user's own "Debug-Modus" setting
  /// (see `main.dart`), on purpose — bathymetry log lines embed GPS
  /// coordinates, so writing them to disk for every install by default
  /// would be a real privacy cost most users never asked for (Copilot
  /// review). The fix here is still a genuine improvement over the old
  /// `assert`: it no longer requires a DEBUG BUILD, which a real user's
  /// installed release/beta app can never be — only that the user (or a
  /// support conversation walking them through it) flips Debug-Modus on in
  /// Settings before reproducing, in any build.
  Future<BathymetryGrid?> _guardedLoad(
    String key,
    GeoPoint center,
    double spanMeters,
    int maxDim,
  ) async {
    try {
      final grid = await _load(key, center, spanMeters, maxDim);
      if (grid != null) return grid;
      // No grid and no definitive answer cached: a transient failure, which
      // offline is every fetch.
      if (await _hasRow(key)) return null;
      return await _pinnedFallback(key);
    } catch (e, stackTrace) {
      _log.warning(
        'getGrid($key) degraded to null',
        error: e,
        stackTrace: stackTrace,
      );
      try {
        return await _pinnedFallback(key);
      } catch (_) {
        return null;
      }
    }
  }

  /// The newest grid a downloaded region holds for the same cell and span
  /// under an earlier selection generation (issue #5356).
  ///
  /// A release that bumps [selectionGeneration] changes every key, and the
  /// fresh fetch it calls for cannot happen offline. A region downloaded to
  /// be used offline keeps its older grids pinned, and this serves them
  /// until a fetch succeeds again.
  ///
  /// The generation ends the key's span part, not the key: a Swiss lake's
  /// key carries the lake's level after it (`...@8000v6@419.07`). The
  /// prefix stops before the generation, so an older grid of any
  /// generation, and of the lake at any level, can stand in.
  ///
  /// A lake pack key (issue #1511) also takes, in this order, the grid a
  /// region pinned for a nearby square of the same water and revision (a
  /// region pins the squares of the map, each keyed at its own cell centre,
  /// while a site asks for its own coordinate), then the grid pinned under
  /// the cell key its point had before the pack's coverage was known.
  Future<BathymetryGrid?> _pinnedFallback(String key) async {
    final parts = key.split('@');
    if (parts.length < 2 || !parts[1].endsWith(selectionGeneration)) {
      return null;
    }
    final span = parts[1].substring(
      0,
      parts[1].length - selectionGeneration.length,
    );
    final coordinate = parts[0].split(',');
    final lat = coordinate.length == 2 ? double.tryParse(coordinate[0]) : null;
    final lon = coordinate.length == 2 ? double.tryParse(coordinate[1]) : null;
    final lakeKey =
        parts.length == 3 &&
        parts[2].startsWith(lakeKeyTag) &&
        lat != null &&
        lon != null;

    var row = await _newestPinned('${parts[0]}@$span');
    if (row == null && lakeKey) {
      // The water and revision named by a square keyed on the lake, or by
      // one the lake crosses away from its centre.
      final water = parts[2].substring(lakeKeyTag.length);
      row = await _nearestPinnedOfWater(lat, lon, [
        '@${parts[1]}@$lakeKeyTag$water',
        '@${parts[1]}@$nearKeyTag$water',
      ]);
    }
    if (row == null && lakeKey) {
      double q(double v) => (v / quantumDeg).floorToDouble() * quantumDeg;
      row = await _newestPinned(
        '${q(lat).toStringAsFixed(2)},${q(lon).toStringAsFixed(2)}@$span',
      );
    }
    if (row == null) return null;
    return BathymetryGridCodec.decodeStored(
      blob: row.gridBlob,
      json: row.gridJson,
    );
  }

  /// The newest pinned 'ok' row whose key starts with [prefix].
  Future<BathymetryCacheData?> _newestPinned(String prefix) {
    final cache = _db.bathymetryCache;
    return (_db.select(cache)
          ..where(
            (c) =>
                c.cacheKey.like('$prefix%') &
                c.status.equals('ok') &
                c.cacheKey.isInQuery(_pinnedKeys()),
          )
          ..orderBy([(c) => OrderingTerm.desc(c.fetchedAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  /// The pinned 'ok' row whose key ends with one of [suffixes] (the span,
  /// generation, water and revision of a lake or near key) and whose centre
  /// lies nearest
  /// [lat], [lon], no further than one cell away: its grid, a base square
  /// several cells wide, then covers the point.
  Future<BathymetryCacheData?> _nearestPinnedOfWater(
    double lat,
    double lon,
    List<String> suffixes,
  ) async {
    final cache = _db.bathymetryCache;
    final rows =
        await (_db.select(cache)..where(
              (c) =>
                  suffixes
                      .map((suffix) => c.cacheKey.like('%$suffix'))
                      .reduce((a, b) => a | b) &
                  c.status.equals('ok') &
                  c.centerLat.isBetweenValues(
                    lat - quantumDeg,
                    lat + quantumDeg,
                  ) &
                  c.centerLon.isBetweenValues(
                    lon - quantumDeg,
                    lon + quantumDeg,
                  ) &
                  c.cacheKey.isInQuery(_pinnedKeys()),
            ))
            .get();
    final cosLat = math.cos(lat * math.pi / 180);
    double distance(BathymetryCacheData r) {
      final dLat = r.centerLat - lat;
      final dLon = (r.centerLon - lon) * cosLat;
      return dLat * dLat + dLon * dLon;
    }

    BathymetryCacheData? nearest;
    for (final r in rows) {
      if (nearest == null || distance(r) < distance(nearest)) nearest = r;
    }
    return nearest;
  }

  BaseSelectStatement _pinnedKeys() {
    final pins = _db.bathymetryRegionPins;
    return _db.selectOnly(pins)..addColumns([pins.cacheKey]);
  }

  Future<BathymetryGrid?> _load(
    String key,
    GeoPoint center,
    double spanMeters,
    int maxDim,
  ) async {
    final row = await (_db.select(
      _db.bathymetryCache,
    )..where((t) => t.cacheKey.equals(key))).getSingleOrNull();
    if (row != null) {
      if (row.status != 'ok') {
        return null; // 'empty' / 'unavailable': definitive, no refetch
      }
      final cached = BathymetryGridCodec.decodeStored(
        blob: row.gridBlob,
        json: row.gridJson,
      );
      if (cached != null) {
        await _recordHit(row, cached);
        return cached;
      }
      // An 'ok' row without a decodable grid is corruption: left in place
      // it would wedge this cell on synthesized terrain forever AND read
      // as a definitive answer to the retry logic. Drop it and fall
      // through to a fresh resolve.
      await (_db.delete(
        _db.bathymetryCache,
      )..where((t) => t.cacheKey.equals(key))).go();
    }

    // Fetch centered on the quantized CELL CENTER so every coordinate in
    // the cell gets the same, fully covering grid -- except where
    // [quantumDegFor] opts out of quantization (swissBATHY3D lakes), or
    // where [spanMeters] asks for a narrower-than-base-square LOD patch
    // (see [_isPatchSpan]): in both cases the raw coordinate itself IS the
    // fetch center, no cell to center on. A patch's own half-width is often
    // smaller than the quantized cell's offset from the real coordinate, so
    // snapping it to the cell center could point the patch nowhere near the
    // actual site.
    final quantum = _isPatchSpan(spanMeters) ? 0.0 : quantumDegFor(center);
    final q = quantize(center);
    final fetchCenter = quantum > 0
        ? GeoPoint(q.lat + quantum / 2, q.lon + quantum / 2)
        : center;
    final res = await _resolver.resolve(fetchCenter, spanMeters: spanMeters);
    final resolved = res.grid;
    if (resolved != null) {
      final grid = _cropToSpan(
        resolved,
        fetchCenter,
        spanMeters,
      ).downsampleTo(maxDim);
      // A provisional grid won only because a better source failed
      // transiently (issue #1770): show it, but write no row, so the next
      // resolve retries the preferred source instead of the cache pinning
      // this fallback forever.
      if (!res.definitive) return grid;
      final blob = BathymetryGridCodec.encode(grid);
      final now = _now().millisecondsSinceEpoch;
      await _db
          .into(_db.bathymetryCache)
          .insertOnConflictUpdate(
            BathymetryCacheCompanion.insert(
              cacheKey: key,
              centerLat: fetchCenter.latitude,
              centerLon: fetchCenter.longitude,
              status: 'ok',
              sourceId: Value(grid.sourceId),
              resolutionMeters: Value(grid.resolutionMeters),
              gridJson: const Value(null),
              gridBlob: Value(blob),
              gridBytes: Value(blob.length),
              fetchedAt: now,
              lastUsedAt: Value(now),
            ),
          );
      await _enforceBudget();
      return grid;
    }
    if (res.definitive) {
      await _db
          .into(_db.bathymetryCache)
          .insertOnConflictUpdate(
            BathymetryCacheCompanion.insert(
              cacheKey: key,
              centerLat: fetchCenter.latitude,
              centerLon: fetchCenter.longitude,
              status: 'empty',
              gridJson: const Value(null),
              gridBlob: const Value(null),
              gridBytes: const Value(null),
              fetchedAt: _now().millisecondsSinceEpoch,
            ),
          );
    }
    return null; // transient: no row, next call retries
  }

  /// Bookkeeping for a cache hit: a legacy JSON row is rewritten in the
  /// compact form (issue #4258), and the last-read stamp the byte budget
  /// evicts by is refreshed once it is [kBathymetryCacheTouchInterval] old.
  ///
  /// Never fails the read: the grid is already in hand, and losing it to a
  /// bookkeeping write would degrade the scene to synthesized terrain.
  Future<void> _recordHit(BathymetryCacheData row, BathymetryGrid grid) async {
    final now = _now();
    try {
      final BathymetryCacheCompanion update;
      if (row.gridBlob == null) {
        final blob = BathymetryGridCodec.encode(grid);
        update = BathymetryCacheCompanion(
          gridJson: const Value(null),
          gridBlob: Value(blob),
          gridBytes: Value(blob.length),
          lastUsedAt: Value(now.millisecondsSinceEpoch),
        );
      } else {
        final usedAt = row.lastUsedAt ?? row.fetchedAt;
        final age = now.millisecondsSinceEpoch - usedAt;
        if (age >= 0 && age < kBathymetryCacheTouchInterval.inMilliseconds) {
          return;
        }
        update = BathymetryCacheCompanion(
          lastUsedAt: Value(now.millisecondsSinceEpoch),
        );
      }
      await (_db.update(
        _db.bathymetryCache,
      )..where((t) => t.cacheKey.equals(row.cacheKey))).write(update);
    } catch (e, stackTrace) {
      _log.warning(
        'cache bookkeeping for ${row.cacheKey} failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Runs the byte budget after a write. Every key still in [_inFlight] is
  /// kept, the caller's own included: a concurrent load for another key may
  /// have written its grid already, and evicting it here would lose it.
  /// Like [_recordHit], a failure is logged rather than allowed to lose the
  /// grid just fetched.
  Future<void> _enforceBudget() async {
    try {
      await evictBathymetryCacheOverBudget(
        _db,
        budgetBytes: _byteBudget,
        keepKeys: _inFlight.keys.toSet(),
      );
    } catch (e, stackTrace) {
      _log.warning(
        'byte budget eviction failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// A `BathymetrySource.fetch` implementation is trusted to honor the
  /// requested span -- and every shipped source does, except
  /// `EtopoErddapSource` (etopo_erddap_source.dart), which floors its own
  /// request box at 10 km regardless of how narrow a caller's span actually
  /// is (see the comment on its `fetch`). The grid that comes back is still
  /// correctly geo-referenced, real data per cell, not corrupted -- but for
  /// a small LOD patch it can be many times wider than the patch's own
  /// intended footprint, stretching the rendered patch far past where the
  /// diver zoomed in.
  ///
  /// Crops back to (approximately) the requested box around [center]
  /// whenever [grid] materially overshoots [spanMeters] in either
  /// dimension; a source that already matches -- everyone but ETOPO -- is
  /// returned untouched, with a tolerance so a near-exact match is never
  /// trimmed over floating-point rounding.
  static BathymetryGrid _cropToSpan(
    BathymetryGrid grid,
    GeoPoint center,
    double spanMeters,
  ) {
    const overshootTolerance = 1.1;
    final mLon = metersPerDegreeLongitude(center.latitude);
    final actualLatSpan =
        (grid.rows - 1) * grid.cellSizeLatDeg.abs() * metersPerDegreeLatitude;
    final actualLonSpan = (grid.cols - 1) * grid.cellSizeLonDeg.abs() * mLon;
    if (actualLatSpan <= spanMeters * overshootTolerance &&
        actualLonSpan <= spanMeters * overshootTolerance) {
      return grid;
    }

    final half = spanMeters / 2;
    final dLat = half / metersPerDegreeLatitude;
    final dLon = half / mLon;

    int rowAt(double lat) => ((lat - grid.originLat) / grid.cellSizeLatDeg)
        .round()
        .clamp(0, grid.rows - 1);
    int colAt(double lon) => ((lon - grid.originLon) / grid.cellSizeLonDeg)
        .round()
        .clamp(0, grid.cols - 1);

    final rStart = rowAt(center.latitude - dLat);
    final rEnd = rowAt(center.latitude + dLat);
    final cStart = colAt(center.longitude - dLon);
    final cEnd = colAt(center.longitude + dLon);
    if (rEnd <= rStart || cEnd <= cStart) {
      // Degenerate crop (spanMeters narrower than one of the source's own
      // cells): keep the original grid rather than hand back a sliver.
      return grid;
    }

    final newRows = rEnd - rStart + 1;
    final newCols = cEnd - cStart + 1;
    final out = List<double?>.filled(newRows * newCols, null);
    for (var r = 0; r < newRows; r++) {
      for (var c = 0; c < newCols; c++) {
        out[r * newCols + c] = grid.depthAt(r + rStart, c + cStart);
      }
    }
    return BathymetryGrid(
      originLat: grid.originLat + grid.cellSizeLatDeg * rStart,
      originLon: grid.originLon + grid.cellSizeLonDeg * cStart,
      cellSizeLatDeg: grid.cellSizeLatDeg,
      cellSizeLonDeg: grid.cellSizeLonDeg,
      rows: newRows,
      cols: newCols,
      depthsMeters: out,
      sourceId: grid.sourceId,
      resolutionMeters: grid.resolutionMeters,
      fetchedAt: grid.fetchedAt,
    );
  }

  /// Deletes every cached row whose winning source was [sourceId]. Used by
  /// the "3D Maps" settings page's swissBATHY3D delete action, alongside
  /// clearing that tile's own rows in [SwissBathyTileCache] -- deleting only
  /// one of the two tables has no visible effect, since the other keeps
  /// serving its already-resolved answer.
  Future<void> clearBySource(String sourceId) async {
    await (_db.delete(
      _db.bathymetryCache,
    )..where((t) => t.sourceId.equals(sourceId))).go();
  }

  /// Deletes every row a lake pack grid won (issue #1511), for the
  /// swissBATHY3D reset: those lakes are now served from the pack.
  Future<void> clearLakePackRows() async {
    await (_db.delete(
      _db.bathymetryCache,
    )..where((t) => t.sourceId.like('lakepack:%'))).go();
  }

  /// Deletes lake pack rows of revisions no longer published, to free their
  /// space: [keyFor] already misses them, since a pack lake key names its
  /// revision. [current] holds the grid source ids of the manifest now
  /// published (see LakePackSource.gridSourceId). Rows a downloaded map
  /// region holds stay, like the byte budget leaves them: the region keeps
  /// its lakes offline until it is downloaded again (issue #5356).
  Future<void> clearStaleLakePackRows(Set<String> current) async {
    final t = _db.bathymetryCache;
    final ids =
        await (_db.selectOnly(t, distinct: true)
              ..addColumns([t.sourceId])
              ..where(t.sourceId.like('lakepack:%')))
            .map((row) => row.read(t.sourceId))
            .get();
    final stale = {for (final id in ids) ?id}.difference(current);
    if (stale.isEmpty) return;
    await (_db.delete(
      t,
    )..where((r) => r.sourceId.isIn(stale) & notPinned(_db, r.cacheKey))).go();
  }

  /// Average stored byte size of a cached 'ok' grid across every provider,
  /// or null when there are no 'ok' rows to average from (e.g. right after a
  /// reset). Used only for the "3D Maps" reload confirmation dialog's
  /// approximate size estimate -- computed BEFORE any deletion, since the
  /// estimate would otherwise have nothing left to average from. Averages
  /// each row's [bathymetryStoredBytes], so no grid is read to compute it.
  Future<int?> averageCachedGridBytes() async {
    final t = _db.bathymetryCache;
    // AVG skips a row whose size is null: an 'ok' row holding no grid.
    final average = bathymetryStoredBytes(t).avg();
    final row =
        await (_db.selectOnly(t)
              ..addColumns([average])
              ..where(t.status.equals('ok')))
            .getSingle();
    return row.read(average)?.toInt();
  }

  /// Deletes every cached row NOT attributed to [sourceId] -- including rows
  /// with no `sourceId` at all (a definitive "no water here" negative from a
  /// GLOBAL source, see the 'empty' branch above, which is never attributed
  /// to any one source). Without including those, a negative cached before
  /// [sourceId] started covering that coordinate (e.g. a swissBATHY3D lake
  /// whitelist addition) would stay permanently unreachable by either this
  /// or [clearBySource]. Rows whose source id starts with [keepSourcePrefix]
  /// stay as well (the lake pack's, whose grid ids carry the survey).
  Future<void> clearAllExceptSource(
    String sourceId, {
    String? keepSourcePrefix,
  }) async {
    await (_db.delete(_db.bathymetryCache)..where((t) {
          final other = t.sourceId.isNull() | t.sourceId.equals(sourceId).not();
          if (keepSourcePrefix == null) return other;
          return other &
              (t.sourceId.isNull() |
                  t.sourceId.like('$keepSourcePrefix%').not());
        }))
        .go();
  }
}
