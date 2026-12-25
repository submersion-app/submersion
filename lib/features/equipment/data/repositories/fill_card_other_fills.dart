import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';

/// Records [count] fills used from the card [cardId] on no logged dive
/// (issue #6093), replacing only that attribute; every other one is written
/// back as it was. Does nothing for a card that no longer exists.
Future<void> setOtherFillsUsed(
  EquipmentRepository equipment,
  String cardId,
  int count,
) async {
  final card = await equipment.getEquipmentById(cardId);
  if (card == null || card.otherFillsUsed == count) return;
  await equipment.saveAttributes(cardId, [
    for (final a in card.attributes)
      if (a.isCustom || a.key != EquipmentAttrKeys.otherFillsUsed) a,
    EquipmentAttribute.curated(
      equipmentId: cardId,
      key: EquipmentAttrKeys.otherFillsUsed,
      valueNum: count.toDouble(),
    ),
  ]);
  SyncEventBus.notifyLocalChange();
}
