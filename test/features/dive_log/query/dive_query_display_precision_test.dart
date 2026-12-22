import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/compiler/query_validator.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/names/name_index.dart';
import 'package:submersion/core/query/syntax/query_parser.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/features/explore/domain/explore_compiler.dart';
import 'package:submersion/features/explore/domain/query_model.dart';
import 'package:submersion/features/query/app_query_registry.dart';

import '../../../helpers/test_database.dart';
import 'dive_query_fixture.dart';

/// Issue #4398: a typed number compares with the value as the app shows it,
/// rounded, not with the unrounded stored value. A dive stored at 8.26 m is
/// listed as 27.1 ft, so `depth < 27.1` must not find it.
void main() {
  late AppDatabase db;
  setUp(() async {
    db = await setUpTestDatabase();
    await seedQueryFixture(db);
    // Shown in feet to one decimal: d1 27.1, d2 27.0, d3 27.2; d5 stays
    // at 40 m (131.2 ft).
    await db.customStatement(
      "UPDATE dives SET max_depth = 8.26 WHERE id = 'd1'",
    );
    await db.customStatement(
      "UPDATE dives SET max_depth = 8.23 WHERE id = 'd2'",
    );
    await db.customStatement(
      "UPDATE dives SET max_depth = 8.29 WHERE id = 'd3'",
    );
    // Shown in pounds to one decimal: d2 12.0 (12.015 lb, the legacy
    // scalar), d5 12.1 (its weight row); d1 keeps 2 kg (4.4 lb).
    await db.customStatement(
      "UPDATE dives SET weight_amount = 5.45 WHERE id = 'd2'",
    );
    await db.customStatement(
      "UPDATE dive_weights SET amount_kg = 5.5 WHERE id = 'w5'",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<void> set(String sql) => db.customStatement(sql);

  final dives = appQueryRegistry.entityFor(QuerySubject.dives);
  const imperial = UnitPrefs(
    depth: DepthUnit.feet,
    temperature: TemperatureUnit.fahrenheit,
    pressure: PressureUnit.psi,
    weight: WeightUnit.pounds,
    volume: VolumeUnit.cubicFeet,
  );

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

  Future<Set<String>> ids(String text, {UnitPrefs prefs = imperial}) {
    final parser = QueryParser(
      appQueryRegistry,
      dives,
      ParseContext(
        prefs: prefs,
        now: DateTime(2026, 11, 9),
        names: const MapNameResolver({}),
      ),
    );
    final parsed = parser.parse(text);
    expect(parsed, isA<ParseOk>(), reason: '$parsed');
    return run((parsed as ParseOk).node);
  }

  /// A plain-word Explore clause ("deeper than 27.1 ft"), as the model
  /// hands it over, lowered and run the same way.
  Future<Set<String>> explore(
    String field,
    String op,
    Object value, {
    String? unit,
  }) {
    final compiled = ExploreCompiler.compile(
      ParsedQuery.fromJson({
        'schemaVersion': kQuerySchemaVersion,
        'subject': 'dives',
        'clauses': [
          {
            'field': field,
            'op': op,
            'value': value,
            'unit': ?unit,
            'text': field,
          },
        ],
      }),
      ExploreCompilerContext(
        units: imperial,
        names: NameIndex.empty,
        now: DateTime(2026, 11, 9),
      ),
    );
    expect(compiled.unplaced, isEmpty);
    return run(compiled.query);
  }

  test('strict bounds leave out a dive shown at the bound', () async {
    expect(await ids('depth < 27.1'), {'d2'}, reason: 'd1 shows 27.1 ft');
    expect(await ids('depth > 27.1'), {'d3', 'd5'});
    expect(await ids('weight > 12'), {'d5'}, reason: 'd2 shows 12.0 lb');
    expect(await ids('weight < 12.1'), {'d1', 'd2'});
  });

  test('inclusive bounds keep a dive shown at the bound', () async {
    expect(await ids('depth <= 27.1'), {'d1', 'd2'});
    expect(await ids('depth >= 27.1'), {'d1', 'd3', 'd5'});
    expect(await ids('weight >= 12'), {'d2', 'd5'});
    expect(await ids('weight <= 12'), {'d1', 'd2'});
  });

  test('equality finds every dive shown as the number', () async {
    expect(await ids('depth = 27.1'), {'d1'});
    expect(await ids('weight = 12'), {'d2'});
    expect(await ids('weight = 12lb'), {'d2'});
    expect(await ids('depth != 27.1'), {'d2', 'd3', 'd5'});
    expect(await ids('depth in [27.0, 27.2]'), {'d2', 'd3'});
  });

  test('between keeps both ends as shown', () async {
    expect(await ids('depth between 27.1 and 27.2'), {'d1', 'd3'});
  });

  test('a number finer than the display compares exactly', () async {
    expect(await ids('depth < 27.15'), {'d1', 'd2'});
    expect(await ids('depth > 27.15'), {'d3', 'd5'});
  });

  test('metric depth reads the same way', () async {
    // d1 at 8.26 m shows 8.3 m; d2 at 8.23 m shows 8.2 m.
    expect(await ids('depth < 8.3', prefs: kMetricPrefs), {'d2'});
    expect(await ids('depth = 8.3', prefs: kMetricPrefs), {'d1', 'd3'});
  });

  group('Explore reads a plain-word number the same way', () {
    test('more and less than are strict, as shown', () async {
      expect(await explore('depth', 'lt', 27.1), {'d2'});
      expect(await explore('depth', 'gt', 27.1), {'d3', 'd5'});
      expect(await explore('depth', 'gt', 27.1, unit: 'ft'), {'d3', 'd5'});
    });

    test('at least and at most take in the value as shown', () async {
      expect(await explore('depth', 'lte', 27.1), {'d1', 'd2'});
      expect(await explore('depth', 'gte', 27.1), {'d1', 'd3', 'd5'});
      expect(await explore('depth', 'between', [27.1, 27.2]), {'d1', 'd3'});
    });

    test('a number finer than the display compares exactly', () async {
      expect(await explore('depth', 'lt', 27.15), {'d1', 'd2'});
    });
  });

  test('a negative value rounds its tie away from zero, as shown', () async {
    // -1.25 C is shown as -1.3 C: toStringAsFixed rounds the tie away from
    // zero, so it belongs to -1.3 and not to -1.2.
    await set("UPDATE dives SET water_temp = -1.25 WHERE id = 'd4'");
    expect(await ids('waterTemp = -1.3', prefs: kMetricPrefs), {'d4'});
    expect(await ids('waterTemp = -1.2', prefs: kMetricPrefs), isEmpty);
    expect(await ids('waterTemp < -1.2', prefs: kMetricPrefs), {'d4'});
    expect(await ids('waterTemp > -1.3', prefs: kMetricPrefs), {
      'd1',
      'd3',
      'd5',
    });
    expect(await ids('waterTemp >= -1.3', prefs: kMetricPrefs), {
      'd1',
      'd3',
      'd4',
      'd5',
    });
  });

  test('visibility reads in the whole metres it is shown in', () async {
    // 26.6 m is listed as 27 m.
    await set("UPDATE dives SET visibility_meters = 26.6 WHERE id = 'd1'");
    expect(await ids('visibility = 27', prefs: kMetricPrefs), {'d1'});
    expect(await ids('visibility < 27', prefs: kMetricPrefs), isEmpty);
    expect(await ids('visibility <= 27', prefs: kMetricPrefs), {'d1'});
    expect(await ids('visibility > 26', prefs: kMetricPrefs), {'d1'});
  });

  // Issue #5214: under 2 a visibility is shown to a tenth, so a typed number
  // there compares at a tenth, and a typed 2 takes in only 1.95 m up.
  test('visibility under 2 reads at the tenth it is shown at', () async {
    await set(
      'UPDATE dives SET visibility_meters = NULL, '
      'visibility_min_meters = NULL, visibility_max_meters = NULL',
    );
    // Shown as 0.5, 1.4, 2, 2 and 1.9 m.
    await set("UPDATE dives SET visibility_meters = 0.5 WHERE id = 'd1'");
    await set("UPDATE dives SET visibility_meters = 1.4 WHERE id = 'd2'");
    await set("UPDATE dives SET visibility_meters = 1.97 WHERE id = 'd3'");
    await set("UPDATE dives SET visibility_meters = 2.4 WHERE id = 'd4'");
    await set("UPDATE dives SET visibility_meters = 1.9 WHERE id = 'd5'");
    Future<Set<String>> m(String text) => ids(text, prefs: kMetricPrefs);

    expect(await m('visibility < 1'), {'d1'});
    expect(await m('visibility = 1'), isEmpty);
    expect(await m('visibility = 0.5'), {'d1'});
    expect(await m('visibility = 2'), {'d3', 'd4'});
    expect(await m('visibility >= 2'), {'d3', 'd4'});
    expect(await m('visibility < 2'), {'d1', 'd2', 'd5'});
    expect(await m('visibility <= 1.9'), {'d1', 'd2', 'd5'});
    // Explore, in feet: d1 is shown as 1.6 ft, under 2 ft.
    expect(await explore('visibility', 'lt', 2), {'d1'});
    // Explore equality is the band shown as the number too: d2 at 0.4 m is
    // shown as 1.3 ft, so "exactly 1.6 ft" leaves it out (1.55 to 1.65 ft),
    // where a half-foot band either side would take it in.
    await set("UPDATE dives SET visibility_meters = 0.4 WHERE id = 'd2'");
    expect(await explore('visibility', 'eq', 1.6), {'d1'});
    expect(await explore('visibility', 'eq', 1.3), {'d2'});
    // d3 (6.46 ft) and d5 (6.23 ft) are both shown as 6 ft.
    expect(await explore('visibility', 'eq', 6), {'d3', 'd5'});
  });
}
