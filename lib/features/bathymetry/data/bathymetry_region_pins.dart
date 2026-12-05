import 'package:drift/drift.dart';

import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';

/// Which bathymetry grids downloaded map regions hold (issue #5356).
class BathymetryRegionPinStore {
  BathymetryRegionPinStore(this._db);

  final LocalCacheDatabase _db;

  /// Records that region [regionId] holds the grids under [keys].
  Future<void> pin(String regionId, Iterable<String> keys) => _db.batch(
    (b) => b.insertAllOnConflictUpdate(_db.bathymetryRegionPins, [
      for (final key in keys)
        BathymetryRegionPinsCompanion.insert(regionId: regionId, cacheKey: key),
    ]),
  );

  /// Lets go of region [regionId]'s grids.
  ///
  /// A grid no other region holds goes back to the ordinary cache when its
  /// key is current, where the byte budget and the sweep look after it. One
  /// of an earlier generation, which nothing but the pin kept, is deleted.
  Future<void> releaseRegion(String regionId) => _db.transaction(() async {
    final t = _db.bathymetryRegionPins;
    final released =
        await (_db.selectOnly(t)
              ..addColumns([t.cacheKey])
              ..where(t.regionId.equals(regionId)))
            .map((r) => r.read(t.cacheKey)!)
            .get();
    await (_db.delete(t)..where((p) => p.regionId.equals(regionId))).go();
    final stillHeld = await pinnedKeys();
    final orphaned = [
      for (final key in released)
        if (!stillHeld.contains(key) && !BathymetryRepository.isCurrentKey(key))
          key,
    ];
    if (orphaned.isEmpty) return;
    await (_db.delete(
      _db.bathymetryCache,
    )..where((c) => c.cacheKey.isIn(orphaned))).go();
  });

  /// Every key some region holds.
  Future<Set<String>> pinnedKeys() async {
    final t = _db.bathymetryRegionPins;
    final keys = await (_db.selectOnly(
      t,
      distinct: true,
    )..addColumns([t.cacheKey])).map((r) => r.read(t.cacheKey)!).get();
    return keys.toSet();
  }
}

/// The keys downloaded regions hold, as a subquery for "not pinned" filters.
Expression<bool> notPinned(LocalCacheDatabase db, GeneratedColumn<String> key) {
  final t = db.bathymetryRegionPins;
  return key.isNotInQuery(db.selectOnly(t)..addColumns([t.cacheKey]));
}
