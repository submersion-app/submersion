part of '../app_database_migrations.dart';

/// How readily marine life identification suggests a species (issue #5844).
extension NamingLevelMigrations on AppDatabase {
  /// v448: diver_settings.marine_life_naming_level (issue #5844), the naming
  /// level that was a per-device preference. Nullable with no default, like
  /// the v262 columns that adopt a device's pref, so null marks a row that
  /// has never held a value. Idempotent; called from the rung and the
  /// beforeOpen backstop.
  Future<void> _assertMarineLifeNamingLevelColumn() async {
    await _addColumnIfMissing(
      'diver_settings',
      'marine_life_naming_level',
      'TEXT',
    );
  }
}
