import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_browse.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';

EquipmentCatalogueRecord _light(
  String id,
  String maker,
  String model, {
  Map<String, Object> attributes = const {},
  List<String> aliases = const [],
  List<String> makerAliases = const [],
}) => EquipmentCatalogueRecord(
  id: id,
  manufacturer: maker,
  manufacturerAliases: makerAliases,
  model: model,
  aliases: aliases,
  type: EquipmentType.light,
  attributes: attributes,
);

EquipmentCatalogue _catalogue(List<EquipmentCatalogueRecord> records) =>
    EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 11, 30),
        records: records,
      ),
    );

EquipmentAttributeDef _def(String key) =>
    EquipmentAttributeCatalog.defFor(key)!;

void main() {
  final kraken = _light(
    'kraken-hydra-1500',
    'Kraken Sports',
    'Hydra 1500',
    makerAliases: ['Kraken'],
    attributes: {'lumens': 1500, 'burn_time_h': 2},
  );
  final bigblue = _light(
    'bigblue-al1200np',
    'Bigblue',
    'AL1200NP',
    aliases: ['AL 1200 NP'],
    attributes: {'lumens': 1200, 'burn_time_h': 2.5, 'depth_rating_m': 100},
  );
  final aqua = _light('aqua-zeta', 'Aqua Lung', 'Zeta');
  final mares = _light(
    'mares-eos-20rz',
    'Mares',
    'EOS 20RZ',
    attributes: {'lumens': 2300},
  );
  const suit = EquipmentCatalogueRecord(
    id: 'bare-velocity-7',
    manufacturer: 'BARE',
    model: 'Velocity 7mm',
    type: EquipmentType.wetsuit,
    attributes: {'thickness_mm': '7/5'},
  );
  final catalogue = _catalogue([kraken, bigblue, aqua, mares, suit]);

  group('EquipmentCatalogue type access', () {
    test('typeCounts lists only types with records', () {
      expect(catalogue.typeCounts, {
        EquipmentType.light: 4,
        EquipmentType.wetsuit: 1,
      });
    });

    test('recordsOfType keeps catalogue order', () {
      expect(catalogue.recordsOfType(EquipmentType.light), [
        kraken,
        bigblue,
        aqua,
        mares,
      ]);
      expect(catalogue.recordsOfType(EquipmentType.bcd), isEmpty);
    });
  });

  group('catalogueMeasure', () {
    test('reads a number', () {
      expect(catalogueMeasure(_def('lumens'), 1200), 1200);
    });

    test('reads the leading figure of a thickness', () {
      expect(catalogueMeasure(_def('thickness_mm'), '7/5'), 7);
      expect(catalogueMeasure(_def('thickness_mm'), '6,5'), 6.5);
      expect(catalogueMeasure(_def('thickness_mm'), 'semi'), isNull);
    });

    test('reads the leading figure of a focal length', () {
      expect(catalogueMeasure(_def('focal_length_mm'), '8-15'), 8);
    });

    test('gives nothing for a choice or a missing value', () {
      expect(catalogueMeasure(_def('beam_type'), 'spot'), isNull);
      expect(catalogueMeasure(_def('lumens'), null), isNull);
    });
  });

  group('catalogueSortDefs', () {
    test('lists the measurable keys some record of the type has', () {
      final keys = catalogueSortDefs(
        catalogue,
        EquipmentType.light,
      ).map((d) => d.key).toList();
      expect(keys, containsAll(['lumens', 'burn_time_h', 'depth_rating_m']));
      expect(keys, isNot(contains('beam_type')));
      expect(keys, isNot(contains('dry_weight_kg')));
    });

    test('includes a thickness read by its leading figure', () {
      final keys = catalogueSortDefs(
        catalogue,
        EquipmentType.wetsuit,
      ).map((d) => d.key);
      expect(keys, ['thickness_mm']);
    });
  });

  group('browseCatalogue', () {
    const all = CatalogueBrowseQuery(type: EquipmentType.light);

    test('sorts by maker then model by default', () {
      expect(browseCatalogue(catalogue, all), [aqua, bigblue, kraken, mares]);
    });

    test('filters by maker, by name or alias', () {
      expect(browseCatalogue(catalogue, all.copyWith(maker: 'Kraken')), [
        kraken,
      ]);
    });

    test('matches words against model aliases without spaces or case', () {
      expect(browseCatalogue(catalogue, all.copyWith(words: 'al 1200')), [
        bigblue,
      ]);
      expect(browseCatalogue(catalogue, all.copyWith(words: 'zzz')), isEmpty);
    });

    test('matches a maker and a model typed together (code review)', () {
      expect(
        browseCatalogue(catalogue, all.copyWith(words: 'Bigblue AL1200')),
        [bigblue],
      );
      expect(browseCatalogue(catalogue, all.copyWith(words: 'kraken hydra')), [
        kraken,
      ]);
      expect(
        browseCatalogue(catalogue, all.copyWith(words: 'bigblue hydra')),
        isEmpty,
      );
    });

    test('matches words against the maker', () {
      expect(browseCatalogue(catalogue, all.copyWith(words: 'mares')), [mares]);
    });

    test('sorts by a spec high to low, records without it last', () {
      expect(browseCatalogue(catalogue, all.copyWith(sortKey: 'lumens')), [
        mares,
        kraken,
        bigblue,
        aqua,
      ]);
    });

    test('ascending flips only the measured records', () {
      expect(
        browseCatalogue(
          catalogue,
          all.copyWith(sortKey: 'lumens', ascending: true),
        ),
        [bigblue, kraken, mares, aqua],
      );
    });
  });

  group('catalogueRowSpecKeys', () {
    test('takes up to three keys in the type order', () {
      expect(catalogueRowSpecKeys(bigblue).length, 3);
      expect(catalogueRowSpecKeys(aqua), isEmpty);
    });

    test('puts the sorted key first when the record has it', () {
      expect(
        catalogueRowSpecKeys(bigblue, sortKey: 'depth_rating_m').first,
        'depth_rating_m',
      );
      expect(
        catalogueRowSpecKeys(kraken, sortKey: 'depth_rating_m'),
        isNot(contains('depth_rating_m')),
      );
    });
  });
}
