import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_water_types.dart';

import '../../../../helpers/test_database.dart';

/// Each selected dive's own water type and its site's (issue #5212), read
/// in chunks so a selection of thousands of dives stays under SQLite's
/// variable limit.
void main() {
  late AppDatabase db;

  setUp(() async => db = await setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  test('reads a selection larger than one chunk', () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion(
            id: const Value('lake'),
            name: const Value('Lake'),
            waterType: const Value('fresh'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    final ids = [for (var i = 0; i < 501; i++) 'dive-$i'];
    await db.batch((b) {
      for (final id in ids) {
        b.insert(
          db.dives,
          DivesCompanion(
            id: Value(id),
            diveDateTime: Value(now),
            // The last dive, alone in the second chunk, reads its site's.
            siteId: Value(id == 'dive-500' ? 'lake' : null),
            waterType: Value(id == 'dive-0' ? 'salt' : null),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
      }
    });

    final read = await readDiveWaterTypes(db, ids);

    expect(read, hasLength(501));
    expect(read['dive-0']!.effective, WaterType.salt);
    expect(read['dive-250']!.effective, isNull);
    expect(read['dive-500']!.own, isNull);
    expect(read['dive-500']!.effective, WaterType.fresh);
  });

  test('an unrecognised water type reads as none', () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('d1'),
            diveDateTime: Value(now),
            waterType: const Value('kelp'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    final read = await readDiveWaterTypes(db, ['d1', 'missing']);
    expect(read.keys, ['d1']);
    expect(read['d1']!.effective, isNull);
  });
}
