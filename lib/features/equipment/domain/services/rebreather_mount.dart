import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';

/// The `mount_configuration` choice for a rebreather worn at the diver's
/// side.
const String kSidemountMountChoice = 'sidemount';

/// Whether an item of [type] with catalog [attributes] is a rebreather worn
/// in sidemount (issue #5785).
///
/// The one rule for this: the diver figure draws such a unit at the side and
/// makes the rig sidemount, and the tank configuration count puts a
/// rebreather dive that carries one under Sidemount rebreather. Its SQL twin
/// in `tank_configuration_sql.dart` is built from the same constants.
bool isSidemountRebreather(
  EquipmentType type,
  Map<String, String?> attributes,
) =>
    type == EquipmentType.rebreather &&
    attributes[EquipmentAttrKeys.mountConfiguration] == kSidemountMountChoice;

/// The distinct `mount_configuration` choices of the rebreathers in [gear],
/// in gear order, for the dive detail.
///
/// Only an item the figure draws on its own counts: a top-level link (not a
/// part of an assembly) that is not installed in another item. A custom
/// attribute of the same name is not the catalog's and is ignored.
List<String> rebreatherMountsOf(Iterable<GearLink> gear) {
  final mounts = <String>[];
  for (final link in gear) {
    final item = link.item;
    if (item.type != EquipmentType.rebreather ||
        !link.isTopLevel ||
        item.parentEquipmentId != null) {
      continue;
    }
    final mount = item.attrText(EquipmentAttrKeys.mountConfiguration);
    if (mount != null && !mounts.contains(mount)) mounts.add(mount);
  }
  return List.unmodifiable(mounts);
}
