import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/equipment/data/catalogue/gear_catalogue_seen_catch_up.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

import '../../../../helpers/test_database.dart';

/// The one-time catch-up (issue #5218): links made before catalogue values
/// were remembered get the catalogue's current values, so only a later
/// change is offered.
const _record = EquipmentCatalogueRecord(
  id: 'apeks-mtx-r',
  manufacturer: 'Apeks',
  model: 'MTX-R',
  type: EquipmentType.secondStage,
  attributes: {'dry_weight_kg': 0.25},
);

final _catalogue = EquipmentCatalogue(
  EquipmentCatalogueFile(
    format: 1,
    generatedAt: DateTime.utc(2026, 11, 29),
    records: const [_record],
  ),
);

void main() {
  late AppDatabase db;
  late EquipmentRepository repo;
  late GearCatalogueSeenCatchUp catchUp;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    repo = EquipmentRepository();
    catchUp = GearCatalogueSeenCatchUp(repository: repo);
  });
  tearDown(tearDownTestDatabase);

  Future<void> stored(
    String id, {
    String model = 'MTX-R',
    String? link = 'apeks-mtx-r',
    EquipmentCatalogueAnswers answers = EquipmentCatalogueAnswers.empty,
  }) async {
    await repo.createEquipment(
      EquipmentItem(
        id: id,
        name: 'Reg $id',
        type: EquipmentType.secondStage,
        brand: 'Apeks',
        model: model,
      ),
    );
    await repo.setCatalogueLink(id, catalogueId: link, answers: answers);
  }

  Future<EquipmentCatalogueAnswers> answersOf(String id) async =>
      (await repo.getEquipmentById(id))!.catalogueAnswers;

  test('seeds a link that has no seen', () async {
    await stored('a');
    expect(await catchUp.run(_catalogue), 1);
    final seen = (await answersOf('a')).seen[_record.id]!;
    expect(seen.asOf, DateTime.utc(2026, 11, 29));
    expect(seen.values, {
      'brand': 'Apeks',
      'model': 'MTX-R',
      'dry_weight_kg': 0.25,
    });
    // Once seeded there is nothing left to do.
    expect(await catchUp.run(_catalogue), 0);
  });

  test('leaves seen that exists', () async {
    final remembered = EquipmentCatalogueAnswers.empty.withSeen(
      _record.id,
      DateTime.utc(2026, 5, 1),
      {'dry_weight_kg': 0.2},
    );
    await stored('a', answers: remembered);
    expect(await catchUp.run(_catalogue), 0);
    expect(await answersOf('a'), remembered);
  });

  test('skips an item whose names left its record', () async {
    await stored('a', model: 'XTX50');
    await stored('b', link: null);
    expect(await catchUp.run(_catalogue), 0);
    expect((await answersOf('a')).seen, isEmpty);
    expect((await answersOf('b')).seen, isEmpty);
  });

  test('keeps the other answers', () async {
    await stored(
      'a',
      answers: EquipmentCatalogueAnswers.empty
          .withDeclined(_record.id, ['dry_weight_kg'])
          .withNotSame('apeks-xtx50'),
    );
    await catchUp.run(_catalogue);
    final answers = await answersOf('a');
    expect(answers.declined[_record.id], {'dry_weight_kg'});
    expect(answers.notSame, {'apeks-xtx50'});
    expect(answers.seen.keys, [_record.id]);
  });

  test('records no diver change', () async {
    await stored('a');
    final changeLog = ChangeLogRepository();
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');
    await db.customStatement('DELETE FROM change_log_events');
    await catchUp.run(_catalogue);
    await changeLog.settleAll();
    expect(
      await db.customSelect('SELECT id FROM change_log_operations').get(),
      isEmpty,
    );
    expect(
      await db.customSelect('SELECT id FROM change_log_events').get(),
      isEmpty,
    );
  });

  test('an item whose stored answers are not JSON is still seeded', () async {
    await stored('a');
    await db.customStatement(
      "UPDATE equipment SET catalogue_answers = 'not json' WHERE id = 'a'",
    );
    expect(await catchUp.run(_catalogue), 1);
    expect((await answersOf('a')).seen.keys, [_record.id]);
  });

  test('a link whose remembered entry is malformed is seeded again', () async {
    await stored('a');
    await db.customStatement(
      'UPDATE equipment SET catalogue_answers = '
      """'{"seen":{"apeks-mtx-r":{"at":"nope","v":{}}}}' WHERE id = 'a'""",
    );
    expect(await catchUp.run(_catalogue), 1);
    expect(
      (await answersOf('a')).seen[_record.id]!.asOf,
      DateTime.utc(2026, 11, 29),
    );
  });

  test('an edit made while it runs is still in the change log', () async {
    await stored('a');
    await repo.createEquipment(
      const EquipmentItem(
        id: 'mine',
        name: 'Mine',
        type: EquipmentType.secondStage,
      ),
    );
    final changeLog = ChangeLogRepository();
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');
    await db.customStatement('DELETE FROM change_log_events');
    final mine = (await repo.getEquipmentById('mine'))!;
    Future<void> edit = Future.value();
    final racing = _Racing(() {
      // The diver renames an item from another screen while the catch-up
      // writes: outside its zone, as an unrelated save is.
      edit = Zone.root.run(
        () => repo.updateEquipment(mine.copyWith(name: 'Mine renamed')),
      );
    });
    await GearCatalogueSeenCatchUp(repository: racing).run(_catalogue);
    await edit;
    await changeLog.settleAll();
    final events = await db
        .customSelect(
          "SELECT id FROM change_log_events WHERE record_id = 'mine'",
        )
        .get();
    expect(events, isNotEmpty);
  });
}

/// Calls [onFirstWrite] when the catch-up makes its first link write.
class _Racing extends EquipmentRepository {
  _Racing(this.onFirstWrite);

  final void Function() onFirstWrite;
  var _started = false;

  @override
  Future<void> setCatalogueLink(
    String id, {
    required String? catalogueId,
    required EquipmentCatalogueAnswers answers,
    bool notify = true,
  }) {
    if (!_started) {
      _started = true;
      onFirstWrite();
    }
    return super.setCatalogueLink(
      id,
      catalogueId: catalogueId,
      answers: answers,
      notify: notify,
    );
  }
}
