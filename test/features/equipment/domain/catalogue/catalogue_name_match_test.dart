import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_match.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// A near miss (a model name with extra words) names its catalogue record,
/// so a link made from one stays live (issue #5196).
const _mtx = EquipmentCatalogueRecord(
  id: 'apeks-mtx-r',
  manufacturer: 'Apeks',
  manufacturerAliases: ['Apeks Diving'],
  model: 'MTX-R',
  type: EquipmentType.secondStage,
);

const _xtx = EquipmentCatalogueRecord(
  id: 'apeks-xtx50',
  manufacturer: 'Apeks',
  model: 'XTX50',
  type: EquipmentType.secondStage,
);

const _xtxNitrox = EquipmentCatalogueRecord(
  id: 'apeks-xtx50-nitrox',
  manufacturer: 'Apeks',
  model: 'XTX50 Nitrox',
  type: EquipmentType.secondStage,
);

final _catalogue = EquipmentCatalogue(
  EquipmentCatalogueFile(
    format: 1,
    generatedAt: DateTime.utc(2026, 11, 29),
    records: const [_mtx, _xtx, _xtxNitrox],
  ),
);

EquipmentItem _item({
  String? brand = 'Apeks',
  String? model = 'MTX-R 2nd stage',
  EquipmentType type = EquipmentType.secondStage,
  String? link = 'apeks-mtx-r',
}) => EquipmentItem(
  id: 'e1',
  name: 'Primary',
  type: type,
  brand: brand,
  model: model,
  catalogueId: link,
);

