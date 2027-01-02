import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/equipment/data/services/bulk_equipment_type_service.dart';
import 'package:submersion/features/equipment/domain/entities/bulk_equipment_type_change.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/other_gear_retype.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/other_gear_retype_actions.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/other_gear_retype_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_type_picker.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/bulk_action.dart';

const _log = LoggerService('EquipmentBulkType');

final bulkEquipmentTypeServiceProvider = Provider<BulkEquipmentTypeService>(
  (ref) => BulkEquipmentTypeService(ref.watch(equipmentRepositoryProvider)),
);

/// Asks for a type and gives it to every item of [items] (issue #6234),
/// treating each item as its page does when the diver changes its type
/// there. Reports what changed, with Undo, and what kept its type. Returns
/// [BulkActionOutcome.cancelled] when no type is picked, so the selection
/// survives.
Future<BulkActionOutcome> changeEquipmentTypes(
  BuildContext context,
  WidgetRef ref, {
  required List<EquipmentItem> items,
}) async {
  if (items.isEmpty) return BulkActionOutcome.cancelled;
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  // Taken now: Undo can run after the list is gone.
  final container = ProviderScope.containerOf(context, listen: false);
  final current = {for (final item in items) item.type};
  final choice = await showEquipmentTypePicker(
    context,
    title: l10n.equipment_bulkType_action,
    selected: current.length == 1 ? current.single : null,
  );
  final type = choice?.type;
  if (type == null) return BulkActionOutcome.cancelled;
  final BulkEquipmentTypeChange change;
  try {
    // The gear a cell or battery can be fitted to, to tell whether it stays
    // fitted under its new type.
    final hosts = await container.read(activeEquipmentProvider.future);
    change = await container
        .read(bulkEquipmentTypeServiceProvider)
        .apply(
          ids: [for (final item in items) item.id],
          type: type,
          retyped: (item, saved) => gearItemRetyped(item, type, [
            for (final host in hosts)
              saved.contains(host.id) ? host.copyWith(type: type) : host,
          ]),
        );
  } catch (e, stackTrace) {
    _log.error(
      'Changing the type of equipment failed',
      error: e,
      stackTrace: stackTrace,
    );
    if (messenger.mounted) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.common_error_tryAgain)),
      );
    }
    return BulkActionOutcome.failed;
  }
  refreshAfterOtherGearRetype(container);
  if (messenger.mounted) {
    showRetypeReceipt(
      container: container,
      messenger: messenger,
      l10n: l10n,
      receipt: change.receipt,
      notes: [
        if (change.locked > 0) l10n.equipment_bulkType_locked(change.locked),
        // Nothing else to report: every item had the type already, unless
        // some were deleted since they were selected.
        if (change.receipt == const RetypeReceipt() && change.locked == 0)
          change.missing > 0
              ? l10n.equipment_retypeOther_failedSnackbar(change.missing)
              : l10n.equipment_bulkType_unchanged(type.localizedName(l10n)),
      ],
    );
  }
  // Nothing was written, whether it failed, kept its type or had it already:
  // the selection stays for another try.
  return change.receipt.retyped.isEmpty
      ? BulkActionOutcome.failed
      : BulkActionOutcome.completed;
}
