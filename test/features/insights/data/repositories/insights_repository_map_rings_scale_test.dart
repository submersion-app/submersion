import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

import '../../../../helpers/test_database.dart';
import 'map_test_seed.dart';
import 'map_test_seed_buddies.dart';

/// The reads of the layers drawn around a site, on a long logbook: 15,000
/// dives at 2,000 sites with 1,500 buddies. Each must cost about what it
/// returns; the bound is wide on purpose, for a slow CI machine.
void main() {
  test('the ring and arrow reads stay quick on a 15,000-dive logbook with '
      '1,500 buddies', () async {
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
      final buddies = [
        for (var i = 0; i < 1500; i++)
          await seed.buddy('Buddy $i', diverId: me, excluded: i % 100 == 0),
      ];
      const points = ['north', 'east', 'south', 'west', 'variable', 'none'];
      for (var i = 0; i < 15000; i++) {
        final reads = i.isEven;
        final dive = await seed.dive(
          siteId: i % 50 == 0 ? null : sites[i % 2000],
          diverId: me,
          maxDepth: 5 + (i % 40).toDouble(),
          currentDirection: reads ? points[i % 6] : null,
          currentStrength: reads ? 'light' : null,
          windDirection: reads ? points[i % 5] : null,
          windSpeed: reads ? (i % 12).toDouble() : null,
          buddyText: i % 10 == 1 ? 'Someone $i' : null,
        );
        if (i % 10 == 1) continue;
        await seed.diveBuddy(dive, buddies[i % 1500]);
        await seed.diveBuddy(dive, buddies[(i * 7 + 1) % 1500]);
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

    for (final (name, filter) in const [
      ('everything', DiveFilterState()),
      ('a filter', DiveFilterState(minDepth: 20)),
    ]) {
      await quick(
        'months under $name',
        () async => (await repository.getMapSiteMonths(
          diverId: me,
          filter: filter,
        )).length,
      );
      await quick(
        'buddies under $name',
        () async => (await repository.getMapBuddies(
          diverId: me,
          filter: filter,
        )).textOnlyDives,
      );
      await quick(
        'currents under $name',
        () async => (await repository.getMapCurrents(
          diverId: me,
          filter: filter,
        )).bySite.length,
      );
      await quick(
        'winds under $name',
        () async => (await repository.getMapWinds(
          diverId: me,
          filter: filter,
        )).bySite.length,
      );
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
