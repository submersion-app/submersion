import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/equipment/data/catalogue/gear_catalogue_apply_service.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_component_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_pairing.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/gear_catalogue_review_providers.dart';

import '../../../../helpers/first_stage_fixtures.dart';
import '../../../../helpers/test_database.dart';

/// The catalogue review list writes a regulator set's connection, ports and
/// ratings to its first stage, and the link to the set (issue #5807).
const _xtx = EquipmentCatalogueRecord(
  id: 'apeks-xtx50',
  manufacturer: 'Apeks',
  model: 'XTX50',
  type: EquipmentType.regulator,
  attributes: {'environmentally_sealed': true, 'lp_ports': 4},
);
const _dst = EquipmentCatalogueRecord(
  id: 'apeks-dst',
  manufacturer: 'Apeks',
  model: 'DST',
  type: EquipmentType.firstStage,
  attributes: {'lp_ports': 4, 'hp_ports': 2},
);

final _catalogue = EquipmentCatalogue(
  EquipmentCatalogueFile(
    format: 1,
    generatedAt: DateTime.utc(2026, 11, 29),
    records: const [_xtx, _dst],
  ),
);

void main() {
  late AppDatabase db;
  late EquipmentRepository repo;
  late EquipmentComponentRepository components;
  late GearCatalogueApplyService service;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    repo = EquipmentRepository();
    components = EquipmentComponentRepository();
    service = GearCatalogueApplyService(repository: repo);
  });
  tearDown(tearDownTestDatabase);

  final set = gearWith(
    'set',
    EquipmentType.regulator,
    brand: 'Apeks',
    model: 'XTX50',
    attrs: {'lp_ports': 5},
  );
  final dst = gearWith(
    'dst',
    EquipmentType.firstStage,
    brand: 'Apeks',
    model: 'DST',
  );

  Future<EquipmentItem> stored(String id) async =>
      (await repo.getEquipmentById(id))!;

  /// The pairs the review list finds, through its own provider. [notMine]
  /// are left out of the diver's gear.
  Future<List<GearCataloguePair>> listed({
    Set<String> notMine = const {},
  }) async {
    final container = ProviderContainer(
      overrides: [
        allEquipmentProvider.overrideWith(
          (ref) async => [
            for (final item in await repo.getAllEquipment())
              if (!notMine.contains(item.id)) item,
          ],
        ),
        equipmentCatalogueProvider.overrideWith((ref) async => _catalogue),
      ],
    );
    addTearDown(container.dispose);
    return container.read(gearCataloguePairsProvider.future);
  }

  Future<GearCataloguePair> pairOf(String id) async =>
      (await listed()).singleWhere((pair) => pair.item.id == id);

  test('Apply fills the stage and links the set, as one change', () async {
    await storeAssembly(set, [dst]);
    final pair = await pairOf('set');
    expect(pair.offer.rows.map((r) => r.fieldName), {
      'environmentally_sealed',
      'lp_ports',
    });
    final changeLog = ChangeLogRepository();
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');

    final written = await service.apply(catalogue: _catalogue, [
      (pair: pair, ticked: {'environmentally_sealed', 'lp_ports'}),
    ]);

    expect(written, 1);
    expect(curatedValues(await stored('dst')), {
      'environmentally_sealed': 1.0,
      'lp_ports': 4.0,
    });
    // What the set stores itself is not the review's to change.
    expect(curatedValues(await stored('set')), {'lp_ports': 5.0});
    expect((await stored('set')).catalogueId, _xtx.id);
    expect((await stored('dst')).catalogueId, isNull);
    await changeLog.settleAll();
    final operations = await db
        .customSelect('SELECT label FROM change_log_operations')
        .get();
    expect(operations.map((row) => row.data['label']), ['bulk_edit']);
  });

  test('Apply leaves a stage it takes nothing for unwritten', () async {
    await storeAssembly(set, [dst]);
    final pair = await pairOf('set');
    await db.customStatement(
      "UPDATE equipment SET updated_at = 1 WHERE id IN ('set', 'dst')",
    );

    await service.apply(catalogue: _catalogue, [(pair: pair, ticked: {})]);

    final stamps = {
      for (final row
          in await db
              .customSelect('SELECT id, updated_at FROM equipment')
              .get())
        row.read<String>('id'): row.read<int>('updated_at'),
    };
    expect((await stored('set')).catalogueId, _xtx.id);
    expect(stamps['dst'], 1);
    expect(stamps['set'], isNot(1));
  });

  test('a stage value changed since the list was built stays', () async {
    await storeAssembly(set, [dst]);
    final pair = await pairOf('set');
    await repo.updateEquipment(
      gearWith(
        'dst',
        EquipmentType.firstStage,
        brand: 'Apeks',
        model: 'DST',
        attrs: {'lp_ports': 3},
      ),
    );
    await service.apply(catalogue: _catalogue, [
      (pair: pair, ticked: {'lp_ports'}),
    ]);

    expect(curatedValues(await stored('dst')), {'lp_ports': 3.0});
  });

  test('a set whose first stage was swapped since is skipped', () async {
    await storeAssembly(set, [dst]);
    final pair = await pairOf('set');
    final other = gearWith('mk25', EquipmentType.firstStage);
    await repo.createEquipment(other);
    final part = (await components.getComponents('set')).single;
    await components.removeComponent(part.id);
    await components.addComponent(parentId: 'set', componentId: 'mk25');

    expect(
      await service.apply(catalogue: _catalogue, [
        (pair: pair, ticked: {'lp_ports'}),
      ]),
      0,
    );
    expect(curatedValues(await stored('mk25')), isEmpty);
    expect(curatedValues(await stored('dst')), isEmpty);
    expect((await stored('set')).catalogueId, isNull);
  });

  test('a regulator given its first stage since is skipped', () async {
    await storeAssembly(set, const []);
    final pair = await pairOf('set');
    await repo.createEquipment(dst);
    await components.addComponent(parentId: 'set', componentId: 'dst');

    expect(
      await service.apply(catalogue: _catalogue, [
        (pair: pair, ticked: {'environmentally_sealed'}),
      ]),
      0,
    );
    expect(curatedValues(await stored('set')), {'lp_ports': 5.0});
  });

  test(
    'a stage that is not the diver\'s own still counts as the set\'s',
    () async {
      await storeAssembly(set, [
        dst.copyWith(
          attributes: gearWith(
            'dst',
            EquipmentType.firstStage,
            attrs: {'lp_ports': 4},
          ).attributes,
        ),
      ]);

      final pair = (await listed(notMine: {'dst'})).single;

      expect(pair.firstStages.map((s) => s.id), ['dst']);
      // The stage has the record's port count, so only the seal is offered.
      expect(pair.offer.rows.map((r) => r.fieldName), {
        'environmentally_sealed',
      });
    },
  );

  test('No thanks turns down what the stage has empty', () async {
    await storeAssembly(set, [dst]);
    await repo.setCatalogueLink(
      'set',
      catalogueId: _xtx.id,
      answers: set.catalogueAnswers,
    );
    await service.noThanks(await pairOf('set'));

    expect((await stored('set')).catalogueAnswers.declined[_xtx.id], {
      'environmentally_sealed',
      'lp_ports',
    });
    expect((await listed()).map((p) => p.item.id), isNot(contains('set')));
  });

  test('a set and its stage in one Apply both end linked', () async {
    await storeAssembly(set, [dst]);
    final pairs = await listed();
    expect(pairs.map((p) => p.item.id), unorderedEquals(['set', 'dst']));
    final written = await service.apply(catalogue: _catalogue, [
      for (final pair in pairs)
        (
          pair: pair,
          ticked: {for (final row in pair.offer.rows) row.fieldName},
        ),
    ]);

    expect(written, 2);
    expect((await stored('set')).catalogueId, _xtx.id);
    expect((await stored('dst')).catalogueId, _dst.id);
    expect(curatedValues(await stored('dst')), {
      'environmentally_sealed': 1.0,
      'lp_ports': 4.0,
      'hp_ports': 2.0,
    });
  });
}
