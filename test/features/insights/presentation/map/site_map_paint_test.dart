import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_map_paint.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';
import '../providers/map_diver_guard_cases.dart';

/// What sizes and color classes are measured against (issue #6431): the
/// whole time track while the slider is narrowed, so the ruler holds still
/// while the data moves.
void main() {
  SiteMapAggregate site(String id, {int dives = 1, double? deepest}) =>
      SiteMapAggregate(
        siteId: id,
        name: id,
        latitude: 0,
        longitude: 0,
        values: SiteMapValues(
          diveCount: dives,
          runtimeSeconds: 0,
          deepestMeters: deepest,
        ),
      );
  const deepest = SiteMapColorMeasure(SiteMapMeasure.deepest);
  const gas = SiteMapColorCategory(SiteMapCategory.course);

  group('with a ruler', () {
    test("a radius is measured against the ruler's largest site", () {
      final shown = [site('a', dives: 3)];
      final paint = SiteMapPaint.of(
        shown,
        SiteMapSizeBy.dives,
        const SiteMapColorNone(),
        const {},
        rulerSites: [site('a', dives: 60), site('b', dives: 15)],
      );
      expect(paint.radiusOf(shown.single.values), bubbleRadius(3, 60));
      expect((paint.minSize, paint.maxSize), (15, 60));
    });

    test("a measure's class comes from the ruler's breaks", () {
      final ruler = [
        for (var i = 1; i <= 5; i++) site('s$i', deepest: i * 10.0),
      ];
      final shown = [site('s1', deepest: 40)];
      final paint = SiteMapPaint.of(
        shown,
        SiteMapSizeBy.dives,
        deepest,
        const {},
        rulerSites: ruler,
      );
      expect(paint.classCount, 5);
      expect((paint.measureMin, paint.measureMax), (10, 50));
      expect(
        paint.colorOf(shown.single.values, null),
        MapDataColors.sequentialAt(3, 5),
      );
    });

    test('a category keeps its color by its rank on the ruler, and a site '
        'its most common value in the range', () {
      const ruler = {
        'a': {'x': 9, 'y': 1},
        'b': {'y': 2},
      };
      const shown = {
        'a': {'y': 1},
      };
      final paint = SiteMapPaint.of(
        [site('a')],
        SiteMapSizeBy.dives,
        gas,
        shown,
        rulerSites: [site('a'), site('b')],
        rulerCounts: ruler,
      );
      expect(paint.ranked, ['x', 'y']);
      expect(paint.legendKeys, ['x', 'y']);
      expect(
        paint.colorOf(site('a').values, paint.counts['a']),
        MapDataColors.categorical[1],
      );
    });

    test('a site with no value in the range is in the legend as No data, '
        'though every site has one on the ruler', () {
      final paint = SiteMapPaint.of(
        [site('a')],
        SiteMapSizeBy.dives,
        deepest,
        const {},
        rulerSites: [site('a', deepest: 30)],
      );
      expect(paint.hasNoData, isTrue);
      expect(paint.colorOf(site('a').values, null), MapDataColors.noData);
    });
  });

  group('the map', () {
    late MapTestSeed seed;
    setUp(() async => seed = MapTestSeed(await setUpTestDatabase()));
    tearDown(tearDownTestDatabase);

    MapTimeRange span(int from, int to) =>
        MapTimeRange(DateTime.utc(from), DateTime.utc(to, 12, 31));

    Future<ProviderContainer> container() async {
      final c = ProviderContainer(overrides: [...await getBaseOverrides()]);
      addTearDown(c.dispose);
      addTearDown(c.listen(siteMapPaintProvider, (_, _) {}).close);
      return c;
    }

    test(
      'a site grows as the range widens, and the legend stays put',
      () async {
        final home = await seed.site();
        final away = await seed.site();
        for (var y = 2012; y <= 2021; y++) {
          await seed.dive(siteId: home, at: DateTime.utc(y, 6, 1));
        }
        await seed.dive(siteId: away, at: DateTime.utc(2012, 6, 1));
        final c = await container();
        double? radius() {
          final paint = c.read(siteMapPaintProvider).value;
          final sites = c.read(siteMapSitesProvider).value ?? const [];
          final at = sites.where((s) => s.siteId == home).firstOrNull;
          return paint == null || at == null ? null : paint.radiusOf(at.values);
        }

        (double, double)? sizes() {
          final paint = c.read(siteMapPaintProvider).value;
          return paint == null ? null : (paint.minSize, paint.maxSize);
        }

        expect(await settleTo(radius, bubbleRadius(10, 10)), 28);
        expect(sizes(), (1, 10));
        for (final (to, dives) in [(2013, 2), (2016, 5)]) {
          c.read(insightsMapTimeRangeProvider.notifier).state = span(2012, to);
          final want = bubbleRadius(dives.toDouble(), 10);
          expect(await settleTo(radius, want), want);
          expect(sizes(), (1, 10));
        }
      },
    );

    test('with no range nothing is read twice; with one the ruler is read '
        'once, however the range moves', () async {
      final reads = <MapReadScope>[];
      final c = ProviderContainer(
        overrides: [
          ...await getBaseOverrides(),
          mapDiveDaysReadProvider.overrideWith(
            (ref, diver) => [
              for (var y = 2012; y <= 2021; y++) MapDiveDay(DateTime.utc(y), 1),
            ],
          ),
          siteMapAggregatesReadProvider.overrideWith((ref, key) async {
            ref.watch(mapScopeFilterProvider(key.scope));
            reads.add(key.scope);
            return [site('a', dives: reads.length)];
          }),
        ],
      );
      addTearDown(c.dispose);
      addTearDown(c.listen(siteMapPaintProvider, (_, _) {}).close);
      int count(MapReadScope s) => reads.where((r) => r == s).length;
      await settleTo(() => c.read(siteMapPaintProvider).hasValue, true);
      expect(count(MapReadScope.shown), 1);
      expect(count(MapReadScope.ruler), 0);
      for (final (i, to) in [2013, 2014, 2015].indexed) {
        c.read(insightsMapTimeRangeProvider.notifier).state = span(2012, to);
        await settleTo(() => count(MapReadScope.shown), i + 2);
      }
      expect(count(MapReadScope.shown), 4);
      expect(count(MapReadScope.ruler), 1);
    });

    test('the extras a choice reads are measured over the whole track '
        'too', () async {
      final reef = await seed.site();
      for (final (i, year) in [2012, 2020, 2021].indexed) {
        final dive = await seed.dive(
          siteId: reef,
          at: DateTime.utc(year, 6, 1),
        );
        await seed.sighting(dive, await seed.species('Species $i'));
      }
      final c = await container();
      c.read(siteMapSizeByProvider.notifier).state = SiteMapSizeBy.species;
      c.read(insightsMapTimeRangeProvider.notifier).state = span(2012, 2013);
      (double?, double?) seen() => (
        c.read(siteMapPaintProvider).value?.maxSize,
        c
            .read(siteMapSitesProvider)
            .value
            ?.firstOrNull
            ?.values
            .size(SiteMapSizeBy.species),
      );
      expect(await settleTo(seen, (3.0, 1.0)), (3.0, 1.0));
    });
  });
}
