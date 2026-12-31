import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';

/// The transmitters the cylinders of [items] other than the one at [index]
/// hold, which that cylinder's picker may not offer (issue #5323). A
/// surface supply hose holds none (issue #5753): one made a hose in this
/// edit frees its transmitter at once, as the save will.
Set<String> takenTransmitters(List<CylinderConfigItem> items, int index) => {
  for (final (j, other) in items.indexed)
    if (j != index && other.tankRole.isCylinder) ?other.transmitterEquipmentId,
};
