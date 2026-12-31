part of '../app_database_migrations.dart';

/// Dive centre prices, trip and dive costs, and centre tags (v414, issue
/// #5286).
extension DiveCenterPricesMigrations on AppDatabase {
  /// Idempotent DDL for everything v414 adds, safe from both the v414 rung
  /// and the beforeOpen backstop. Each piece is skipped on a partial
  /// migration-test fixture that lacks its parent table, so a fixture
  /// written for an older rung gains no table whose foreign keys point
  /// nowhere.
  Future<void> _assertDiveCenterPricesSchema() async {
    Future<bool> has(String table) async => (await customSelect(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable<String>(table)],
    ).get()).isNotEmpty;
    if (await has('dive_centers')) {
      await _addColumnIfMissing('dive_centers', 'prices_as_of', 'INTEGER');
      await Migrator(this).createTable(diveCenterPrices);
      if (await has('tags')) {
        await _assertTagScopeColumns();
        await Migrator(this).createTable(diveCenterTags);
        await assertMediaAndDocumentTagUniqueness(this);
      }
    }
    if (await has('dives')) {
      await _addColumnIfMissing('dives', 'cost', 'REAL');
      await _addColumnIfMissing('dives', 'cost_currency', 'TEXT');
    }
    if (await has('trips') &&
        await has('divers') &&
        await has('dive_centers')) {
      await Migrator(this).createTable(tripCosts);
    }
  }
}
