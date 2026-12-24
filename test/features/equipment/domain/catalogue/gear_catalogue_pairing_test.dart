import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_pairing.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

import '../../../../helpers/first_stage_fixtures.dart';

/// Pairing the diver's existing gear with catalogue records (issue #5196):
/// exact matches are Same model, near misses Check these, and nothing is
/// offered that the catalogue cannot be sure of.
EquipmentCatalogueRecord _record(
  String id,
  String maker,
  String model, {
  EquipmentType type = EquipmentType.secondStage,
  Map<String, Object> attributes = const {'cold_water_rated': true},
  List<String> aliases = const [],
}) => EquipmentCatalogueRecord(
  id: id,
  manufacturer: maker,
  model: model,
  aliases: aliases,
  type: type,
  attributes: attributes,
);

EquipmentCatalogue _catalogue(List<EquipmentCatalogueRecord> records) =>
    EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 11, 29),
        records: records,
      ),
    );

EquipmentItem _item(
  String id, {
  String? brand = 'Apeks',
  String? model = 'MTX-R',
  String name = 'Primary',
  EquipmentType type = EquipmentType.secondStage,
  String? link,
  EquipmentCatalogueAnswers answers = EquipmentCatalogueAnswers.empty,
  List<EquipmentAttribute> attributes = const [],
}) => EquipmentItem(
  id: id,
  name: name,
  type: type,
  brand: brand,
  model: model,
  catalogueId: link,
  catalogueAnswers: answers,
  attributes: attributes,
);

final _mtx = _record('apeks-mtx-r', 'Apeks', 'MTX-R');
final _xtx = _record('apeks-xtx50', 'Apeks', 'XTX50');

