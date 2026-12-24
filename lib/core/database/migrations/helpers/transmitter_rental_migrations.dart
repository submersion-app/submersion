part of '../app_database_migrations.dart';

/// Whether a transmitter is used on rental cylinders (v475, issue #5838).
extension TransmitterRentalMigrations on AppDatabase {
  /// `transmitters.on_rental_cylinders` (v475, issue #5838). Off for every
  /// existing entry: the diver turns it on in the transmitter's setup. Safe
  /// from both the v475 rung and the beforeOpen backstop.
  Future<void> _assertTransmitterRentalCylindersColumn() async {
    await _addColumnIfMissing(
      'transmitters',
      'on_rental_cylinders',
      'INTEGER NOT NULL DEFAULT 0 CHECK (on_rental_cylinders IN (0, 1))',
    );
  }
}
