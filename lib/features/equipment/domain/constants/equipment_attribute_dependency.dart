import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';

/// Whether [def] may be shown and kept, given how its item's other curated
/// attributes stand: always for an attribute with no
/// [EquipmentAttributeDef.shownWhen], otherwise only while the attribute it
/// depends on holds the required choice (issue #5808). [curatedTextOf] gives
/// a curated attribute's stored text by key, or null when it has none.
bool attributeDependencyMet(
  EquipmentAttributeDef def,
  String? Function(String key) curatedTextOf,
) {
  final dependency = def.shownWhen;
  return dependency == null ||
      curatedTextOf(dependency.key) == dependency.value;
}

/// [attributes] without the curated ones whose dependency the list itself
/// does not meet, such as a DIN thread beside a yoke connection or no
/// connection at all. Custom fields are the diver's own and always stay.
/// The rest keep their order.
List<EquipmentAttribute> dropUnmetDependents(
  List<EquipmentAttribute> attributes,
) {
  final curatedText = {
    for (final a in attributes)
      if (!a.isCustom) a.key: a.valueText,
  };
  return [
    for (final a in attributes)
      if (a.isCustom ||
          switch (EquipmentAttributeCatalog.defFor(a.key)) {
            final def? => attributeDependencyMet(def, (k) => curatedText[k]),
            null => true,
          })
        a,
  ];
}
