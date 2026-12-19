import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';

import '../../../../helpers/test_database.dart';
import 'map_test_seed.dart';

const _scales = VisibilityScales.uniform(VisibilityScale.tropical);

void main() {
  late InsightsRepository repository;
  late MapTestSeed seed;

  setUp(() async {
    final db = await setUpTestDatabase();
    repository = InsightsRepository();
    seed = MapTestSeed(db);
  });

  tearDown(tearDownTestDatabase);

  Future<Map<String, Map<String, int>>> counts(
    SiteMapCategory category, {
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => repository.getSiteMapCategoryCounts(
    category: category,
    scales: _scales,
    diverId: diverId,
    filter: filter,
  );

  test('circuit counts each dive mode', () async {
    final a = await seed.site();
    await seed.dive(siteId: a, diveMode: 'oc');
    await seed.dive(siteId: a, diveMode: 'oc');
    await seed.dive(siteId: a, diveMode: 'ccr');

    expect((await counts(SiteMapCategory.circuit))[a], {'oc': 2, 'ccr': 1});
  });

  test('gas counts by class; gas-excluded and gauge dives have no value '
      'and the counts add up to the dive count', () async {
    final a = await seed.site();
    final nitrox = await seed.dive(siteId: a);
    await seed.tank(nitrox, o2: 32);
    final air = await seed.dive(siteId: a);
    await seed.tank(air);
    final excluded = await seed.dive(siteId: a, excludedFromGas: true);
    await seed.tank(excluded, o2: 32);
    final gauge = await seed.dive(siteId: a, diveMode: 'gauge');
    await seed.tank(gauge, o2: 32);

    final gas = (await counts(SiteMapCategory.gas))[a]!;
    expect(gas, {'nitrox': 1, 'air': 1, kSiteMapNoValueKey: 2});
    final aggregate = (await repository.getSiteMapAggregates()).single;
    expect(
      gas.values.fold<int>(0, (s, c) => s + c),
      aggregate.values.diveCount,
    );
  });

  test(
    'entry takes the dive\'s own method, else a single-method site\'s',
    () async {
      final one = await seed.site(entryMethod: 'shore');
      final two = await seed.site(entryMethod: 'shore,boat');
      await seed.dive(siteId: one, entryMethod: 'boat');
      await seed.dive(siteId: one);
      await seed.dive(siteId: two);

      final entry = await counts(SiteMapCategory.entry);
      expect(entry[one], {'boat': 1, 'shore': 1});
      expect(entry[two], {kSiteMapNoValueKey: 1});
    },
  );

  test('water type takes the dive\'s own, else its site\'s', () async {
    final fresh = await seed.site(waterType: 'fresh');
    final none = await seed.site();
    await seed.dive(siteId: fresh, waterType: 'salt');
    await seed.dive(siteId: fresh);
    await seed.dive(siteId: none);

    final water = await counts(SiteMapCategory.waterType);
    expect(water[fresh], {'salt': 1, 'fresh': 1});
    expect(water[none], {kSiteMapNoValueKey: 1});
  });

  test('visibility uses the keys the visibility card emits', () async {
    final a = await seed.site();
    await seed.dive(siteId: a, visibilityMeters: 40);
    await seed.dive(siteId: a, visibilityMin: 1, visibilityMax: 2);
    await seed.dive(siteId: a, visibilityMin: 2, visibilityMax: 40);
    await seed.dive(siteId: a, visibility: 'good');
    await seed.dive(siteId: a);

    final vis = (await counts(SiteMapCategory.visibility))[a]!;
    final card = await repository.getVisibilityDistribution(scales: _scales);
    expect(vis.keys.toSet(), {...card.map((s) => s.label), kSiteMapNoValueKey});
    expect(vis[kSiteMapNoValueKey], 1);
    expect(vis.values.fold<int>(0, (s, c) => s + c), 5);
  });

  test('a dive with two types counts under each; one with none has no '
      'value', () async {
    final a = await seed.site();
    final both = await seed.dive(siteId: a);
    await seed.diveType(both, 'wreck');
    await seed.diveType(both, 'deep');
    await seed.dive(siteId: a);

    expect((await counts(SiteMapCategory.diveType))[a], {
      'wreck': 1,
      'deep': 1,
      kSiteMapNoValueKey: 1,
    });
  });

  for (final category in SiteMapCategory.values) {
    test('${category.name} keeps out what the map leaves out', () async {
      final me = await seed.diver();
      final other = await seed.diver();
      final a = await seed.site();
      final b = await seed.site();
      final offMap = await seed.site(lat: null);
      Future<void> withTank(String diveId) => seed.tank(diveId);
      await withTank(await seed.dive(siteId: a, diverId: me, maxDepth: 30));
      await withTank(await seed.dive(siteId: a, diverId: me, maxDepth: 5));
      await withTank(
        await seed.dive(siteId: a, diverId: me, maxDepth: 30, planned: true),
      );
      await withTank(
        await seed.dive(siteId: a, diverId: me, maxDepth: 30, excluded: true),
      );
      await withTank(await seed.dive(siteId: a, diverId: other, maxDepth: 30));
      await withTank(await seed.dive(siteId: b, diverId: other, maxDepth: 30));
      await withTank(
        await seed.dive(siteId: offMap, diverId: me, maxDepth: 30),
      );

      final result = await counts(
        category,
        diverId: me,
        filter: const DiveFilterState(minDepth: 20),
      );
      expect(result.keys, [a]);
      expect(result[a]!.values.fold<int>(0, (s, c) => s + c), 1);
    });
  }
}
