import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/ownership_end.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The item's end of ownership in a sitting (issue #5588).
final gearOwnershipEndField = gearAttributeField(
  EquipmentAttrKeys.ownershipEndDate,
);

/// Set while the diver's own clear of the end date stands, so a later
/// status change neither brings the stored date back nor fills in today.
const _endClearedNote = 'gear-ownership-end-cleared';

/// Sets the item's status in [session], and with it when the item left the
/// diver's hands (issue #5588): today for a status that ends ownership,
/// none for one that does not, a status changed and changed back getting
/// the stored date back. Every place a sitting changes the status goes
/// through here (the Details dropdown, a move's status offer, a new item's
/// requested status), so none leaves a stale date behind.
///
/// Picking the status already set changes nothing: a dropdown reports it,
/// and an old undated item must not take today as its end.
void setGearStatus(
  EditSession<EquipmentItem> session,
  EquipmentStatus status, {
  DateTime? now,
}) {
  final from = session.valueOf(gearStatusField);
  if (status == from) return;
  session.set(gearStatusField, status);
  final cleared = session.recall<bool>(_endClearedNote) ?? false;
  final stored = session.stored;
  session.set(
    gearOwnershipEndField,
    cleared
        ? null
        : ownershipEndAfterStatus(
            session.valueOf(gearOwnershipEndField),
            status,
            from: from,
            now: now ?? DateTime.now(),
            // The stored date belongs to the item only while it was stored
            // as gone; on owned gear it is stale.
            restore: endsOwnership(gearShownStatus(stored))
                ? gearOwnershipEndField.read(stored)
                : null,
          ),
  );
}

/// Sets the end date the diver picked, or cleared with null. A clear holds
/// through later status changes until a date is picked again.
void setGearOwnershipEnd(
  EditSession<EquipmentItem> session,
  EquipmentAttribute? end,
) {
  session.remember(_endClearedNote, end == null ? true : null);
  session.set(gearOwnershipEndField, end);
}