void main() {
  test('an exact match is Same model', () {
    final pairs = findGearCataloguePairs([_item('e1')], _catalogue([_mtx]));
    expect(pairs.single.kind, GearPairKind.sameModel);
    expect(pairs.single.record.id, 'apeks-mtx-r');
  });

  test('extra words is Check these', () {
    final pairs = findGearCataloguePairs([
      _item('e1', model: 'MTX-R 2nd stage'),
    ], _catalogue([_mtx, _xtx]));
    expect(pairs.single.kind, GearPairKind.checkThese);
    expect(pairs.single.record.id, 'apeks-mtx-r');
  });

  test('no brand, model equals one record of the type, is Check these', () {
    final pairs = findGearCataloguePairs([
      _item('e1', brand: null, model: 'XTX50'),
    ], _catalogue([_mtx, _xtx]));
    expect(pairs.single.kind, GearPairKind.checkThese);
    expect(pairs.single.record.id, 'apeks-xtx50');
  });

  test('no brand and no model: the name is matched', () {
    final pairs = findGearCataloguePairs([
      _item('e1', brand: null, model: null, name: 'XTX50'),
    ], _catalogue([_mtx, _xtx]));
    expect(pairs.single.record.id, 'apeks-xtx50');
  });

  test("no brand and two makers' records match: nothing", () {
    final pairs = findGearCataloguePairs(
      [_item('e1', brand: null, model: 'Delta')],
      _catalogue([
        _record('a-delta', 'Apeks', 'Delta'),
        _record('o-delta', 'Oceanic', 'Delta'),
      ]),
    );
    expect(pairs, isEmpty);
  });

  test('two rule 1 candidates tie: nothing', () {
    final pairs = findGearCataloguePairs(
      [_item('e1', model: 'MTX-R XTX')],
      _catalogue([
        _record('a', 'Apeks', 'MTX-R'),
        _record('b', 'Apeks', 'R XTX'),
      ]),
    );
    expect(pairs, isEmpty);
  });

  test('the one sharing more words wins', () {
    final pairs = findGearCataloguePairs(
      [_item('e1', model: 'MTX-R Octo 2nd stage')],
      _catalogue([
        _record('a', 'Apeks', 'MTX-R'),
        _record('b', 'Apeks', 'MTX-R Octo'),
      ]),
    );
    expect(pairs.single.record.id, 'b');
  });

  test('a notSame record is excluded before the tie-break', () {
    final pairs = findGearCataloguePairs(
      [
        _item(
          'e1',
          model: 'MTX-R XTX',
          answers: const EquipmentCatalogueAnswers(notSame: {'b'}),
        ),
      ],
      _catalogue([
        _record('a', 'Apeks', 'MTX-R'),
        _record('b', 'Apeks', 'R XTX'),
      ]),
    );
    expect(pairs.single.record.id, 'a');
  });

  test('a notSame exact record is never offered', () {
    final pairs = findGearCataloguePairs([
      _item(
        'e1',
        answers: const EquipmentCatalogueAnswers(notSame: {'apeks-mtx-r'}),
      ),
    ], _catalogue([_mtx]));
    expect(pairs, isEmpty);
  });

  test('a linked item appears only with new empty-field values', () {
    final filled = _item(
      'e1',
      link: 'apeks-mtx-r',
      attributes: [
        EquipmentAttribute.curated(
          equipmentId: 'e1',
          key: 'cold_water_rated',
          valueNum: 1,
        ),
      ],
    );
    expect(findGearCataloguePairs([filled], _catalogue([_mtx])), isEmpty);
    final pairs = findGearCataloguePairs([
      _item('e1', link: 'apeks-mtx-r'),
    ], _catalogue([_mtx]));
    expect(pairs.single.kind, GearPairKind.sameModel);
  });

  test('a linked item whose names no longer name its record is left off', () {
    final pairs = findGearCataloguePairs([
      _item('e1', model: 'XTX50', link: 'apeks-mtx-r'),
    ], _catalogue([_mtx, _xtx]));
    expect(pairs, isEmpty);
  });

  test('a linked item renamed to a sibling model is left off', () {
    final pairs = findGearCataloguePairs(
      [_item('e1', model: 'XTX50', link: 'apeks-xtx50-nitrox')],
      _catalogue([
        _xtx,
        _record('apeks-xtx50-nitrox', 'Apeks', 'XTX50 Nitrox'),
      ]),
    );
    expect(pairs, isEmpty);
  });

  test('a linked near-miss item still takes part', () {
    final pairs = findGearCataloguePairs([
      _item('e1', model: 'MTX-R 2nd stage', link: 'apeks-mtx-r'),
    ], _catalogue([_mtx]));
    expect(pairs.single.kind, GearPairKind.sameModel);
  });

  test('two identical items both pair with one record', () {
    final pairs = findGearCataloguePairs([
      _item('e1'),
      _item('e2', name: 'Spare'),
    ], _catalogue([_mtx]));
    expect(pairs.map((p) => p.item.id), unorderedEquals(['e1', 'e2']));
    expect(pairs.map((p) => p.record.id).toSet(), {'apeks-mtx-r'});
  });

  test('another type never pairs', () {
    final pairs = findGearCataloguePairs([
      _item('e1', type: EquipmentType.firstStage),
    ], _catalogue([_mtx]));
    expect(pairs, isEmpty);
  });

  test('a typo in a short code never pairs', () {
    final pairs = findGearCataloguePairs([
      _item('e1', model: 'MXT-R'),
    ], _catalogue([_mtx]));
    expect(pairs, isEmpty);
  });

  test('an estimated weight counts as empty', () {
    final record = _record(
      'apeks-mtx-r',
      'Apeks',
      'MTX-R',
      attributes: const {'dry_weight_kg': 0.2},
    );
    final pairs = findGearCataloguePairs([
      _item(
        'e1',
        link: 'apeks-mtx-r',
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: 'e1',
            key: 'dry_weight_kg',
            valueNum: 0.25,
          ),
        ],
        answers: const EquipmentCatalogueAnswers(
          estimates: {'dry_weight_kg': (from: 'other', value: 0.25)},
        ),
      ),
    ], _catalogue([record]));
    expect(pairs.single.offer.tickedByDefault, 1);
  });

  test('a grown offer is a new key', () {
    final before = findGearCataloguePairs([
      _item('e1'),
    ], _catalogue([_mtx])).single.key;
    final grown = _record(
      'apeks-mtx-r',
      'Apeks',
      'MTX-R',
      attributes: const {'cold_water_rated': true, 'dry_weight_kg': 0.2},
    );
    final after = findGearCataloguePairs([
      _item('e1'),
    ], _catalogue([grown])).single.key;
    expect(after, isNot(before));
  });

  test('pairs are sorted by item name', () {
    final pairs = findGearCataloguePairs([
      _item('e1', name: 'Zeta'),
      _item('e2', name: 'alpha'),
    ], _catalogue([_mtx]));
    expect(pairs.map((p) => p.item.name), ['alpha', 'Zeta']);
  });

  group('updates (issue #5218)', () {
    final weighed = _record(
      'apeks-mtx-r',
      'Apeks',
      'MTX-R',
      attributes: const {'dry_weight_kg': 0.25},
    );
    EquipmentItem linked(double weight, {double seen = 0.2}) => _item(
      'e1',
      link: weighed.id,
      attributes: [
        EquipmentAttribute.curated(
          equipmentId: 'e1',
          key: 'dry_weight_kg',
          valueNum: weight,
        ),
      ],
      answers: EquipmentCatalogueAnswers.empty.withSeen(
        weighed.id,
        DateTime.utc(2026, 5, 1),
        {'brand': 'Apeks', 'model': 'MTX-R', 'dry_weight_kg': seen},
      ),
    );

    test('a linked item with an update is listed as updated', () {
      // Typed by the diver: the update starts unticked, and still lists.
      final pair = findGearCataloguePairs([
        linked(0.22),
      ], _catalogue([weighed])).single;
      expect(pair.kind, GearPairKind.updated);
      expect(pair.offer.hasUpdates, isTrue);
    });

    test('a linked item with nothing changed is not listed', () {
      expect(
        findGearCataloguePairs([
          linked(0.25, seen: 0.25),
        ], _catalogue([weighed])),
        isEmpty,
      );
    });

    test('an update makes a new key', () {
      final before = findGearCataloguePairs([
        linked(0.22),
      ], _catalogue([weighed])).single;
      final moved = _record(
        'apeks-mtx-r',
        'Apeks',
        'MTX-R',
        attributes: const {'dry_weight_kg': 0.3},
      );
      final after = findGearCataloguePairs([
        linked(0.22),
      ], _catalogue([moved])).single;
      expect(after.key, isNot(before.key));
      expect(after.key, contains('dry_weight_kg=0.3'));
    });
  });

  group('typos (issue #5770)', () {
    EquipmentCatalogueRecord computer(String id, String model) =>
        EquipmentCatalogueRecord(
          id: id,
          manufacturer: 'Shearwater',
          manufacturerAliases: const ['Shearwater Research'],
          model: model,
          type: EquipmentType.computer,
        );
    final catalogue = _catalogue([
      computer('perdix', 'Perdix'),
      computer('perdix-2', 'Perdix 2'),
      computer('petrel', 'Petrel'),
    ]);
    GearCataloguePair? pairOf(
      String? brand,
      String? model, {
      EquipmentCatalogue? of,
      EquipmentCatalogueAnswers answers = EquipmentCatalogueAnswers.empty,
    }) => findGearCataloguePairs([
      _item(
        'e1',
        brand: brand,
        model: model,
        type: EquipmentType.computer,
        answers: answers,
      ),
    ], of ?? catalogue).singleOrNull;
    Set<String> ticked(GearCataloguePair? pair) => {
      for (final row in pair!.offer.rows)
        if (row.startTicked) row.fieldName,
    };

    test('a misspelled brand is Check these, its spelling ticked', () {
      final pair = pairOf('Shearwatr', 'Perdix 2');
      expect(pair?.kind, GearPairKind.checkThese);
      expect(pair?.record.id, 'perdix-2');
      expect(ticked(pair), {'brand'});
    });

    test('a misspelled brand still allows extra words in the model', () {
      final pair = pairOf('Shearwatr', 'Petrel black');
      expect(pair?.kind, GearPairKind.checkThese);
      expect(pair?.record.id, 'petrel');
      expect(ticked(pair), {'brand'});
    });

    test('a misspelled model is Check these, its spelling ticked', () {
      final pair = pairOf('Shearwater', 'Perdx 2');
      expect(pair?.kind, GearPairKind.checkThese);
      expect(pair?.record.id, 'perdix-2');
      expect(ticked(pair), {'model'});
    });

    test('both misspelled are both corrected', () {
      final pair = pairOf('Shearwatr', 'Perdx');
      expect(pair?.record.id, 'perdix');
      expect(ticked(pair), {'brand', 'model'});
    });

    test('an alias of the maker is not a misspelling', () {
      expect(ticked(pairOf('Shearwater Research', 'Perdx 2')), {'model'});
    });

    test('a tie, a rejected record or no brand offers nothing', () {
      final twins = _catalogue([
        computer('a', 'Tericas'),
        computer('b', 'Tericos'),
      ]);
      expect(pairOf('Shearwater', 'Tericus', of: twins), isNull);
      expect(
        pairOf(
          'Shearwater',
          'Perdx 2',
          answers: const EquipmentCatalogueAnswers(notSame: {'perdix-2'}),
        ),
        isNull,
      );
      expect(pairOf(null, 'Perdx 2'), isNull);
    });

    test('a model short code the catalogue lacks pairs with no sibling', () {
      expect(
        pairOf('Shearwater', 'XTX40', of: _catalogue([computer('x', 'XTX50')])),
        isNull,
      );
    });

    test('a model that is exactly a rejected record is no typo', () {
      final siblings = _catalogue([
        computer('a', 'Tericas'),
        computer('b', 'Tericos'),
      ]);
      expect(
        pairOf(
          'Shearwater',
          'Tericas',
          of: siblings,
          answers: const EquipmentCatalogueAnswers(notSame: {'a'}),
        ),
        isNull,
      );
    });

    group('beside a model with a shorter name', () {
      final suits = _catalogue([
        computer('bz', 'BZ420X'),
        computer('heated', 'BZ420X Heated'),
      ]);

      test('a typo of the longer one is offered that one', () {
        for (final brand in ['Shearwater', 'Shearwatr']) {
          final pair = pairOf(brand, 'BZ420X Heatd', of: suits);
          expect(pair?.record.id, 'heated');
          expect(pair?.kind, GearPairKind.checkThese);
          expect(ticked(pair), contains('model'));
        }
      });

      test('a word that is a typo of nothing is an extra word', () {
        final pair = pairOf('Shearwater', 'BZ420X black', of: suits);
        expect(pair?.record.id, 'bz');
        expect(ticked(pair), isEmpty);
      });

      test('the shorter one is offered once the longer is rejected', () {
        final pair = pairOf(
          'Shearwater',
          'BZ420X Heatd',
          of: suits,
          answers: const EquipmentCatalogueAnswers(notSame: {'heated'}),
        );
        expect(pair?.record.id, 'bz');
      });
    });

    test('a typo of two models alike is not offered as a third', () {
      final suits = _catalogue([
        computer('bz', 'BZ420X'),
        computer('heated', 'BZ420X Heated'),
        computer('heats', 'BZ420X Heats'),
      ]);
      expect(pairOf('Shearwater', 'BZ420X Heatd', of: suits), isNull);
      expect(
        pairOf(
          'Shearwater',
          'BZ420X Heatd',
          of: suits,
          answers: const EquipmentCatalogueAnswers(notSame: {'heats'}),
        )?.record.id,
        'heated',
      );
    });

    test('words that are all right are no typo of another model', () {
      final skins = _catalogue([
        computer('sleeve', 'Ultra Skin Short Sleeve'),
        computer('shorts', 'Ultra Skin Shorts'),
      ]);
      final pair = pairOf('Shearwater', 'Ultra Skin Short', of: skins);
      expect(pair?.record.id, 'sleeve');
    });

    test('a tie on extra words is not settled by a typo', () {
      final seawings = _catalogue([
        computer('nova', 'Seawing Nova'),
        computer('gorilla', 'Seawing Gorilla'),
        computer('plural', 'Seawings'),
      ]);
      expect(pairOf('Shearwater', 'Seawing', of: seawings), isNull);
    });
  });

  group('a regulator set (issue #5807)', () {
    final record = _record(
      'apeks-xtx50-set',
      'Apeks',
      'XTX50',
      type: EquipmentType.regulator,
      attributes: const {'lp_ports': 4},
    );
    final set = _item(
      'set',
      model: 'XTX50',
      type: EquipmentType.regulator,
      link: record.id,
    );
    List<GearCataloguePair> pairs(List<EquipmentItem> stages) =>
        findGearCataloguePairs(
          [set],
          _catalogue([record]),
          firstStages: {'set': stages},
        );

    test('is listed for what its first stage has empty', () {
      final stage = gearWith('dst', EquipmentType.firstStage);

      expect(pairs([stage]).single.firstStage, stage);
      expect(pairs([stage]).single.offer.rows.single.fieldName, 'lp_ports');
    });

    test('is not listed once its first stage has every value', () {
      expect(
        pairs([
          gearWith('dst', EquipmentType.firstStage, attrs: {'lp_ports': 4}),
        ]),
        isEmpty,
      );
    });

    test('is not listed for a first-stage value with two of them', () {
      expect(
        pairs([
          gearWith('dst', EquipmentType.firstStage),
          gearWith('mk25', EquipmentType.firstStage),
        ]),
        isEmpty,
      );
    });

    test('a misspelled one is corrected and compared with its stage', () {
      final stage = gearWith(
        'dst',
        EquipmentType.firstStage,
        attrs: {'lp_ports': 4},
      );
      final pair = findGearCataloguePairs(
        [
          _item(
            'set',
            brand: 'Apecks',
            model: 'XTX50',
            type: EquipmentType.regulator,
          ),
        ],
        _catalogue([record]),
        firstStages: {
          'set': [stage],
        },
      ).single;

      expect(pair.kind, GearPairKind.checkThese);
      expect(pair.firstStage, stage);
      expect(pair.offer.rows.single.fieldName, 'brand');
      expect(pair.offer.rows.single.startTicked, isTrue);
    });
  });
}
