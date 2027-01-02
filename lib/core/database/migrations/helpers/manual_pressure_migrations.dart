part of '../app_database_migrations.dart';

extension ManualPressureMigrations on AppDatabase {
  /// v832: standalone manual pressure facts for Dive Day (#6339).
  Future<void> _assertManualPressureObservationSchema() async {
    final m = Migrator(this);
    if (await _tableExists('divers') &&
        !(await _tableExists('manual_pressure_observations'))) {
      await m.createTable(manualPressureObservations);
    }
    if (await _tableExists('manual_pressure_observations')) {
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_manual_pressure_observations_diver_time '
        'ON manual_pressure_observations(diver_id, observed_at)',
      );
    }
  }
}
