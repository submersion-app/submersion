import 'package:flutter/foundation.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The gear item page's open sitting, for what reaches the item from
/// outside the page: a photo dropped on it (issue #5374). Set by the page
/// while the item is unlocked, cleared when it locks or the page goes. The
/// gear counterpart of `openDiveSittingProvider`.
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

final openGearSittingProvider = StateProvider<OpenGearSitting?>((ref) => null);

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
