part of '../app_database_migrations.dart';

/// The gear item page's card order and visibility (v408, issue #4975), and
/// where single gear types differ from it (v860, issue #4185).
extension EquipmentDetailSectionsMigrations on AppDatabase {
  /// `diver_settings.equipment_detail_sections` (TEXT, nullable). No
  /// backfill: null reads as the order the page always had. Safe from both
  /// the v408 rung and the beforeOpen backstop.
  Future<void> _assertEquipmentDetailSectionsColumn() async {
    await _addColumnIfMissing(
      'diver_settings',
      'equipment_detail_sections',
      'TEXT',
    );
  }

  /// `diver_settings.equipment_type_sections` (TEXT, nullable). No backfill:
  /// null reads as every type following the shared choice. Safe from both the
  /// v860 rung and the beforeOpen backstop.
  Future<void> _assertEquipmentTypeSectionsColumn() async {
    await _addColumnIfMissing(
      'diver_settings',
      'equipment_type_sections',
      'TEXT',
    );
  }
}
