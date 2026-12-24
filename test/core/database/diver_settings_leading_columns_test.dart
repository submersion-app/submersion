import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';

import '../../helpers/test_database.dart';

/// `DiverSettings` takes its leading columns from a mixin in its own file, to
/// keep the table library under the 800-line guard (issue #6133). These pin
/// what a fresh install's CREATE TABLE must keep from that move.
void main() {
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  test('diver_settings.diver_id still references divers', () async {
    // drift_dev resolves a mixin column's references() in the TABLE's
    // library. Without the Divers import there, it drops the constraint
    // without an error and the analyzer calls the import unused.
    final keys = await db
        .customSelect("PRAGMA foreign_key_list('diver_settings')")
        .get();

    expect(
      keys.map(
        (k) => (
          k.read<String>('table'),
          k.read<String>('from'),
          k.read<String>('to'),
        ),
      ),
      contains(('divers', 'diver_id', 'id')),
    );
  });

  test('the mixin columns still lead, in their declared order', () async {
    // drift_dev lists a mixin's columns before the class's own, so the
    // mixin may hold only the leading block, or the order would change.
    final names = [
      for (final column
          in await db.customSelect("PRAGMA table_info('diver_settings')").get())
        column.read<String>('name'),
    ];

    expect(names.take(3), ['id', 'diver_id', 'depth_unit']);
    expect(
      names.indexOf('safety_review_enabled'),
      greaterThan(names.indexOf('default_deco_stop_source')),
      reason:
          'the leading columns come before the first column declared in '
          'DiverSettings itself; another mixin may add its own in between',
    );
    expect(names.last, 'hlc');
  });
}
