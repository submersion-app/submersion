import 'package:drift/drift.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/maps/domain/entities/cached_region.dart'
    as domain;

/// Repository for managing cached map regions.
class OfflineMapRepository {
  AppDatabase get _db => DatabaseService.instance.database;

  /// Emits whenever the `cached_regions` table changes so the offline-map
  /// providers refresh after a download completes or a region is evicted.
  Stream<void> watchRegionsChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.cachedRegions));

  /// Get all cached regions.
  Future<List<domain.CachedRegion>> getAllRegions() async {
    final rows = await _db.select(_db.cachedRegions).get();
    return rows.map(_rowToEntity).toList();
  }

  /// Get a cached region by ID.
  Future<domain.CachedRegion?> getRegionById(String id) async {
    final row = await (_db.select(
      _db.cachedRegions,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row != null ? _rowToEntity(row) : null;
  }

  /// Create a new cached region record.
  ///
  /// [id] is minted by the caller rather than here, because a region's tiles
  /// live in a store named after it and that store has to exist before the
  /// download that fills it can start.
  Future<domain.CachedRegion> createRegion({
    required String id,
    required String name,
    required double minLat,
    required double maxLat,
    required double minLng,
    required double maxLng,
    required int minZoom,
    required int maxZoom,
    required int tileCount,
    required int sizeBytes,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;

    await _db
        .into(_db.cachedRegions)
        .insert(
          CachedRegionsCompanion.insert(
            id: id,
            name: name,
            minLat: minLat,
            maxLat: maxLat,
            minLng: minLng,
            maxLng: maxLng,
            minZoom: minZoom,
            maxZoom: maxZoom,
            tileCount: tileCount,
            sizeBytes: sizeBytes,
            createdAt: now,
            lastAccessedAt: now,
          ),
        );

    return domain.CachedRegion(
      id: id,
      name: name,
      minLat: minLat,
      maxLat: maxLat,
      minLng: minLng,
      maxLng: maxLng,
      minZoom: minZoom,
      maxZoom: maxZoom,
      tileCount: tileCount,
      sizeBytes: sizeBytes,
      createdAt: DateTime.fromMillisecondsSinceEpoch(now),
      lastAccessedAt: DateTime.fromMillisecondsSinceEpoch(now),
    );
  }

  /// Update last accessed timestamp.
  Future<void> touchRegion(String id) async {
    await (_db.update(_db.cachedRegions)..where((t) => t.id.equals(id))).write(
      CachedRegionsCompanion(
        lastAccessedAt: Value(DateTime.now().millisecondsSinceEpoch),
      ),
    );
  }

  /// Delete a cached region record.
  Future<void> deleteRegion(String id) async {
    await (_db.delete(_db.cachedRegions)..where((t) => t.id.equals(id))).go();
  }

  domain.CachedRegion _rowToEntity(CachedRegion row) {
    return domain.CachedRegion(
      id: row.id,
      name: row.name,
      minLat: row.minLat,
      maxLat: row.maxLat,
      minLng: row.minLng,
      maxLng: row.maxLng,
      minZoom: row.minZoom,
      maxZoom: row.maxZoom,
      tileCount: row.tileCount,
      sizeBytes: row.sizeBytes,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      lastAccessedAt: DateTime.fromMillisecondsSinceEpoch(row.lastAccessedAt),
    );
  }
}
