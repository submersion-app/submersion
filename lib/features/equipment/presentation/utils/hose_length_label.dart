import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_units.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The length a hose row shows while the Equipment page is sorted by hose
/// length (issue #2149), as the detail page shows it: in the unit the hose
/// was entered in when one was picked (issue #4534), else the diver's.
///
/// Null for anything but a hose with a typed length, so the row keeps its
/// type word. A non-hose carrying a stray length row (retyped from a hose)
/// still sorts by it, but is not labelled with it.
String? hoseLengthLabel(
  EquipmentItem item,
  UnitFormatter units,
  AppLocalizations l10n,
) {
  if (item.type != EquipmentType.hose) return null;
  final attr = item.attr(EquipmentAttrKeys.hoseLength);
  if (attr == null || attr.valueNum == null) return null;
  return formatAttributeValue(
    attr,
    EquipmentAttributeCatalog.defFor(EquipmentAttrKeys.hoseLength),
    units,
    l10n,
  );
}
