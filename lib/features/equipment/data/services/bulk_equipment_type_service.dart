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
  /// the item would leave it; it is given the ids of the items retyped so
  /// far, since one of them can be what another is fitted to. A host goes
  /// before what is fitted to it, so a host that failed to save still counts
  /// with the type it kept.
  ///
  /// The item of a dive computer or transmitter keeps its type, as on its
  /// own page (issue #3676), and one that already has [type] is left alone,
  /// except that it comes off a host whose new type cannot hold it.
  /// Everything is written in one transaction, so the list reloads and sync
  /// hears of it once, and History shows one change. Each item has its own
  /// savepoint: one that fails is rolled back whole and does not stop the
  /// rest.
  Future<BulkEquipmentTypeChange> apply({
    required List<String> ids,
    required EquipmentType type,
    required EquipmentItem Function(EquipmentItem item, Set<String> saved)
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
        final saved = <String>{};
        final changed = <RetypedItem>[];
        final detached = <RetypedItem>[];
        var lockedOut = 0;
        var missing = 0;
        var failed = 0;
        for (final id in await _hostsFirst(ids)) {
          try {
            // Read afresh, so an edit or sync since the list was built is
            // not overwritten.
            final before = await _repository.getEquipmentById(id);
            if (before == null) {
              missing++;
              continue;
            }
            if (before.type == type) {
              if (!saved.contains(before.parentEquipmentId)) continue;
              final next = retyped(before, saved);
              if (next.parentEquipmentId == before.parentEquipmentId) continue;
              detached.add(
                await _repository.transaction(() => _retype(before, next)),
              );
              continue;
            }
            if (locked.contains(id)) {
              lockedOut++;
              continue;
            }
            changed.add(
              await _repository.transaction(
                () => _retype(before, retyped(before, saved)),
              ),
            );
            saved.add(id);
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
          receipt: RetypeReceipt(
            retyped: changed,
            detached: detached,
            failed: failed,
          ),
          locked: lockedOut,
          missing: missing,
        );
      }),
    ),
  );

  /// [ids] with each item after the one it is fitted to, otherwise in the
  /// order given. One that cannot be read keeps its place: its own change
  /// reports the failure.
  Future<Set<String>> _hostsFirst(List<String> ids) async {
    final hostOf = {for (final id in ids) id: await _hostOf(id)};
    final ordered = <String>{};
    for (final id in ids) {
      final chain = <String>{};
      String? next = id;
      while (next != null && hostOf.containsKey(next) && chain.add(next)) {
        next = hostOf[next];
      }
      ordered.addAll(chain.toList().reversed);
    }
    return ordered;
  }

  Future<String?> _hostOf(String id) async {
    try {
      return (await _repository.getEquipmentById(id))?.parentEquipmentId;
    } catch (e, stackTrace) {
      _log.warning(
        'Could not read what equipment $id is fitted to',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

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
