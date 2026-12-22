import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/bathymetry/data/bathymetry_region_pins.dart';
import 'package:submersion/features/bathymetry/data/region_depth_store.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/local_cache_database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_resolver.dart';
import 'package:submersion/features/bathymetry/data/sources/emodnet_source.dart';
import 'package:submersion/features/bathymetry/data/sources/etopo_erddap_source.dart';
import 'package:submersion/features/bathymetry/data/sources/gmrt_source.dart';
import 'package:submersion/features/bathymetry/data/sources/noaa_dem_source.dart';
import 'package:submersion/features/bathymetry/data/sources/swiss_bathy_tile_cache_repository.dart';
import 'package:submersion/features/bathymetry/data/sources/swissbathy3d_source.dart';
import 'package:submersion/features/bathymetry/data/swiss_lake_depth_service.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_source.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';

const _log = LoggerService('bathymetryProviders');

/// Every dive site's own coordinate already logged in the app, regardless of
/// diver -- bathymetry pre-caching is purely geographic, not diver-scoped.
/// Sites without GPS ([DiveSite.location] null) are skipped; they have no
/// tile to pre-cache. Reads [siteRepositoryProvider] rather than
/// constructing a `SiteRepository` directly, matching every other call
/// site's DI convention (Copilot review). The only production wiring
/// point for [KnownDiveSiteLocations], kept here rather than inline at
/// each [SwissBathy3dSource] construction site below so the two that pass
/// it share one instance and one doc comment -- the third,
/// [swissBathyManualRefreshProvider], deliberately omits it: its
/// `refreshAllCachedTiles()` never reads `knownSiteLocations` at all.
Future<List<GeoPoint>> _knownDiveSiteLocations(Ref ref) async {
  final sites = await ref.read(siteRepositoryProvider).getAllSites();
  return [
    for (final site in sites)
      if (site.location != null) site.location!,
  ];
}

/// Public wrapper around [_knownDiveSiteLocations], so the "3D Maps"
/// settings page's reload action can reuse the exact same list
/// [SwissBathy3dSource]'s sibling pre-cache already reads, instead of
/// querying [siteRepositoryProvider] a second, independent way.
final knownDiveSiteLocationsProvider = FutureProvider<List<GeoPoint>>(
  (ref) => _knownDiveSiteLocations(ref),
);

/// How long a TRANSIENT null (fetch failure, cache DB not ready) survives
/// before the grid provider forgets it and lets the next read retry.
/// Without this, one offline moment would pin "no bathymetry" onto a cell
/// for the whole app session — Riverpod families memoize their last value.
/// Mutable only so tests can zero it.
@visibleForTesting
Duration bathymetryTransientRetryBackoff = const Duration(seconds: 30);

/// Shared swissBATHY3D tile cache repository, so the "3D Maps" settings
/// page's delete action reaches the same table the resolver reads through
/// [bathymetryRepositoryProvider], without constructing its own throwaway
/// instance. Null when the local cache database is not initialized,
/// matching [bathymetryRepositoryProvider].
final swissBathyTileCacheRepositoryProvider =
    Provider<SwissBathyTileCacheRepository?>((ref) {
      try {
        final db = LocalCacheDatabaseService.instance.database;
        return SwissBathyTileCacheRepository(db);
      } on StateError {
        return null;
      }
    });

/// The single [SwissBathy3dSource] instance every provider in this file
/// shares -- [bathymetryRepositoryProvider]'s resolver, [
/// swissLakeDepthServiceProvider], and the "3D Maps" reload action's
/// [swissBathyWarmKnownSitesProvider] (see bathymetry_reset_providers.dart)
/// all reach the exact same tile cache and known-site-locations wiring
/// instead of each constructing its own separate, functionally-identical
/// instance. Null when the local cache database is not initialized,
/// matching every other provider in this file.
final swissBathy3dSourceProvider = Provider<SwissBathy3dSource?>((ref) {
  try {
    final db = LocalCacheDatabaseService.instance.database;
    return SwissBathy3dSource(
      tileCache: SwissBathyTileCacheRepository(db),
      knownSiteLocations: () => _knownDiveSiteLocations(ref),
    );
  } on StateError {
    return null;
  }
});

