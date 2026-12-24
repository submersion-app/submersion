import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_apply.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_catalogue_sitting.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_components_sitting.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_details_editor.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_first_stage_sitting.dart';
import 'package:submersion/features/equipment/presentation/providers/catalogue_gear_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/first_stage_fixtures.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// The catalogue review of a regulator set compares with its first stage
/// and writes to it (issue #5807).
void main() {
  EquipmentCatalogueRecord record({Object lpPorts = 4}) =>
      EquipmentCatalogueRecord(
        id: 'apeks-xtx50',
        manufacturer: 'Apeks',
        model: 'XTX50',
        type: EquipmentType.regulator,
        attributes: {
          'environmentally_sealed': true,
          'lp_ports': lpPorts,
          'hp_ports': 2,
        },
      );
  EquipmentItem set([Map<String, Object> attrs = const {}]) => gearWith(
    'set',
    EquipmentType.regulator,
    brand: 'Apeks',
    model: 'XTX50',
    attrs: attrs,
  );
  EquipmentItem stage([Map<String, Object> attrs = const {}]) =>
      gearWith('dst', EquipmentType.firstStage, attrs: attrs);
  Set<String> keys(CatalogueOffer offer) => {
    for (final row in offer.rows) row.fieldName,
  };

  group('the offer', () {
    test('is what the first stage has empty, whatever the set stores', () {
      final offer = offerForGear(
        set({'hp_ports': 2, 'lp_ports': 5}),
        record(),
        firstStages: [
          stage({'lp_ports': 4}),
        ],
      );

      expect(keys(offer), {'environmentally_sealed', 'hp_ports'});
      expect(offer.tickedByDefault, 2);
    });

    test('leaves the first stage\'s fields out for several stages', () {
      final offer = offerForGear(
        set().copyWith(brand: '', model: ''),
        record(),
        firstStages: [stage(), gearWith('mk25', EquipmentType.firstStage)],
      );

      expect(keys(offer), {'brand', 'model'});
    });

    test('is the item\'s own without a first stage', () {
      final item = set({'lp_ports': 5});

      expect(
        keys(offerForGear(item, record())),
        keys(offerFor(item, record())),
      );
    });

    test('is the item\'s own for a record that is no regulator', () {
      const light = EquipmentCatalogueRecord(
        id: 'x',
        manufacturer: 'X',
        model: 'Y',
        type: EquipmentType.firstStage,
        attributes: {'lp_ports': 4},
      );

      expect(
        keys(
          offerForGear(
            set(),
            light,
            firstStages: [
              stage({'lp_ports': 4}),
            ],
          ),
        ),
        contains('lp_ports'),
      );
    });
  });

  group('the review', () {
    late EditSession<EquipmentItem> session;
    tearDown(() => session.dispose());

    void review(
      EquipmentCatalogueRecord record,
      EquipmentItem firstStage,
      Set<String> ticked, {
      DateTime? date,
    }) => holdGearCatalogueReview(
      session,
      offerForGear(
        session.working,
        record,
        firstStages: [firstStageInSitting(session, firstStage)],
        catalogueDate: date,
      ),
      GearCatalogueApply(ticked),
      firstStage: firstStage,
    );

    test('puts the values on the stage and the link on the set', () {
      session = EditSession(set());
      review(record(), stage(), {'environmentally_sealed', 'lp_ports'});

      expect(curatedValues(firstStageInSitting(session, stage())), {
        'environmentally_sealed': 1.0,
        'lp_ports': 4.0,
      });
      expect(curatedValues(session.working), isEmpty);
      expect(session.valueOf(gearCatalogueIdField), 'apeks-xtx50');
    });

    test('remembers a field left unticked, on the set', () {
      session = EditSession(set());
      review(record(), stage(), {'environmentally_sealed', 'lp_ports'});

      final again = offerForGear(
        session.working,
        record(),
        firstStages: [firstStageInSitting(session, stage())],
      );
      expect(again.rows, isEmpty);
    });

    test('keeps a stage value changed after the sheet opened', () {
      session = EditSession(set());
      final offer = offerForGear(
        session.working,
        record(),
        firstStages: [stage()],
      );
      holdFirstStageSpecs(
        session,
        shown: stage(),
        next: stage({'lp_ports': 3}),
      );
      holdGearCatalogueReview(
        session,
        offer,
        const GearCatalogueApply({'lp_ports'}),
        firstStage: stage(),
      );

      expect(curatedValues(firstStageInSitting(session, stage())), {
        'lp_ports': 3.0,
      });
    });

    test(
      'offers what the catalogue changed since, over the stage\'s value',
      () {
        session = EditSession(set());
        review(record(), stage(), {
          'environmentally_sealed',
          'lp_ports',
          'hp_ports',
        }, date: DateTime.utc(2026));
        final corrected = record(lpPorts: 5);
        final offer = offerForGear(
          session.working,
          corrected,
          firstStages: [firstStageInSitting(session, stage())],
          catalogueDate: DateTime.utc(2027),
        );

        expect(offer.updates.single.fieldName, 'lp_ports');
        expect(offer.updates.single.startTicked, isTrue);
        review(corrected, stage(), {'lp_ports'}, date: DateTime.utc(2027));
        expect(
          firstStageInSitting(session, stage()).attr('lp_ports')?.valueNum,
          5,
        );
      },
    );

    group('with several first stages', () {
      final other = gearWith('mk25', EquipmentType.firstStage);
      final corrected = record(lpPorts: 5);
      CatalogueOffer offerWith(EquipmentItem item, List<EquipmentItem> parts) =>
          offerForGear(
            item,
            corrected,
            firstStages: parts,
            catalogueDate: DateTime.utc(2027),
          );

      // The set as its review leaves it, by how it was answered.
      final answers = <String, EquipmentItem Function(CatalogueOffer)>{
        for (final result in const [
          GearCatalogueNoThanks(),
          GearCatalogueApply({}),
        ])
          '${result.runtimeType}': (offer) {
            holdGearCatalogueReview(session, offer, result);
            return session.working;
          },
        "the review list's Apply": (offer) =>
            gearItemWithCatalogueApplied(session.working, offer, const {}),
      };
      for (final MapEntry(key: name, value: answer) in answers.entries) {
        test('an update it cannot show is offered later, after $name', () {
          session = EditSession(set());
          review(record(), stage(), {
            'environmentally_sealed',
            'lp_ports',
            'hp_ports',
          }, date: DateTime.utc(2026));
          final dst = firstStageInSitting(session, stage());
          final several = offerWith(session.working, [dst, other]);
          expect(several.rows, isEmpty);

          final answered = answer(several);

          final alone = offerWith(answered, [dst]);
          expect(alone.updates.map((r) => r.fieldName), ['lp_ports']);
        });
      }

      test('a new link remembers every value it starts from', () {
        session = EditSession(set());
        holdGearCatalogueReview(
          session,
          offerWith(session.working, [stage(), other]),
          const GearCatalogueApply({}),
        );

        final seen = session.working.catalogueAnswers.seen[corrected.id];
        expect(seen?.values, containsPair('lp_ports', 5));
      });
    });

    test('sets no DIN thread on a stage that stays yoke', () {
      const din = EquipmentCatalogueRecord(
        id: 'din',
        manufacturer: 'Apeks',
        model: 'XTX50',
        type: EquipmentType.regulator,
        attributes: {'connection': 'din', 'din_thread': 'm26x2'},
      );
      final yoke = stage({'connection': 'yoke'});
      session = EditSession(set());
      review(din, yoke, {'din_thread'});

      expect(curatedValues(firstStageInSitting(session, yoke)), {
        'connection': 'yoke',
      });
    });
  });

  group('in the editor', () {
    setUp(() async {
      await setUpTestDatabase();
      addTearDown(SyncCoordinator.reset);
    });
    tearDown(tearDownTestDatabase);

    final catalogue = EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 11, 30),
        records: [record()],
      ),
    );

    Future<EditSession<EquipmentItem>> pump(
      WidgetTester tester,
      EquipmentItem item,
      EquipmentItem firstStage,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 2600);
      addTearDown(tester.view.reset);
      final session = EditSession(item);
      addTearDown(session.dispose);
      gearItemComponentsList
        ..loadNone(session)
        ..set(session, partsOf(item.id, [firstStage]));
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            ...await getBaseOverrides(),
            activeEquipmentProvider.overrideWith((ref) async => const []),
            equipmentDiveCountProvider(item.id).overrideWith((ref) async => 0),
            equipmentTripCountProvider(item.id).overrideWith((ref) async => 0),
            equipmentItemProvider(
              firstStage.id,
            ).overrideWith((ref) async => firstStage),
            equipmentCatalogueProvider.overrideWith((ref) async => catalogue),
            catalogueGearByRecordProvider.overrideWith((ref) async => const {}),
          ],
          child: SingleChildScrollView(
            child: GearItemDetailsEditor(session: session),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return session;
    }

    testWidgets('Review fills the stage\'s empty fields', (tester) async {
      final session = await pump(tester, set(), stage({'lp_ports': 3}));
      await tester.tap(find.byKey(const ValueKey('gear-catalogue-review')));
      await tester.pumpAndSettle();
      // The ports differ and start unticked: sealed and HP ports are taken.
      await tester.tap(find.text('Apply 2'));
      await tester.pumpAndSettle();

      expect(curatedValues(session.working), isEmpty);
      expect(
        curatedValues(firstStageInSitting(session, stage({'lp_ports': 3}))),
        {'lp_ports': 3.0, 'environmentally_sealed': 1.0, 'hp_ports': 2.0},
      );
    });

    testWidgets('a picked model is compared with the stage too', (
      tester,
    ) async {
      final item = set().copyWith(brand: 'Other', model: 'Thing');
      final session = await pump(tester, item, stage());
      await tester.tap(find.byKey(const ValueKey('gear-catalogue-browse')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('catalogue-search')),
        '',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('catalogue-row-apeks-xtx50')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('catalogue-use-model')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply 5'));
      await tester.pumpAndSettle();

      expect(session.valueOf(gearBrandField), 'Apeks');
      expect(curatedValues(session.working), isEmpty);
      expect(curatedValues(firstStageInSitting(session, stage())), {
        'environmentally_sealed': 1.0,
        'lp_ports': 4.0,
        'hp_ports': 2.0,
      });
    });
  });

  test('Save writes the stage\'s rows under the stage\'s own ids', () async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    addTearDown(tearDownTestDatabase);
    await storeAssembly(set(), [stage()]);
    final session = EditSession(set());
    addTearDown(session.dispose);
    holdGearCatalogueReview(
      session,
      offerForGear(set(), record(), firstStages: [stage()]),
      const GearCatalogueApply({'lp_ports'}),
      firstStage: stage(),
    );
    await session.runHeldWrites();

    final attribute = (await EquipmentRepository().getEquipmentById(
      'dst',
    ))!.attr('lp_ports')!;
    expect(attribute.valueNum, 4);
    expect(attribute.equipmentId, 'dst');
    expect(attribute.id, EquipmentAttribute.curatedId('dst', 'lp_ports'));
  });
}
