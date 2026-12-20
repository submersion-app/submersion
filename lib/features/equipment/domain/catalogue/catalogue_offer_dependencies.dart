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
/// that row would set the required value, and unticks it when it would
/// not. Ticking or unticking a row also unticks the fields that would then
/// lose what they depend on.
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
  // A parent row whose record value would not meet the dependency is
  // unticked instead: the row is offered only when the item's own value or
  // the record's meets it, so the item's value then keeps the field.
  final parentMeets = parent != null && parent.recordValue == dependency!.value;
  return {
    for (final name in ticked)
      if (!_losesItsParent(offer, name, field, ticking: true) &&
          (parent == null || parentMeets || name != parent.fieldName))
        name,
    field,
    if (parentMeets) parent.fieldName,
  };
}

/// Whether [name]'s row depends on [toggled]'s field and the value that
/// field takes after the toggle would not meet it: the record's value when
/// [ticking], the item's own value when unticking.
bool _losesItsParent(
  CatalogueOffer offer,
  String name,
  String toggled, {
  bool ticking = false,
}) {
  final row = offer.rows.where((r) => r.fieldName == name).firstOrNull;
  final dependency = row == null ? null : _dependencyOf(row);
  if (dependency == null || dependency.key != toggled) return false;
  final parent = offer.rows.firstWhere((r) => r.fieldName == toggled);
  final value = ticking ? parent.recordValue : parent.itemValue;
  return value != dependency.value;
}
