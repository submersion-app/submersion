import 'package:drift/drift.dart';

/// The bathymetry grids a downloaded map region holds for offline use
/// (issue #5356).
///
/// A pinned grid sits outside the bathymetry byte budget, survives the
/// sweep of superseded generations, and is released with the last region
/// that holds it. The region rows live in the main database
/// (`cached_regions`); this table keeps only their ids, since the two
/// tables are in different databases. Local-only, like the grids.
class BathymetryRegionPins extends Table {
  @override
  String get tableName => 'bathymetry_region_pins';

  /// `cached_regions.id` in the main database.
  TextColumn get regionId => text()();

  /// `bathymetry_cache.cache_key`.
  TextColumn get cacheKey => text()();

  @override
  Set<Column> get primaryKey => {regionId, cacheKey};
}