void main() {
  test('extra words match whole words only', () {
    expect(catalogueExtraWordsMatch('MTX-R', 'MTX-R 2nd stage'), isTrue);
    expect(catalogueExtraWordsMatch('MTX-R 2nd stage', 'MTX-R'), isTrue);
    expect(catalogueExtraWordsMatch('Perdix', 'Perdix 2'), isTrue);
    expect(catalogueExtraWordsMatch('Mk 2', 'Mk 25'), isFalse);
    expect(catalogueExtraWordsMatch('MTX-R', 'XTX50'), isFalse);
    expect(catalogueExtraWordsMatch('', 'X'), isFalse);
  });

  test('words are case-folded runs of letters and digits', () {
    expect(catalogueNameWords('MTX-R 2nd Stage'), ['mtx', 'r', '2nd', 'stage']);
    expect(catalogueNameWords('Puck Pro +'), ['puck', 'pro', 'plus']);
  });

  test('a record is named exactly or by extra words, same maker and type', () {
    expect(catalogueNamesRecord(_item(), _mtx, _catalogue), isTrue);
    expect(
      catalogueNamesRecord(_item(model: 'MTX-R'), _mtx, _catalogue),
      isTrue,
    );
    expect(
      catalogueNamesRecord(_item(brand: 'Apeks Diving'), _mtx, _catalogue),
      isTrue,
    );
    expect(
      catalogueNamesRecord(_item(brand: 'Mares'), _mtx, _catalogue),
      isFalse,
    );
    expect(
      catalogueNamesRecord(
        _item(type: EquipmentType.firstStage),
        _mtx,
        _catalogue,
      ),
      isFalse,
    );
    expect(
      catalogueNamesRecord(_item(model: 'XTX50'), _mtx, _catalogue),
      isFalse,
    );
  });

  test('a near-miss link stays at Save', () {
    expect(catalogueIdAfterRename(_item(), _catalogue), 'apeks-mtx-r');
  });

  test('a rename to another model drops it', () {
    expect(catalogueIdAfterRename(_item(model: 'XTX50'), _catalogue), isNull);
  });

  // A sibling the catalogue holds exactly (review of #5196): the names now
  // name that model, so the link to the longer one is not kept.
  test('a rename to a sibling model the catalogue has exactly drops it', () {
    final renamed = _item(model: 'XTX50', link: 'apeks-xtx50-nitrox');
    expect(catalogueNamesRecord(renamed, _xtxNitrox, _catalogue), isFalse);
    expect(catalogueIdAfterRename(renamed, _catalogue), isNull);
  });

  test('extra words that name no other record keep the link', () {
    final item = _item(
      model: 'XTX50 Nitrox 2nd stage',
      link: 'apeks-xtx50-nitrox',
    );
    expect(catalogueIdAfterRename(item, _catalogue), 'apeks-xtx50-nitrox');
  });

  group('typos (issue #5770)', () {
    const nova = EquipmentCatalogueRecord(
      id: 'scubapro-nova',
      manufacturer: 'Scubapro',
      model: 'Seawing Nova',
      type: EquipmentType.fins,
    );
    const novaTwo = EquipmentCatalogueRecord(
      id: 'scubapro-nova-2',
      manufacturer: 'Scubapro',
      model: 'Seawing Nova 2',
      type: EquipmentType.fins,
    );
    const maresNova = EquipmentCatalogueRecord(
      id: 'mares-nova',
      manufacturer: 'Mares',
      model: 'Seawing Nova',
      type: EquipmentType.fins,
    );
    final fins = EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 12, 23),
        records: const [nova, novaTwo, maresNova],
      ),
    );
    bool names(String brand, String model) => catalogueNamesRecord(
      _item(
        brand: brand,
        model: model,
        type: EquipmentType.fins,
        link: nova.id,
      ),
      nova,
      fins,
    );

    test('a misspelled brand, model or both still name the record', () {
      expect(names('Scubpro', 'Seawing Nova'), isTrue);
      expect(names('Scubapro', 'Seawng Nova'), isTrue);
      expect(names('Scubpro', 'Seawng Nova'), isTrue);
      expect(names('Scubpro', 'Seawing Nova blue'), isTrue);
    });

    test('another model or maker does not, however the brand is spelled', () {
      expect(names('Scubpro', 'Seawing Nova 2'), isFalse);
      expect(names('Mares', 'Seawng Nova'), isFalse);
      expect(names('Scubpro', 'Jetfin'), isFalse);
      expect(
        catalogueNamesRecord(_item(model: 'XTX40'), _xtx, _catalogue),
        isFalse,
      );
    });

    test('a typo nearer another model does not name the record', () {
      EquipmentCatalogueRecord challenger(String id, String model) =>
          EquipmentCatalogueRecord(
            id: id,
            manufacturer: 'Scubapro',
            model: model,
            type: EquipmentType.fins,
          );
      final plain = challenger('plain', 'Challenger');
      final other = challenger('other', 'Challengeros');
      final both = EquipmentCatalogue(
        EquipmentCatalogueFile(
          format: 1,
          generatedAt: DateTime.utc(2026, 12, 23),
          records: [plain, other],
        ),
      );
      final item = _item(
        brand: 'Scubapro',
        model: 'Challengerox',
        type: EquipmentType.fins,
        link: 'plain',
      );
      expect(catalogueNamesRecord(item, plain, both), isFalse);
      expect(catalogueNamesRecord(item, other, both), isTrue);
      // Nearer, but the diver said it is not theirs.
      expect(
        catalogueNamesRecord(
          item.copyWith(
            catalogueAnswers: const EquipmentCatalogueAnswers(
              notSame: {'other'},
            ),
          ),
          plain,
          both,
        ),
        isTrue,
      );
    });

    group('beside a model with a longer name', () {
      EquipmentCatalogueRecord suit(String id, String model) =>
          EquipmentCatalogueRecord(
            id: id,
            manufacturer: 'Santi',
            model: model,
            type: EquipmentType.drysuit,
          );
      final plain = suit('plain', 'BZ420X');
      final heated = suit('heated', 'BZ420X Heated');
      final sleeve = suit('sleeve', 'Ultra Skin Short Sleeve');
      final shorts = suit('shorts', 'Ultra Skin Shorts');
      final suits = EquipmentCatalogue(
        EquipmentCatalogueFile(
          format: 1,
          generatedAt: DateTime.utc(2026, 12, 24),
          records: [plain, heated, sleeve, shorts],
        ),
      );
      String? linkAfter(
        String model,
        EquipmentCatalogueRecord linked, {
        Set<String> notSame = const {},
      }) => catalogueIdAfterRename(
        _item(
          brand: 'Santi',
          model: model,
          type: EquipmentType.drysuit,
          link: linked.id,
        ).copyWith(
          catalogueAnswers: EquipmentCatalogueAnswers(notSame: notSame),
        ),
        suits,
      );

      test('a typo of the longer one ends a link to the shorter', () {
        expect(linkAfter('BZ420X Heatd', plain), isNull);
        expect(linkAfter('BZ420X Heatd', heated), heated.id);
      });

      test('extra words, or a rejected longer one, keep it', () {
        expect(linkAfter('BZ420X black', plain), plain.id);
        expect(
          linkAfter('BZ420X Heatd', plain, notSame: {heated.id}),
          plain.id,
        );
      });

      test('words that are all right are no typo of another model', () {
        expect(linkAfter('Ultra Skin Short', sleeve), sleeve.id);
      });
    });
  });
}
