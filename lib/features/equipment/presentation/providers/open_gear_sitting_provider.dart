import 'package:flutter/foundation.dart';

import 'package:collection/collection.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// A gear item page as a photo dropped on its item finds it (issue #5374):
/// the item it shows and its open sitting, null while the item is locked.
/// The gear counterpart of `openDiveSittingProvider`.
@immutable
class OpenGearSitting {
  const OpenGearSitting({
    required this.page,
    required this.equipmentId,
    required this.session,
    required this.showPhotosCard,
  });

  /// The page this entry is for: each page has at most one.
  final Object page;

  final String equipmentId;

  /// The open sitting, or null while the item is locked.
  final EditSession<EquipmentItem>? session;

  /// Brings the Photos card into view as its editor, so a held drop shows.
  final VoidCallback showPhotosCard;
}

/// Every gear item page alive, oldest first, locked or not. Each page keeps
/// its own entry ([withGearPage]) from the time it is built until it goes.
/// A locked page counts too: pushed above an unlocked pane on the same item,
/// it is the one a drop lands on, and it refuses.
final openGearSittingsProvider = StateProvider<List<OpenGearSitting>>(
  (ref) => const [],
);

/// [pages] once [page] shows [entry]: its entry replaced where it stands,
/// added at the end if it had none, or taken away when [entry] is null.
List<OpenGearSitting> withGearPage(
  List<OpenGearSitting> pages, {
  required Object page,
  required OpenGearSitting? entry,
}) {
  final at = pages.indexWhere((p) => identical(p.page, page));
  if (entry == null) {
    return at < 0 ? pages : [...pages.take(at), ...pages.skip(at + 1)];
  }
  if (at < 0) return [...pages, entry];
  return [...pages.take(at), entry, ...pages.skip(at + 1)];
}

/// The newest page on [equipmentId] in [pages], which is the one on top, or
/// null when no page shows it.
OpenGearSitting? openGearSittingFor(
  List<OpenGearSitting> pages,
  String equipmentId,
) => pages.lastWhereOrNull((p) => p.equipmentId == equipmentId);

/// What a photo dropped on a gear item does.
enum GearDropAnswer {
  /// Held in the item's open sitting until Save.
  hold,

  /// Refused with a hint to unlock the item: it is locked, being saved, or
  /// no page shows it.
  refuse,
}

/// The answer for a drop on [equipmentId], given the newest [open] page on
/// it (see [openGearSittingFor]).
GearDropAnswer gearDropAnswer({
  required OpenGearSitting? open,
  required String equipmentId,
}) {
  if (open == null || open.equipmentId != equipmentId) {
    return GearDropAnswer.refuse;
  }
  final session = open.session;
  if (session == null || session.isDisposed || session.isFrozen) {
    return GearDropAnswer.refuse;
  }
  return GearDropAnswer.hold;
}
