part of '../app_database_migrations.dart';

/// Body measurements imported from Apple Health (issue #5786).
extension DiverHealthMeasurementMigrations on AppDatabase {
  Future<void> _assertDiverHealthMeasurementsTable() async {
    await Migrator(this).createTable(diverHealthMeasurements);
  }
}
