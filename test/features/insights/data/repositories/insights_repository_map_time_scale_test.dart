import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

import '../../../../helpers/test_database.dart';
import 'map_test_seed.dart';

/// The time slider's and the comparison's reads on a long logbook: 15,000
/// dives at 2,000 sites. Each must cost about what it returns; the bound is
/// wide on purpose, for a slow CI machine.
void main() {
  test('the day counts and the comparison stay quick on a 15,000-dive '
      'logbook', () async {
    final db = await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    final repository = InsightsRepository();
    final seed = MapTestSeed(db);
    late String me;
    await db.transaction(() async {
      me = await seed.diver();
      final sites = [
        for (var i = 0; i < 2000; i++)
          await seed.site(
            diverId: me,
            lat: -60 + (i % 120).toDouble(),
            lon: -179 + (i % 358).toDouble(),
          ),
      ];
      final start = DateTime.utc(1995, 1, 1, 9);
      for (var i = 0; i < 15000; i++) {
        await seed.dive(
          siteId: i % 50 == 0 ? null : sites[i % 2000],
          diverId: me,
          at: start.add(Duration(hours: 18 * i)),
          maxDepth: 5 + (i % 40).toDouble(),
        );
      }
    });

    Future<void> quick(String what, Future<int> Function() read) async {
      final watch = Stopwatch()..start();
      final rows = await read();
      watch.stop();
      expect(rows, greaterThan(0), reason: '$what read nothing');
      expect(
        watch.elapsedMilliseconds,
        lessThan(1000),
        reason: '$what took ${watch.elapsedMilliseconds} ms for $rows rows',
      );
    }

    const deep = DiveFilterState(minDepth: 30);
    const shallow = DiveFilterState(maxDepth: 15);
    for (final (name, filter) in const [
      ('everything', DiveFilterState()),
      ('a filter', deep),
    ]) {
      await quick(
        'days under $name',
        () async => (await repository.getMapDiveDayCounts(
          diverId: me,
          filter: filter,
        )).length,
      );
      await quick(
        '$name against another group',
        () async => (await repository.getSiteMapCompare(
          diverId: me,
          first: filter,
          second: shallow,
        )).length,
      );
    }
  });
}
