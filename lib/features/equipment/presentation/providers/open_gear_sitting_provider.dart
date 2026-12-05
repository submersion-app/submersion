import 'package:flutter/foundation.dart';

import 'package:collection/collection.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// A gear item page's open sitting, for what reaches the item from outside
/// the page: a photo dropped on it (issue #5374). The gear counterpart of
/// `openDiveSittingProvider`.
@immutable
class OpenGearSitting {
  const OpenGearSitting({
    required this.equipmentId,
    required this.session,
    required this.showPhotosCard,
  });

  final String equipmentId;
  final EditSession<EquipmentItem> session;

  /// Brings the Photos card into view as its editor, so a held drop shows.
  final VoidCallback showPhotosCard;
}

/// Every gear item page's open sitting, oldest first. Each page adds its
/// own while its item is unlocked and takes away only its own when it locks
/// or goes ([withOpenGearSitting]), so an item unlocked in the list's pane
/// keeps taking drops after another item's page pushed above it locks.
final openGearSittingsProvider = StateProvider<List<OpenGearSitting>>(
  (ref) => const [],
);

/// [sittings] once a page that last told [told] tells [open] instead: its
/// old entry goes, and [open], when there is one, joins at the end.
List<OpenGearSitting> withOpenGearSitting(
  List<OpenGearSitting> sittings, {
  required EditSession<EquipmentItem>? told,
  required OpenGearSitting? open,
}) => [
  for (final s in sittings)
    if (told == null || s.session != told) s,
  ?open,
];

/// The open sitting on [equipmentId] in [sittings], the newest if more than
/// one page has it unlocked, or null.
OpenGearSitting? openGearSittingFor(
  List<OpenGearSitting> sittings,
  String equipmentId,
) => sittings.lastWhereOrNull((s) => s.equipmentId == equipmentId);

/// What a photo dropped on a gear item does.
enum GearDropAnswer {
  /// Held in the item's open sitting until Save.
  hold,

  /// Refused with a hint to unlock the item: it is locked, being saved, or
  /// another item is the one unlocked.
  refuse,
}

/// The answer for a drop on [equipmentId], given the [open] sitting.
GearDropAnswer gearDropAnswer({
  required OpenGearSitting? open,
  required String equipmentId,
}) {
  if (open == null || open.equipmentId != equipmentId) {
    return GearDropAnswer.refuse;
  }
  final session = open.session;
  if (session.isDisposed || session.isFrozen) return GearDropAnswer.refuse;
  return GearDropAnswer.hold;
}
