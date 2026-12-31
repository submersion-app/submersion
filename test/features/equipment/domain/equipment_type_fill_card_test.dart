import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/gear_feature.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_groups.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_order.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_synonyms.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/figure/domain/figure_placement.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_type_icon.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The Fill card type (issue #6093): a prepaid card of cylinder fills. It is
/// a consumable the diver owns, never gear worn on a dive.
void main() {
  test('carries a label, an icon and a persisted .name', () {
    final en = lookupAppLocalizations(const Locale('en'));
    expect(EquipmentType.fillCard.localizedName(en), 'Fill card');
    // `.name` is what `equipment.type` persists.
    expect(EquipmentType.fillCard.name, 'fillCard');
    expect(
      equipmentTypeIcon(EquipmentType.fillCard),
      Icons.confirmation_number_outlined,
    );
  });

  test('has a label in every locale, never the English fallback', () {
    for (final locale in AppLocalizations.supportedLocales) {
      if (locale.languageCode == 'en') continue;
      expect(
        EquipmentType.fillCard.localizedName(lookupAppLocalizations(locale)),
        isNot('Fill card'),
        reason: locale.languageCode,
      );
    }
  });

  test('sits with the consumables, after the battery', () {
    expect(EquipmentType.fillCard.group, EquipmentTypeGroup.consumables);
    for (final table in [
      kCanonicalTypeOrder,
      kHeadToToeTypeOrder,
      kDressingTypeOrder,
    ]) {
      expect(
        table.indexOf(EquipmentType.fillCard),
        table.indexOf(EquipmentType.battery) + 1,
      );
    }
  });

  test('is found by the words divers use for it', () {
    for (final word in ['air card', 'gas card', 'punch card']) {
      expect(kEquipmentTypeSynonyms[EquipmentType.fillCard], contains(word));
    }
  });

  test('has no place on the figure, no colour and no mass', () {
    expect(FigurePlacement.forType(EquipmentType.fillCard).zones, isEmpty);
    expect(FigurePlacement.trayTypes, contains(EquipmentType.fillCard));
    expect(EquipmentAttributeCatalog.hasColor(EquipmentType.fillCard), isFalse);
    final feature = GearFeature.fromEquipment(
      id: 'c1',
      type: EquipmentType.fillCard,
      name: 'Nitrox card',
    );
    expect(feature.dryMassKg, 0.0);
    expect(feature.priorKg, 0.0);
  });

  test('isFillCard is true for a card only', () {
    EquipmentItem item(EquipmentType type) =>
        EquipmentItem(id: 'i', name: 'n', type: type);
    expect(item(EquipmentType.fillCard).isFillCard, isTrue);
    expect(item(EquipmentType.battery).isFillCard, isFalse);
  });
}
