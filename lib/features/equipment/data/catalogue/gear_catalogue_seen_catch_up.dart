import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_match.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// Linked items whose answers remember nothing of their record. Answers
/// that are not JSON count as remembering nothing.
const _unseededLinks = r'''
SELECT id FROM equipment
WHERE catalogue_id IS NOT NULL
  AND (CASE WHEN json_valid(catalogue_answers)
       THEN json_type(catalogue_answers, '$.seen."' || catalogue_id || '"')
       END) IS NULL
ORDER BY id
''';

/// Remembers the catalogue's current values for links made before they
/// were remembered (issue #5218), so a difference the diver already has is
/// left alone and only a later change of the catalogue is offered.
///
/// A link already remembered is not touched, nor is an item whose brand and
/// model no longer name its record. The writes are marked for sync like
/// any edit, and kept out of the change history: the diver did not make
/// them. Started only when it cannot write over an answer from another
/// device (`CatalogueSeenCatchUpGate`).
class GearCatalogueSeenCatchUp {
  GearCatalogueSeenCatchUp({EquipmentRepository? repository})
    : _repository = repository ?? EquipmentRepository();

  final EquipmentRepository _repository;

  /// Seeds every linked item that needs it from [catalogue]; returns how
  /// many it wrote.
  Future<int> run(EquipmentCatalogue catalogue) async {
    final date = catalogue.generatedAt;
    final db = DatabaseService.instance.databaseOrNull;
    if (date == null || catalogue.isEmpty || db == null) return 0;
    // Only links with nothing remembered of their record: once every link
    // is seeded, a run costs this one query.
    final rows = await db.customSelect(_unseededLinks).get();
    if (rows.isEmpty) return 0;
    final waiting = [for (final row in rows) row.read<String>('id')];
    // One transaction, with the change log silenced inside it: no other
    // write can land while the triggers are off, so an edit the diver
    // makes meanwhile is still logged. Each item is read again inside it,
    // so an answer that arrived since the query is kept.
    final written = await _repository.transaction(
      () => ChangeLogScope.suppressed(
        db,
        label: 'catalogue_seen',
        source: ChangeLogSource.system,
        recordSummary: false,
        body: () async {
          var count = 0;
          for (final id in waiting) {
            final item = await _repository.getEquipmentById(id);
            if (item == null || !_needs(item, catalogue)) continue;
            final record = catalogue.byId(item.catalogueId!)!;
            await _repository.setCatalogueLink(
              id,
              catalogueId: item.catalogueId,
              answers: item.catalogueAnswers.withSeen(
                record.id,
                date,
                catalogueSeenValues(record),
              ),
              notify: false,
            );
            count++;
          }
          return count;
        },
      ),
    );
    if (written > 0) SyncEventBus.notifyLocalChange();
    return written;
  }

  static bool _needs(EquipmentItem? item, EquipmentCatalogue catalogue) {
    final linked = item?.catalogueId;
    if (item == null || linked == null) return false;
    final record = catalogue.byId(linked);
    return record != null &&
        !item.catalogueAnswers.seen.containsKey(linked) &&
        !item.catalogueAnswers.notSame.contains(linked) &&
        catalogueNamesRecord(item, record, catalogue);
  }
}
