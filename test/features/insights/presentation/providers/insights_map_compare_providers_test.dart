import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/query/dive_filter_query.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/map/map_compare.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_compare_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';
import 'package:submersion/features/query/domain/entities/saved_query.dart';
import 'package:submersion/features/query/domain/saved_query_load.dart';
import 'package:submersion/features/query/presentation/providers/saved_query_providers.dart';

import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';
import 'map_diver_guard_cases.dart';

final _now = DateTime.utc(2025);

/// A saved group of the dives at a depth.
SavedQueryLoad saved(
  String id, {
  double? deeperThan,
  double? shallowerThan,
  String? diverId,
  bool broken = false,
}) => SavedQueryLoad(
  SavedQuery(
    id: id,
    diverId: diverId,
    subject: 'dives',
    name: 'Group $id',
    queryJson: '{}',
    createdAt: _now,
    updatedAt: _now,
  ),
  node: broken
      ? null
      : DiveFilterState(
          minDepth: deeperThan,
          maxDepth: shallowerThan,
        ).toQuery(),
  problem: broken ? SavedQueryProblem.unreadable : null,
);

/// Comparing two groups on the Insights map (issue #6431).
void main() {
  final deep = saved('deep', deeperThan: 30);
  final shallow = saved('shallow', shallowerThan: 15);

  group('the groups', () {
    late MapTestSeed seed;
    setUp(() async => seed = MapTestSeed(await setUpTestDatabase()));
    tearDown(tearDownTestDatabase);

    Future<ProviderContainer> container(
      String diver, {
      List<SavedQueryLoad>? loads,
      StateProvider<List<SavedQueryLoad>>? live,
    }) async {
      final c = await ringContainer(diver, [
        savedQueryLoadsProvider('dives').overrideWith(
          (ref) async =>
              live == null ? loads ?? [deep, shallow] : ref.watch(live),
        ),
      ]);
      addTearDown(c.listen(siteMapCompareGroupProvider, (_, _) {}).close);
      await settleTo(() => c.read(siteMapCompareGroupsProvider).hasValue, true);
      return c;
    }

    List<String> offered(ProviderContainer c) => [
      for (final g in c.read(siteMapCompareGroupsProvider).value!) g.id,
    ];

    test('the first group is not offered', () async {
      final c = await container(await seed.diver());
      // All dives is what the map shows.
      expect(offered(c), ['deep', 'shallow']);
      expect(c.read(mapFirstGroupProvider).id, kMapCompareAllDives);

      c.read(insightsFilterProvider.notifier).state = DiveFilterState(
        query: deep.node,
      );
      expect(offered(c), [kMapCompareAllDives, 'shallow']);
      expect(c.read(mapFirstGroupProvider), (id: 'deep', name: 'Group deep'));

      c.read(insightsFilterProvider.notifier).state = const DiveFilterState(
        minRating: 4,
      );
      expect(offered(c), [kMapCompareAllDives, 'deep', 'shallow']);
      expect(c.read(mapFirstGroupProvider), (id: null, name: null));
    });

    test(
      'a time range does not make the first group a custom filter',
      () async {
        final c = await container(await seed.diver());
        c.read(insightsMapTimeRangeProvider.notifier).state = MapTimeRange(
          DateTime.utc(2019),
          DateTime.utc(2019, 12, 31),
        );
        expect(c.read(mapFirstGroupProvider).id, kMapCompareAllDives);
      },
    );

    test('a group that cannot be applied, or is another diver\'s, is not '
        'offered', () async {
      final me = await seed.diver();
      final c = await container(
        me,
        loads: [
          saved('broken', broken: true),
          saved('theirs', deeperThan: 1, diverId: 'someone-else'),
          saved('mine', deeperThan: 1, diverId: me),
        ],
      );
      expect(offered(c), ['mine']);
    });

    test('a deleted pick falls back to the first offered, and with none '
        'offered there is no group', () async {
      final live = StateProvider<List<SavedQueryLoad>>(
        (ref) => [deep, shallow],
      );
      final c = await container(await seed.diver(), live: live);
      c.read(siteMapCompareGroupChoiceProvider.notifier).state = 'shallow';
      String? picked() => c.read(siteMapCompareGroupProvider)?.id;
      expect(picked(), 'shallow');
      c.read(live.notifier).state = [deep];
      expect(await settleTo(picked, 'deep'), 'deep');
      c.read(live.notifier).state = [];
      expect(await settleTo(picked, null), isNull);
    });

    test('a diver switch forgets the pick', () async {
      final c = await container(await seed.diver());
      c.read(siteMapCompareGroupChoiceProvider.notifier).state = 'shallow';
      await c.read(currentDiverIdProvider.notifier).setCurrentDiver('b');
      expect(c.read(siteMapCompareGroupChoiceProvider), isNull);
    });

    test('while comparing the sites are the union of both groups', () async {
      final me = await seed.diver();
      final wall = await seed.site(name: 'Wall');
      final reef = await seed.site(name: 'Reef');
      await seed.dive(siteId: wall, diverId: me, maxDepth: 40);
      await seed.dive(siteId: wall, diverId: me, maxDepth: 10);
      await seed.dive(siteId: reef, diverId: me, maxDepth: 8);
      final c = await container(me);
      c.read(insightsFilterProvider.notifier).state = DiveFilterState(
        query: deep.node,
      );
      c.read(siteMapCompareGroupChoiceProvider.notifier).state = 'shallow';
      addTearDown(c.listen(siteMapSitesProvider, (_, _) {}).close);
      Map<String, (int, SiteCompareCounts?)> sites() => {
        for (final s in c.read(siteMapSitesProvider).value ?? const [])
          s.siteId: (s.values.diveCount, s.values.compare),
      };
      await settleTo(() => sites().length, 1);
      expect(sites(), {wall: (1, null)});

      c.read(siteMapColorByProvider.notifier).state =
          const SiteMapColorCompare();
      expect(await settleTo(() => sites().length, 2), 2);
      expect(sites(), {
        wall: (1, const SiteCompareCounts(1, 1, 0)),
        // Only the second group has dived it: no dives of the first.
        reef: (0, const SiteCompareCounts(0, 1, 0)),
      });
    });

    test('the second group follows the time range and not the Insights '
        'filter', () async {
      final me = await seed.diver();
      final site = await seed.site();
      for (final (year, depth, rating) in [
        (2019, 40.0, 5),
        (2019, 10.0, 1),
        (2023, 10.0, 1),
        (2023, 12.0, 5),
      ]) {
        await seed.dive(
          siteId: site,
          diverId: me,
          at: DateTime.utc(year, 5, 1, 9),
          maxDepth: depth,
          rating: rating,
        );
      }
      await seed.dive(
        siteId: null,
        diverId: me,
        at: DateTime.utc(2023, 5, 2),
        maxDepth: 9,
      );
      final c = await container(me);
      c.read(insightsFilterProvider.notifier).state = const DiveFilterState(
        minRating: 4,
      );
      c.read(siteMapCompareGroupChoiceProvider.notifier).state = 'shallow';
      addTearDown(
        c.listen(siteMapCompareProvider(MapReadScope.shown), (_, _) {}).close,
      );
      addTearDown(c.listen(siteMapCompareOffMapProvider, (_, _) {}).close);
      (SiteCompareCounts?, int) state() => (
        c
            .read(siteMapCompareProvider(MapReadScope.shown))
            .value
            ?.firstOrNull
            ?.counts,
        c.read(siteMapCompareOffMapProvider),
      );
      const all = (SiteCompareCounts(2, 3, 1), 1);
      expect(await settleTo(state, all), all);
      c.read(insightsMapTimeRangeProvider.notifier).state = MapTimeRange(
        DateTime.utc(2019),
        DateTime.utc(2019, 12, 31),
      );
      const in2019 = (SiteCompareCounts(1, 1, 0), 0);
      expect(await settleTo(state, in2019), in2019);
    });
  });

  runDiverGuardCases<List<SiteCompareRow>?>(
    'the comparison',
    overrides: [
      savedQueryLoadsProvider(
        'dives',
      ).overrideWith((ref) async => [saved('any', deeperThan: 0)]),
    ],
    keyedOverride: (read) => siteMapCompareReadProvider.overrideWith(
      (ref, key) => read(key.diverId),
    ),
    shown: siteMapCompareProvider(MapReadScope.shown),
    fixture: (diver) => const [
      SiteCompareRow(
        siteId: 's',
        name: 'S',
        latitude: 1,
        longitude: 1,
        counts: SiteCompareCounts(1, 1, 1),
      ),
    ],
    sitesOf: (data) => {
      for (final r in data ?? const <SiteCompareRow>[])
        if (r.counts.first > 0) r.siteId,
    },
  );
}
