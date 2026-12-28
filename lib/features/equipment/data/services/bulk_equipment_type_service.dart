import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/bulk_equipment_type_change.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/other_gear_retype.dart';

/// Gives many equipment items one type (issue #6234).
///
/// Every write goes through [EquipmentRepository.updateEquipment], so each
/// change is an ordinary edit that syncs like any other. The result's receipt
/// is undone by `OtherGearRetypeService.undo`, which puts back only what is
/// still as this left it.
class BulkEquipmentTypeService {
  BulkEquipmentTypeService(this._repository);

  final EquipmentRepository _repository;
  final _log = LoggerService.forClass(BulkEquipmentTypeService);

  /// Retypes the items in [ids] to [type], each as [retyped] says an edit of
  /// the item would leave it.
  ///
  /// The item of a dive computer or transmitter keeps its type, as on its
  /// own page (issue #3676), and one that already has [type] is left alone.
  /// Everything is written in one transaction, so the list reloads once, but
  /// each item in its own savepoint: one that fails is rolled back whole and
  /// does not stop the rest.
  Future<BulkEquipmentTypeChange> apply({
    required List<String> ids,
    required EquipmentType type,
    required EquipmentItem Function(EquipmentItem item) retyped,
  }) => _repository.transaction(() async {
    final changed = <RetypedItem>[];
    var locked = 0;
    var failed = 0;
    for (final id in ids) {
      try {
        // Read afresh, so an edit or sync since the list was built is not
        // overwritten.
        final before = await _repository.getEquipmentById(id);
        if (before == null || before.type == type) continue;
        if (await _repository.hasDeviceRecord(id)) {
          locked++;
          continue;
        }
        changed.add(
          await _repository.transaction(() async {
            await _repository.updateEquipment(retyped(before));
            // Read back rather than built here, so Undo compares like with
            // like.
            final after = await _repository.getEquipmentById(id);
            return RetypedItem(before: before, after: after!);
          }),
        );
      } catch (e, stackTrace) {
        _log.error(
          'Failed to change the type of equipment: $id',
          error: e,
          stackTrace: stackTrace,
        );
        failed++;
      }
    }
    return BulkEquipmentTypeChange(
      receipt: RetypeReceipt(retyped: changed, failed: failed),
      locked: locked,
    );
  });
}
