import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_ring_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';

import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';
import '../../data/repositories/map_test_seed_buddies.dart';
import 'map_diver_guard_cases.dart';

/// The Seasons and Buddies layers' providers, over the real repository
/// (issue #6412). Widget tests override them with fixtures, so this is
/// where their own wiring runs.
void main() {
  runDiverGuardCases<MapSeasons>(
    'seasons',
    raw: mapSeasonsProvider,
    shown: mapSeasonsShownProvider,
    fixture: (diver) =>
        MapSeasons(diverId: diver, bySite: {'s': List.filled(12, 1)}),
    sitesOf: (data) => data.bySite.keys.toSet(),
  );
  runDiverGuardCases<MapBuddies>(
    'buddies',
    raw: mapBuddiesProvider,
    shown: mapBuddiesShownProvider,
    fixture: (diver) => MapBuddies(
      diverId: diver,
      buddies: const [],
      bySite: const {'s': MapBuddySite(noBuddy: 1, dives: 1)},
    ),
    sitesOf: (data) => data.bySite.keys.toSet(),
  );

  group('the picked buddy', () {
    late MapTestSeed seed;
    setUp(() async => seed = MapTestSeed(await setUpTestDatabase()));
    tearDown(tearDownTestDatabase);

    test('reads as all buddies while the filter leaves them out, and '
        'returns when they do', () async {
      final me = await seed.diver();
      final site = await seed.site(diverId: me);
      final kim = await seed.buddy('Kim', diverId: me);
      await seed.diveBuddy(
        await seed.dive(siteId: site, diverId: me, maxDepth: 10),
        kim,
      );
      await seed.dive(siteId: site, diverId: me, maxDepth: 30);
      final container = await ringContainer(me);
      final sub = container.listen(mapBuddyPickedProvider, (_, _) {});
      addTearDown(sub.close);
      String? picked() => container.read(mapBuddyPickedProvider);

      container.read(mapBuddyChoiceProvider.notifier).state = kim;
      expect(await settleTo(picked, kim), kim);

      final filter = container.read(insightsFilterProvider.notifier);
      filter.state = const DiveFilterState(minDepth: 20);
      expect(await settleTo(picked, null), isNull);
      filter.state = const DiveFilterState();
      expect(await settleTo(picked, kim), kim);
    });

    test('stays picked through a stretch of time without them, with the '
        "whole track's buddies in the picker", () async {
      final me = await seed.diver();
      final site = await seed.site(diverId: me);
      final kim = await seed.buddy('Kim', diverId: me);
      final lou = await seed.buddy('Lou', diverId: me);
      for (final (buddy, year) in [(kim, 2019), (kim, 2020), (lou, 2023)]) {
        await seed.diveBuddy(
          await seed.dive(
            siteId: site,
            diverId: me,
            at: DateTime.utc(year, 5, 1, 9),
          ),
          buddy,
        );
      }
      final container = await ringContainer(me);
      final sub = container.listen(mapBuddyPickedProvider, (_, _) {});
      addTearDown(sub.close);
      container.read(mapBuddyChoiceProvider.notifier).state = kim;
      expect(
        await settleTo(() => container.read(mapBuddyPickedProvider), kim),
        kim,
      );

      container.read(insightsMapTimeRangeProvider.notifier).state =
          MapTimeRange(DateTime.utc(2023), DateTime.utc(2023, 12, 31));
      String shown() {
        final data = container.read(mapBuddiesShownProvider).value;
        if (data == null) return '';
        return '${data.buddies.map((b) => b.label).join(',')} '
            '${data.bySite[site]?.byBuddy}';
      }

      // Kim keeps first place, and so their color, with no dive in 2023.
      final expected = 'Kim,Lou {$lou: 1}';
      expect(await settleTo(shown, expected), expected);
      expect(container.read(mapBuddyPickedProvider), kim);
    });

    test('is cleared by a diver switch', () async {
      final a = await seed.diver(name: 'A');
      final b = await seed.diver(name: 'B');
      final container = await ringContainer(a);
      container.read(mapBuddyChoiceProvider.notifier).state = 'kim';
      final diver = container.read(currentDiverIdProvider.notifier);
      await diver.setCurrentDiver(b);
      expect(container.read(mapBuddyChoiceProvider), isNull);
      await diver.setCurrentDiver(a);
      expect(container.read(mapBuddyChoiceProvider), isNull);
    });
  });
}
