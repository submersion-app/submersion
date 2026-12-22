import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/compiler/query_validator.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/presentation/query_completions.dart';
import 'package:submersion/core/query/presentation/query_editor_context.dart';
import 'package:submersion/core/query/presentation/query_labels.dart';
import 'package:submersion/core/query/syntax/query_parser.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/features/query/app_query_registry.dart';

import '../../../helpers/test_database.dart';

/// A cylinder's role in a query (issue #5495), so a rule can tag a Nitrox
/// dive by its back gas and not by a stage or deco bottle.
///
/// nx: EAN32 back gas. airDeco: air back gas, EAN50 deco. sm: EAN32 on both
/// sidemount cylinders. argon: air back gas and an argon suit bottle.
void main() {
  late AppDatabase db;
  final now = DateTime(2026, 12, 7).millisecondsSinceEpoch;

  setUp(() async {
    db = await setUpTestDatabase();
    Future<void> dive(String id) => db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diveDateTime: Value(now),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    Future<void> tank(String diveId, int order, String role, double o2) => db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion(
            id: Value('$diveId-$order'),
            diveId: Value(diveId),
            tankRole: Value(role),
            o2Percent: Value(o2),
            hePercent: const Value(0.0),
            tankOrder: Value(order),
          ),
        );
    await dive('nx');
    await tank('nx', 0, 'backGas', 32);
    await dive('airDeco');
    await tank('airDeco', 0, 'backGas', 21);
    await tank('airDeco', 1, 'deco', 50);
    await dive('sm');
    await tank('sm', 0, 'sidemountLeft', 32);
    await tank('sm', 1, 'sidemountRight', 32);
    await dive('argon');
    await tank('argon', 0, 'backGas', 21);
    await tank('argon', 1, 'suitInflation', 21);
    await dive('future');
    await tank('future', 0, 'roleFromANewerApp', 32);
    await dive('blank');
    await tank('blank', 0, '', 32);
  });

  tearDown(tearDownTestDatabase);

  final dives = appQueryRegistry.entityFor(QuerySubject.dives);

  Future<Set<String>> ids(String text) async {
    final parsed = QueryParser(
      appQueryRegistry,
      dives,
      ParseContext(
        prefs: kMetricPrefs,
        now: DateTime(2026, 12, 7),
        names: const MapNameResolver({}),
      ),
    ).parse(text);
    expect(parsed, isA<ParseOk>(), reason: '$parsed');
    final node = (parsed as ParseOk).node;
    expect(validateQuery(node, dives, appQueryRegistry), isEmpty);
    final q = compileQuery(node, dives, appQueryRegistry, rootAlias: 'd');
    final rows = await db
        .customSelect(
          'SELECT d.id FROM dives d WHERE ${q.where}',
          variables: q.params.map((p) => Variable(p)).toList(),
        )
        .get();
    return rows.map((r) => r.read<String>('id')).toSet();
  }

  test('an O2 condition alone also matches a deco bottle', () async {
    expect(await ids('tanks.o2 > 21'), {
      'nx',
      'airDeco',
      'sm',
      'future',
      'blank',
    });
  });

  test('role and O2 together test the same cylinder', () async {
    expect(await ids('tanks[role = backGas and o2 > 21]'), {
      'nx',
      'future',
      'blank',
    });
  });

  // The role the app shows: TankRole.fromName reads an unknown or empty
  // role as back gas, and so does the tank configuration classifier.
  test('an unknown or empty role reads as back gas', () async {
    expect(await ids('tanks.role = backGas'), {
      'nx',
      'airDeco',
      'argon',
      'future',
      'blank',
    });
  });

  // The role is never unset, so `:none` could only ever match nothing.
  test('a role offers no is-set forms', () {
    final role = appQueryRegistry.entityFor(QuerySubject.tanks).field('role')!;
    expect(role.ops, {QueryOp.eq, QueryOp.neq, QueryOp.inList});
    for (final text in ['tanks.role:none', 'tanks.role:any']) {
      final parsed = QueryParser(
        appQueryRegistry,
        dives,
        ParseContext(
          prefs: kMetricPrefs,
          now: DateTime(2026, 12, 7),
          names: const MapNameResolver({}),
        ),
      ).parse(text);
      final refused =
          parsed is! ParseOk ||
          validateQuery(parsed.node, dives, appQueryRegistry).isNotEmpty;
      expect(refused, isTrue, reason: text);
    }
  });

  test('the Text tab suggests roles inside a cylinder group', () {
    final context = QueryEditorContext(
      registry: appQueryRegistry,
      root: dives,
      prefs: kMetricPrefs,
      names: const MapNameResolver({}),
      labels: const MapQueryLabels(),
      now: () => DateTime(2026, 12, 7),
    );
    List<String> offered(String text) =>
        completionsAt(text, text.length, context).map((c) => c.text).toList();
    expect(offered('tanks[role = st'), ['stage']);
    expect(offered('tanks[role in [backGas, si'), [
      'sidemountLeft',
      'sidemountRight',
    ]);
    expect(offered('tanks[role = backGas and o'), ['o2']);
  });

  test('a role list matches either role', () async {
    expect(
      await ids('tanks[role in [sidemountLeft, sidemountRight] and o2 > 21]'),
      {'sm'},
    );
  });

  test('a suit bottle is found by its role', () async {
    expect(await ids('tanks[role = suitInflation]'), {'argon'});
  });

  test('a deco bottle is found by its role', () async {
    expect(await ids('tanks.role = deco'), {'airDeco'});
  });
}
