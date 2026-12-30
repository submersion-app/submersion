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

/// The purchase date a status change filled in, so changing back can take
/// that one back and no other.
const _purchaseFilledNote = 'gear-purchase-date-filled';

/// Set while the diver's own clear of the end date stands, so a later
/// status change neither brings the stored date back nor fills in today.
const _endClearedNote = 'gear-ownership-end-cleared';

/// Set while a clear of the day gear sold stands for Sold alone: the item
/// has a date from before it, which another status goes back to (issue
/// #6254).
const _soldClearedNote = 'gear-sold-date-cleared';

/// The end date held under [status] when the sitting left it, so changing
/// back brings back that one: the day gear sold and the day it was retired
/// are not the same date (issue #6254).
String _endNote(EquipmentStatus status) => 'gear-ownership-end-${status.name}';

/// What the item was gone as when the sitting changed it to Sold, and since
/// when, for one that was: leaving Sold goes on from there, so a status
/// picked by mistake on the way does not make today the date.
const _beforeSoldNote = 'gear-before-sold';
typedef _Gone = ({EquipmentStatus status, EquipmentAttribute? end});

/// Sets the item's status in [session], and with it when the item left the
/// diver's hands (issue #5588): today for a status that ends ownership, none
/// for one that does not, a status changed and changed back getting the date
/// it had, stored or typed. Gear stored as not owned (issue #3326) that is now
/// the diver's also gets a purchase date, see [_fillPurchaseDate]. Every place a sitting
/// changes the status goes through here (the Details dropdown, a move's status
/// offer, a new item's requested status), so none leaves a stale date behind.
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
  // The switch of gear not owned (issue #3326) goes back to what is stored:
  // it means nothing under another status, and gear that becomes a rental
  // starts with it on.
  session
    ..set(gearStatusField, status)
    ..set(gearKeptField, gearKeptField.read(session.stored));
  _fillPurchaseDate(session, status, now ?? DateTime.now());
  final current = session.valueOf(gearOwnershipEndField);
  if (endsOwnership(from)) session.remember(_endNote(from), current);
  if (status == EquipmentStatus.sold) {
    session.remember(
      _beforeSoldNote,
      endsOwnership(from) ? (status: from, end: current) : null,
    );
  }
  final before = from == EquipmentStatus.sold
      ? session.recall<_Gone>(_beforeSoldNote)
      : null;
  // With a date from before Sold, a clear since then was of the day it
  // sold: it holds for that status, and no other.
  if (before?.end != null && session.recall<bool>(_endClearedNote) == true) {
    session
      ..remember(_endClearedNote, null)
      ..remember(_soldClearedNote, true);
  }
  final cleared =
      session.recall<bool>(_endClearedNote) == true ||
      (status == EquipmentStatus.sold &&
          session.recall<bool>(_soldClearedNote) == true);
  final held = endsOwnership(status)
      ? session.recall<EquipmentAttribute>(_endNote(status))
      : null;
  final EquipmentAttribute? end;
  if (cleared) {
    end = null;
  } else if (before != null && before.status == status) {
    end = before.end;
  } else {
    end =
        held ??
        ownershipEndAfterStatus(
          before == null ? current : before.end,
          status,
          from: before?.status ?? from,
          now: now ?? DateTime.now(),
          restore: _storedEndFor(session.stored, status),
        );
  }
  session.set(gearOwnershipEndField, end);
}

/// [stored]'s end date as one [status] may take back. It belongs to the item
/// only while it was stored as gone; on owned gear it is stale. And a date
/// it was retired or lost on is not the day it sold (issue #6254).
EquipmentAttribute? _storedEndFor(
  EquipmentItem stored,
  EquipmentStatus status,
) {
  final was = gearShownStatus(stored);
  final belongs =
      endsOwnership(was) &&
      (status != EquipmentStatus.sold || was == EquipmentStatus.sold);
  return belongs ? gearOwnershipEndField.read(stored) : null;
}

/// Dates the purchase today when gear stored as not owned (issue #3326) gets
/// a status that says the diver has it, so its service clocks start there
/// and not at the rental. A date already set stays. Changing on to a status
/// that does not say so takes back the date filled in here, unless the
/// diver has changed it since; a date they cleared is not filled in again.
///
/// Read from the stored status, not the one before: the diver's own gear
/// changed to Not owned and back in one sitting was not bought today.
void _fillPurchaseDate(
  EditSession<EquipmentItem> session,
  EquipmentStatus status,
  DateTime now,
) {
  if (!session.stored.isRental) return;
  final theirs =
      status != EquipmentStatus.rental &&
      status != EquipmentStatus.wanted &&
      !endsOwnership(status);
  final date = session.valueOf(gearPurchaseDateField);
  final filled = session.recall<DateTime>(_purchaseFilledNote);
  if (theirs && date == null && filled == null) {
    final today = DateTime(now.year, now.month, now.day);
    session
      ..remember(_purchaseFilledNote, today)
      ..set(gearPurchaseDateField, today);
  } else if (!theirs && filled != null && date == filled) {
    session
      ..remember(_purchaseFilledNote, null)
      ..set(gearPurchaseDateField, null);
  }
}

/// Sets the end date the diver picked, or cleared with null. A clear holds
/// through later status changes until a date is picked again.
void setGearOwnershipEnd(
  EditSession<EquipmentItem> session,
  EquipmentAttribute? end,
) {
  session.remember(_endClearedNote, end == null ? true : null);
  if (end != null) session.remember(_soldClearedNote, null);
  session.set(gearOwnershipEndField, end);
}
