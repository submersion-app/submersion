import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_attribute_keys.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_units.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_attribute_form_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The spec facts added for the equipment catalogue's coverage (issue
/// #5118 phase 2, #5145): curated on their types, labelled, and offerable
/// by a catalogue record.
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  Set<String> keysOf(EquipmentType type) => {
    for (final def in EquipmentAttributeCatalog.attributesFor(type)) def.key,
  };

  test('a light may be offered burn time and depth rating', () {
    expect(
      keysOf(EquipmentType.light),
      containsAll(['burn_time_h', 'depth_rating_m']),
    );
    final offerable = exportEquipmentAttributeKeys()['light']!;
    expect(offerable['burn_time_h'], {'kind': 'number'});
    expect(offerable['depth_rating_m'], {'kind': 'number'});
    expect(
      EquipmentAttributeCatalog.defFor('burn_time_h')!.dimension,
      AttributeDimension.durationH,
    );
  });

  test(
    'a first stage and a regulator set may be offered sealing and ports',
    () {
      for (final type in [EquipmentType.firstStage, EquipmentType.regulator]) {
        expect(
          keysOf(type),
          containsAll(['environmentally_sealed', 'lp_ports', 'hp_ports']),
          reason: type.name,
        );
        final offerable = exportEquipmentAttributeKeys()[type.name]!;
        expect(offerable['environmentally_sealed'], {'kind': 'flag'});
        expect(offerable['lp_ports'], {'kind': 'number'});
        expect(offerable['hp_ports'], {'kind': 'number'});
      }
      expect(keysOf(EquipmentType.secondStage), isNot(contains('lp_ports')));
    },
  );

  test('a BCD may be offered its integrated weight capacity', () {
    expect(keysOf(EquipmentType.bcd), contains('pocket_capacity_kg'));
    expect(
      EquipmentAttributeCatalog.defFor('pocket_capacity_kg')!.dimension,
      AttributeDimension.massKg,
    );
    expect(exportEquipmentAttributeKeys()['bcd']!['pocket_capacity_kg'], {
      'kind': 'number',
    });
  });

  test('a mask may be offered its internal volume', () {
    expect(keysOf(EquipmentType.mask), contains('internal_volume_ml'));
    final def = EquipmentAttributeCatalog.defFor('internal_volume_ml')!;
    expect(def.kind, AttributeKind.number);
    expect(def.dimension, AttributeDimension.none);
  });

  test('every new key is labelled; the reused ones explain themselves', () {
    for (final key in [
      'environmentally_sealed',
      'lp_ports',
      'hp_ports',
      'internal_volume_ml',
    ]) {
      expect(attributeLabel(l10n, key), isNot(key), reason: key);
    }
    expect(attributeLabel(l10n, 'internal_volume_ml'), contains('mL'));
    // Shared with DPVs and weight pockets: the helper reads right on each.
    expect(attributeHelperText(l10n, 'burn_time_h'), isNotNull);
    expect(attributeHelperText(l10n, 'pocket_capacity_kg'), isNotNull);
  });

  test("a light's depth rating shows in the diver's depth unit", () {
    const imperial = UnitFormatter(AppSettings(depthUnit: DepthUnit.feet));
    final attr = EquipmentAttribute.curated(
      equipmentId: 'l1',
      key: 'depth_rating_m',
      valueNum: 100,
    );
    final shown = formatAttributeValue(
      attr,
      EquipmentAttributeCatalog.defFor('depth_rating_m'),
      imperial,
      l10n,
    );
    expect(shown, contains('328'));
  });

  test('a custom field named like a new key stays the diver own', () {
    const custom = EquipmentAttribute(
      id: 'c1',
      equipmentId: 'm1',
      key: 'Internal volume',
      isCustom: true,
      valueText: 'about 100',
    );
    final saved = gearAttributesToSave(
      EquipmentType.mask,
      [
        EquipmentAttribute.curated(
          equipmentId: 'm1',
          key: 'internal_volume_ml',
          valueNum: 95,
        ),
      ],
      [custom],
    );
    expect(saved.where((a) => a.isCustom).single.valueText, 'about 100');
    expect(saved.firstWhere((a) => a.key == 'internal_volume_ml').valueNum, 95);
  });

  testWidgets('the number fields show their helper to the diver', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: EquipmentAttributeFormSection(
              type: EquipmentType.bcd,
              values: const {},
              units: const UnitFormatter(AppSettings()),
              onChanged: (_) {},
              onCleared: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.attrHelper_pocket_capacity_kg), findsOneWidget);
  });
}
