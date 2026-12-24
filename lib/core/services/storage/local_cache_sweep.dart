import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_cache_budget.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_region_pins.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/reef/data/repositories/reef_cache_dao.dart';

/// SharedPreferences key holding the last local cache sweep's epoch millis.
///
/// Per-device by nature, like the scratch sweep's stamp: the local cache
/// database is never synced, so what this device pruned is not news to a peer.
const String kLocalCacheSweepStampKey = 'local_cache_sweep_last_run_ms';

/// How often the sweep runs. Dead rows accumulate slowly (a bathymetry
/// generation bump ships with a release, and deletions are rare), and each
/// pass checks cached ids against the library.
const Duration kLocalCacheSweepInterval = Duration(days: 7);

/// Whether a local cache sweep is due.
///
/// A stamp more than a day in the future can only come from a broken clock,
/// and must not suppress sweeping until real time catches up: the same
/// defence as `isCadenceDue`. Less than that is ordinary skew.
bool shouldSweepLocalCache({
  required DateTime? lastSweptAt,
  required DateTime now,
}) {
  if (lastSweptAt == null) return true;
  if (lastSweptAt.isAfter(now.add(const Duration(days: 1)))) return true;
  return now.difference(lastSweptAt) >= kLocalCacheSweepInterval;
}

/// What one sweep pass deleted, per table.
class LocalCacheSweepReport {
  const LocalCacheSweepReport({
    required this.bathymetryRows,
    required this.trackGeometryRows,
    required this.decoRows,
    required this.verticalDistanceRows,
    required this.assetRows,
    required this.reefRows,
    this.identificationEmbeddingRows = 0,
    this.mediaAspectRows = 0,
    this.diverCheckRows = 0,
    this.diverMarkRows = 0,
    this.diverVideoCheckRows = 0,
    this.diverTrackRows = 0,
    required this.vacuumed,
  });

  final int bathymetryRows;
  final int trackGeometryRows;
  final int decoRows;
  final int verticalDistanceRows;
  final int assetRows;
  final int reefRows;

  /// Marine life crop embeddings whose identification is gone (issue #4668).
  final int identificationEmbeddingRows;

  /// Learned thumbnail shapes whose media item is gone (issue #4738).
  final int mediaAspectRows;

  /// Photos' diver checks, and the divers they found, whose photo is gone
  /// (issue #5887).
  final int diverCheckRows;
  final int diverMarkRows;

  /// Videos' diver checks, and the diver tracks they followed, whose video
  /// is gone (issue #5887).
  final int diverVideoCheckRows;
  final int diverTrackRows;

  /// Whether the pass ran VACUUM to give freed pages back to the filesystem.
  final bool vacuumed;

  int get rowsDeleted =>
      bathymetryRows +
      trackGeometryRows +
      decoRows +
      verticalDistanceRows +
      assetRows +
      reefRows +
      identificationEmbeddingRows +
      mediaAspectRows +
      diverCheckRows +
      diverMarkRows +
      diverVideoCheckRows +
      diverTrackRows;

  @override
  String toString() =>
      'LocalCacheSweepReport(bathymetry: $bathymetryRows, '
      'trackGeometry: $trackGeometryRows, deco: $decoRows, '
      'verticalDistance: $verticalDistanceRows, '
      'asset: $assetRows, reef: $reefRows, '
      'identificationEmbedding: $identificationEmbeddingRows, '
      'mediaAspect: $mediaAspectRows, '
      'diverCheck: $diverCheckRows, diverMark: $diverMarkRows, '
      'diverVideoCheck: $diverVideoCheckRows, diverTrack: $diverTrackRows, '
      'vacuumed: $vacuumed)';
}

