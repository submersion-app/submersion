import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/expected_structure.dart';
import 'package:submersion/core/database/open_check/structure_check.dart';

import '../../../helpers/test_database.dart';

/// Launch skips the full open pass when the live structure matches the
/// expected one (issue #6053), so the expected one must name everything a
/// fresh database holds. A failure here means an index, trigger or raw table
/// was added without being listed.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = createTestDatabase();
    await db.customSelect('SELECT 1').get();
  });
  tearDown(() => db.close());

  test('a fresh database has no differences', () async {
    expect(await findStructureDifferences(db), isEmpty);
  });

  test('the raw lists name everything drift does not declare', () async {
    final live = await readStructure(db);
    String lines(Set<String> names) =>
        (names.toList()..sort()).map((n) => "  '$n',").join('\n');

    expect(
      live.indexes,
      kRawIndexes,
      reason: 'kRawIndexes should hold:\n${lines(live.indexes)}',
    );
    expect(
      live.triggers,
      kRawTriggers,
      reason: 'kRawTriggers should hold:\n${lines(live.triggers)}',
    );
    final declared = {for (final t in db.allTables) t.actualTableName};
    expect(
      live.tables.keys.toSet().difference(declared),
      kRawTables.keys.toSet(),
      reason: 'kRawTables should hold every table drift does not declare',
    );
  });

  test('nothing expected is also listed as a leftover', () {
    final expected = expectedStructure(db);
    final names = {
      for (final MapEntry(key: table, value: columns)
          in expected.tables.entries) ...{
        table,
        for (final column in columns.keys) '$table.$column',
      },
    };
    expect(names.intersection(kLeftoverStructure), isEmpty);
  });
}
