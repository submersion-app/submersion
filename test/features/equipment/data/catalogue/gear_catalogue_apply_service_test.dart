import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/equipment/data/catalogue/gear_catalogue_apply_service.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_pairing.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

import '../../../../helpers/test_database.dart';

/// The review list's writes (issue #5196): every Apply is one bulk change,
/// read against the item as stored now.
const _record = EquipmentCatalogueRecord(
  id: 'apeks-mtx-r',
  manufacturer: 'Apeks',
  model: 'MTX-R',
  type: EquipmentType.secondStage,
  attributes: {'cold_water_rated': true, 'dry_weight_kg': 0.2},
);

final _catalogue = EquipmentCatalogue(
  EquipmentCatalogueFile(
    format: 1,
    generatedAt: DateTime.utc(2026, 11, 29),
    records: const [_record],
  ),
);

EquipmentItem _item(String id, {String? link}) => EquipmentItem(
  id: id,
  name: 'Reg $id',
  type: EquipmentType.secondStage,
  brand: 'Apeks',
  model: 'MTX-R',
  catalogueId: link,
);

/// Fails the write of item 'b', the way a full disk would.
class _FailingRepository extends EquipmentRepository {
  @override
  Future<void> updateEquipment(
    EquipmentItem item, {
    bool notify = true,
    bool moveClocks = true,
  }) {
    if (item.id == 'b') throw StateError('disk full');
    return super.updateEquipment(item, notify: notify, moveClocks: moveClocks);
  }
}

Object? _value(EquipmentItem item, String key) =>
    item.attributes.where((a) => a.key == key).firstOrNull?.valueNum;

