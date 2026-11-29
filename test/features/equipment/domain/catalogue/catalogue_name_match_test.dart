import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_match.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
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

final _catalogue = EquipmentCatalogue(
  EquipmentCatalogueFile(
    format: 1,
    generatedAt: DateTime.utc(2026, 11, 29),
    records: const [_mtx, _xtx],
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
    expect(catalogueNamesRecord(_item(), _mtx), isTrue);
    expect(catalogueNamesRecord(_item(model: 'MTX-R'), _mtx), isTrue);
    expect(catalogueNamesRecord(_item(brand: 'Apeks Diving'), _mtx), isTrue);
    expect(catalogueNamesRecord(_item(brand: 'Mares'), _mtx), isFalse);
    expect(
      catalogueNamesRecord(_item(type: EquipmentType.firstStage), _mtx),
      isFalse,
    );
    expect(catalogueNamesRecord(_item(model: 'XTX50'), _mtx), isFalse);
  });

  test('a near-miss link stays at Save', () {
    expect(catalogueIdAfterRename(_item(), _catalogue), 'apeks-mtx-r');
  });

  test('a rename to another model drops it', () {
    expect(catalogueIdAfterRename(_item(model: 'XTX50'), _catalogue), isNull);
  });
}
