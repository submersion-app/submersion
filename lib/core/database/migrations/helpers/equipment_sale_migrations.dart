part of '../app_database_migrations.dart';

/// What a gear item sold for and to whom (issue #6254).
extension EquipmentSaleMigrations on AppDatabase {
  /// v780: equipment.buyer_buddy_id and equipment.buyer_dive_center_id,
  /// nullable links with SET NULL foreign keys, and equipment.sale_price
  /// and sale_currency. No backfill: no sale was recorded before.
  /// Idempotent; called from the v780 onUpgrade step and the beforeOpen
  /// backstop.
  ///
  /// A foreign key names its parent only when that table exists, as for the
  /// seller ([EquipmentSellerMigrations]).
  Future<void> _assertEquipmentSaleColumns() async {
    if (!await _tableExists('equipment')) return;
    Future<String> link(String parent) async => await _tableExists(parent)
        ? 'TEXT REFERENCES $parent(id) ON DELETE SET NULL'
        : 'TEXT';
    await _addColumnIfMissing(
      'equipment',
      'buyer_buddy_id',
      await link('buddies'),
    );
    await _addColumnIfMissing(
      'equipment',
      'buyer_dive_center_id',
      await link('dive_centers'),
    );
    await _addColumnIfMissing('equipment', 'sale_price', 'REAL');
    await _addColumnIfMissing('equipment', 'sale_currency', 'TEXT');
  }
}
