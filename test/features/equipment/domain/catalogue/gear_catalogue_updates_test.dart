import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

final _may = DateTime.utc(2026, 5, 1);
final _june = DateTime.utc(2026, 6, 1);

/// The record as a June catalogue states it: the dry weight was corrected
/// from 0.20 kg to 0.25 kg.
const _bcd = EquipmentCatalogueRecord(
  id: 'acme-wing',
  manufacturer: 'Acme',
  model: 'Wing',
  type: EquipmentType.bcd,
  attributes: {'dry_weight_kg': 0.25, 'lift_capacity_kg': 18},
);

EquipmentAttribute _attr(String key, double value) => EquipmentAttribute(
  id: 'a-$key',
  equipmentId: 'e1',
  key: key,
  valueNum: value,
);

/// Linked to [_bcd], having seen the May record (0.20 kg, 18 kg lift).
EquipmentItem _item({
  List<EquipmentAttribute> attributes = const [],
  EquipmentCatalogueAnswers? answers,
}) => EquipmentItem(
  id: 'e1',
  name: 'My wing',
  type: EquipmentType.bcd,
  brand: 'Acme',
  model: 'Wing',
  attributes: attributes,
  catalogueId: _bcd.id,
  catalogueAnswers:
      answers ??
      EquipmentCatalogueAnswers.empty.withSeen(_bcd.id, _may, {
        'brand': 'Acme',
        'model': 'Wing',
        'dry_weight_kg': 0.2,
        'lift_capacity_kg': 18.0,
      }),
);

CatalogueOfferRow? _row(CatalogueOffer offer, String field) =>
    offer.rows.where((r) => r.fieldName == field).firstOrNull;

void main() {
  test('a changed value the diver took arrives ticked, with was', () {
    final item = _item(
      attributes: [_attr('dry_weight_kg', 0.2), _attr('lift_capacity_kg', 18)],
    );
    final offer = offerFor(item, _bcd, catalogueDate: _june);
    final row = _row(offer, 'dry_weight_kg')!;
    expect(row.previousValue, 0.2);
    expect(row.itemValue, 0.2);
    expect(row.recordValue, 0.25);
    expect(row.startTicked, isTrue);
    expect(offer.hasUpdates, isTrue);
    expect(offer.updates.map((r) => r.fieldName), ['dry_weight_kg']);
  });

  test('a changed value the diver typed arrives unticked', () {
    final item = _item(
      attributes: [_attr('dry_weight_kg', 0.22), _attr('lift_capacity_kg', 18)],
    );
    final row = _row(
      offerFor(item, _bcd, catalogueDate: _june),
      'dry_weight_kg',
    )!;
    expect(row.previousValue, 0.2);
    expect(row.startTicked, isFalse);
  });

  test('no seen, no update', () {
    final item = _item(
      attributes: [_attr('dry_weight_kg', 0.2), _attr('lift_capacity_kg', 18)],
      answers: EquipmentCatalogueAnswers.empty,
    );
    final offer = offerFor(item, _bcd, catalogueDate: _june);
    final row = _row(offer, 'dry_weight_kg')!;
    expect(row.previousValue, isNull);
    expect(row.startTicked, isFalse);
    expect(offer.hasUpdates, isFalse);
  });

  test('an older catalogue offers nothing', () {
    final item = _item(
      attributes: [_attr('dry_weight_kg', 0.2), _attr('lift_capacity_kg', 18)],
      answers: EquipmentCatalogueAnswers.empty.withSeen(_bcd.id, _june, {
        'dry_weight_kg': 0.2,
      }),
    );
    final older = offerFor(item, _bcd, catalogueDate: _may);
    expect(older.hasUpdates, isFalse);
    expect(_row(older, 'dry_weight_kg')!.startTicked, isFalse);
    expect(offerFor(item, _bcd).hasUpdates, isFalse);
  });

  test('a value equal to the new one is no update', () {
    final item = _item(
      attributes: [_attr('dry_weight_kg', 0.25), _attr('lift_capacity_kg', 18)],
    );
    final offer = offerFor(item, _bcd, catalogueDate: _june);
    expect(_row(offer, 'dry_weight_kg'), isNull);
    expect(offer.hasUpdates, isFalse);
  });

  test('an empty or estimated field stays a gap', () {
    final empty = _item(attributes: [_attr('lift_capacity_kg', 18)]);
    final gap = _row(
      offerFor(empty, _bcd, catalogueDate: _june),
      'dry_weight_kg',
    )!;
    expect(gap.previousValue, isNull);
    expect(gap.startTicked, isTrue);

    final estimated = _item(
      attributes: [_attr('dry_weight_kg', 0.2), _attr('lift_capacity_kg', 18)],
      answers: EquipmentCatalogueAnswers.empty
          .withSeen(_bcd.id, _may, {'dry_weight_kg': 0.2})
          .withEstimate('dry_weight_kg', 'other-wing', 0.2),
    );
    final fill = _row(
      offerFor(estimated, _bcd, catalogueDate: _june),
      'dry_weight_kg',
    )!;
    expect(fill.previousValue, isNull);
    expect(fill.startTicked, isTrue);
  });

  test('a field the record dropped offers nothing', () {
    final item = _item(
      attributes: [_attr('dry_weight_kg', 0.25), _attr('lift_capacity_kg', 18)],
      answers: EquipmentCatalogueAnswers.empty.withSeen(_bcd.id, _may, {
        'dry_weight_kg': 0.25,
        'lift_capacity_kg': 18.0,
        'buoyancy_kg': -1.0,
      }),
    );
    final offer = offerFor(item, _bcd, catalogueDate: _june);
    expect(offer.rows, isEmpty);
    expect(offer.hasUpdates, isFalse);
  });

  test('a linked item with an update shows the editor line', () {
    final item = _item(
      attributes: [_attr('dry_weight_kg', 0.22), _attr('lift_capacity_kg', 18)],
    );
    final offer = offerFor(item, _bcd, catalogueDate: _june);
    expect(offer.tickedByDefault, 0);
    expect(showOfferLine(item, offer), isTrue);
  });

  test('catalogueSeenValues names brand, model and each attribute', () {
    expect(catalogueSeenValues(_bcd), {
      'brand': 'Acme',
      'model': 'Wing',
      'dry_weight_kg': 0.25,
      'lift_capacity_kg': 18.0,
    });
  });
}
