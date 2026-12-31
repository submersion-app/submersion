import 'package:flutter/material.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_status_change.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_ownership_end_label.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_date_picker.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The date a retired, sold or lost item left the diver's hands (issue
/// #5588), drawn under the status and labelled by it. Nothing for gear
/// still owned. Capped at today, like the purchase date.
class GearOwnershipEndField extends StatelessWidget {
  const GearOwnershipEndField({
    super.key,
    required this.session,
    required this.units,
  });

  final EditSession<EquipmentItem> session;
  final UnitFormatter units;

  @override
  Widget build(BuildContext context) {
    final label = ownershipEndLabel(
      context.l10n,
      session.valueOf(gearStatusField),
    );
    if (label == null) return const SizedBox.shrink();
    final ms = session.valueOf(gearOwnershipEndField)?.valueNum;
    final date = ms == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(ms.round());
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: InkWell(
        key: const ValueKey('gear-edit-ownership-end'),
        onTap: () => _pick(context, date),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: const Icon(Icons.event_busy),
            suffixIcon: date == null
                ? const Icon(Icons.calendar_today)
                : IconButton(
                    icon: const Icon(Icons.clear),
                    tooltip: context.l10n.equipment_edit_clearDate,
                    onPressed: () => setGearOwnershipEnd(session, null),
                  ),
          ),
          child: Text(date == null ? '--' : units.formatDate(date)),
        ),
      ),
    );
  }

  Future<void> _pick(BuildContext context, DateTime? date) async {
    final now = DateTime.now();
    final picked = await showAppDatePicker(
      context: context,
      initialDate: (date == null || date.isAfter(now)) ? now : date,
      firstDate: DateTime(1950),
      lastDate: now,
    );
    if (picked == null) return;
    setGearOwnershipEnd(
      session,
      EquipmentAttribute.curated(
        equipmentId: '',
        key: EquipmentAttrKeys.ownershipEndDate,
        valueNum: picked.millisecondsSinceEpoch.toDouble(),
      ),
    );
  }
}
