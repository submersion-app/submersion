part of '../app_database_migrations.dart';

/// The fill card a dive tank was filled from (issue #6093, v690).
/// Idempotent, so it serves as the rung and the beforeOpen backstop.
extension FillCardMigrations on AppDatabase {
  /// dive_tanks.fill_card_id, its fill_card_fills and the index a card's
  /// dives are read by. No backfill: no tank had a card before. Skipped on
  /// a partial migration-test fixture without the table.
  Future<void> _assertFillCardLinkSchema() async {
    if (!await _tableExists('dive_tanks')) return;
    await _addColumnIfMissing(
      'dive_tanks',
      'fill_card_id',
      'TEXT REFERENCES equipment(id) ON DELETE SET NULL',
    );
    await _addColumnIfMissing('dive_tanks', 'fill_card_fills', 'INTEGER');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_dive_tanks_fill_card '
      'ON dive_tanks(fill_card_id)',
    );
  }
}
