import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/gear_feature.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/assembly_totals.dart';
import 'package:submersion/features/equipment/domain/services/components_index.dart';
import 'package:submersion/features/equipment/domain/services/gear_feature_mapper.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_catalogue_sitting.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Where an estimated weight or buoyancy feeds in (issue #5145): weaker
/// than the diver's own figure in the buoyancy model, counted as estimated
/// in totals, offered over by the real catalogue value, and forgotten once
/// the value no longer matches.
EquipmentItem _item(
  String id, {
  EquipmentType type = EquipmentType.bcd,
  double? buoyancy,
  double? dry,
  EquipmentCatalogueAnswers answers = EquipmentCatalogueAnswers.empty,
  String? brand,
  String? model,
  String? catalogueId,
}) => EquipmentItem(
  id: id,
  name: id,
  type: type,
  brand: brand,
  model: model,
  catalogueId: catalogueId,
  catalogueAnswers: answers,
  attributes: [
    if (buoyancy != null)
      EquipmentAttribute.curated(
        equipmentId: id,
        key: EquipmentAttrKeys.buoyancyKg,
        valueNum: buoyancy,
      ),
    if (dry != null)
      EquipmentAttribute.curated(
        equipmentId: id,
        key: EquipmentAttrKeys.dryWeightKg,
        valueNum: dry,
      ),
  ],
);

final _estimatedBuoyancy = EquipmentCatalogueAnswers.empty.withEstimate(
  EquipmentAttrKeys.buoyancyKg,
  'apeks-wtx-d30',
  2.0,
);

