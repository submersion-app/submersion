import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_seller_rules.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_fitting.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_seller.dart';
import 'package:submersion/features/equipment/domain/entities/other_gear_retype.dart';
import 'package:submersion/features/equipment/domain/services/equipment_type_from_name.dart';

/// Retypes gear that earlier imports stored as [EquipmentType.other] from
/// what its name says it is (issue #1886), after the diver reviews it.
///
/// Every write goes through [EquipmentRepository.updateEquipment], so a
/// retype is an ordinary edit: it stamps `updatedAt`, marks the item and its
/// attributes pending, and syncs to other devices like any other change.
class OtherGearRetypeService {
  OtherGearRetypeService(this._repository);

  final EquipmentRepository _repository;
  final _log = LoggerService.forClass(OtherGearRetypeService);

  /// [diverId]'s Other items whose name says what they are, by name.
  Future<List<RetypeCandidate>> findCandidates(String diverId) async {
    final items = await _repository.getAllEquipment(diverId: diverId);
    final candidates = [for (final item in items) ?candidateFor(item)];
    return candidates..sort((a, b) {
      final byName = compareTextForSort(a.item.name, b.item.name);
      return byName != 0 ? byName : a.item.id.compareTo(b.item.id);
    });
  }

  /// What retyping [item] would write, or null when it is not an Other item
  /// whose name says what it is.
  static RetypeCandidate? candidateFor(EquipmentItem item) {
    if (item.type != EquipmentType.other) return null;
    final read = typeFromName(item.name);
    if (read == null) return null;
    final thickness = read.thickness;
    final writesThickness =
        thickness != null &&
        isValidThicknessDesignation(thickness) &&
        _takesThickness(read.type) &&
        !_hasThickness(item);
    return RetypeCandidate(
      item: item,
      type: read.type,
      thickness: writesThickness ? thickness : null,
    );
  }

  /// Retypes each of [candidates] that is still an Other item reading as the
  /// same type. Each item is read afresh, so an edit or sync since the list
  /// was built is not overwritten, and written in its own transaction:
  /// [EquipmentRepository.updateEquipment] writes the row, its attributes
  /// and the pending mark in separate steps, and a throw in a later step
  /// must not leave the type changed with the item counted as failed. One
  /// failed item does not stop the rest.
  Future<RetypeReceipt> apply(List<RetypeCandidate> candidates) async {
    final retyped = <RetypedItem>[];
    var failed = 0;
    for (final listed in candidates) {
      try {
        final change = await _repository.transaction(() => _retype(listed));
        if (change != null) retyped.add(change);
      } catch (e, stackTrace) {
        _log.error(
          'Failed to retype equipment: ${listed.item.id}',
          error: e,
          stackTrace: stackTrace,
        );
        failed++;
      }
    }
    return RetypeReceipt(retyped: retyped, failed: failed);
  }

  /// Retypes [listed] as it is stored now; null when it changed since.
  Future<RetypedItem?> _retype(RetypeCandidate listed) async {
    final before = await _repository.getEquipmentById(listed.item.id);
    final candidate = before == null ? null : candidateFor(before);
    if (before == null || candidate == null || candidate.type != listed.type) {
      return null;
    }
    final thickness = candidate.thickness;
    await _repository.updateEquipment(
      before.copyWith(
        type: candidate.type,
        attributes: [
          ...before.attributes,
          if (thickness != null)
            EquipmentAttribute.curated(
              equipmentId: before.id,
              key: EquipmentAttrKeys.thicknessMm,
              valueText: thickness,
              valueNum: parsePrimaryThickness(thickness),
            ),
        ],
      ),
    );
    // Read back rather than built here, so Undo compares like with like.
    final after = await _repository.getEquipmentById(before.id);
    return RetypedItem(before: before, after: after!);
  }

