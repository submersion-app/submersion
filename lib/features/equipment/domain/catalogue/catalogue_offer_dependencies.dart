import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';

/// A catalogue review's rows kept consistent with the attributes they set
/// (issue #5808): a DIN thread is stored only beside a DIN connection, so a
/// review must never apply one the save would drop.

/// The dependency of [row]'s attribute, or null when it stands alone.
AttributeDependency? _dependencyOf(CatalogueOfferRow row) {
  final key = row.attributeKey;
  return key == null ? null : EquipmentAttributeCatalog.defFor(key)?.shownWhen;
}

/// [ticked] after the diver toggles [field] in [offer]'s review. Ticking a
/// dependent field also ticks the row that sets what it depends on, when
/// that row would set the required value; unticking a row also unticks the
/// fields that would then lose what they depend on.
Set<String> catalogueTicksToggled(
  CatalogueOffer offer,
  Set<String> ticked,
  String field,
) {
  if (ticked.contains(field)) {
    final left = {...ticked}..remove(field);
    return {
      for (final name in left)
        if (!_losesItsParent(offer, name, field)) name,
    };
  }
  final row = offer.rows.where((r) => r.fieldName == field).firstOrNull;
  final dependency = row == null ? null : _dependencyOf(row);
  final parent = dependency == null
      ? null
      : offer.rows.where((r) => r.fieldName == dependency.key).firstOrNull;
  return {
    ...ticked,
    field,
    if (parent != null && parent.recordValue == dependency!.value)
      parent.fieldName,
  };
}

/// Whether [name]'s row depends on [unticked]'s field and the item's own
/// value there would not meet it.
bool _losesItsParent(CatalogueOffer offer, String name, String unticked) {
  final row = offer.rows.where((r) => r.fieldName == name).firstOrNull;
  final dependency = row == null ? null : _dependencyOf(row);
  if (dependency == null || dependency.key != unticked) return false;
  final parent = offer.rows.firstWhere((r) => r.fieldName == unticked);
  return parent.itemValue != dependency.value;
}
