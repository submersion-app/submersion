import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';

import '../../../helpers/test_database.dart';

/// A peer's trip tombstone takes the trip link off the photos on that trip
/// itself (issue #1746). Since v433 the link is a media_owner_links row
/// (issue #5272), and foreign keys are off here, as on an upgraded database,
/// so without this a photo the peer never saw keeps naming a deleted trip:
/// hidden from every profile and never swept.
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    // The upgraded database: nothing clears trip_id when the trip goes.
    await db.customStatement('PRAGMA foreign_keys = OFF');
    for (final id in ['t1', 't2']) {
      await db
          .into(db.trips)
          .insert(
            TripsCompanion.insert(
              id: id,
              name: 'Red Sea $id',
              startDate: const Value(1000),
              endDate: const Value(2000),
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
    }
    await db.customStatement(
      'INSERT INTO media (id, file_path, file_type, trip_id, created_at, '
      "updated_at) VALUES ('dinner', 'a', 'photo', 't1', 0, 0), "
      "('other', 'b', 'photo', 't2', 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  // A trip link is a media_owner_links row since v433 (issue #5272): the
  // insert above folds each trip_id into one.
  Future<String?> tripOf(String id) async =>
      (await db
              .customSelect(
                'SELECT trip_id FROM media_owner_links '
                'WHERE media_id = ? AND trip_id IS NOT NULL',
                variables: [Variable.withString(id)],
              )
              .getSingleOrNull())
          ?.read<String?>('trip_id');

  test('applying a trip deletion clears the trip link of its photos', () async {
    expect(await tripOf('dinner'), 't1');

    await serializer.deleteRecord('trips', 't1');

    expect(await serializer.fetchRecord('trips', 't1'), isNull);
    expect(await tripOf('dinner'), isNull);
    // Linked to nothing now, so the orphan sweep takes it, as it would
    // after SET NULL.
    expect(
      await MediaRepository().getSweepableOrphanIds(
        olderThan: DateTime.utc(2100),
      ),
      contains('dinner'),
    );
  });

  test('a photo on another trip keeps its link', () async {
    await serializer.deleteRecord('trips', 't1');

    expect(await tripOf('other'), 't2');
  });
}
