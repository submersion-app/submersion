import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_order.dart';

/// The families a diver browses equipment types by in the type picker
/// (#5248), declared in the order the picker shows them.
///
/// They are the families [kCanonicalTypeOrder] already sorts by; a test
/// holds the two together, so a type moved in one moves in the other.
enum EquipmentTypeGroup {
  lifeSupport,
  buoyancyTrim,
  exposureProtection,
  visionPropulsion,
  instruments,
  accessories,
  transport,
  consumables,
}

/// Each type's [EquipmentTypeGroup].
///
/// An exhaustive switch rather than a map, so a new type is a compile error
/// until it has a group, and no type can sit in two.
extension EquipmentTypeGrouping on EquipmentType {
  EquipmentTypeGroup get group => switch (this) {
    EquipmentType.regulator ||
    EquipmentType.firstStage ||
    EquipmentType.secondStage ||
    EquipmentType.hose ||
    EquipmentType.rebreather ||
    EquipmentType.tank ||
    // A transmitter reads the cylinder's pressure, so it stays beside it.
    EquipmentType.transmitter => EquipmentTypeGroup.lifeSupport,
    EquipmentType.bcd ||
    EquipmentType.backplate ||
    EquipmentType.wing ||
    EquipmentType.harness ||
    EquipmentType.tankBand ||
    EquipmentType.weightPocket ||
    EquipmentType.gearPocket ||
    EquipmentType.weights => EquipmentTypeGroup.buoyancyTrim,
    EquipmentType.rashGuard ||
    EquipmentType.baselayer ||
    EquipmentType.undersuit ||
    EquipmentType.wetsuit ||
    EquipmentType.drysuit ||
    EquipmentType.vest ||
    EquipmentType.shorts ||
    EquipmentType.hood ||
    EquipmentType.gloves ||
    EquipmentType.boots ||
    EquipmentType.socks => EquipmentTypeGroup.exposureProtection,
    EquipmentType.mask ||
    EquipmentType.snorkel ||
    EquipmentType.fins ||
    EquipmentType.dpv => EquipmentTypeGroup.visionPropulsion,
    EquipmentType.computer ||
    EquipmentType.instrument ||
    EquipmentType.compass => EquipmentTypeGroup.instruments,
    EquipmentType.light ||
    EquipmentType.camera ||
    EquipmentType.lens ||
    EquipmentType.port ||
    EquipmentType.housing ||
    EquipmentType.trayHandle ||
    EquipmentType.armClamp ||
    EquipmentType.strobe ||
    // A video light is one of the camera's parts, not a dive light.
    EquipmentType.videoLight ||
    EquipmentType.floatArm ||
    EquipmentType.smb ||
    EquipmentType.reel ||
    EquipmentType.knife ||
    EquipmentType.tool => EquipmentTypeGroup.accessories,
    EquipmentType.bag => EquipmentTypeGroup.transport,
    EquipmentType.o2Cell ||
    EquipmentType.battery ||
    EquipmentType.fillCard ||
    EquipmentType.other => EquipmentTypeGroup.consumables,
  };
}

/// The types in [group], in [kCanonicalTypeOrder].
List<EquipmentType> typesInGroup(EquipmentTypeGroup group) => [
  for (final type in kCanonicalTypeOrder)
    if (type.group == group) type,
];
