import 'package:flutter/material.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/icons/mdi_icons.dart';
import 'package:submersion/core/icons/submersion_icons.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// The glyph that stands for [type] everywhere it appears: the equipment list,
/// the equipment detail header, the dive-edit gear row, and the equipment
/// picker sheet.
///
/// The switch is exhaustive on purpose. Four copies of this mapping used to
/// live in those four files, two of them ending in a generic fallback, so a
/// new equipment type silently rendered as a backpack in half the app while
/// the compiler stayed quiet. With no default arm, the next type added to
/// [EquipmentType] is a build error here instead.
///
/// Issue #1189 reported that the glyphs "don't really fit the equipment": most
/// types pointed at a metaphor rather than the object, and the two exposure
/// suits shared one hanger. Three sources answer that, tried in this order:
/// a shape drawn for Submersion when no icon font has the object at all
/// ([SubmersionIcons]); a dive glyph already sitting unused in the bundled
/// Material Design Icons font ([MdiIcons]); and a Material icon where the
/// object is generic enough to have one.
///
/// No tallies here on purpose: every type added to [EquipmentType] moves them,
/// and a stale count in a comment is worse than none when someone is checking
/// icon coverage. `test/core/icons/vendored_icon_font_coverage_test.dart` is
/// what actually holds each glyph to the font it names.
IconData equipmentTypeIcon(EquipmentType type) {
  switch (type) {
    case EquipmentType.regulator:
      return SubmersionIcons.regulator;
    // Regulator parts (issue #1487).
    case EquipmentType.firstStage:
      return SubmersionIcons.firstStage;
    case EquipmentType.secondStage:
      return SubmersionIcons.secondStage;
    case EquipmentType.hose:
      return Icons.cable;
    case EquipmentType.bcd:
      return SubmersionIcons.bcd;
    // Backplate-and-wing parts (issue #1487): a plate, a donut, webbing.
    case EquipmentType.backplate:
      return Icons.crop_portrait;
    case EquipmentType.wing:
      return Icons.donut_large;
    case EquipmentType.harness:
      return Icons.link;
    // Rig accessories (#1877). No icon font has any of the three, so they
    // are drawn: each must read apart from the BCD they used to be filed as.
    case EquipmentType.tankBand:
      return SubmersionIcons.tankBand;
    case EquipmentType.weightPocket:
      return SubmersionIcons.weightPocket;
    case EquipmentType.gearPocket:
      return SubmersionIcons.gearPocket;
    // The two suits share a silhouette but not a glyph: the drysuit carries
    // the attached hood and boots that distinguish it in the water.
    case EquipmentType.wetsuit:
      return SubmersionIcons.wetsuit;
    case EquipmentType.drysuit:
      return SubmersionIcons.drysuit;
    // The drysuit layers (#1537) share the wardrobe family without sharing a
    // glyph: the undersuit is the suit silhouette quilted, the base layer a
    // short-bodied top that cannot be mistaken for a suit at 20px.
    case EquipmentType.undersuit:
      return SubmersionIcons.undersuit;
    case EquipmentType.baselayer:
      return SubmersionIcons.baselayer;
    // A crew-neck shirt: the warm-water top, drawn from the bundled MDI font
    // rather than the wardrobe family, so it does not read as a third layer.
    case EquipmentType.rashGuard:
      return MdiIcons.tshirtCrew;
    // Sleeveless and hooded (#3108), so it reads apart from the suits, the
    // base layer and the hood at 20px.
    case EquipmentType.vest:
      return SubmersionIcons.vest;
    // Drawn (#5548): a waistband and two flared legs.
    case EquipmentType.shorts:
      return SubmersionIcons.shorts;
    case EquipmentType.mask:
      return MdiIcons.divingScubaMask;
    case EquipmentType.fins:
      return MdiIcons.divingFlippers;
    case EquipmentType.snorkel:
      return MdiIcons.divingSnorkel;
    case EquipmentType.boots:
      return SubmersionIcons.boots;
    // Drawn (#2900): no icon font has a sock. It has a cuff and no sole, so
    // it reads apart from the bootie in the same exposure family.
    case EquipmentType.socks:
      return SubmersionIcons.socks;
    case EquipmentType.gloves:
      return SubmersionIcons.gloves;
    case EquipmentType.hood:
      return SubmersionIcons.hood;
    case EquipmentType.tank:
      return MdiIcons.divingScubaTank;
    case EquipmentType.rebreather:
      return SubmersionIcons.rebreather;
    case EquipmentType.transmitter:
      return Icons.sensors;
    case EquipmentType.weights:
      return MdiIcons.weight;
    case EquipmentType.computer:
      return Icons.watch;
    // A needle gauge covers the whole analog family the type stands for: SPG,
    // depth gauge, bottom timer, console.
    case EquipmentType.instrument:
      return MdiIcons.gauge;
    case EquipmentType.compass:
      return MdiIcons.compass;
    case EquipmentType.light:
      return Icons.flashlight_on;
    case EquipmentType.camera:
      return Icons.camera_alt;
    // Photo rig parts (issue #1487, #1997). The six #1997 parts have no
    // shape in any icon font, so they are drawn.
    case EquipmentType.lens:
      return SubmersionIcons.lens;
    case EquipmentType.port:
      return SubmersionIcons.port;
    case EquipmentType.housing:
      return Icons.photo_camera_back;
    case EquipmentType.trayHandle:
      return SubmersionIcons.trayHandle;
    case EquipmentType.armClamp:
      return SubmersionIcons.armClamp;
    case EquipmentType.strobe:
      return Icons.flash_on;
    case EquipmentType.videoLight:
      return SubmersionIcons.videoLight;
    case EquipmentType.floatArm:
      return SubmersionIcons.floatArm;
    case EquipmentType.knife:
      return MdiIcons.knifeMilitary;
    // Crossed screwdriver and wrench: a save-a-dive kit, not one wrench, which
    // is what `other` used to show.
    case EquipmentType.tool:
      return MdiIcons.tools;
    // A diver-down flag rather than a literal sausage buoy: it is the closest
    // dive-domain shape in the bundled font, and it beats a generic pennant.
    case EquipmentType.smb:
      return MdiIcons.divingScubaFlag;
    case EquipmentType.reel:
      return SubmersionIcons.reel;
    case EquipmentType.dpv:
      return SubmersionIcons.dpv;
    // An upright suitcase (#2952). It reads as luggage at list size, and a
    // bag is carried to the dive rather than worn on it.
    case EquipmentType.bag:
      return Icons.luggage;
    case EquipmentType.o2Cell:
      return Icons.sensors;
    case EquipmentType.battery:
      return Icons.battery_full;
    case EquipmentType.fillCard:
      return Icons.confirmation_number_outlined;
    // A wrench until #1518, when Tool became a type of its own and the two
    // would have read as the same idea. The catch-all now says catch-all.
    case EquipmentType.other:
      return Icons.category;
  }
}

/// The glyph for one item rather than its type: a tank worn as a twin set
/// (issue #4641) shows the twin set icon, everything else its type's icon.
/// Use it wherever a specific item is shown; places that stand for a whole
/// type (filters, type pickers) keep [equipmentTypeIcon].
IconData equipmentItemIcon(EquipmentItem item) => equipmentIconFor(
  item.type,
  wornAs: item.attrText(EquipmentAttrKeys.wornAs),
);

/// [equipmentItemIcon] for callers holding an item's type and its stored
/// Worn as choice instead of the item, such as the diver figure's inputs.
IconData equipmentIconFor(EquipmentType type, {String? wornAs}) =>
    type == EquipmentType.tank && wornAs == kWornAsTwinSet
    ? SubmersionIcons.tankTwinSet
    : equipmentTypeIcon(type);
