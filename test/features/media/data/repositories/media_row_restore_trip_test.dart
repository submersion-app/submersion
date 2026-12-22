import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_row_restore.dart';

import '../../../../helpers/test_database.dart';

/// An undone delete puts a photo back on its trip, or on none when the trip
/// was deleted since, as the link's SET NULL would have (issue #1746).
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      'INSERT INTO trips (id, name, start_date, end_date, created_at, '
      "updated_at) VALUES ('t1', 'Bonaire', 0, 1, 0, 0), "
      "('t2', 'Curacao', 0, 1, 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO media (id, file_path, file_type, created_at, updated_at, '
      "trip_id) VALUES ('m1', 'a', 'photo', 1, 1, 't1'), "
      "('m2', 'b', 'photo', 1, 1, 't2')",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<String?> tripOf(String id) async =>
      (await MediaRepository().getMediaById(id))?.tripId;

  test('a restored photo keeps a live trip and drops a deleted one', () async {
    final snapshot = await readMediaRows(db, ['m1', 'm2']);
    await MediaRepository().deleteMultipleMedia(['m1', 'm2']);
    await db.customStatement("DELETE FROM trips WHERE id = 't2'");

    await restoreMediaRows(db, SyncRepository(), snapshot, now: 10);

    expect(await tripOf('m1'), 't1');
    expect(await MediaRepository().getMediaById('m2'), isNotNull);
    expect(await tripOf('m2'), isNull);
  });
}