/// Null when the local cache database is not initialized (early startup,
/// plain widget tests): bathymetry silently degrades to synthesized
/// terrain rather than erroring.
final bathymetryRepositoryProvider = Provider<BathymetryRepository?>((ref) {
  final swissSource = ref.watch(swissBathy3dSourceProvider);
  if (swissSource == null) return null;
  try {
    final db = LocalCacheDatabaseService.instance.database;
    final lakePack = LakePackSource(
      // The coverage known on the device, never a wait on the pack host
      // (issue #1511); each use also lets a due fetch of the published
      // release start in the background.
      locator: () {
        ref.read(lakeLocatorProvider.notifier).refreshIfDue();
        return ref.read(lakeLocatorProvider.future);
      },
      tiles: () => ref.read(lakeTileRepositoryProvider.future),
      // From the store itself: offlineLakeCopyProvider retries a folder that
      // cannot be listed, and a depth lookup must not wait for that.
      offlineCopy: (waterId) async =>
          (await ref.read(lakeOfflineStoreProvider.future))?.copyOf(waterId),
    );
    final repository = BathymetryRepository(
      db: db,
      // A cached view also lets a due check for a newer release start.
      onRead: () => ref.read(lakeLocatorProvider.notifier).refreshIfDue(),
      resolver: BathymetryResolver(
        // Tier order: the lake pack first (issue #1511: the same lakes as
        // swissBATHY3D and more, read as tiles that are cached and can be
        // kept offline; it declines outside its lakes during probe), then
        // swissBATHY3D direct (lake-only, ~0.5-2 m, beats every other tier
        // where it applies), then regional survey data
        // (NOAA's coastal mosaic leads only where it is MATERIALLY finer,
        // which the resolver's preemption factor decides; where the mosaic
        // holds nothing but its ETOPO background it declines during probe
        // and is never fetched), then global GMRT, then the coarse
        // public-domain fallback.
        sources: [
          lakePack,
          swissSource,
          NoaaDemSource(),
          EmodnetSource(),
          GmrtSource(),
          EtopoErddapSource(),
        ],
      ),
    );
    _followLakePack(ref, repository);
    return repository;
  } on StateError {
    return null;
  }
});

/// Keeps cached lake grids in step with the lake pack (issue #1511) whether
/// or not a grid is missing: starts a due fetch of the published release
/// once terrain is in use, and on each new coverage frees the rows of
/// revisions it no longer has and drops the grids held in memory, whose
/// keys now point elsewhere (BathymetryRepository.keyFor), so every view
/// reads its grid again.
void _followLakePack(Ref ref, BathymetryRepository repository) {
  // Without coverage (the pack withdrawn or unusable) no revision is
  // current, so every unpinned row of the pack goes.
  void dropStale(LakeLocator? locator) => unawaited(
    repository
        .clearStaleLakePackRows(
          locator == null
              ? const {}
              : LakePackSource.gridSourceIds(locator.manifest),
        )
        .catchError((Object e) {
          _log.warning('Could not drop stale lake grids', error: e);
        }),
  );

  ref.listen<AsyncValue<LakeLocator?>>(lakeLocatorProvider, (previous, next) {
    if (!next.hasValue) return;
    final locator = next.value;
    if (locator?.manifest == previous?.value?.manifest) return;
    ref
      ..invalidate(bathymetryGridProvider)
      ..invalidate(mapBathymetryGridProvider)
      ..invalidate(bathymetryPatchGridProvider);
    dropStale(locator);
  });
  // A coverage read before this repository existed: nothing in memory can
  // predate the repository, so only its stale rows go.
  if (ref.read(lakeLocatorProvider).value case final locator?) {
    dropStale(locator);
  }
  ref.read(lakeLocatorProvider.notifier).refreshIfDue();
}

/// Depth queries for Swiss dive sites via swissBATHY3D directly (Part 1 of
/// the Bathymetrie-Daten Schweiz task) — bypasses the resolver's tiered
/// best-source-wins mosaic since this is a single-coordinate lookup, not a
/// terrain grid for rendering. Null when the local cache database is not
/// initialized, matching [bathymetryRepositoryProvider].
final swissLakeDepthServiceProvider = Provider<SwissLakeDepthService?>((ref) {
  final swissSource = ref.watch(swissBathy3dSourceProvider);
  if (swissSource == null) return null;
  return SwissLakeDepthService(swissSource);
});

/// Immediately revalidates every cached swissBATHY3D tile's freshness (the
/// "reload map data" action in Settings > Appearance), instead of waiting
/// for each tile's individual [SwissBathy3dSource.staleCheckInterval] to
/// elapse. Null when the local cache database is not initialized, matching
/// [bathymetryRepositoryProvider].
final swissBathyManualRefreshProvider =
    Provider<Future<SwissBathyRefreshSummary?> Function()>((ref) {
      return () async {
        final LocalCacheDatabase db;
        try {
          db = LocalCacheDatabaseService.instance.database;
        } on StateError {
          return null;
        }
        final source = SwissBathy3dSource(
          tileCache: SwissBathyTileCacheRepository(db),
        );
        return source.refreshAllCachedTiles();
      };
    });

