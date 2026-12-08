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

/// A dive's gas class from its bottom gas (issue #5510): the `gas` field and
/// the `air`, `nitrox` and `trimix` words find the same dives.
///
/// air: air back gas, EAN50 deco. nx: EAN32 back gas. tx: 21/35 with EAN50
/// and oxygen. suit: an argon suit bottle only.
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
    Future<void> tank(
      String diveId,
      int order,
      String role,
      double o2, [
      double he = 0,
    ]) => db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion(
            id: Value('$diveId-$order'),
            diveId: Value(diveId),
            tankRole: Value(role),
            o2Percent: Value(o2),
            hePercent: Value(he),
            tankOrder: Value(order),
          ),
        );
    await dive('air');
    await tank('air', 0, 'backGas', 21);
    await tank('air', 1, 'deco', 50);
    await dive('nx');
    await tank('nx', 0, 'backGas', 32);
    await dive('tx');
    await tank('tx', 0, 'backGas', 21, 35);
    await tank('tx', 1, 'deco', 50);
    await tank('tx', 2, 'deco', 100);
    await dive('suit');
    await tank('suit', 0, 'suitInflation', 0);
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

  test('gas = nitrox is the EAN32 dive alone, not the deco bottles', () async {
    expect(await ids('gas = nitrox'), {'nx'});
  });

  test('gas = air is the air dive with an EAN50 deco bottle', () async {
    expect(await ids('gas = air'), {'air'});
  });

  test('gas = trimix is the trimix dive', () async {
    expect(await ids('gas = trimix'), {'tx'});
  });

  test('the gas words find what the gas field finds', () async {
    for (final word in ['air', 'nitrox', 'trimix']) {
      expect(await ids(word), await ids('gas = $word'), reason: word);
    }
  });

  test('a dive no cylinder can name has no gas', () async {
    expect(await ids('gas:none'), {'suit'});
  });
}
