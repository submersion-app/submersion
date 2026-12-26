import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/fill_gas_kind.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// What a fill card records about itself (issue #6093).
void main() {
  EquipmentItem card(Map<String, Object> values) => EquipmentItem(
    id: 'c1',
    name: 'Nitrox card',
    type: EquipmentType.fillCard,
    attributes: [
      for (final MapEntry(:key, :value) in values.entries)
        EquipmentAttribute(
          id: key,
          equipmentId: 'c1',
          key: key,
          valueNum: value is num ? value.toDouble() : null,
          valueText: value is String ? value : null,
        ),
    ],
  );

  final defs = EquipmentAttributeCatalog.attributesFor(EquipmentType.fillCard);
  final keys = [for (final d in defs) d.key];

  test('a card lists its own four attributes first', () {
    expect(keys.take(4), [
      EquipmentAttrKeys.fillCapacity,
      EquipmentAttrKeys.fillGasKind,
      EquipmentAttrKeys.otherFillsUsed,
      EquipmentAttrKeys.expiresOn,
    ]);
    expect(EquipmentAttrKeys.fillCapacity, 'fill_capacity');
    expect(EquipmentAttrKeys.fillGasKind, 'fill_gas_kind');
    expect(EquipmentAttrKeys.otherFillsUsed, 'other_fills_used');
    expect(EquipmentAttrKeys.expiresOn, 'expires_on');
  });

  test('a card has no buoyancy and no dry weight, but keeps its identity', () {
    expect(keys, isNot(contains(EquipmentAttrKeys.buoyancyKg)));
    expect(keys, isNot(contains(EquipmentAttrKeys.dryWeightKg)));
    expect(keys, contains(EquipmentAttrKeys.identifier));
    expect(keys, contains(EquipmentAttrKeys.passportId));
    final battery = [
      for (final d in EquipmentAttributeCatalog.attributesFor(
        EquipmentType.battery,
      ))
        d.key,
    ];
    expect(battery, contains(EquipmentAttrKeys.buoyancyKg));
    expect(battery, contains(EquipmentAttrKeys.dryWeightKg));
  });

  test('only the expiry date may be in the future', () {
    expect(
      [
        for (final d in defs)
          if (d.allowsFutureDate) d.key,
      ],
      [EquipmentAttrKeys.expiresOn],
    );
    for (final type in EquipmentType.values) {
      if (type == EquipmentType.fillCard) continue;
      expect(
        EquipmentAttributeCatalog.attributesFor(
          type,
        ).where((d) => d.allowsFutureDate),
        isEmpty,
        reason: type.name,
      );
    }
  });

  test('the gas kinds offered are the enum, in order', () {
    expect(
      EquipmentAttributeCatalog.defFor(
        EquipmentAttrKeys.fillGasKind,
      )!.choiceKeys,
      [for (final kind in FillGasKind.values) kind.name],
    );
  });

  test('the capacity is a whole number of at least one fill', () {
    expect(card({'fill_capacity': 8.0}).fillCapacity, 8);
    expect(card({'fill_capacity': 1}).fillCapacity, 1);
    expect(card({'fill_capacity': 0}).fillCapacity, isNull);
    expect(card({'fill_capacity': -3}).fillCapacity, isNull);
    expect(card({}).fillCapacity, isNull);
  });

  test('other fills used never reads below zero', () {
    expect(card({'other_fills_used': 2}).otherFillsUsed, 2);
    expect(card({'other_fills_used': -2}).otherFillsUsed, 0);
    expect(card({}).otherFillsUsed, 0);
  });

  test('an unset or unknown gas kind reads as any gas', () {
    expect(card({'fill_gas_kind': 'trimix'}).fillGasKind, FillGasKind.trimix);
    expect(card({'fill_gas_kind': 'argon'}).fillGasKind, FillGasKind.any);
    expect(card({}).fillGasKind, FillGasKind.any);
  });

  // Stored as local midnight, a day picked in London read as the day before
  // in New York.
  test('the expiry is a day of the calendar, the same in every timezone', () {
    final stored = DateTime.utc(2027, 6, 30).millisecondsSinceEpoch;
    expect(
      card({'expires_on': stored}).fillCardExpiresOn,
      DateTime(2027, 6, 30),
    );
    final def = EquipmentAttributeCatalog.defFor(EquipmentAttrKeys.expiresOn)!;
    expect(def.numberOfDate(DateTime(2027, 6, 30)), stored);
    expect(def.dateOfNumber(stored.toDouble()), DateTime(2027, 6, 30));
    // Every other date keeps the local midnight it always had.
    final hydro = EquipmentAttributeCatalog.defFor('last_hydro_test')!;
    final local = DateTime(2027, 6, 30);
    expect(hydro.numberOfDate(local), local.millisecondsSinceEpoch);
    expect(hydro.dateOfNumber(hydro.numberOfDate(local)), local);
    expect(card({}).fillCardExpiresOn, isNull);
  });

  test('every field and option has a label in every locale', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      for (final def in defs.take(4)) {
        expect(attributeLabel(l10n, def.key), isNot(def.key));
        for (final option in def.choiceKeys) {
          expect(
            attributeChoiceLabel(l10n, def.key, option),
            isNot(option),
            reason: '${locale.languageCode} ${def.key} $option',
          );
        }
      }
    }
  });
}
