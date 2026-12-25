import 'package:drift/drift.dart';

/// The last forecast fetched for each place, for the site weather card
/// (issue #6022).
///
/// Local-only by construction: every device fetches its own, so a row carries
/// no HLC, is never synced and is never backed up. Losing a row costs one
/// request.
@DataClassName('SiteForecastCacheRow')
class SiteForecastCache extends Table {
  @override
  String get tableName => 'site_forecast_cache';

  /// The name of a `ForecastSource`.
  TextColumn get source => text()();

  /// The rounded position, as `ReefCoordinateKey.format` writes it.
  TextColumn get coordKey => text()();

  /// The response as it arrived.
  TextColumn get body => text()();

  /// Epoch milliseconds.
  IntColumn get fetchedAt => integer()();

  @override
  Set<Column> get primaryKey => {source, coordKey};
}

/// The table as [SiteForecastCache] declares it, for the open backstop that
/// heals a database a colliding branch stamped at v30 first. Keep the columns
/// in step with the class.
const String kCreateSiteForecastCacheSql = '''
  CREATE TABLE IF NOT EXISTS site_forecast_cache (
    source TEXT NOT NULL,
    coord_key TEXT NOT NULL,
    body TEXT NOT NULL,
    fetched_at INTEGER NOT NULL,
    PRIMARY KEY (source, coord_key)
  )
''';