void main() {
  test('an estimated buoyancy is a prior, not the diver own figure', () {
    final estimated = GearFeature.fromEquipment(
      id: 'b',
      type: EquipmentType.bcd,
      name: 'BCD',
      buoyancyKg: 2.0,
      buoyancyIsEstimate: true,
    );
    expect(estimated.priorKg, 2.0);
    expect(estimated.hasUserSpec, isFalse);
    final typed = GearFeature.fromEquipment(
      id: 'b',
      type: EquipmentType.bcd,
      name: 'BCD',
      buoyancyKg: 2.0,
    );
    expect(estimated.priorStrength, lessThan(typed.priorStrength));
  });

  test('the mapper passes an estimate as one, and a stale mark as typed', () {
    final live = gearFeatureFromEquipment(
      _item('b', buoyancy: 2.0, answers: _estimatedBuoyancy),
    )!;
    expect(live.hasUserSpec, isFalse);
    final stale = gearFeatureFromEquipment(
      _item('b', buoyancy: 2.5, answers: _estimatedBuoyancy),
    )!;
    expect(stale.hasUserSpec, isTrue);
  });

  test('totals count the parts whose value is an estimate', () {
    final t0 = DateTime(2026, 1, 1);
    EquipmentComponent edge(String child, int order) => EquipmentComponent(
      id: 'rig>$child',
      parentEquipmentId: 'rig',
      componentEquipmentId: child,
      sortOrder: order,
      createdAt: t0,
      updatedAt: t0,
    );
    final items = {
      'rig': _item('rig', type: EquipmentType.weights),
      'wing': _item('wing', buoyancy: 2.0, answers: _estimatedBuoyancy),
      'plate': _item('plate', buoyancy: -2.5, dry: 2.9),
    };
    final totals = AssemblyTotals.of(
      'rig',
      index: ComponentsIndex.fromRows([edge('wing', 0), edge('plate', 1)]),
      itemFor: (id) => items[id],
      isActive: (_) => true,
    );
    expect(totals.buoyancy, (kg: -0.5, parts: 2));
    expect(totals.buoyancyEstimated, 1);
    expect(totals.dryWeightEstimated, 0);
  });

  test('totals count an estimated dry weight too', () {
    final t0 = DateTime(2026, 1, 1);
    final items = {
      'rig': _item('rig', type: EquipmentType.weights),
      'wing': _item(
        'wing',
        dry: 1.6,
        answers: EquipmentCatalogueAnswers.empty.withEstimate(
          EquipmentAttrKeys.dryWeightKg,
          'apeks-wtx-d30',
          1.6,
        ),
      ),
      'plate': _item('plate', dry: 2.9),
    };
    final totals = AssemblyTotals.of(
      'rig',
      index: ComponentsIndex.fromRows([
        for (final (i, child) in ['wing', 'plate'].indexed)
          EquipmentComponent(
            id: 'rig>$child',
            parentEquipmentId: 'rig',
            componentEquipmentId: child,
            sortOrder: i,
            createdAt: t0,
            updatedAt: t0,
          ),
      ]),
      itemFor: (id) => items[id],
      isActive: (_) => true,
    );
    expect(totals.dryWeight, (kg: 4.5, parts: 2));
    expect(totals.dryWeightEstimated, 1);
  });

  test('the real catalogue value is offered ticked over an estimate', () {
    const record = EquipmentCatalogueRecord(
      id: 'apeks-wtx-d40',
      manufacturer: 'Apeks',
      model: 'WTX-D40',
      type: EquipmentType.bcd,
      attributes: {'buoyancy_kg': 2.4},
    );
    final offer = offerFor(
      _item(
        'b',
        brand: 'Apeks',
        model: 'WTX-D40',
        buoyancy: 2.0,
        answers: _estimatedBuoyancy,
      ),
      record,
    );
    final row = offer.rows.singleWhere(
      (r) => r.fieldName == EquipmentAttrKeys.buoyancyKg,
    );
    expect(row.startTicked, isTrue);
  });

  test('a row declined over an estimate is not offered again', () {
    const record = EquipmentCatalogueRecord(
      id: 'apeks-wtx-d40',
      manufacturer: 'Apeks',
      model: 'WTX-D40',
      type: EquipmentType.bcd,
      attributes: {'buoyancy_kg': 2.4},
    );
    final session = EditSession(
      _item(
        'b',
        brand: 'Apeks',
        model: 'WTX-D40',
        buoyancy: 2.0,
        answers: _estimatedBuoyancy,
      ),
    );
    addTearDown(session.dispose);
    final offer = offerFor(session.working, record);
    holdGearCatalogueReview(session, offer, const GearCatalogueApply({}));
    // The diver kept the borrowed figure over this model's: still an
    // estimate, and not asked about again.
    expect(session.valueOf(gearCatalogueAnswersField).estimates.keys, [
      EquipmentAttrKeys.buoyancyKg,
    ]);
    final again = offerFor(session.working, record);
    expect(
      again.rows.map((r) => r.fieldName),
      isNot(contains(EquipmentAttrKeys.buoyancyKg)),
    );
  });

  test('save forgets a mark whose value changed and keeps a live one', () {
    final catalogue = EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 11, 28),
        records: const [],
      ),
    );
    final both = _estimatedBuoyancy.withEstimate(
      EquipmentAttrKeys.dryWeightKg,
      'apeks-wtx-d30',
      1.6,
    );
    final saved = gearItemCatalogueAtSave(
      _item('b', buoyancy: 2.0, dry: 1.9, answers: both),
      catalogue,
    );
    expect(saved.catalogueAnswers.estimates.keys, [
      EquipmentAttrKeys.buoyancyKg,
    ]);
  });

  test('linking a model that states the value ends the estimate', () {
    // The linked model states the same 2 kg the estimate took, so no row is
    // offered for it; the value is now the model's own, not an estimate.
    const record = EquipmentCatalogueRecord(
      id: 'apeks-wtx-d40',
      manufacturer: 'Apeks',
      model: 'WTX-D40',
      type: EquipmentType.bcd,
      attributes: {'buoyancy_kg': 2.0, 'lift_capacity_kg': 18.1},
    );
    final session = EditSession(
      _item(
        'b',
        brand: 'Apeks',
        model: 'WTX-D40',
        buoyancy: 2.0,
        answers: _estimatedBuoyancy,
      ),
    );
    addTearDown(session.dispose);
    final offer = offerFor(session.working, record);
    expect(
      offer.rows.map((r) => r.fieldName),
      isNot(contains(EquipmentAttrKeys.buoyancyKg)),
    );
    holdGearCatalogueReview(
      session,
      offer,
      GearCatalogueApply({for (final r in offer.rows) r.fieldName}),
    );
    final answers = session.valueOf(gearCatalogueAnswersField);
    expect(answers.estimates, isEmpty);
    expect(session.valueOf(gearCatalogueIdField), 'apeks-wtx-d40');
  });

  test('a review keeps an estimate the linked model does not state', () {
    const record = EquipmentCatalogueRecord(
      id: 'apeks-wtx-d40',
      manufacturer: 'Apeks',
      model: 'WTX-D40',
      type: EquipmentType.bcd,
      attributes: {'lift_capacity_kg': 18.1},
    );
    final session = EditSession(
      _item(
        'b',
        brand: 'Apeks',
        model: 'WTX-D40',
        buoyancy: 2.0,
        answers: _estimatedBuoyancy,
      ),
    );
    addTearDown(session.dispose);
    final offer = offerFor(session.working, record);
    holdGearCatalogueReview(
      session,
      offer,
      GearCatalogueApply({for (final r in offer.rows) r.fieldName}),
    );
    expect(session.valueOf(gearCatalogueAnswersField).estimates.keys, [
      EquipmentAttrKeys.buoyancyKg,
    ]);
  });
}