void main() {
  late AppDatabase db;
  late EquipmentRepository repo;
  late GearCatalogueApplyService service;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    repo = EquipmentRepository();
    service = GearCatalogueApplyService(repository: repo);
  });
  tearDown(tearDownTestDatabase);

  Future<GearCataloguePair> listed(EquipmentItem item) async {
    await repo.createEquipment(item);
    final stored = (await repo.getEquipmentById(item.id))!;
    return findGearCataloguePairs([stored], _catalogue).single;
  }

  test('apply links every requested item in one bulk change', () async {
    final a = await listed(_item('a'));
    final b = await listed(_item('b'));
    final changeLog = ChangeLogRepository();
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');
    final written = await service.apply(catalogue: _catalogue, [
      (pair: a, ticked: {'cold_water_rated', 'dry_weight_kg'}),
      (pair: b, ticked: {'cold_water_rated'}),
    ]);
    expect(written, 2);
    final storedA = (await repo.getEquipmentById('a'))!;
    final storedB = (await repo.getEquipmentById('b'))!;
    expect(
      (storedA.catalogueId, storedB.catalogueId),
      ('apeks-mtx-r', 'apeks-mtx-r'),
    );
    expect(_value(storedA, 'dry_weight_kg'), 0.2);
    expect(_value(storedB, 'dry_weight_kg'), isNull);
    expect(storedB.catalogueAnswers.declined['apeks-mtx-r'], {'dry_weight_kg'});
    await changeLog.settleAll();
    final operations = await db
        .customSelect('SELECT label FROM change_log_operations')
        .get();
    expect(operations.map((row) => row.data['label']), ['bulk_edit']);
  });

  group('a misspelled item (issue #5770)', () {
    const perdix = EquipmentCatalogueRecord(
      id: 'shearwater-perdix-2',
      manufacturer: 'Shearwater',
      model: 'Perdix 2',
      type: EquipmentType.computer,
    );
    final catalogue = EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 12, 23),
        records: const [perdix],
      ),
    );
    Future<EquipmentItem> applied(Set<String> ticked) async {
      await repo.createEquipment(
        const EquipmentItem(
          id: 'a',
          name: 'Computer',
          type: EquipmentType.computer,
          brand: 'Shearwatr',
          model: 'Perdx 2',
        ),
      );
      final stored = (await repo.getEquipmentById('a'))!;
      final pair = findGearCataloguePairs([stored], catalogue).single;
      expect(
        await service.apply(catalogue: catalogue, [
          (pair: pair, ticked: ticked),
        ]),
        1,
      );
      return (await repo.getEquipmentById('a'))!;
    }

    test('is linked with its spelling corrected', () async {
      final item = await applied({'brand', 'model'});
      expect((item.brand, item.model), ('Shearwater', 'Perdix 2'));
      expect(item.catalogueId, perdix.id);
    });

    test('is linked with its own spelling when the diver keeps it', () async {
      final item = await applied(const {});
      expect((item.brand, item.model), ('Shearwatr', 'Perdx 2'));
      expect(item.catalogueId, perdix.id);
      expect(catalogueIdAfterRename(item, catalogue), perdix.id);
      expect(findGearCataloguePairs([item], catalogue), isEmpty);
    });

    test('is linked to the model it misspells, not a shorter one', () async {
      const heated = EquipmentCatalogueRecord(
        id: 'santi-bz420x-heated',
        manufacturer: 'Santi',
        model: 'BZ420X Heated',
        type: EquipmentType.undersuit,
      );
      final suits = EquipmentCatalogue(
        EquipmentCatalogueFile(
          format: 1,
          generatedAt: DateTime.utc(2026, 12, 23),
          records: const [
            EquipmentCatalogueRecord(
              id: 'santi-bz420x',
              manufacturer: 'Santi',
              model: 'BZ420X',
              type: EquipmentType.undersuit,
            ),
            heated,
          ],
        ),
      );
      await repo.createEquipment(
        const EquipmentItem(
          id: 'a',
          name: 'Undersuit',
          type: EquipmentType.undersuit,
          brand: 'Santy',
          model: 'BZ420X Heatd',
        ),
      );
      final stored = (await repo.getEquipmentById('a'))!;
      final pair = findGearCataloguePairs([stored], suits).single;
      final applied = await service.apply(catalogue: suits, [
        (pair: pair, ticked: const {'brand', 'model'}),
      ]);
      expect(applied, 1);
      final item = (await repo.getEquipmentById('a'))!;
      expect((item.brand, item.model), ('Santi', 'BZ420X Heated'));
      expect(item.catalogueId, heated.id);
    });

    test('keeps its spelling without giving up the brand for good', () async {
      final kept = await applied(const {'model'});
      expect((kept.brand, kept.model), ('Shearwatr', 'Perdix 2'));
      // Later the diver clears the brand, and Save drops the link.
      final cleared = EquipmentItem(
        id: kept.id,
        name: kept.name,
        type: kept.type,
        model: kept.model,
        catalogueAnswers: kept.catalogueAnswers,
      );
      await repo.updateEquipment(cleared);
      await repo.setCatalogueLink(
        kept.id,
        catalogueId: null,
        answers: kept.catalogueAnswers,
      );
      final stored = (await repo.getEquipmentById(kept.id))!;
      final pair = findGearCataloguePairs([stored], catalogue).single;
      final ticked = {
        for (final row in pair.offer.rows)
          if (row.startTicked) row.fieldName,
      };
      expect(ticked, {'brand'});
      expect(
        await service.apply(catalogue: catalogue, [
          (pair: pair, ticked: ticked),
        ]),
        1,
      );
      expect((await repo.getEquipmentById(kept.id))!.brand, 'Shearwater');
    });
  });

  test('a value changed since listing is not overwritten', () async {
    final pair = await listed(_item('a'));
    final changed = (await repo.getEquipmentById('a'))!.copyWith(
      attributes: [
        EquipmentAttribute.curated(
          equipmentId: 'a',
          key: 'dry_weight_kg',
          valueNum: 0.4,
        ),
      ],
    );
    await repo.updateEquipment(changed);
    await service.apply(catalogue: _catalogue, [
      (pair: pair, ticked: {'dry_weight_kg'}),
    ]);
    final stored = (await repo.getEquipmentById('a'))!;
    expect(_value(stored, 'dry_weight_kg'), 0.4);
    expect(stored.catalogueId, 'apeks-mtx-r');
  });

  test('nothing is written for an item deleted since listing', () async {
    final pair = await listed(_item('a'));
    await repo.deleteEquipment('a');
    expect(
      await service.apply(catalogue: _catalogue, [
        (pair: pair, ticked: {'dry_weight_kg'}),
      ]),
      0,
    );
    expect(await repo.getEquipmentById('a'), isNull);
  });

  test('notSame records the answer', () async {
    final pair = await listed(_item('a'));
    await service.notSame(pair);
    final stored = (await repo.getEquipmentById('a'))!;
    expect(stored.catalogueAnswers.notSame, {'apeks-mtx-r'});
    expect(stored.catalogueId, isNull);
    expect(findGearCataloguePairs([stored], _catalogue), isEmpty);
  });

  test('noThanks declines the offered fields', () async {
    final pair = await listed(_item('a', link: 'apeks-mtx-r'));
    await service.noThanks(pair);
    final stored = (await repo.getEquipmentById('a'))!;
    expect(stored.catalogueAnswers.declined['apeks-mtx-r'], {
      'cold_water_rated',
      'dry_weight_kg',
    });
    expect(stored.catalogueId, 'apeks-mtx-r');
    expect(findGearCataloguePairs([stored], _catalogue), isEmpty);
  });

  test('an item linked elsewhere since listing is left as it is', () async {
    final pair = await listed(_item('a'));
    await repo.setCatalogueLink(
      'a',
      catalogueId: 'other-record',
      answers: pair.item.catalogueAnswers,
    );
    expect(
      await service.apply(catalogue: _catalogue, [
        (pair: pair, ticked: {'dry_weight_kg'}),
      ]),
      0,
    );
    final stored = (await repo.getEquipmentById('a'))!;
    expect(stored.catalogueId, 'other-record');
    expect(_value(stored, 'dry_weight_kg'), isNull);
  });

  test('a link the names would not show is not made', () async {
    // No brand: rule 2 pairs it by model, and leaving the brand unticked
    // would make a link no page shows and no Unlink can reach.
    final pair = await listed(
      const EquipmentItem(
        id: 'a',
        name: 'Reg a',
        type: EquipmentType.secondStage,
        model: 'MTX-R',
      ),
    );
    expect(pair.kind, GearPairKind.checkThese);
    expect(
      await service.apply(catalogue: _catalogue, [
        (pair: pair, ticked: {'dry_weight_kg'}),
      ]),
      0,
    );
    expect((await repo.getEquipmentById('a'))!.catalogueId, isNull);
  });

  test('a write that fails leaves the whole batch unwritten', () async {
    final a = await listed(_item('a'));
    final b = await listed(_item('b'));
    final failing = GearCatalogueApplyService(repository: _FailingRepository());
    await expectLater(
      failing.apply(catalogue: _catalogue, [
        (pair: a, ticked: {'dry_weight_kg'}),
        (pair: b, ticked: {'dry_weight_kg'}),
      ]),
      throwsStateError,
    );
    final stored = (await repo.getEquipmentById('a'))!;
    expect(stored.catalogueId, isNull);
    expect(_value(stored, 'dry_weight_kg'), isNull);
  });

  // Copilot review of #5204: a catalogue update while the page is open.
  test('a record changed since listing is not applied', () async {
    final pair = await listed(_item('a'));
    final updated = EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 11, 30),
        records: const [
          EquipmentCatalogueRecord(
            id: 'apeks-mtx-r',
            manufacturer: 'Apeks',
            model: 'MTX-R',
            type: EquipmentType.secondStage,
            attributes: {'cold_water_rated': true, 'dry_weight_kg': 0.25},
          ),
        ],
      ),
    );
    expect(
      await service.apply(catalogue: updated, [
        (pair: pair, ticked: {'dry_weight_kg'}),
      ]),
      0,
    );
    final stored = (await repo.getEquipmentById('a'))!;
    expect(stored.catalogueId, isNull);
    expect(_value(stored, 'dry_weight_kg'), isNull);
  });

  // Copilot review of #5204: an item unshared while the page is open. An
  // ownerless item is visible to no diver by id, as the gear list reads it.
  test('an item the diver can no longer see is left alone', () async {
    final pair = await listed(_item('a'));
    expect(
      await service.apply(catalogue: _catalogue, diverId: 'd2', [
        (pair: pair, ticked: {'dry_weight_kg'}),
      ]),
      0,
    );
    await service.notSame(pair, diverId: 'd2');
    await service.noThanks(pair, diverId: 'd2');
    final stored = (await repo.getEquipmentById('a'))!;
    expect(stored.catalogueId, isNull);
    expect(stored.catalogueAnswers.isEmpty, isTrue);
  });

  // Copilot review of #5204: a field filled while the sheet was open is not
  // declined, so it is offered again if it is ever cleared.
  test('noThanks declines only fields still empty now', () async {
    final pair = await listed(_item('a', link: 'apeks-mtx-r'));
    final filled = (await repo.getEquipmentById('a'))!.copyWith(
      attributes: [
        EquipmentAttribute.curated(
          equipmentId: 'a',
          key: 'cold_water_rated',
          valueNum: 1,
        ),
      ],
    );
    await repo.updateEquipment(filled);
    await service.noThanks(pair);
    final stored = (await repo.getEquipmentById('a'))!;
    expect(stored.catalogueAnswers.declined['apeks-mtx-r'], {'dry_weight_kg'});
  });

  // Copilot review of #5204: answers given elsewhere since listing win.
  test('an item answered elsewhere since listing is left as it is', () async {
    final pair = await listed(_item('a'));
    await repo.setCatalogueLink(
      'a',
      catalogueId: null,
      answers: pair.item.catalogueAnswers.withNotSame('apeks-mtx-r'),
    );
    expect(
      await service.apply(catalogue: _catalogue, [
        (pair: pair, ticked: {'dry_weight_kg'}),
      ]),
      0,
    );
    final stored = (await repo.getEquipmentById('a'))!;
    expect(stored.catalogueId, isNull);
    expect(_value(stored, 'dry_weight_kg'), isNull);
  });

  test('Not this model leaves a link made since listing', () async {
    final pair = await listed(_item('a'));
    await repo.setCatalogueLink(
      'a',
      catalogueId: 'apeks-mtx-r',
      answers: pair.item.catalogueAnswers,
    );
    await service.notSame(pair);
    final stored = (await repo.getEquipmentById('a'))!;
    expect(stored.catalogueId, 'apeks-mtx-r');
    expect(stored.catalogueAnswers.notSame, isEmpty);
  });

  test('No thanks leaves an item unlinked since listing', () async {
    final pair = await listed(_item('a', link: 'apeks-mtx-r'));
    await repo.setCatalogueLink(
      'a',
      catalogueId: null,
      answers: pair.item.catalogueAnswers,
    );
    await service.noThanks(pair);
    final stored = (await repo.getEquipmentById('a'))!;
    expect(stored.catalogueAnswers.declined, isEmpty);
  });

  group('what the diver saw (issue #5218)', () {
    final may = DateTime.utc(2026, 5, 1);

    /// Stored linked, with [weight] typed and the record's May weight of
    /// 0.25 kg remembered; the catalogue now says 0.2 kg.
    Future<GearCataloguePair> linkedPair(double weight) async {
      await repo.createEquipment(
        _item('a', link: _record.id).copyWith(
          attributes: [
            EquipmentAttribute.curated(
              equipmentId: 'a',
              key: 'dry_weight_kg',
              valueNum: weight,
            ),
          ],
        ),
      );
      await repo.setCatalogueLink(
        'a',
        catalogueId: _record.id,
        answers: EquipmentCatalogueAnswers.empty.withSeen(_record.id, may, {
          'brand': 'Apeks',
          'model': 'MTX-R',
          'dry_weight_kg': 0.25,
        }),
      );
      final stored = (await repo.getEquipmentById('a'))!;
      return GearCataloguePair(
        item: stored,
        record: _record,
        kind: GearPairKind.sameModel,
        offer: offerFor(stored, _record, catalogueDate: _catalogue.generatedAt),
      );
    }

    Map<String, Object>? seen(EquipmentItem item) =>
        item.catalogueAnswers.seen[_record.id]?.values;

    test('linking remembers every field', () async {
      final pair = await listed(_item('a'));
      await service.apply(catalogue: _catalogue, [
        (pair: pair, ticked: {'cold_water_rated'}),
      ]);
      final stored = (await repo.getEquipmentById('a'))!;
      expect(seen(stored), {
        'brand': 'Apeks',
        'model': 'MTX-R',
        'cold_water_rated': 1.0,
        'dry_weight_kg': 0.2,
      });
      expect(
        stored.catalogueAnswers.seen[_record.id]!.asOf,
        _catalogue.generatedAt,
      );
    });

    test('No thanks keeps the updates', () async {
      final pair = await linkedPair(0.25);
      expect(pair.offer.updates.single.startTicked, isTrue);
      await service.noThanks(pair);
      final stored = (await repo.getEquipmentById('a'))!;
      expect(_value(stored, 'dry_weight_kg'), 0.25);
      expect(seen(stored)!['dry_weight_kg'], 0.2);
      expect(stored.catalogueAnswers.declined[_record.id], {
        'cold_water_rated',
      });
    });

    test('the list leaves an unticked update unsettled', () async {
      final pair = await linkedPair(0.3);
      expect(pair.offer.updates.single.startTicked, isFalse);
      await service.apply(catalogue: _catalogue, settleUnticked: false, [
        (pair: pair, ticked: {'cold_water_rated'}),
      ]);
      final stored = (await repo.getEquipmentById('a'))!;
      expect(_value(stored, 'dry_weight_kg'), 0.3);
      expect(seen(stored)!['dry_weight_kg'], 0.25);
      expect(seen(stored)!['cold_water_rated'], 1.0);
    });

    test('Not this model forgets seen', () async {
      final pair = await linkedPair(0.25);
      await service.notSame(pair);
      final stored = (await repo.getEquipmentById('a'))!;
      expect(stored.catalogueId, isNull);
      expect(stored.catalogueAnswers.seen, isEmpty);
    });

    test('an unlink through the link write forgets seen', () async {
      await linkedPair(0.25);
      final stored = (await repo.getEquipmentById('a'))!;
      await repo.setCatalogueLink(
        'a',
        catalogueId: null,
        answers: stored.catalogueAnswers,
      );
      final after = (await repo.getEquipmentById('a'))!;
      expect(after.catalogueAnswers.seen, isEmpty);
    });
  });
}
