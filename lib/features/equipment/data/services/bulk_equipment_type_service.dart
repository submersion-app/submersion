import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/domain/entities/bulk_equipment_type_change.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/other_gear_retype.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/domain/services/attribute_service_baselines.dart';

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
  /// the item would leave it; it is given the ids of every item being
  /// retyped, since one of them can be what another is fitted to.
  ///
  /// The item of a dive computer or transmitter keeps its type, as on its
  /// own page (issue #3676), and one that already has [type] is left alone.
  /// Everything is written in one transaction, so the list reloads and sync
  /// hears of it once, and History shows one change. Each item has its own
  /// savepoint: one that fails is rolled back whole and does not stop the
  /// rest.
  Future<BulkEquipmentTypeChange> apply({
    required List<String> ids,
    required EquipmentType type,
    required EquipmentItem Function(EquipmentItem item, Set<String> retyping)
    retyped,
  }) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.bulkEdit,
    body: () => SyncEventBus.holdNotices(
      () => _repository.transaction(() async {
        final locked = <String>{
          for (final id in ids)
            if (await _repository.hasDeviceRecord(id)) id,
        };
        final retyping = {...ids}.difference(locked);
        final changed = <RetypedItem>[];
        var lockedOut = 0;
        var failed = 0;
        for (final id in ids) {
          try {
            // Read afresh, so an edit or sync since the list was built is
            // not overwritten.
            final before = await _repository.getEquipmentById(id);
            if (before == null || before.type == type) continue;
            if (locked.contains(id)) {
              lockedOut++;
              continue;
            }
            changed.add(
              await _repository.transaction(
                () => _retype(before, retyped(before, retyping)),
              ),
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
          locked: lockedOut,
        );
      }),
    ),
  );

  Future<RetypedItem> _retype(EquipmentItem before, EquipmentItem next) async {
    final schedules = ServiceScheduleRepository();
    // Only an inspection date the new type lacks takes a clock's baseline.
    final losesDate = clearedServiceBaselines(
      current: next.attributes,
      previous: before.attributes,
    ).isNotEmpty;
    final clocks = losesDate
        ? await schedules.getSchedulesForEquipment(before.id)
        : const <ServiceSchedule>[];
    await _repository.updateEquipment(next);
    final clocksAfter = {
      if (losesDate)
        for (final clock in await schedules.getSchedulesForEquipment(before.id))
          clock.id: clock,
    };
    // Read back rather than built here, so Undo compares like with like.
    final after = await _repository.getEquipmentById(before.id);
    return RetypedItem(
      before: before,
      after: after!,
      clearedClocks: [
        for (final clock in clocks)
          if (clocksAfter[clock.id] case final now?
              when clock.anchorDate != null && now.anchorDate == null)
            ClearedServiceClock(before: clock, after: now),
      ],
    );
  }
}
