import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/compiler/query_validator.dart';
import 'package:submersion/core/query/domain/query_error_code.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/syntax/query_parser.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/features/query/app_query_registry.dart';

import '../../../helpers/test_database.dart';
import 'dive_query_fixture.dart';

/// Issue #5783: dives are found by altitude, their own else their site's,
/// in the diver's altitude unit.
void main() {
  late AppDatabase db;
  setUp(() async {
    db = await setUpTestDatabase();
    await seedQueryFixture(db);
    for (final sql in [
      'UPDATE dives SET altitude = NULL',
      'UPDATE dive_sites SET altitude = NULL',
      // d1 and d2 dive Salt Pier at 10 m, but d2 recorded its own 900 m.
      "UPDATE dive_sites SET altitude = 10 WHERE id = 's1'",
      "UPDATE dives SET altitude = 900 WHERE id = 'd2'",
      // d5 (mine) and d6 (another diver's) dive the Cenote at 850 m.
      "UPDATE dive_sites SET altitude = 850 WHERE id = 's3'",
    ]) {
      await db.customStatement(sql);
    }
  });
  tearDown(tearDownTestDatabase);

  final dives = appQueryRegistry.entityFor(QuerySubject.dives);
  const feetAltitude = UnitPrefs(
    depth: DepthUnit.meters,
    temperature: TemperatureUnit.celsius,
    pressure: PressureUnit.bar,
    weight: WeightUnit.kilograms,
    volume: VolumeUnit.liters,
    altitude: AltitudeUnit.feet,
  );
  const feetDepth = UnitPrefs(
    depth: DepthUnit.feet,
    temperature: TemperatureUnit.celsius,
    pressure: PressureUnit.bar,
    weight: WeightUnit.kilograms,
    volume: VolumeUnit.liters,
  );

  ParseResult parse(String text, UnitPrefs prefs) => QueryParser(
    appQueryRegistry,
    dives,
    ParseContext(
      prefs: prefs,
      now: DateTime(2026, 12, 19),
      names: const MapNameResolver({}),
    ),
  ).parse(text);

  Future<Set<String>> ids(String text, {UnitPrefs prefs = kMetricPrefs}) async {
    final parsed = parse(text, prefs);
    expect(parsed, isA<ParseOk>(), reason: '$parsed');
    final node = (parsed as ParseOk).node;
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

  test('a dive at a high site matches through the site', () async {
    expect(await ids('altitude >= 800'), {'d2', 'd5'});
  });

  test("a dive's own altitude wins over its site's", () async {
    expect(await ids('altitude < 800'), {'d1'});
  });

  test('a dive with no altitude anywhere is empty', () async {
    expect(await ids('altitude:none'), {'d3', 'd4'});
  });

  test('a bare number reads in the altitude unit', () async {
    expect(await ids('altitude >= 2625', prefs: feetAltitude), {'d2', 'd5'});
    expect(await ids('altitude >= 800m', prefs: feetAltitude), {'d2', 'd5'});
  });

  test('the depth unit does not change an altitude', () async {
    expect(await ids('altitude >= 800', prefs: feetDepth), {'d2', 'd5'});
  });

  test('a unit of another kind is refused', () {
    final parsed = parse('altitude > 30c', kMetricPrefs);
    expect(parsed, isA<ParseFailure>());
    expect(
      (parsed as ParseFailure).error.code,
      QueryErrorCode.wrongUnitForField,
    );
  });
}
