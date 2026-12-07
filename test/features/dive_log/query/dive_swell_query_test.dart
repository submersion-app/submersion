import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/compiler/query_validator.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/syntax/query_parser.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/features/query/app_query_registry.dart';

import '../../../helpers/test_database.dart';
import 'dive_query_fixture.dart';

/// Issue #5197: swell is searchable, and a band pick matches a bound only
/// when its whole range does, as a visibility range does (issue #3226).
void main() {
  late AppDatabase db;
  setUp(() async {
    db = await setUpTestDatabase();
    await seedQueryFixture(db);
    await db.customStatement(
      'UPDATE dives SET swell_height = NULL, swell_min_meters = NULL, '
      'swell_max_meters = NULL',
    );
    for (final sql in [
      "UPDATE dives SET swell_height = 0.8 WHERE id = 'd1'",
      // Medium, Small, an imported range across an edge, and High.
      "UPDATE dives SET swell_min_meters = 0.5, swell_max_meters = 1.25 "
          "WHERE id = 'd2'",
      "UPDATE dives SET swell_min_meters = 0.1, swell_max_meters = 0.5 "
          "WHERE id = 'd3'",
      "UPDATE dives SET swell_min_meters = 0.3, swell_max_meters = 0.8 "
          "WHERE id = 'd4'",
      "UPDATE dives SET swell_min_meters = 1.25 WHERE id = 'd5'",
    ]) {
      await db.customStatement(sql);
    }
  });
  tearDown(tearDownTestDatabase);

  final dives = appQueryRegistry.entityFor(QuerySubject.dives);

  Future<Set<String>> run(QueryNode? node) async {
    expect(validateQuery(node, dives, appQueryRegistry), isEmpty);
    final q = compileQuery(node, dives, appQueryRegistry, rootAlias: 'd');
    final rows = await db
        .customSelect(
          'SELECT d.id FROM dives d WHERE d.diver_id = ? AND ${q.where}',
          variables: [
            const Variable<String>('me'),
            ...q.params.map((p) => Variable(p)),
          ],
        )
        .get();
    return rows.map((r) => r.read<String>('id')).toSet();
  }

  Future<Set<String>> ids(String text) {
    final parser = QueryParser(
      appQueryRegistry,
      dives,
      ParseContext(
        prefs: kMetricPrefs,
        now: DateTime(2026, 11, 9),
        names: const MapNameResolver({}),
      ),
    );
    final parsed = parser.parse(text);
    expect(parsed, isA<ParseOk>(), reason: '$parsed');
    return run((parsed as ParseOk).node);
  }

  test('at least a height: whole ranges only, an open top counts', () async {
    expect(await ids('swell >= 0.5'), {'d1', 'd2', 'd5'});
  });

  test('at most a height: a range needs its top under it', () async {
    expect(await ids('swell <= 0.5'), {'d3'});
    expect(await ids('swell <= 1.25'), {'d1', 'd2', 'd3', 'd4'});
  });

  test('none is a dive with no height and no range', () async {
    await db.customStatement(
      "UPDATE dives SET swell_min_meters = NULL WHERE id = 'd5'",
    );
    expect(await ids('swell:none'), {'d5'});
  });

  test('feet compare a band pick by its ends as shown', () async {
    final parser = QueryParser(
      appQueryRegistry,
      dives,
      ParseContext(
        prefs: const UnitPrefs(
          depth: DepthUnit.feet,
          temperature: TemperatureUnit.fahrenheit,
          pressure: PressureUnit.psi,
          weight: WeightUnit.pounds,
          volume: VolumeUnit.cubicFeet,
        ),
        now: DateTime(2026, 11, 9),
        names: const MapNameResolver({}),
      ),
    );
    Future<Set<String>> feet(String text) =>
        run((parser.parse(text) as ParseOk).node);
    // Small reads "0.3-1.6 ft" and Medium "1.6-4.1 ft", so a bound typed
    // as the caption shows it takes each band (0.5 m is 1.64 ft).
    expect(await feet('swell <= 1.6'), contains('d3'));
    expect(await feet('swell >= 1.6'), containsAll(['d2', 'd5']));
    // A between reads its ends the same way: Medium is 1.6 to 4.1 ft
    // though 1.25 m is 4.101 ft.
    expect(await feet('swell between 1.6 and 4.1'), contains('d2'));
    expect(await feet('swell between 0.3 and 1.6'), contains('d3'));
  });

  test('feet compare the height as shown', () async {
    final parser = QueryParser(
      appQueryRegistry,
      dives,
      ParseContext(
        prefs: const UnitPrefs(
          depth: DepthUnit.feet,
          temperature: TemperatureUnit.fahrenheit,
          pressure: PressureUnit.psi,
          weight: WeightUnit.pounds,
          volume: VolumeUnit.cubicFeet,
        ),
        now: DateTime(2026, 11, 9),
        names: const MapNameResolver({}),
      ),
    );
    // 0.8 m shows as 2.6 ft.
    final parsed = parser.parse('swell = 2.6') as ParseOk;
    expect(await run(parsed.node), {'d1'});
  });
}
