import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/icons/submersion_icons.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_piece_ids.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_groups.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_order.dart';
import 'package:submersion/features/equipment/domain/constants/observation_tag_catalog.dart';
import 'package:submersion/features/equipment/domain/models/equipment_attr_condition.dart';
import 'package:submersion/features/equipment/figure/domain/figure_composer.dart';
import 'package:submersion/features/equipment/figure/domain/figure_model.dart';
import 'package:submersion/features/equipment/figure/domain/figure_zone.dart';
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
      expect(shorts.zone, FigureZone.underlayer);
      expect(shorts.pieceIds, ['shorts_front', 'shorts_back']);
      expect(model.tray, isEmpty);
    });

    test('worn alone, they still sit on the underlayer anchor', () {
      final model = composeFigure(const [
        FigureItemInput(id: 's', type: EquipmentType.shorts, name: 'Boards'),
      ]);
      expect(model.placed.single.zone, FigureZone.underlayer);
    });

    test('with the under-layers full they find the waist', () {
      final model = composeFigure(const [
        FigureItemInput(id: 'd', type: EquipmentType.drysuit, name: 'Dry'),
        FigureItemInput(id: 'u', type: EquipmentType.undersuit, name: 'U'),
        FigureItemInput(id: 'b', type: EquipmentType.baselayer, name: 'B'),
        FigureItemInput(id: 's', type: EquipmentType.shorts, name: 'Tech'),
      ]);
      expect(model.tray, isEmpty);
      final shorts = model.placed.singleWhere((p) => p.item.id == 's');
      expect(shorts.zone, FigureZone.waist);
    });

    test('the trim view draws them side-on from the same piece', () {
      expect(trimPieceIdsForGearPieces(['shorts_front', 'shorts_back']), [
        'shorts_side',
      ]);
      expect(trimArtwork, contains('shorts_side'));
    });
  });
}