/// Deletes rows in `submersion_local.db` that nothing will read again
/// (issue #1929), then shrinks the file when that freed enough to matter.
///
/// - Bathymetry grids whose key [BathymetryRepository.keyFor] can no longer
///   build: every earlier generation, and Swiss lake rows keyed under a level
///   the lake no longer documents. These are most of the file.
/// - Current bathymetry grids past the byte budget, least recently read first
///   (issue #4258). A write already enforces it; this covers an install whose
///   cache was over budget before the budget existed and that fetches nothing
///   new.
/// - Track geometry, deco classifications and resolved asset ids whose track,
///   dive or media item is gone from the library. A delete made on this device
///   evicts some of them directly; a delete applied by sync, or one from a
///   path that never learned about these caches, does not.
/// - Marine life crop embeddings whose identification is gone.
/// - Learned thumbnail shapes whose media item is gone.
/// - Photos' diver checks and the divers they found, whose photo is gone: a
///   delete applied by sync drops the photo's fish rows itself, which is
///   how every other path finds a check to remove.
/// - Reef rows past their lifetime, which reads ignore but never remove.
///
/// Everything here is derived data that is rebuilt on demand, so the cost of
/// a row deleted early is one recompute or refetch.
///
/// The orphan checks span two databases, so they cannot be one `DELETE ...
/// WHERE NOT IN (SELECT ...)`. Cached ids are read first and then looked up
/// in the library: a row cached after that read is never a candidate, so a
/// record created mid-sweep cannot lose its fresh cache row.
class LocalCacheSweep {
  LocalCacheSweep({
    required LocalCacheDatabase localCache,
    required AppDatabase library,
  }) : _local = localCache,
       _library = library;

  final LocalCacheDatabase _local;
  final AppDatabase _library;
  final _log = LoggerService.forClass(LocalCacheSweep);

  /// Free space worth a VACUUM. `auto_vacuum` is off, so deleted rows only
  /// move pages to the freelist and the file keeps its size. Below this a
  /// launch pays nothing; the superseded bathymetry on a typical install is
  /// well above it.
  static const int vacuumThresholdBytes = 1024 * 1024;

