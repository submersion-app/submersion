import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/gear_buoyancy_traits.dart';
import 'package:submersion/core/buoyancy/gear_feature.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/icons/submersion_icons.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_piece_ids.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_groups.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_order.dart';
import 'package:submersion/features/equipment/domain/constants/observation_tag_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/models/equipment_attr_condition.dart';
import 'package:submersion/features/equipment/domain/services/gear_feature_mapper.dart';
import 'package:submersion/features/equipment/figure/domain/figure_composer.dart';
import 'package:submersion/features/equipment/figure/domain/figure_model.dart';
import 'package:submersion/features/equipment/figure/domain/figure_position.dart';
import 'package:submersion/features/equipment/figure/domain/figure_zone.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_type_icon.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_artwork.gen.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The Shorts type (issue #5548): neoprene, tech and board shorts, worn alone
/// in warm water or layered with a suit. A layer, not a suit, so a dive in a
/// full suit and shorts still has one suit.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));

  group('type', () {
    test('carries a label, a glyph and a persisted .name', () {
      expect(EquipmentType.shorts.displayName, 'Shorts');
      expect(EquipmentType.shorts.localizedName(en), 'Shorts');
      // `.name` is what `equipment.type` persists: part of the storage
      // contract, not a detail.
      expect(EquipmentType.shorts.name, 'shorts');
      expect(equipmentTypeIcon(EquipmentType.shorts), SubmersionIcons.shorts);
    });

    test('has its own label in every locale', () {
      // German divers say "Shorts" too, so the check is a table rather than
      // "never the English word".
      const expected = {
        'ar': 'شورت',
        'de': 'Shorts',
        'en': 'Shorts',
        'es': 'Pantalón corto',
        'fr': 'Short',
        'he': 'מכנסיים קצרים',
        'hu': 'Rövidnadrág',
        'it': 'Pantaloncini',
        'ja': 'ショートパンツ',
        'nl': 'Korte broek',
        'pt': 'Bermuda',
        'zh': '短裤',
      };
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = lookupAppLocalizations(locale);
        expect(
          EquipmentType.shorts.localizedName(l10n),
          expected[locale.languageCode],
          reason: locale.languageCode,
        );
      }
    });

    test('files with the exposure protection', () {
      expect(EquipmentType.shorts.group, EquipmentTypeGroup.exposureProtection);
    });

    test('sits after the vest in every order', () {
      for (final table in [
        kHeadToToeTypeOrder,
        kDressingTypeOrder,
        kCanonicalTypeOrder,
      ]) {
        expect(
          table.indexOf(EquipmentType.shorts),
          table.indexOf(EquipmentType.vest) + 1,
        );
      }
    });

    test('takes the tear and seam observations of a wetsuit', () {
      expect(
        observationTagsFor(EquipmentType.shorts),
        observationTagsFor(EquipmentType.wetsuit),
      );
    });

    test('is a layer, never reached by the suit thickness filter', () {
      expect(
        EquipmentAttrCondition.suitTypes,
        isNot(contains(EquipmentType.shorts)),
      );
    });
  });

  group('figure', () {
    test('draws on the hips without taking the suit from a wetsuit', () {
      final model = composeFigure(const [
        FigureItemInput(id: 'w', type: EquipmentType.wetsuit, name: 'Suit'),
        FigureItemInput(id: 's', type: EquipmentType.shorts, name: 'Shorts'),
      ]);
      final suit = model.placed.singleWhere((p) => p.item.id == 'w');
      final shorts = model.placed.singleWhere((p) => p.item.id == 's');
      expect(suit.zone, FigureZone.suit);
      // Labelled from the waistband, so the leader points at the shorts.
      expect(shorts.zone, FigureZone.waist);
      expect(shorts.pieceIds, ['shorts_front', 'shorts_back']);
      expect(model.tray, isEmpty);
    });

    test(
      'worn over a drysuit and its under-layers, they still find a place',
      () {
        final model = composeFigure(const [
          FigureItemInput(id: 'd', type: EquipmentType.drysuit, name: 'Dry'),
          FigureItemInput(id: 'u', type: EquipmentType.undersuit, name: 'U'),
          FigureItemInput(id: 'b', type: EquipmentType.baselayer, name: 'B'),
          FigureItemInput(id: 's', type: EquipmentType.shorts, name: 'Tech'),
        ]);
        expect(model.tray, isEmpty);
        final shorts = model.placed.singleWhere((p) => p.item.id == 's');
        expect(shorts.zone, FigureZone.waist);
      },
    );

    test('a weight belt keeps the waist; the shorts move to the thigh', () {
      final model = composeFigure(const [
        FigureItemInput(id: 'w', type: EquipmentType.weights, name: 'Belt'),
        FigureItemInput(id: 's', type: EquipmentType.shorts, name: 'Shorts'),
      ]);
      final zones = {for (final p in model.placed) p.item.id: p.zone};
      expect(zones['w'], FigureZone.waist);
      expect(zones['s'], FigureZone.thighLeft);
      expect(model.tray, isEmpty);
    });

    test('with no weight belt, a second SMB keeps the thigh', () {
      final model = composeFigure(const [
        FigureItemInput(id: 's', type: EquipmentType.shorts, name: 'Tech'),
        FigureItemInput(id: 'a', type: EquipmentType.smb, name: 'SMB'),
        FigureItemInput(id: 'b', type: EquipmentType.smb, name: 'Backup SMB'),
      ]);
      final zones = {for (final p in model.placed) p.item.id: p.zone};
      expect(zones['s'], FigureZone.waist);
      expect(zones['a'], FigureZone.buttDRing);
      expect(zones['b'], FigureZone.thighLeft);
      expect(model.tray, isEmpty);
    });

    test('belt and two thigh pockets taken, the shorts move up', () {
      const thigh = {'pocket_mount': 'thigh'};
      final model = composeFigure(const [
        FigureItemInput(id: 'w', type: EquipmentType.weights, name: 'Belt'),
        FigureItemInput(
          id: 'p1',
          type: EquipmentType.gearPocket,
          name: 'Left pocket',
          attributes: thigh,
        ),
        FigureItemInput(
          id: 'p2',
          type: EquipmentType.gearPocket,
          name: 'Right pocket',
          attributes: thigh,
        ),
        FigureItemInput(id: 's', type: EquipmentType.shorts, name: 'Tech'),
      ]);
      final zones = {for (final p in model.placed) p.item.id: p.zone};
      expect(zones['p1'], FigureZone.thighLeft);
      expect(zones['p2'], FigureZone.thighRight);
      expect(zones['s'], FigureZone.underlayer);
      expect(model.tray, isEmpty);
    });

    test('every spot draws them alike, so no position is offered', () {
      expect(pickableFigureZones(EquipmentType.shorts, const {}), isEmpty);
    });

    test('the trim view draws them side-on from the same piece', () {
      expect(trimPieceIdsForGearPieces(['shorts_front', 'shorts_back']), [
        'shorts_side',
      ]);
      expect(trimArtwork, contains('shorts_side'));
    });
  });

  group('attributes', () {
    final shared = {
      ...EquipmentAttributeCatalog.universal,
      ...EquipmentAttributeCatalog.purchase,
      ...EquipmentAttributeCatalog.ownership,
      ...EquipmentAttributeCatalog.appearance,
    }.map((d) => d.key).toSet();

    test('shorts record size, thickness and kind', () {
      final keys = EquipmentAttributeCatalog.attributesFor(
        EquipmentType.shorts,
      ).map((d) => d.key).where((k) => !shared.contains(k)).toList();
      expect(keys, [
        EquipmentAttrKeys.size,
        EquipmentAttrKeys.thicknessMm,
        EquipmentAttrKeys.shortsType,
      ]);
    });

    test('the kind is a choice of neoprene, tech and board', () {
      final kind = EquipmentAttributeCatalog.defFor(
        EquipmentAttrKeys.shortsType,
      )!;
      expect(kind.key, 'shorts_type');
      expect(kind.kind, AttributeKind.choice);
      expect(kind.choiceKeys, ['neoprene', 'tech', 'board']);
    });

    test('every field and option has a label in every locale', () {
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = lookupAppLocalizations(locale);
        for (final def in EquipmentAttributeCatalog.attributesFor(
          EquipmentType.shorts,
        )) {
          expect(
            attributeLabel(l10n, def.key),
            isNot(def.key),
            reason: '${locale.languageCode}: attrLabel_${def.key}',
          );
          for (final option in def.choiceKeys) {
            expect(
              attributeChoiceLabel(l10n, def.key, option),
              isNot(option),
              reason: '${locale.languageCode}: attrChoice_${def.key}_$option',
            );
          }
        }
      }
    });
  });

  group('buoyancy', () {
    GearFeature shorts({double? mm, String? kind}) => GearFeature.fromEquipment(
      id: 's',
      type: EquipmentType.shorts,
      name: 'Shorts',
      traits: GearBuoyancyTraits(primaryThicknessMm: mm, shortsType: kind),
    );

    test('neoprene lifts 0.15 kg per millimetre', () {
      expect(shorts(mm: 1.5, kind: 'neoprene').priorKg, closeTo(0.225, 1e-9));
    });

    test('a thickness with no kind is read as neoprene', () {
      // Only neoprene is sold by the millimetre.
      expect(shorts(mm: 3).priorKg, closeTo(0.45, 1e-9));
    });

    test('tech and board shorts add no lift, whatever the thickness', () {
      expect(shorts(mm: 3, kind: 'tech').priorKg, 0.0);
      expect(shorts(mm: 3, kind: 'board').priorKg, 0.0);
      expect(shorts(kind: 'board').priorKg, 0.0);
    });

    test('an implausible thickness is clamped', () {
      expect(shorts(mm: 15).priorKg, 1.5);
    });

    test('with nothing filled in they fall back to their own default', () {
      expect(shorts().priorKg, 0.2);
      expect(shorts().dryMassKg, 0.3);
    });

    test('a thickness stated only in the name still counts', () {
      final named = GearFeature.fromEquipment(
        id: 's',
        type: EquipmentType.shorts,
        name: 'Neosport 1.5mm Xspan Shorts',
      );
      expect(named.priorKg, closeTo(0.225, 1e-9));
      // Unless the kind says they are not neoprene.
      final tech = GearFeature.fromEquipment(
        id: 's',
        type: EquipmentType.shorts,
        name: '2mm tech shorts',
        traits: const GearBuoyancyTraits(shortsType: 'tech'),
      );
      expect(tech.priorKg, 0.0);
    });

    test(
      'with no kind stored, a name that says board or tech adds no lift',
      () {
        GearFeature named(String name, {GearBuoyancyTraits? traits}) =>
            GearFeature.fromEquipment(
              id: 's',
              type: EquipmentType.shorts,
              name: name,
              traits: traits,
            );
        for (final name in [
          'Board shorts',
          'Boardshorts',
          'Tech shorts',
          'Cargo shorts',
          'Swim shorts',
          'Badeshorts',
          '2mm board shorts',
        ]) {
          expect(named(name).priorKg, 0.0, reason: name);
        }
        // A thickness stored without a kind does not outweigh the name.
        expect(
          named(
            'Board shorts',
            traits: const GearBuoyancyTraits(primaryThicknessMm: 2),
          ).priorKg,
          0.0,
        );
        // A stored kind wins over the name.
        expect(
          named(
            'Board shorts',
            traits: const GearBuoyancyTraits(
              primaryThicknessMm: 1.5,
              shortsType: 'neoprene',
            ),
          ).priorKg,
          closeTo(0.225, 1e-9),
        );
        // A name that names no kind keeps the neoprene default.
        expect(named('Neoprene shorts').priorKg, 0.2);
        expect(named('Shorts').priorKg, 0.2);
      },
    );

    test('the mapper reads the kind from the stored item', () {
      final feature = gearFeatureFromEquipment(
        EquipmentItem(
          id: 's',
          name: 'Tech shorts',
          type: EquipmentType.shorts,
          attributes: [
            EquipmentAttribute.curated(
              equipmentId: 's',
              key: EquipmentAttrKeys.thicknessMm,
              valueText: '3',
              valueNum: 3,
            ),
            EquipmentAttribute.curated(
              equipmentId: 's',
              key: EquipmentAttrKeys.shortsType,
              valueText: 'tech',
            ),
          ],
        ),
      )!;
      expect(feature.priorKg, 0.0);
    });
  });
}
