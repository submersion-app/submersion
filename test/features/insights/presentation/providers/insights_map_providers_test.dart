import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';

/// The Insights map's providers read the real repository under the Insights
/// filter (issue #5871). Every widget test overrides them with fixtures, so
/// this is where their own wiring is exercised.
void main() {
  late MapTestSeed seed;
  late ProviderContainer container;
  final shownSites = siteMapAggregatesReadProvider((
    diverId: null,
    scope: MapReadScope.shown,
  ));

  setUp(() async {
    seed = MapTestSeed(await setUpTestDatabase());
    container = ProviderContainer(overrides: (await getBaseOverrides()).cast());
  });

  tearDown(() async {
    container.dispose();
    await tearDownTestDatabase();
  });

  test('the four data providers answer from the database', () async {
    final a = await seed.site(name: 'Alpha');
    final b = await seed.site(name: 'Bravo');
    await seed.dive(siteId: a, maxDepth: 30, diveMode: 'ccr');
    await seed.dive(siteId: b, maxDepth: 12);
    final unplaced = await seed.dive(siteId: null);

    final sites = await container.read(shownSites.future);
    expect(sites.map((s) => s.name), unorderedEquals(['Alpha', 'Bravo']));

    final circuit = await container.read(
      siteMapCategoryCountsProvider(SiteMapCategory.circuit).future,
    );
    expect(circuit[a], {'ccr': 1});

    final pairs = await container.read(siteJourneyPairsProvider.future);
    expect(pairs, hasLength(1));

    expect(await container.read(offMapDiveIdsReadProvider(null).future), [
      unplaced,
    ]);
  });

  test('a filter change re-reads under the new filter', () async {
    final a = await seed.site();
    final b = await seed.site();
    await seed.dive(siteId: a, maxDepth: 30);
    await seed.dive(siteId: b, maxDepth: 12);
    final sub = container.listen(siteMapAggregatesProvider, (_, _) {});
    addTearDown(sub.close);
    expect(await container.read(shownSites.future), hasLength(2));

    container.read(insightsFilterProvider.notifier).state =
        const DiveFilterState(minDepth: 20);

    final narrowed = await container.read(shownSites.future);
    expect(narrowed.map((s) => s.siteId), [a]);
  });

  test('the choices start at dives, one color and nothing selected', () {
    expect(container.read(siteMapSizeByProvider), SiteMapSizeBy.dives);
    expect(container.read(siteMapColorByProvider), const SiteMapColorNone());
    expect(container.read(selectedMapItemProvider), isNull);
  });
}
