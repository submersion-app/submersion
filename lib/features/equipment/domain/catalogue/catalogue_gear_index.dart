import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// [items] by the catalogue record each is linked to, for "In your gear"
/// (issue #5301). Every status counts, so a diver sees a model they sold or
/// want before adding it again. A link counts only while it is live: the
/// record is in [catalogue] and the item's names still name it
/// ([catalogueIdAfterRename]), as the manufacturer card has it.
Map<String, List<EquipmentItem>> catalogueGearIndex(
  List<EquipmentItem> items,
  EquipmentCatalogue catalogue,
) {
  final index = <String, List<EquipmentItem>>{};
  for (final item in items) {
    final id = catalogueIdAfterRename(item, catalogue);
    if (id == null || catalogue.byId(id) == null) continue;
    (index[id] ??= []).add(item);
  }
  return index;
}
