import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_types/data/repositories/dive_type_repository.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/site_types/data/repositories/site_type_dive_type_repository.dart';
import 'package:submersion/features/site_types/data/repositories/site_type_repository.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';

import '../../../../helpers/test_database.dart';

/// The site type to dive type mapping stores only differences from the
/// name match (issue #2026).
void main() {
  late AppDatabase db;
  late SiteTypeDiveTypeRepository repository;
  late List<DiveTypeEntity> diveTypes;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = SiteTypeDiveTypeRepository();
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'One', 0, 0), ('d2', 'Two', 0, 0)",
    );
    diveTypes = await DiveTypeRepository().getAllDiveTypes(diverId: 'd1');
  });

  tearDown(tearDownTestDatabase);

  final epoch = DateTime(2026);
  SiteTypeEntity siteType(String id, String name) => SiteTypeEntity(
    id: id,
    name: name,
    isBuiltIn: true,
    createdAt: epoch,
    updatedAt: epoch,
  );
  final wreck = siteType('wreck', 'Wreck');
  final quarry = siteType('quarry', 'Quarry');

  Future<List<SiteTypeDiveTypeRow>> rows() =>
      db.select(db.siteTypeDiveTypes).get();

  test('ticking a pair the names do not match writes one linked row', () async {
    await repository.setMapping(
      diverId: 'd1',
      siteType: quarry,
      diveTypes: diveTypes,
      selectedDiveTypeIds: {'training'},
    );
    final all = await rows();
    expect(all, hasLength(1));
    expect(
      (all.single.siteTypeId, all.single.diveTypeId, all.single.linked),
      ('quarry', 'training', true),
    );
  });

  test('unticking a name match writes one unlinked row', () async {
    await repository.setMapping(
      diverId: 'd1',
      siteType: wreck,
      diveTypes: diveTypes,
      selectedDiveTypeIds: const {},
    );
    final all = await rows();
    expect(all, hasLength(1));
    expect((all.single.diveTypeId, all.single.linked), ('wreck', false));
  });

  // A row once written is kept and updated, never deleted, so a peer's
  // copy of the same pair settles against it by clock (sync applies the
  // table by its natural key; a tombstone could not reach the peer's id).
  test('ticking the name match again keeps its row, now agreeing', () async {
    for (final selected in [
      <String>{},
      {'wreck'},
    ]) {
      await repository.setMapping(
        diverId: 'd1',
        siteType: wreck,
        diveTypes: diveTypes,
        selectedDiveTypeIds: selected,
      );
    }
    final all = await rows();
    expect(all, hasLength(1));
    expect((all.single.diveTypeId, all.single.linked), ('wreck', true));
  });

  test('a mapping equal to the name match stores nothing', () async {
    await repository.setMapping(
      diverId: 'd1',
      siteType: wreck,
      diveTypes: diveTypes,
      selectedDiveTypeIds: {'wreck'},
    );
    expect(await rows(), isEmpty);
  });

  test('rows belong to their diver', () async {
    await repository.setMapping(
      diverId: 'd1',
      siteType: quarry,
      diveTypes: diveTypes,
      selectedDiveTypeIds: {'training'},
    );
    expect(await repository.getLinks('d1'), hasLength(1));
    expect(await repository.getLinks('d2'), isEmpty);
    expect(await repository.getLinks(null), isEmpty);
  });

  test('deleting a custom site type deletes its rows', () async {
    final custom = await SiteTypeRepository().createSiteType(
      SiteTypeEntity.create(id: '', name: 'Sump', diverId: 'd1'),
    );
    await repository.setMapping(
      diverId: 'd1',
      siteType: custom,
      diveTypes: diveTypes,
      selectedDiveTypeIds: {'cave'},
    );
    expect(await rows(), hasLength(1));
    await SiteTypeRepository().deleteSiteType(custom.id);
    expect(await rows(), isEmpty);
  });

  test('deleting a custom dive type deletes its rows', () async {
    final custom = await DiveTypeRepository().createDiveType(
      DiveTypeEntity.create(id: '', name: 'Quarry training', diverId: 'd1'),
    );
    await repository.setMapping(
      diverId: 'd1',
      siteType: quarry,
      diveTypes: [...diveTypes, custom],
      selectedDiveTypeIds: {custom.id},
    );
    expect(await rows(), hasLength(1));
    await DiveTypeRepository().deleteDiveType(custom.id);
    expect(await rows(), isEmpty);
  });

  test('an import keeps only pairs naming types this database has', () async {
    await repository.importLinks('d1', [
      (siteTypeId: 'quarry', diveTypeId: 'training', linked: true),
      (siteTypeId: 'never_imported_x1', diveTypeId: 'cave', linked: true),
      (siteTypeId: 'wreck', diveTypeId: 'never_imported_y2', linked: true),
    ]);
    final all = await rows();
    expect(all.map((r) => (r.siteTypeId, r.diveTypeId)), [
      ('quarry', 'training'),
    ]);
  });
}
