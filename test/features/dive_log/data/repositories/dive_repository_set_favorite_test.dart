import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late DiveRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  test('setFavorite sets the flag explicitly', () async {
    final dive = await repository.createDive(
      Dive(id: '', dateTime: DateTime(2024, 3, 1, 9)),
    );

    await repository.setFavorite(dive.id, true);
    expect((await repository.getDiveById(dive.id))!.isFavorite, isTrue);

    await repository.setFavorite(dive.id, false);
    expect((await repository.getDiveById(dive.id))!.isFavorite, isFalse);
  });

  // A dive deleted while its page was open (a sync, say) must not leave a
  // sync record pointing at a row that does not exist (issue #5298).
  test('setFavorite on an unknown id leaves no pending sync record', () async {
    await repository.setFavorite('does-not-exist', true);

    final db = DatabaseService.instance.database;
    expect(await db.select(db.syncRecords).get(), isEmpty);
  });
}
