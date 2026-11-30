import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_apply.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// Applying a review-list pairing to a stored item (issue #5196): the same
/// field rules as the gear editor's catalogue review.
const _record = EquipmentCatalogueRecord(
  id: 'apeks-mtx-r',
  manufacturer: 'Apeks',
  model: 'MTX-R',
  type: EquipmentType.secondStage,
  attributes: {'cold_water_rated': true, 'dry_weight_kg': 0.2},
);

EquipmentAttribute _attr(String key, double value) =>
    EquipmentAttribute.curated(equipmentId: 'e1', key: key, valueNum: value);

const _item = EquipmentItem(
  id: 'e1',
  name: 'Primary',
  type: EquipmentType.secondStage,
  brand: 'apeks',
  model: 'MTX-R 2nd stage',
);

Object? _value(EquipmentItem item, String key) => catalogueComparableValue(
  item.attributes.where((a) => a.key == key).firstOrNull,
);

void main() {
  test('ticked empty fields fill, held values stay', () {
    final item = _item.copyWith(attributes: [_attr('dry_weight_kg', 0.3)]);
    final offer = offerFor(item, _record);
    final next = gearItemWithCatalogueApplied(item, offer, {
      'cold_water_rated',
      'dry_weight_kg',
    });
    expect(_value(next, 'cold_water_rated'), 1);
    // The diver's own 0.3 was offered unticked; ticking it takes 0.2.
    expect(_value(next, 'dry_weight_kg'), 0.2);
    final kept = gearItemWithCatalogueApplied(item, offer, {
      'cold_water_rated',
    });
    expect(_value(kept, 'dry_weight_kg'), 0.3);
    expect(next.attributes.map((a) => a.equipmentId).toSet(), {'e1'});
  });

  test('a value changed since listing is not overwritten', () {
    final offer = offerFor(_item, _record);
    final changed = _item.copyWith(attributes: [_attr('dry_weight_kg', 0.4)]);
    final next = gearItemWithCatalogueApplied(changed, offer, {
      'dry_weight_kg',
    });
    expect(_value(next, 'dry_weight_kg'), 0.4);
  });

  test('unticked empty rows are declined', () {
    final offer = offerFor(_item, _record);
    final next = gearItemWithCatalogueApplied(_item, offer, {
      'cold_water_rated',
    });
    expect(next.catalogueAnswers.declined['apeks-mtx-r'], {'dry_weight_kg'});
    expect(_value(next, 'dry_weight_kg'), isNull);
  });

  test('brand and model spelling rows apply only when ticked', () {
    final offer = offerFor(_item, _record);
    final untouched = gearItemWithCatalogueApplied(_item, offer, const {});
    expect((untouched.brand, untouched.model), ('apeks', 'MTX-R 2nd stage'));
    final spelled = gearItemWithCatalogueApplied(_item, offer, {
      'brand',
      'model',
    });
    expect((spelled.brand, spelled.model), ('Apeks', 'MTX-R'));
  });

  test('apply links the item', () {
    final next = gearItemWithCatalogueApplied(
      _item,
      offerFor(_item, _record),
      const {},
    );
    expect(next.catalogueId, 'apeks-mtx-r');
  });

  test("a filled estimate equal to the record's is no longer one", () {
    final item = _item.copyWith(
      attributes: [_attr('dry_weight_kg', 0.25)],
      catalogueAnswers: const EquipmentCatalogueAnswers(
        estimates: {'dry_weight_kg': (from: 'other', value: 0.25)},
      ),
    );
    final next = gearItemWithCatalogueApplied(item, offerFor(item, _record), {
      'dry_weight_kg',
    });
    expect(_value(next, 'dry_weight_kg'), 0.2);
    expect(next.catalogueAnswers.estimates, isEmpty);
  });

  group('what the diver saw (issue #5218)', () {
    final may = DateTime.utc(2026, 5, 1);
    final june = DateTime.utc(2026, 6, 1);

    /// Linked, having seen the record when it said 0.25 kg.
    EquipmentItem linked(double weight) => _item.copyWith(
      brand: 'Apeks',
      model: 'MTX-R',
      catalogueId: _record.id,
      attributes: [_attr('dry_weight_kg', weight)],
      catalogueAnswers: EquipmentCatalogueAnswers.empty.withSeen(
        _record.id,
        may,
        {'brand': 'Apeks', 'model': 'MTX-R', 'dry_weight_kg': 0.25},
      ),
    );

    test('linking remembers every field', () {
      final next = gearItemWithCatalogueApplied(
        _item,
        offerFor(_item, _record, catalogueDate: june),
        const {},
      );
      expect(next.catalogueAnswers.seen[_record.id]!.asOf, june);
      expect(next.catalogueAnswers.seen[_record.id]!.values, {
        'brand': 'Apeks',
        'model': 'MTX-R',
        'cold_water_rated': 1.0,
        'dry_weight_kg': 0.2,
      });
    });

    test('taking an update moves seen', () {
      final item = linked(0.25);
      final offer = offerFor(item, _record, catalogueDate: june);
      expect(offer.updates.single.fieldName, 'dry_weight_kg');
      final next = gearItemWithCatalogueApplied(item, offer, {'dry_weight_kg'});
      expect(_value(next, 'dry_weight_kg'), 0.2);
      expect(
        next.catalogueAnswers.seen[_record.id]!.values['dry_weight_kg'],
        0.2,
      );
      expect(next.catalogueAnswers.seen[_record.id]!.asOf, june);
    });

    test('keeping an update moves seen and leaves the value', () {
      final item = linked(0.25);
      final offer = offerFor(item, _record, catalogueDate: june);
      final next = gearItemWithCatalogueApplied(item, offer, const {});
      expect(_value(next, 'dry_weight_kg'), 0.25);
      expect(
        next.catalogueAnswers.seen[_record.id]!.values['dry_weight_kg'],
        0.2,
      );
      // The empty field left unticked is declined; the update is kept.
      expect(next.catalogueAnswers.declined[_record.id], {'cold_water_rated'});
    });

    test('the list leaves an unticked update unsettled', () {
      final item = linked(0.3);
      final offer = offerFor(item, _record, catalogueDate: june);
      expect(offer.updates.single.startTicked, isFalse);
      final next = gearItemWithCatalogueApplied(item, offer, const {
        'cold_water_rated',
      }, settleUnticked: false);
      expect(_value(next, 'dry_weight_kg'), 0.3);
      expect(
        next.catalogueAnswers.seen[_record.id]!.values['dry_weight_kg'],
        0.25,
      );
      expect(offerFor(next, _record, catalogueDate: june).hasUpdates, isTrue);
    });

    test('an older catalogue writes no seen', () {
      final item = linked(0.25).copyWith(
        catalogueAnswers: EquipmentCatalogueAnswers.empty.withSeen(
          _record.id,
          june,
          {'dry_weight_kg': 0.25},
        ),
      );
      final offer = offerFor(item, _record, catalogueDate: may);
      final next = gearItemWithCatalogueApplied(item, offer, const {});
      expect(next.catalogueAnswers.seen, item.catalogueAnswers.seen);
    });
  });
}
