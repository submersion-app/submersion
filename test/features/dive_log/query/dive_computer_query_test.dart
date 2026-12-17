import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/compiler/query_validator.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/registry/query_entity.dart';
import 'package:submersion/core/query/syntax/query_parser.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/features/query/app_query_registry.dart';

import '../../../helpers/test_database.dart';

/// `computer` on dives counts every computer the dive shows (#5703): the
/// attributed one, a computer whose recording the dive carries, and
/// dive-computer gear on the dive.
void main() {
  late AppDatabase db;
  const now = 1735689600000;

  setUp(() async {
    db = await setUpTestDatabase();
    Future<void> sql(String s) => db.customStatement(s);
    await sql(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('me', 'Me', $now, $now)",
    );
    await sql(
      'INSERT INTO equipment (id, diver_id, name, type, created_at, '
      "updated_at) VALUES ('perdixGear', 'me', 'Shearwater Perdix 2', "
      "'computer', $now, $now), ('looseGear', 'me', 'Old wrist computer', "
      "'computer', $now, $now), ('fins', 'me', 'Fins', 'fins', $now, $now)",
    );
    await sql(
      'INSERT INTO dive_computers (id, diver_id, name, equipment_id, '
      "created_at, updated_at) VALUES ('perdix', 'me', 'Perdix 2', "
      "'perdixGear', $now, $now), ('teric', 'me', 'Teric', NULL, $now, $now)",
    );
    // attributed: computer_id. gearTwin: the Perdix's gear item only.
    // looseGear: a dive-computer item no registered computer owns.
    // secondary: Teric only as a recording source. recorded: Teric only
    // through a profile series. bare: fins only.
    // dangling: a computer_id whose row is gone.
    await sql(
      'INSERT INTO dives (id, diver_id, dive_date_time, computer_id, '
      "created_at, updated_at) VALUES "
      "('attributed', 'me', $now, 'perdix', $now, $now), "
      "('gearTwin', 'me', $now, NULL, $now, $now), "
      "('looseGear', 'me', $now, NULL, $now, $now), "
      "('secondary', 'me', $now, NULL, $now, $now), "
      "('recorded', 'me', $now, NULL, $now, $now), "
      "('bare', 'me', $now, NULL, $now, $now)",
    );
    await sql('PRAGMA foreign_keys = OFF');
    await sql(
      'INSERT INTO dives (id, diver_id, dive_date_time, computer_id, '
      "created_at, updated_at) VALUES "
      "('dangling', 'me', $now, 'gone', $now, $now)",
    );
    await sql('PRAGMA foreign_keys = ON');
    await sql(
      'INSERT INTO dive_equipment (dive_id, equipment_id) VALUES '
      "('gearTwin', 'perdixGear'), ('gearTwin', 'fins'), "
      "('looseGear', 'looseGear'), ('bare', 'fins')",
    );
    await sql(
      'INSERT INTO dive_data_sources (id, dive_id, computer_id, is_primary, '
      "imported_at, created_at) VALUES ('src', 'secondary', 'teric', 0, "
      '$now, $now)',
    );
    await sql(
      'INSERT INTO dive_profile_series (id, dive_id, computer_id, '
      'sample_count, start_timestamp, end_timestamp, max_depth, first_depth, '
      'last_depth, codec_version, samples, created_at, updated_at) VALUES '
      "('ps', 'recorded', 'teric', 0, 0, 0, 0, 0, 0, 1, X'', $now, $now)",
    );
    // Reef: only the loose-gear dive. Wall: only the bare dive.
    await sql(
      'INSERT INTO dive_sites (id, diver_id, name, created_at, updated_at) '
      "VALUES ('reef', 'me', 'Reef', $now, $now), "
      "('wall', 'me', 'Wall', $now, $now)",
    );
    await sql("UPDATE dives SET site_id = 'reef' WHERE id = 'looseGear'");
    await sql("UPDATE dives SET site_id = 'wall' WHERE id = 'bare'");
  });
  tearDown(tearDownTestDatabase);

  final dives = appQueryRegistry.entityFor(QuerySubject.dives);
  final parser = QueryParser(
    appQueryRegistry,
    dives,
    ParseContext(
      prefs: kMetricPrefs,
      now: DateTime(2026, 12, 13),
      names: const MapNameResolver({}),
    ),
  );

  Future<Set<String>> ids(String text, {QueryEntity? root}) async {
    final entity = root ?? dives;
    final parsed = QueryParser(
      appQueryRegistry,
      entity,
      ParseContext(
        prefs: kMetricPrefs,
        now: DateTime(2026, 12, 13),
        names: const MapNameResolver({}),
      ),
    ).parse(text);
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

  test('computer:none leaves out a dive whose gear holds a computer', () async {
    expect(await ids('computer:none'), {'bare', 'dangling'});
  });

  test('computer:any is the exact complement of computer:none', () async {
    expect(await ids('computer:any'), {
      'attributed',
      'gearTwin',
      'looseGear',
      'secondary',
      'recorded',
    });
  });

  test('a computer matches through its gear twin on the dive', () async {
    expect(await ids('computer.name = "Perdix 2"'), {'attributed', 'gearTwin'});
  });

  test('a computer matches a dive it recorded as a second source', () async {
    expect(await ids('computer.name = "Teric"'), {'secondary', 'recorded'});
  });

  test('a plain word finds a dive its computer recorded as a source', () async {
    expect(await ids('Teric'), {'secondary', 'recorded'});
  });

  test('a site reads dives.computer the way Dives reads computer', () async {
    final sites = appQueryRegistry.entityFor(QuerySubject.sites);
    expect(await ids('dives.computer:none', root: sites), {'wall'});
    expect(await ids('dives.computer:any', root: sites), {'reef'});
  });

  test('computer:none probes each source by its dive index', () async {
    final parsed = parser.parse('computer:none') as ParseOk;
    final q = compileQuery(
      parsed.node,
      dives,
      appQueryRegistry,
      rootAlias: 'd',
    );
    final plan = await db
        .customSelect(
          'EXPLAIN QUERY PLAN SELECT d.id FROM dives d WHERE ${q.where}',
          variables: [for (final p in q.params) Variable(p)],
        )
        .get();
    final lines = plan.map((r) => r.data['detail'].toString()).toList();
    // Every correlated subquery runs once per dive, so none may scan: each
    // probes an index. An uncorrelated list (the gear twins) runs once.
    final scans = [
      for (var i = 1; i < lines.length; i++)
        if (lines[i].startsWith('SCAN') &&
            lines[i - 1].startsWith('CORRELATED'))
          lines[i],
    ];
    expect(scans, isEmpty, reason: lines.join('\n'));
  });
}
