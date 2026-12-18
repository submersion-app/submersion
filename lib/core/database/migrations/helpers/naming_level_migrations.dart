part of '../app_database_migrations.dart';

/// How readily marine life identification suggests a species (issue #5844).
extension NamingLevelMigrations on AppDatabase {
  /// v454: diver_settings.marine_life_naming_level (issue #5844), the naming
  /// level that was a per-device preference, the clock it syncs under,
  /// marine_life_naming_level_hlc, and marine_life_naming_level_adopted,
  /// which marks a level carried over rather than chosen. Nullable with no default, like the v262
  /// columns that adopt a device's pref, so null marks a row that has never
  /// held a value; no clock is backfilled, as no level was ever written
  /// before. Idempotent; called from the rung and the beforeOpen backstop.
  Future<void> _assertMarineLifeNamingLevelColumn() async {
    await _addColumnIfMissing(
      'diver_settings',
      'marine_life_naming_level',
      'TEXT',
    );
    await _addColumnIfMissing(
      'diver_settings',
      'marine_life_naming_level_hlc',
      'TEXT',
    );
    await _addColumnIfMissing(
      'diver_settings',
      'marine_life_naming_level_adopted',
      'INTEGER',
    );
  }
}