/// Saves and releases downloaded map regions' depth (issue #5356), or null
/// until the local cache and the repository are ready: a region download
/// then saves its tiles alone.
final regionDepthStoreProvider = Provider<RegionDepthStore?>((ref) {
  try {
    final repository = ref.watch(bathymetryRepositoryProvider);
    if (repository == null) return null;
    return RegionDepthStore(
      repository: repository,
      pins: BathymetryRegionPinStore(
        LocalCacheDatabaseService.instance.database,
      ),
    );
  } catch (_) {
    return null;
  }
});

/// The cached/fetched grid for a QUANTIZED coordinate cell. Callers must
/// key the family with [BathymetryRepository.quantize] so every coordinate
/// in a cell shares one entry. Never errors: null means no real terrain —
/// but only DEFINITIVE nulls (a cached "no water here") are memoized;
/// transient failures self-invalidate after
/// [bathymetryTransientRetryBackoff] so a later visit retries. A provisional
/// grid (a fallback reached past a transiently failing source, issue #1770)
/// is kept for the session like any grid; the repository wrote no row for
/// it, so the next session re-resolves and can reach the better source.
// no-tick: a write-once cache in the local-only cache database. Rows are keyed
// by quantized cell and never updated in place -- a span change misses the old
// key rather than rewriting it -- and the transient-failure case already
// self-invalidates on a backoff timer.
final bathymetryGridProvider =
    FutureProvider.family<BathymetryGrid?, ({double lat, double lon})>(
      _loadGrid,
    );

/// The same grid as [bathymetryGridProvider] for the map's view-following
/// depth layer (issue #5356), disposed once no square on screen reads it.
///
/// That layer reads every cell the diver pans over, not only selected
/// sites, so keeping each grid resident for the session would grow memory
/// with the distance browsed. Panning back reads the local cache instead.
final mapBathymetryGridProvider = FutureProvider.autoDispose
    .family<BathymetryGrid?, ({double lat, double lon})>(_loadGrid);

/// Loads [cell]'s grid, never erroring, and retries later after a transient
/// failure.
Future<BathymetryGrid?> _loadGrid(
  Ref ref,
  ({double lat, double lon}) cell,
) async {
  void retryLater() {
    final timer = Timer(bathymetryTransientRetryBackoff, ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }

  final repo = ref.watch(bathymetryRepositoryProvider);
  if (repo == null) {
    retryLater(); // cache DB may simply not be ready yet
    return null;
  }
  final center = BathymetryRepository.cellPoint(cell);
  final grid = await repo.getGrid(center);
  if (grid == null && !await repo.hasCachedAnswer(center)) {
    retryLater(); // transient failure, not a real "no water here"
  }
  return grid;
}

/// A smaller, additional LOD patch grid for one site -- the `medium`/`fine`
/// stages in `bathymetry_lod.dart`. Unlike [bathymetryGridProvider], the
/// key carries the exact site center (not a quantized cell): a patch is
/// requested for one specific site's zoomed-in view, not shared across
/// nearby coordinates the way the always-loaded base square is. Same
/// never-errors/transient-retry contract as [bathymetryGridProvider].
///
/// `autoDispose`, unlike [bathymetryGridProvider]: the base provider is
/// keyed by a coarse, coalescing quantized cell, so its entry count stays
/// bounded by how many distinct 0.02 degree cells the diver has ever
/// visited -- cheap to keep resident for the app session. A patch entry is
/// keyed by exact coordinate AND LOD stage, so browsing many sites and
/// zooming into each would otherwise leave an unbounded, never-freed trail
/// of these heavier (per-site, per-stage) grids in memory. Autodispose lets
/// a stage/site combination that is no longer being watched (the diver
/// zoomed back out, or left the site) free its entry instead.
// no-tick: a write-once cache in the local-only cache database. Rows are keyed
// by exact coordinate and span and never updated in place -- a span change
// misses the old key rather than rewriting it -- and the transient-failure
// case already self-invalidates on a backoff timer.
final bathymetryPatchGridProvider = FutureProvider.autoDispose
    .family<
      BathymetryGrid?,
      ({double lat, double lon, double spanMeters, int maxDim})
    >((ref, request) async {
      void retryLater() {
        final timer = Timer(
          bathymetryTransientRetryBackoff,
          ref.invalidateSelf,
        );
        ref.onDispose(timer.cancel);
      }

      final repo = ref.watch(bathymetryRepositoryProvider);
      if (repo == null) {
        retryLater(); // cache DB may simply not be ready yet
        return null;
      }
      final center = GeoPoint(request.lat, request.lon);
      final grid = await repo.getGridForSpan(
        center,
        request.spanMeters,
        maxDim: request.maxDim,
      );
      if (grid == null &&
          !await repo.hasCachedAnswer(center, spanMeters: request.spanMeters)) {
        retryLater(); // transient failure, not a real "no water here"
      }
      return grid;
    });
