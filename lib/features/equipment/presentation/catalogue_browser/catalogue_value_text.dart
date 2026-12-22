import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_browse.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_units.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// [record]'s value for [key] as the browser, the model page and Compare
/// show it: in the diver's units, a choice by its localized label. Null
/// when the record has none.
String? catalogueValueText(
  AppLocalizations l10n,
  UnitFormatter units,
  EquipmentCatalogueRecord record,
  String key,
) {
  final value = record.attributes[key];
  final attr = record.attributeFor(key);
  if (value == null || attr == null) return null;
  final def = EquipmentAttributeCatalog.defFor(key);
  if (def?.kind == AttributeKind.choice && value is String) {
    return attributeChoiceLabel(l10n, key, value);
  }
  final shown = formatAttributeValue(attr, def, units, l10n);
  return shown.isEmpty ? '$value' : shown;
}

/// The line under a browser row's name: up to three of [record]'s specs,
/// each with its label ("Lumens 1200 · Burn time 2.5 h"), [sortKey] first.
/// Empty when the record gives none.
String catalogueSpecLine(
  AppLocalizations l10n,
  UnitFormatter units,
  EquipmentCatalogueRecord record, {
  String? sortKey,
}) => [
  for (final key in catalogueRowSpecKeys(record, sortKey: sortKey))
    if (catalogueValueText(l10n, units, record, key) case final value?)
      l10n.equipment_catalogueBrowser_specPair(
        attributeLabel(l10n, key),
        value,
      ),
].join(' · ');
