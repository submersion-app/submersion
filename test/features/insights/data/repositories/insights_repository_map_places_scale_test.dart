import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

import '../../../../helpers/test_database.dart';
import 'map_test_seed.dart';

/// The places reads on a long logbook with a large site library: 15,000
/// dives, 6,000 sites, 1,500 wishes, 3,000 landmarks and 8,000 gas fills.
///
/// Each read must cost about what it returns. A lookup that walks every
/// dive of the diver once per site (or every wish once per site) is correct
/// on a small log and takes seconds on this one, with the database busy
/// throughout. The bound is wide on purpose: a good plan answers in tens of
/// milliseconds, a per-site scan in several seconds.
void main() {
  test('the places reads stay quick on a 15,000-dive logbook with a '
      '6,000-site library', () async {
    final db = await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    final repository = InsightsRepository();
    final seed = MapTestSeed(db);
    late String me;
    await db.transaction(() async {
      me = await seed.diver();
      final sites = [
        for (var i = 0; i < 6000; i++)
          await seed.site(
            diverId: me,
            lat: -60 + (i % 120).toDouble(),
            lon: -179 + (i % 358).toDouble(),
          ),
      ];
      final centres = [
        for (var i = 0; i < 20; i++) await seed.diveCentre(diverId: me),
      ];
      final trips = [
        for (var i = 0; i < 500; i++) await seed.trip(diverId: me),
      ];
      // Every dive at one of the first 2,000 sites: 4,000 stay undived.
      for (var i = 0; i < 15000; i++) {
        await seed.dive(
          siteId: sites[i % 2000],
          diverId: me,
          maxDepth: 5 + (i % 40).toDouble(),
          tripId: trips[i % 500],
          diveCenterId: centres[i % 20],
        );
      }
      for (var i = 0; i < 3000; i++) {
        await seed.feature(sites[i * 2]);
      }
      for (var i = 0; i < 1500; i++) {
        await seed.wish(trips[i % 500], sites[2000 + i]);
      }
      for (var i = 0; i < 500; i++) {
        final slot = await seed.tripCylinder(trips[i]);
        for (var k = 0; k < 16; k++) {
          await seed.fill(slot, centreId: centres[(i + k) % 20], o2: 32);
        }
      }
    });

    const deep = DiveFilterState(minDepth: 20);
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

    await quick(
      'sites not dived',
      () async =>
          (await repository.getMapUndivedSites(diverId: me)).sites.length,
    );
    await quick(
      'the sites chambers are measured from',
      () async => (await repository.getMapChamberSites(diverId: me)).length,
    );
    await quick(
      'wishes',
      () async => (await repository.getMapWishes(diverId: me)).sites.length,
    );
    await quick(
      'landmarks',
      () async =>
          (await repository.getMapLandmarks(diverId: me)).landmarks.length,
    );
    await quick(
      'landmarks under a filter',
      () async => (await repository.getMapLandmarks(
        diverId: me,
        filter: deep,
      )).landmarks.length,
    );
    await quick(
      'dive centers under a filter',
      () async => (await repository.getMapDiveCentres(
        diverId: me,
        filter: deep,
      )).centres.length,
    );
  }, timeout: const Timeout(Duration(minutes: 3)));
}
