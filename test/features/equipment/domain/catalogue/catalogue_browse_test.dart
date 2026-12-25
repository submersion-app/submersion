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

  group('closestInCatalogue (issue #5770)', () {
    final catalogue = _catalogue([
      _light('b', 'Bigblue', 'Hydro 900', attributes: {'lumens': 900}),
      _light('a', 'Kraken', 'Hydra 1500', attributes: {'lumens': 1500}),
      _light('c', 'Kraken', 'Hydras 1000', attributes: {'lumens': 1000}),
      _light('d', 'Mares', 'EOS 20RZ'),
    ]);
    List<String> closest(
      String words, {
      String? maker,
      String? sortKey,
      EquipmentType type = EquipmentType.light,
    }) => [
      for (final record in closestInCatalogue(
        catalogue,
        CatalogueBrowseQuery(
          type: type,
          maker: maker,
          words: words,
          sortKey: sortKey,
        ),
      ))
        record.id,
    ];

    test('lists the models a typo is near, by name', () {
      expect(closest('Hydrq'), ['b', 'a', 'c']);
    });

    test('puts the fewest edits first, then the sort in use', () {
      // One edit from Kraken against two, whatever the lumens say.
      expect(closest('kraxen hydra'), ['a', 'c']);
      expect(closest('Hydrq', sortKey: 'lumens'), ['a', 'c', 'b']);
      expect(closest('bigbleu hydra'), ['b']);
    });

    test('keeps the chosen type and maker', () {
      expect(closest('Hydrq', maker: 'Kraken'), ['a', 'c']);
      expect(closest('Hydrq', type: EquipmentType.wetsuit), isEmpty);
    });

    test('lists nothing for no words, or for another number', () {
      expect(closest(''), isEmpty);
      expect(closest('Hydrq 9'), isEmpty);
    });
  });
}
