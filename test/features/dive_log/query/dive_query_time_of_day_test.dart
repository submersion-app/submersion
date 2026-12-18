import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/compiler/query_validator.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/syntax/query_parser.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/query/app_query_registry.dart';

import '../../../helpers/test_database.dart';

/// Issue #5623: the `timeOfDay` field buckets a dive by sunrise and sunset at
/// its site, as Insights > Time Patterns does, so a rule or an agent's query
/// can find the dusk and night dives the chart shows.
///
/// Bonaire on 1 March 2025: sunrise near 06:49, sunset near 18:42.
void main() {
  late AppDatabase db;

  int clock(int hour, int minute, {int day = 1}) =>
      DateTime.utc(2025, 3, day, hour, minute).millisecondsSinceEpoch;

  Future<void> dive(
    String id, {
    required int start,
    int? exit,
    int? bottomTime,
    String? siteId,
  }) => db
      .into(db.dives)
      .insert(
        DivesCompanion(
          id: Value(id),
          diveDateTime: Value(start),
          entryTime: Value(start),
          exitTime: Value(exit),
          bottomTime: Value(bottomTime),
          siteId: Value(siteId),
          createdAt: const Value(0),
          updatedAt: const Value(0),
        ),
      );

  setUp(() async {
    db = await setUpTestDatabase();
    await db
        .into(db.diveSites)
        .insert(
          const DiveSitesCompanion(
            id: Value('bonaire'),
            name: Value('bonaire'),
            latitude: Value(12.15),
            longitude: Value(-68.27),
            createdAt: Value(0),
            updatedAt: Value(0),
          ),
        );
    await db
        .into(db.diveSites)
        .insert(
          const DiveSitesCompanion(
            id: Value('unplaced'),
            name: Value('unplaced'),
            createdAt: Value(0),
            updatedAt: Value(0),
          ),
        );
    // Each placed dive lands in another bucket on the 06:00 / 18:00 fallback.
    await dive(
      'dawn',
      start: clock(6, 20),
      exit: clock(7, 10),
      siteId: 'bonaire',
    );
    await dive(
      'still-night',
      start: clock(6, 5),
      exit: clock(6, 35),
      siteId: 'bonaire',
    );
    await dive(
      'morning',
      start: clock(9, 0),
      exit: clock(9, 50),
      siteId: 'bonaire',
    );
    await dive(
      'still-afternoon',
      start: clock(18, 5),
      exit: clock(18, 30),
      siteId: 'bonaire',
    );
    await dive(
      'dusk',
      start: clock(18, 10),
      exit: clock(19, 0),
      siteId: 'bonaire',
    );
    // No exit time: the bottom time, stored in seconds, ends it.
    await dive(
      'dusk-by-duration',
      start: clock(18, 20),
      bottomTime: 50 * 60,
      siteId: 'bonaire',
    );
    // A site without coordinates and no site at all take 06:00 / 18:00.
    await dive(
      'fallback-night',
      start: clock(18, 5),
      exit: clock(18, 40),
      siteId: 'unplaced',
    );
    await dive('no-site-night', start: clock(21, 0), exit: clock(21, 45));
  });

  tearDown(tearDownTestDatabase);

  final dives = appQueryRegistry.entityFor(QuerySubject.dives);

  Future<Set<String>> ids(String text) async {
    final parsed = QueryParser(
      appQueryRegistry,
      dives,
      ParseContext(
        prefs: kMetricPrefs,
        now: DateTime(2026, 12, 12),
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

  test('timeOfDay = night uses the sunset at the site', () async {
    expect(await ids('timeOfDay = night'), {
      'still-night',
      'fallback-night',
      'no-site-night',
    });
  });

  test('timeOfDay = dusk crosses sunset, by exit or by duration', () async {
    expect(await ids('timeOfDay = dusk'), {'dusk', 'dusk-by-duration'});
  });

  test('the other buckets', () async {
    expect(await ids('timeOfDay = dawn'), {'dawn'});
    expect(await ids('timeOfDay = morning'), {'morning'});
    expect(await ids('timeOfDay = afternoon'), {'still-afternoon'});
  });

  test('a rule condition for dusk and night dives', () async {
    expect(await ids('timeOfDay in [dusk, night]'), {
      'dusk',
      'dusk-by-duration',
      'still-night',
      'fallback-night',
      'no-site-night',
    });
  });

  test('every dive with a date has a time of day', () async {
    expect(await ids('timeOfDay is empty'), isEmpty);
  });

  test('the field finds the dives the Time Patterns chart counts', () async {
    final chart = await InsightsRepository().getDivesByTimeOfDay();
    for (final MapEntry(key: label, value: chartIds)
        in chart.diveIdsByBucket.entries) {
      expect(
        await ids('timeOfDay = ${label.toLowerCase()}'),
        chartIds.toSet(),
        reason: label,
      );
    }
  });
}
