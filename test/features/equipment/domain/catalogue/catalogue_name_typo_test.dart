import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_typo.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';

/// The word-by-word typo rule (issue #5770): a typo in a word is forgiven,
/// a different number, short code or Roman numeral is a different model.
EquipmentCatalogueRecord _r(
  String maker,
  String model, {
  EquipmentType type = EquipmentType.computer,
  List<String> makerAliases = const [],
}) => EquipmentCatalogueRecord(
  id: '$maker $model',
  manufacturer: maker,
  manufacturerAliases: makerAliases,
  model: model,
  type: type,
);

final _catalogue = EquipmentCatalogue(
  EquipmentCatalogueFile(
    format: 1,
    generatedAt: DateTime.utc(2026, 12, 23),
    records: [
      _r('Shearwater', 'Perdix 2', makerAliases: ['Shearwater Research']),
      _r('Crest', 'CR-4'),
      _r('Aqua Lung', 'Storm', type: EquipmentType.fins),
      _r('Scubapro', 'Seawing Nova', type: EquipmentType.fins),
      _r('Cresta', 'Wave', type: EquipmentType.fins),
      _r('Marens', 'A', type: EquipmentType.mask),
      _r('Maress', 'B', type: EquipmentType.mask),
    ],
  ),
);

void main() {
  group('catalogueModelTypoEdits', () {
    int? edits(String typed, String model) =>
        catalogueModelTypoEdits(typed, [model]);

    test('forgives a typo in a word', () {
      expect(edits('Perdx 2', 'Perdix 2'), 1);
      expect(edits('Perdx2', 'Perdix 2'), 1);
      expect(edits('Peridx AI', 'Perdix AI'), 1);
      expect(edits('perdix-2', 'Perdix 2'), 0);
    });

    test('allows two edits only in a word of eight letters or more', () {
      expect(edits('Suprchanel', 'Superchannel'), 2);
      expect(edits('Prdx', 'Perdix'), isNull);
    });

    test('keeps sibling models apart', () {
      expect(edits('AL1200NP', 'AL1200WP'), isNull);
      expect(edits('i550', 'i550C'), isNull);
      expect(edits('XTX40', 'XTX50'), isNull);
      expect(edits('Mk 2', 'Mk 25'), isNull);
      expect(edits('Geo 4.0', 'Veo 4.0'), isNull);
      expect(
        edits(
          'Housing for Canon EOS R6 Mark II',
          'Housing for Canon EOS R6 Mark III',
        ),
        isNull,
      );
    });

    test('needs as many words', () {
      expect(edits('Perdx', 'Perdix 2'), isNull);
    });

    test('takes the nearest of several names, and nothing from no words', () {
      expect(catalogueModelTypoEdits('Perdx', ['Petrel', 'Perdix']), 1);
      expect(edits('', 'Perdix'), isNull);
      expect(edits('...', '...'), isNull);
    });
  });

  group('catalogueClosestMaker', () {
    String? closest(EquipmentType type, String? brand) =>
        catalogueClosestMaker(_catalogue, type, brand);

    test('finds the maker through a typo in its name or an alias', () {
      expect(closest(EquipmentType.computer, 'Shearwatr'), 'Shearwater');
      expect(
        closest(EquipmentType.computer, 'Shearwater Reserch'),
        'Shearwater',
      );
      expect(closest(EquipmentType.fins, 'Aqualng'), 'Aqua Lung');
      expect(closest(EquipmentType.fins, 'Scubpro'), 'Scubapro');
    });

    test('leaves a brand that names a maker of any type alone', () {
      expect(closest(EquipmentType.computer, 'shearwater'), isNull);
      // One edit from Cresta, but itself a maker, of computers.
      expect(closest(EquipmentType.fins, 'Crest'), isNull);
    });

    test('guesses between no two makers', () {
      expect(closest(EquipmentType.mask, 'Mares'), isNull);
    });

    test('is null for a blank or unknown brand', () {
      expect(closest(EquipmentType.fins, null), isNull);
      expect(closest(EquipmentType.fins, ' '), isNull);
      expect(closest(EquipmentType.fins, 'Hollis'), isNull);
    });
  });

  group('catalogueTypedEdits', () {
    test('matches each word on its own, the last one while typed', () {
      expect(catalogueTypedEdits('Shearwatr', ['Shearwater']), 1);
      expect(catalogueTypedEdits('Shearwt', ['Shearwater']), 1);
      expect(catalogueTypedEdits('Perdx A', ['Perdix AI']), 1);
      expect(catalogueTypedEdits('Aqualng', ['Aqua Lung']), 1);
      expect(
        catalogueTypedEdits('sherwater perdx 2', ['Shearwater', 'Perdix 2']),
        2,
      );
    });

    test('keeps numbers and short codes exact', () {
      expect(catalogueTypedEdits('Perdx 2', ['Perdix 2']), 1);
      expect(catalogueTypedEdits('Perdx 2', ['Perdix']), isNull);
      expect(catalogueTypedEdits('Scubpro mk2', ['Scubapro', 'MK25']), isNull);
      expect(catalogueTypedEdits('Mrak II', ['Mark III']), isNull);
    });

    test('is null for no words and for text no name is near', () {
      expect(catalogueTypedEdits('...', ['Perdix']), isNull);
      expect(catalogueTypedEdits('', ['Perdix']), isNull);
      expect(catalogueTypedEdits('a' * 400, ['Perdix']), isNull);
      expect(catalogueTypedEdits('perdx', const []), isNull);
    });
  });
}
