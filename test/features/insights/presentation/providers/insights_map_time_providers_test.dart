import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';
import 'map_diver_guard_cases.dart';

void main() {
  group('the time range', () {
    late MapTestSeed seed;
    setUp(() async => seed = MapTestSeed(await setUpTestDatabase()));
    tearDown(tearDownTestDatabase);

    Future<ProviderContainer> container({List<MapDiveDay>? days}) async {
      final c = ProviderContainer(
        overrides: [
          ...await getBaseOverrides(),
          if (days != null)
            mapDiveDaysReadProvider.overrideWith((ref, diver) => days),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    final spring = MapTimeRange(
      DateTime.utc(2019, 3, 1),
      DateTime.utc(2019, 5, 31),
    );

    group('the map filter', () {
      test('with no range it is the Insights filter', () async {
        final c = await container();
        const filter = DiveFilterState(tagIds: ['t']);
        c.read(insightsFilterProvider.notifier).state = filter;
        expect(identical(c.read(insightsMapFilterProvider), filter), isTrue);
      });

      test('a range narrows the shown scope and leaves the ruler scope and the '
          'Insights filter alone', () async {
        final c = await container();
        const filter = DiveFilterState(tagIds: ['t']);
        c.read(insightsFilterProvider.notifier).state = filter;
        c.read(insightsMapTimeRangeProvider.notifier).state = spring;

        final shown = c.read(mapScopeFilterProvider(MapReadScope.shown));
        expect(shown.startDate, spring.start);
        expect(shown.endDate, spring.end);
        expect(shown.tagIds, ['t']);
        expect(shown, c.read(insightsMapFilterProvider));
        expect(c.read(mapScopeFilterProvider(MapReadScope.ruler)), filter);
        expect(c.read(insightsFilterProvider), filter);
      });

      test('the ruler is the shown scope until a range is set', () async {
        final c = await container();
        expect(c.read(mapRulerScopeProvider), MapReadScope.shown);
        c.read(insightsMapTimeRangeProvider.notifier).state = spring;
        expect(c.read(mapRulerScopeProvider), MapReadScope.ruler);
      });

      test('a new Insights filter or a new diver clears the range', () async {
        final c = await container();
        c.read(insightsMapTimeRangeProvider.notifier).state = spring;
        c.read(insightsFilterProvider.notifier).state = const DiveFilterState(
          tagIds: ['t'],
        );
        expect(c.read(insightsMapTimeRangeProvider), isNull);

        c.read(insightsMapTimeRangeProvider.notifier).state = spring;
        await c.read(currentDiverIdProvider.notifier).setCurrentDiver('other');
        expect(c.read(insightsMapTimeRangeProvider), isNull);
      });
    });

    group('the track', () {
      final year = [
        MapDiveDay(DateTime.utc(2019, 1, 10), 2),
        MapDiveDay(DateTime.utc(2019, 12, 20), 1),
      ];

      test(
        'the shown range is the whole steps the asked one touches',
        () async {
          final c = await container(days: year);
          final sub = c.listen(mapTimeTrackProvider, (_, _) {});
          addTearDown(sub.close);
          await c.read(mapDiveDaysReadProvider(null).future);
          c.read(insightsMapTimeRangeProvider.notifier).state = MapTimeRange(
            DateTime.utc(2019, 3, 10),
            DateTime.utc(2019, 5, 2),
          );
          expect(c.read(mapShownTimeRangeProvider), spring);
          expect(c.read(insightsMapFilterProvider).startDate, spring.start);
        },
      );

      test('a range outside the track shows all time and stays asked for, and '
          'comes back when the track reaches it', () async {
        final site = await seed.site();
        await seed.dive(siteId: site, at: DateTime.utc(2023, 1, 1, 9));
        await seed.dive(siteId: site, at: DateTime.utc(2023, 6, 1, 9));
        final c = await container();
        final sub = c.listen(mapShownTimeRangeProvider, (_, _) {});
        addTearDown(sub.close);
        c.read(insightsMapTimeRangeProvider.notifier).state = spring;
        expect(
          await settleTo(() => c.read(mapShownTimeRangeProvider), null),
          isNull,
        );
        expect(c.read(insightsMapTimeRangeProvider), spring);
        expect(c.read(mapRulerScopeProvider), MapReadScope.shown);

        // An import reaches back to 2019: the asked range is on the track.
        await seed.dive(siteId: site, at: DateTime.utc(2019, 4, 1, 9));
        final shown = await settleTo(
          () => c.read(mapShownTimeRangeProvider) != null,
          true,
        );
        expect(shown, isTrue);
      });

      test('with no range the days are not read', () async {
        var reads = 0;
        final c = ProviderContainer(
          overrides: [
            ...await getBaseOverrides(),
            mapDiveDaysReadProvider.overrideWith((ref, diver) {
              reads++;
              return year;
            }),
          ],
        );
        addTearDown(c.dispose);
        c.read(insightsMapFilterProvider);
        c.read(mapRulerScopeProvider);
        expect(reads, 0);
      });
    });
  });

  runDiverGuardCases<MapTimeTrack>(
    'the time track',
    keyedOverride: (read) => mapDiveDaysReadProvider.overrideWith(
      (ref, diver) async => [
        for (final (i, n) in (await read(diver)).stepDives.indexed)
          MapDiveDay(DateTime.utc(2019, 1, 1 + i), n),
      ],
    ),
    shown: mapTimeTrackProvider,
    fixture: (diver) => MapTimeTrack.of([MapDiveDay(DateTime.utc(2019), 1)]),
    sitesOf: (data) => {
      for (final (i, n) in data.stepDives.indexed)
        if (n > 0) '${data.stepStarts[i]}',
    },
    add: (seed, diver, depth) async {
      // Each dive has a day of its own, a day apart, so steps are days.
      final at = DateTime.utc(2019, 1, ++_days, 9);
      await seed.dive(siteId: null, diverId: diver, at: at, maxDepth: depth);
      return '${DateTime.utc(2019, 1, _days)}';
    },
  );
}

int _days = 0;
