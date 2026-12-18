import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/unlogged_dive_start_time_repair.dart';

import '../../../helpers/test_database.dart';

/// Issue #5702. Most sync payloads and many imports name no dive; the
/// repair then has nothing to read, so it opens no transaction and no
/// suppression for them.
void main() {
  late AppDatabase db;

  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  test('no dives named opens no suppression', () async {
    // A lapsed lease, which a suppression opened and ended would clear.
    await db.customStatement(
      'UPDATE change_log_context SET suppressed_until = 1 WHERE id = 1',
    );

    expect(await repairDiveStartTimesUnlogged(db, diveIds: const []), 0);

    final row = await db
        .customSelect(
          'SELECT suppressed_until FROM change_log_context WHERE id = 1',
        )
        .getSingle();
    expect(row.read<int?>('suppressed_until'), 1);
  });
}