  /// Throws on a database failure the caller should see.
  Future<LocalCacheSweepReport> run({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final bathymetryRows = await _sweepBathymetry(at);
    final trackGeometryRows = await _sweepOrphans(
      localTable: _local.gpsTrackGeometryCache,
      localId: _local.gpsTrackGeometryCache.trackId,
      libraryTable: _library.gpsTracks,
      libraryId: _library.gpsTracks.id,
    );
    final decoRows = await _sweepOrphans(
      localTable: _local.decoClassificationCache,
      localId: _local.decoClassificationCache.diveId,
      libraryTable: _library.dives,
      libraryId: _library.dives.id,
    );
    final verticalDistanceRows = await _sweepOrphans(
      localTable: _local.diveVerticalDistanceCache,
      localId: _local.diveVerticalDistanceCache.diveId,
      libraryTable: _library.dives,
      libraryId: _library.dives.id,
    );
    final assetRows = await _sweepOrphans(
      localTable: _local.localAssetCache,
      localId: _local.localAssetCache.mediaId,
      libraryTable: _library.media,
      libraryId: _library.media.id,
    );
    final identificationEmbeddingRows = await _sweepOrphans(
      localTable: _local.identificationEmbeddings,
      localId: _local.identificationEmbeddings.identificationId,
      libraryTable: _library.mediaIdentifications,
      libraryId: _library.mediaIdentifications.id,
    );
    final mediaAspectRows = await _sweepOrphans(
      localTable: _local.mediaAspectCache,
      localId: _local.mediaAspectCache.mediaId,
      libraryTable: _library.media,
      libraryId: _library.media.id,
    );
    final diverCheckRows = await _sweepOrphans(
      localTable: _local.diverChecks,
      localId: _local.diverChecks.mediaId,
      libraryTable: _library.media,
      libraryId: _library.media.id,
    );
    final diverMarkRows = await _sweepOrphans(
      localTable: _local.diverMarks,
      localId: _local.diverMarks.mediaId,
      libraryTable: _library.media,
      libraryId: _library.media.id,
    );
    final diverVideoCheckRows = await _sweepOrphans(
      localTable: _local.diverVideoChecks,
      localId: _local.diverVideoChecks.mediaId,
      libraryTable: _library.media,
      libraryId: _library.media.id,
    );
    final diverTrackRows = await _sweepOrphans(
      localTable: _local.diverTracks,
      localId: _local.diverTracks.mediaId,
      libraryTable: _library.media,
      libraryId: _library.media.id,
    );
    final reefRows = await ReefCacheDao(_local, now: () => at).deleteExpired();
    final vacuumed = await _vacuumIfWorthIt();

    final report = LocalCacheSweepReport(
      bathymetryRows: bathymetryRows,
      trackGeometryRows: trackGeometryRows,
      decoRows: decoRows,
      verticalDistanceRows: verticalDistanceRows,
      assetRows: assetRows,
      reefRows: reefRows,
      identificationEmbeddingRows: identificationEmbeddingRows,
      mediaAspectRows: mediaAspectRows,
      diverCheckRows: diverCheckRows,
      diverMarkRows: diverMarkRows,
      diverVideoCheckRows: diverVideoCheckRows,
      diverTrackRows: diverTrackRows,
      vacuumed: vacuumed,
    );
    if (report.rowsDeleted > 0 || vacuumed) {
      _log.info('Local cache sweep: $report');
    }
    return report;
  }

  /// Reads only the keys and sizes: the grids themselves run to hundreds of
  /// kilobytes a row.
  Future<int> _sweepBathymetry(DateTime now) async {
    final table = _local.bathymetryCache;
    final keys = await (_local.selectOnly(
      table,
    )..addColumns([table.cacheKey])).map((r) => r.read(table.cacheKey)!).get();
    // A downloaded region's grids stay whatever their generation: the region
    // was downloaded to work offline (issue #5356).
    final pinned = await BathymetryRegionPinStore(_local).pinnedKeys();
    final dead = keys
        .where(
          (key) =>
              !BathymetryRepository.isCurrentKey(key) && !pinned.contains(key),
        )
        .toList();
    final stale = await _deleteWhereIn(table, table.cacheKey, dead);
    // Grids used within the last hour are kept: a load may have just
    // written one, and the sweep cannot see the repository's loads.
    final evicted = await evictBathymetryCacheOverBudget(
      _local,
      keepUsedSince: now
          .subtract(kBathymetryCacheTouchInterval)
          .millisecondsSinceEpoch,
    );
    return stale + evicted;
  }

  Future<int> _sweepOrphans({
    required TableInfo<Table, dynamic> localTable,
    required GeneratedColumn<String> localId,
    required TableInfo<Table, dynamic> libraryTable,
    required GeneratedColumn<String> libraryId,
  }) async {
    final cached = await (_local.selectOnly(
      localTable,
      distinct: true,
    )..addColumns([localId])).map((r) => r.read(localId)!).get();
    if (cached.isEmpty) return 0;

    final live = <String>{};
    for (final chunk in seriesIdChunks(cached)) {
      final rows =
          await (_library.selectOnly(libraryTable)
                ..addColumns([libraryId])
                ..where(libraryId.isIn(chunk)))
              .map((r) => r.read(libraryId)!)
              .get();
      live.addAll(rows);
    }

    final orphans = cached.where((id) => !live.contains(id)).toList();
    return _deleteWhereIn(localTable, localId, orphans);
  }

  Future<int> _deleteWhereIn(
    TableInfo<Table, dynamic> table,
    GeneratedColumn<String> column,
    List<String> values,
  ) async {
    var deleted = 0;
    for (final chunk in seriesIdChunks(values)) {
      deleted += await (_local.delete(
        table,
      )..where((_) => column.isIn(chunk))).go();
    }
    return deleted;
  }

  /// Gated on the freelist rather than on what this pass deleted, so space
  /// freed by any other path (an evicted media cache entry, a dropped track)
  /// is reclaimed too. The #1375 design kept VACUUM off the main database
  /// because two isolates contend for its lock; this database has a single
  /// connection, on the worker isolate `LocalCacheDatabaseService` owns, so
  /// the rewrite neither contends nor blocks the UI.
  Future<bool> _vacuumIfWorthIt() async {
    final freePages = await _pragmaInt('freelist_count');
    final pageSize = await _pragmaInt('page_size');
    if (freePages * pageSize < vacuumThresholdBytes) return false;
    await _local.customStatement('VACUUM');
    return true;
  }

  Future<int> _pragmaInt(String name) async {
    final row = await _local.customSelect('PRAGMA $name').getSingle();
    return row.read<int>(name);
  }
}
