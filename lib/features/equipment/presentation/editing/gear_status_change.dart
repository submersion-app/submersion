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

/// Set while the diver's own clear of the end date stands, so a change to a
/// status the sitting has not left yet neither brings the stored date back
/// nor fills in today. One it has left gets the date it had ([_endNote]).
const _endClearedNote = 'gear-ownership-end-cleared';

/// The end date held under [status] when the sitting left it, so changing
/// back brings back that one: the day gear sold and the day it was retired
/// are not the same date (issue #6254). None is kept too, stored undated or
/// cleared, so coming back does not make today the date.
String _endNote(EquipmentStatus status) => 'gear-ownership-end-${status.name}';

/// What the item was gone as when the sitting changed it to Sold, and since
/// when, for one that was: leaving Sold goes on from there, so a status
/// picked by mistake on the way does not make today the date.
const _beforeSoldNote = 'gear-before-sold';

/// The end date a note holds, and the status it was held under. With
/// [isStored] it was the stored record's and no change of the diver's, so it
/// is read from there again when it comes back ([_heldNow]).
typedef _Held = ({
  EquipmentStatus status,
  EquipmentAttribute? end,
  bool isStored,
});

/// Sets the item's status in [session], and with it when the item left the
/// diver's hands (issue #5588): today for a status that ends ownership, none
/// for one that does not, a status changed and changed back getting the date
/// it had, stored, typed or none. Gear stored as not owned (issue #3326) that is now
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
  final _Held? held = endsOwnership(from)
      ? (
          status: from,
          end: current,
          isStored:
              _storedEndBelongs(session.stored, from) &&
              gearOwnershipEndField.same(
                current,
                gearOwnershipEndField.read(session.stored),
              ),
        )
      : null;
  if (held != null) session.remember(_endNote(from), held);
  if (status == EquipmentStatus.sold) session.remember(_beforeSoldNote, held);
  final before = from == EquipmentStatus.sold
      ? _heldNow(session, _beforeSoldNote)
      : null;
  // With a date from before Sold, a clear since then was of the day it
  // sold, which Sold's own note keeps: other statuses go on without it.
  if (before?.end != null) session.remember(_endClearedNote, null);
  final left = endsOwnership(status)
      ? _heldNow(session, _endNote(status))
      : null;
  final EquipmentAttribute? end;
  if (left != null) {
    // Its own date, whatever was cleared under another status since.
    end = left.end;
  } else if (session.recall<bool>(_endClearedNote) == true) {
    end = null;
  } else {
    end = ownershipEndAfterStatus(
      before == null ? current : before.end,
      status,
      from: before?.status ?? from,
      now: now ?? DateTime.now(),
      restore: _storedEndBelongs(session.stored, status)
          ? gearOwnershipEndField.read(session.stored)
          : null,
    );
  }
  session.set(gearOwnershipEndField, end);
}

/// What the note [key] holds, as of the record stored now. A date that was
/// only the stored one is the stored one still, which a sync may have
/// corrected since; putting the old one back would undo that. Null when
/// nothing is held, or the stored record no longer has a date for it, such
/// as gear brought back on another device.
_Held? _heldNow(EditSession<EquipmentItem> session, String key) {
  final held = session.recall<_Held>(key);
  if (held == null || !held.isStored) return held;
  if (!_storedEndBelongs(session.stored, held.status)) return null;
  return (
    status: held.status,
    end: gearOwnershipEndField.read(session.stored),
    isStored: true,
  );
}

/// Whether [stored]'s end date is one [status] may take back. It belongs to
/// the item only while it was stored as gone; on owned gear it is stale. And
/// a date it was retired or lost on is not the day it sold (issue #6254).
bool _storedEndBelongs(EquipmentItem stored, EquipmentStatus status) {
  final was = gearShownStatus(stored);
  return endsOwnership(was) &&
      (status != EquipmentStatus.sold || was == EquipmentStatus.sold);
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
/// through changes to statuses not set before in the sitting, until a date
/// is picked again.
void setGearOwnershipEnd(
  EditSession<EquipmentItem> session,
  EquipmentAttribute? end,
) {
  session.remember(_endClearedNote, end == null ? true : null);
  session.set(gearOwnershipEndField, end);
}
