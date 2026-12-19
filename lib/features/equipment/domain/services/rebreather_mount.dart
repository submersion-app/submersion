import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/equipment/domain/services/gear_tree.dart';

/// The `mount_configuration` choice for a rebreather worn at the diver's
/// side.
const String kSidemountMountChoice = 'sidemount';

/// Whether an item of [type] with catalog [attributes] is a rebreather worn
/// in sidemount (issue #5785).
///
/// The diver figure draws such a unit at the side and makes the rig
/// sidemount. The tank configuration count puts a rebreather dive that
/// carries one under Sidemount rebreather through a SQL copy of this test in
/// `tank_configuration_sql.dart`, built from the same constants.
bool isSidemountRebreather(
  EquipmentType type,
  Map<String, String?> attributes,
) =>
    type == EquipmentType.rebreather &&
    attributes[EquipmentAttrKeys.mountConfiguration] == kSidemountMountChoice;

/// The distinct `mount_configuration` choices of the rebreathers in [gear],
/// in gear order, for the dive detail.
///
/// Only an item the dive's figure draws counts: a root of
/// [GearTree.build], so a part of an assembly that is on the dive is drawn
/// as that assembly, while a part whose assembly is not on the dive is
/// promoted and counts. A custom attribute of the same name is not the
/// catalog's and is ignored.
List<String> rebreatherMountsOf(List<GearLink> gear) {
  final mounts = <String>[];
  for (final node in GearTree.build(gear)) {
    final item = node.link.item;
    if (item.type != EquipmentType.rebreather) continue;
    final mount = item.attrText(EquipmentAttrKeys.mountConfiguration);
    if (mount != null && !mounts.contains(mount)) mounts.add(mount);
  }
  return List.unmodifiable(mounts);
}
