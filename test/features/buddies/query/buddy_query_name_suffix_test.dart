import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/compiler/query_validator.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/syntax/query_parser.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/features/query/app_query_registry.dart';

import '../../../helpers/test_database.dart';

/// Text search finds a buddy, and a dive with that buddy, by the buddy's
/// name suffix (issue #5795).
void main() {
  late AppDatabase db;
  const now = 1735689600000;

  setUp(() async {
    db = await setUpTestDatabase();
    Future<void> sql(String s) => db.customStatement(s);
    await sql(
      'INSERT INTO buddies (id, name, name_suffix, created_at, updated_at) '
      "VALUES ('eg', 'Test Buddy', 'Égypt', $now, $now), "
      "('mx', 'Test Buddy', 'Mexico', $now, $now)",
    );
    await sql(
      'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
      "VALUES ('d1', $now, $now, $now), ('d2', $now, $now, $now)",
    );
    await sql(
      'INSERT INTO dive_buddies (id, dive_id, buddy_id, created_at) '
      "VALUES ('db1', 'd1', 'eg', $now), ('db2', 'd2', 'mx', $now)",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<Set<String>> ids(QuerySubject subject, String text) async {
    final entity = appQueryRegistry.entityFor(subject);
    final parser = QueryParser(
      appQueryRegistry,
      entity,
      ParseContext(
        prefs: kMetricPrefs,
        now: DateTime(2026, 9, 28),
        names: const MapNameResolver({}),
      ),
    );
    final parsed = parser.parse(text);
    expect(parsed, isA<ParseOk>(), reason: '$parsed');
    final node = (parsed as ParseOk).node;
    expect(validateQuery(node, entity, appQueryRegistry), isEmpty);
    final q = compileQuery(node, entity, appQueryRegistry);
    final rows = await db
        .customSelect(
          q.idSubquery(),
          variables: [for (final p in q.params) Variable(p)],
        )
        .get();
    return rows.map((r) => r.read<String>('id')).toSet();
  }

  test('buddy text search matches the suffix, accent-folded', () async {
    expect(await ids(QuerySubject.buddies, '"egypt"'), {'eg'});
  });

  test('dive text search matches a buddy suffix', () async {
    expect(await ids(QuerySubject.dives, '"mexico"'), {'d2'});
  });
}
