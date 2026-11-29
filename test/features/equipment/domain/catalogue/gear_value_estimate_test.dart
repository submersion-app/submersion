import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_value_estimate.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// The closest catalogue model for an empty weight or buoyancy (issue
/// #5145): same maker first, then the most matching spec values, and never
/// a guess with nothing in common.
EquipmentCatalogueRecord _suit(
  String id,
  String maker,
  String thickness,
  String style, {
  double? weight,
  List<String> makerAliases = const [],
}) => EquipmentCatalogueRecord(
  id: id,
  manufacturer: maker,
  manufacturerAliases: makerAliases,
  model: id,
  type: EquipmentType.wetsuit,
  attributes: {
    'thickness_mm': thickness,
    'suit_style': style,
    'dry_weight_kg': ?weight,
  },
);

EquipmentCatalogue _catalogue(List<EquipmentCatalogueRecord> records) =>
    EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 11, 28),
        records: records,
      ),
    );

EquipmentAttribute _attr(String key, {String? text, double? num}) =>
    EquipmentAttribute(
      id: 'a-$key',
      equipmentId: 'e1',
      key: key,
      valueText: text,
      valueNum: num,
    );

EquipmentItem _wetsuit({
  String? brand = 'Bare',
  List<EquipmentAttribute> attributes = const [],
  String? catalogueId,
  EquipmentCatalogueAnswers answers = EquipmentCatalogueAnswers.empty,
}) => EquipmentItem(
  id: 'e1',
  name: 'My suit',
  type: EquipmentType.wetsuit,
  brand: brand,
  attributes: attributes,
  catalogueId: catalogueId,
  catalogueAnswers: answers,
);

final _sevenFull = [
  _attr('thickness_mm', text: '7'),
  _attr('suit_style', text: 'full'),
];

void main() {
  test('the same maker comes first, even with fewer spec matches', () {
    final catalogue = _catalogue([
      _suit('other-7-full', 'Waterproof', '7', 'full', weight: 2.4),
      _suit('bare-3-full', 'Bare', '3', 'full', weight: 1.1),
    ]);
    final estimate = estimateGearValue(
      _wetsuit(attributes: _sevenFull),
      catalogue,
      'dry_weight_kg',
    );
    expect(estimate?.source.id, 'bare-3-full');
    expect(estimate?.value, 1.1);
  });

  test('within a maker, the most matching specs win', () {
    final catalogue = _catalogue([
      _suit('bare-3-shorty', 'Bare', '3', 'shorty', weight: 0.9),
      _suit('bare-7-full', 'Bare', '7', 'full', weight: 2.2),
      _suit('bare-5-full', 'Bare', '5', 'full', weight: 1.8),
    ]);
    final estimate = estimateGearValue(
      _wetsuit(attributes: _sevenFull),
      catalogue,
      'dry_weight_kg',
    );
    expect(estimate?.source.id, 'bare-7-full');
  });

  test('another maker counts when a spec value matches', () {
    final catalogue = _catalogue([
      _suit('waterproof-7-full', 'Waterproof', '7', 'full', weight: 2.4),
    ]);
    final estimate = estimateGearValue(
      _wetsuit(brand: null, attributes: _sevenFull),
      catalogue,
      'dry_weight_kg',
    );
    expect(estimate?.source.id, 'waterproof-7-full');
  });

  test('nothing in common: no estimate', () {
    final catalogue = _catalogue([
      _suit('waterproof-3-shorty', 'Waterproof', '3', 'shorty', weight: 0.8),
    ]);
    expect(
      estimateGearValue(
        _wetsuit(brand: null, attributes: _sevenFull),
        catalogue,
        'dry_weight_kg',
      ),
      isNull,
    );
    expect(
      estimateGearValue(_wetsuit(brand: null), catalogue, 'dry_weight_kg'),
      isNull,
    );
  });

  test('a maker alias is the same maker', () {
    final catalogue = _catalogue([
      _suit(
        'aqua-lung-solaflex',
        'Aqua Lung',
        '8/7',
        'full',
        weight: 2.6,
        makerAliases: ['Aqualung'],
      ),
    ]);
    final estimate = estimateGearValue(
      _wetsuit(brand: 'Aqualung'),
      catalogue,
      'dry_weight_kg',
    );
    expect(estimate?.source.id, 'aqua-lung-solaflex');
  });

  test('only records with the value, and none the diver ruled out', () {
    final catalogue = _catalogue([
      _suit('bare-7-full', 'Bare', '7', 'full'),
      _suit('bare-7-full-b', 'Bare', '7', 'full', weight: 2.2),
      _suit('bare-7-full-c', 'Bare', '7', 'full', weight: 2.3),
    ]);
    final item = _wetsuit(
      attributes: _sevenFull,
      catalogueId: 'bare-7-full',
      answers: EquipmentCatalogueAnswers.empty.withNotSame('bare-7-full-b'),
    );
    expect(
      estimateGearValue(item, catalogue, 'dry_weight_kg')?.source.id,
      'bare-7-full-c',
    );
  });

  test('a tie keeps catalogue order, so the pick is stable', () {
    final catalogue = _catalogue([
      _suit('bare-7-full-a', 'Bare', '7', 'full', weight: 2.1),
      _suit('bare-7-full-b', 'Bare', '7', 'full', weight: 2.2),
    ]);
    expect(
      estimateGearValue(
        _wetsuit(attributes: _sevenFull),
        catalogue,
        'dry_weight_kg',
      )?.source.id,
      'bare-7-full-a',
    );
  });

  test('a field with a value, or another key, gets no estimate', () {
    final catalogue = _catalogue([
      _suit('bare-7-full', 'Bare', '7', 'full', weight: 2.2),
    ]);
    expect(
      estimateGearValue(
        _wetsuit(attributes: [..._sevenFull, _attr('dry_weight_kg', num: 2.0)]),
        catalogue,
        'dry_weight_kg',
      ),
      isNull,
    );
    expect(
      estimateGearValue(
        _wetsuit(attributes: _sevenFull),
        catalogue,
        'thickness_mm',
      ),
      isNull,
    );
  });

  test('an estimated field still counts as empty, so the offer stays', () {
    final catalogue = _catalogue([
      _suit('bare-7-full', 'Bare', '7', 'full', weight: 2.2),
    ]);
    final item = _wetsuit(
      attributes: [..._sevenFull, _attr('dry_weight_kg', num: 2.2)],
      answers: EquipmentCatalogueAnswers.empty.withEstimate(
        'dry_weight_kg',
        'bare-7-full',
        2.2,
      ),
    );
    expect(isGearValueEstimated(item, 'dry_weight_kg'), isTrue);
    expect(
      estimateGearValue(item, catalogue, 'dry_weight_kg')?.source.id,
      'bare-7-full',
    );
  });
}
