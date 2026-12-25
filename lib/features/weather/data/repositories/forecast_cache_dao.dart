import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/reef/domain/services/reef_coordinate_key.dart';
import 'package:submersion/features/weather/data/services/forecast_service.dart';

/// Reads and writes the forecasts saved on this device, one per source and
/// rounded position.
class ForecastCacheDao {
  ForecastCacheDao(this._db);

  /// How long a row is kept. No forecast reaches this far, so an older row
  /// has no day left to show.
  static const Duration retention = Duration(days: 7);

  final LocalCacheDatabase _db;

  Future<({String body, DateTime fetchedAt})?> read(
    ForecastSource source,
    GeoPoint point,
  ) async {
    final row =
        await (_db.select(_db.siteForecastCache)..where(
              (t) =>
                  t.source.equals(source.name) &
                  t.coordKey.equals(ReefCoordinateKey.format(point)),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    return (
      body: row.body,
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(
        row.fetchedAt,
        isUtc: true,
      ),
    );
  }

  /// Saves [body] as fetched now, and deletes every row past [retention], so
  /// a site looked at once does not keep its forecast for good.
  Future<void> write(ForecastSource source, GeoPoint point, String body) async {
    final now = clock.now();
    await _db.transaction(() async {
      await _db
          .into(_db.siteForecastCache)
          .insertOnConflictUpdate(
            SiteForecastCacheCompanion.insert(
              source: source.name,
              coordKey: ReefCoordinateKey.format(point),
              body: body,
              fetchedAt: now.millisecondsSinceEpoch,
            ),
          );
      await (_db.delete(_db.siteForecastCache)..where(
            (t) => t.fetchedAt.isSmallerThanValue(
              now.subtract(retention).millisecondsSinceEpoch,
            ),
          ))
          .go();
    });
  }
}
