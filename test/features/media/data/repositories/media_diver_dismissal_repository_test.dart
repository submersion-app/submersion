import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/media/data/repositories/media_diver_dismissal_repository.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';

import '../../../../helpers/test_database.dart';
import 'species_photo_fixtures.dart';

/// "Don't ask about this one" on a found diver (issue #5887): a synced
/// record of the dismissed mark's box on its photo.
void main() {
  late MediaDiverDismissalRepository repository;
  AppDatabase db() => DatabaseService.instance.database;

  const box = IdentificationBox(x: 0.2, y: 0.1, width: 0.2, height: 0.6);

  Future<bool> isPending(String id) async => (await (db().select(
    db().syncRecords,
  )..where((t) => t.recordId.equals(id))).get()).isNotEmpty;

  setUp(() async {
    await setUpTestDatabase();
    repository = MediaDiverDismissalRepository();
    await insertTestDiver('A');
    await insertTestDive(id: 'd1', at: DateTime(2024, 1, 10), diverId: 'A');
    await insertTestMedia(id: 'p1', diveId: 'd1');
    await insertTestMedia(id: 'p2', diveId: 'd1');
  });

  tearDown(tearDownTestDatabase);

  test('a dismissal reads back on its photo only', () async {
    final added = await repository.add('p1', box);

    final found = await repository.forMedia('p1');
    expect(found.single.id, added.id);
    expect(found.single.box, box);
    expect(await repository.forMedia('p2'), isEmpty);
  });

  test('a dismissal is marked for sync', () async {
    final added = await repository.add('p1', box);

    expect(await isPending(added.id), isTrue);
  });

  test('a given id is kept, so devices can write the same one', () async {
    final added = await repository.add('p1', box, id: 'fixed');

    expect(added.id, 'fixed');
    expect((await repository.forMedia('p1')).single.id, 'fixed');
  });

  test('deleting the photo removes its dismissals', () async {
    await repository.add('p1', box);

    await (db().delete(db().media)..where((t) => t.id.equals('p1'))).go();

    expect(await repository.forMedia('p1'), isEmpty);
  });

  test('watch emits as dismissals are added', () async {
    final expectation = expectLater(
      repository.watch('p1').map((d) => d.length),
      emitsInOrder([0, 1]),
    );
    await Future<void>.delayed(Duration.zero);
    await repository.add('p1', box);
    await expectation;
  });
}