  /// Puts back each item in [receipt] that is still exactly as the retype
  /// left it. An item edited, retyped again or deleted since, on this device
  /// or by a sync, is skipped rather than overwritten: Undo reverses only
  /// its own change, and so with the service clocks a retype cleared. Each
  /// item is written in its own transaction, as in [apply]; History shows
  /// them as one change. An item goes back on its host only when the host is
  /// still there, is of a type that can hold it and, if it was retyped too,
  /// got its own type back; one that was only taken off its host is skipped
  /// when the host did not.
  Future<RetypeUndoResult> undo(RetypeReceipt receipt) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.bulkEdit,
    body: () => _undo(receipt),
  );

  Future<RetypeUndoResult> _undo(RetypeReceipt receipt) async {
    final retyped = {for (final change in receipt.retyped) change.id};
    final restored = <String>{};
    var skipped = 0;
    var failed = 0;
    for (final change in [...receipt.retyped, ...receipt.detached]) {
      if (receipt.detached.contains(change) &&
          !restored.contains(change.before.parentEquipmentId)) {
        skipped++;
        continue;
      }
      try {
        final undone = await _repository.transaction(() async {
          final current = await _repository.getEquipmentById(change.id);
          if (current != change.after) return false;
          final hostId = change.before.parentEquipmentId;
          // A bulk change lists a host before what came off it, so the
          // host's own undo is settled by now.
          final hostSettled =
              !retyped.contains(hostId) || restored.contains(hostId);
          await _repository.updateEquipment(
            _restorable(
              change,
              onHost: hostSettled && await _hostTakes(change.before),
            ),
            moveClocks: false,
          );
          await _restoreClocks(change);
          return true;
        });
        if (undone) {
          restored.add(change.id);
        } else {
          skipped++;
        }
      } catch (e, stackTrace) {
        _log.error(
          'Failed to undo retype of equipment: ${change.id}',
          error: e,
          stackTrace: stackTrace,
        );
        failed++;
      }
    }
    return RetypeUndoResult(
      restored: restored.length,
      skipped: skipped,
      failed: failed,
    );
  }

  /// Whether the host [item] is fitted to is still stored, with a type that
  /// can hold it: a sync or an edit can have changed it since.
  Future<bool> _hostTakes(EquipmentItem item) async {
    final hostId = item.parentEquipmentId;
    if (hostId == null) return false;
    final host = await _repository.getEquipmentById(hostId);
    return host != null && parentTypesFor(item.type).contains(host.type);
  }

  /// [change]'s item as it was. The name of a linked seller or buyer stays
  /// as the retype refreshed it: the old one would read as typed by hand and
  /// drop the link (issue #5140). Unless [onHost], it stays fitted to what
  /// the retype left it fitted to.
  static EquipmentItem _restorable(RetypedItem change, {required bool onHost}) {
    final fittedTo = change.after.parentEquipmentId;
    var item = onHost
        ? change.before
        : change.before.copyWith(
            parentEquipmentId: fittedTo,
            clearParentEquipmentId: fittedTo == null,
          );
    for (final role in GearContactRole.values) {
      final linked =
          role.buddyIdOf(item) != null || role.diveCenterIdOf(item) != null;
      final name = change.after.attrText(role.attrKey);
      if (linked && name != null) item = withContactName(item, role, name);
    }
    return item;
  }

  /// Puts back the baseline of each clock the retype took it from, unless
  /// the clock was given another since. The rest of the clock stays as it is
  /// now, so an interval changed in the meantime is kept.
  Future<void> _restoreClocks(RetypedItem change) async {
    if (change.clearedClocks.isEmpty) return;
    final schedules = ServiceScheduleRepository();
    final current = {
      for (final clock in await schedules.getSchedulesForEquipment(change.id))
        clock.id: clock,
    };
    for (final cleared in change.clearedClocks) {
      final ClearedServiceClock(:before, :after) = cleared;
      final clock = current[after.id];
      if (clock == null ||
          clock.anchorDate != after.anchorDate ||
          clock.anchorSetAt != after.anchorSetAt) {
        continue;
      }
      await schedules.updateSchedule(
        clock.copyWith(
          anchorDate: before.anchorDate,
          anchorSetAt: before.anchorSetAt,
        ),
      );
    }
  }

  static bool _takesThickness(EquipmentType type) =>
      EquipmentAttributeCatalog.attributesFor(
        type,
      ).any((def) => def.key == EquipmentAttrKeys.thicknessMm);

  static bool _isThickness(EquipmentAttribute a) =>
      !a.isCustom && a.key == EquipmentAttrKeys.thicknessMm;

  static bool _hasThickness(EquipmentItem item) =>
      item.attributes.any((a) => _isThickness(a) && a.hasValue);
}
