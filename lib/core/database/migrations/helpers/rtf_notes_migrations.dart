part of '../app_database_migrations.dart';

/// v445 (issue #5754): notes a Diving Log import stored as RTF.
extension RtfNotesMigrations on AppDatabase {
  /// [repairRtfNotes] over the [rtfNoteColumns] this file has, guarded on
  /// each table's columns as the other helpers are, for migration fixtures
  /// that build only part of the schema.
  Future<void> _repairRtfNotes() async {
    final present = <RtfNoteColumn>[];
    for (final target in rtfNoteColumns) {
      if (await _columnExists(target.table, target.column) &&
          await _columnExists(target.table, 'updated_at') &&
          await _columnExists(target.table, 'hlc') &&
          (target.filter == null ||
              await _columnExists(target.table, 'shared_library_id'))) {
        present.add(target);
      }
    }
    await repairRtfNotes(
      this,
      columns: present,
      markPending: await _tableExists('sync_records'),
    );
  }
}
