import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/trip_site_wish_identity.dart';
import 'package:submersion/core/services/sync/replaced_wish_ids.dart';

import '../../../helpers/test_database.dart';

/// The ids of dropped wish copies this device remembers (issue #6119).
void main() {
  late AppDatabase db;
  late ReplacedWishIds replaced;

  setUp(() async {
    db = await setUpTestDatabase();
    replaced = ReplacedWishIds(db);
  });

  tearDown(tearDownTestDatabase);

  test('ids add up over several syncs', () async {
    expect(await replaced.load(), isEmpty);
    await replaced.add({'old-1': 'shared-1'});
    await replaced.add({'old-2': 'shared-2'});
    await replaced.add(const {});

    expect(await replaced.load(), {'old-1': 'shared-1', 'old-2': 'shared-2'});
  });

  for (final stored in ['{"old-1":', '["old-1"]', '{"old-1": 1}']) {
    test('an unreadable value ($stored) does not stop a sync, and gives way '
        'to the next id', () async {
      await db
          .into(db.settings)
          .insert(
            SettingsCompanion.insert(
              key: replacedWishIdsSettingsKey,
              value: Value(stored),
              updatedAt: 1,
            ),
          );

      expect(await replaced.load(), isEmpty);
      await replaced.add({'old-2': 'shared-2'});
      expect(await replaced.load(), {'old-2': 'shared-2'});
    });
  }
}
