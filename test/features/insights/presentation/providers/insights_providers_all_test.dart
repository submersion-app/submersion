import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_gas_lane_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/insights/presentation/providers/my_role_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// Smoke coverage for every Insights-tab provider (issue #453). Each provider
/// is a thin delegate that reads the repository + current diver + active
/// [insightsFilterProvider] and forwards to a single repository aggregate.
/// Reading each `.future` against an empty in-memory database exercises the
/// provider body (and the shared `_keepAliveWithExpiry` cache helper) and
/// asserts the whole surface resolves without throwing.
void main() {
  setUp(() async {
    await setUpTestDatabase();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<ProviderContainer> makeContainer({
    DiveFilterState filter = const DiveFilterState(),
    GasConsumptionLane? lane,
  }) async {
    final overrides = await getBaseOverrides();
    final container = ProviderContainer(
      overrides: [
        ...overrides,
        insightsFilterProvider.overrideWith((ref) => filter),
        if (lane != null) insightsGasLaneProvider.overrideWithValue(lane),
      ].cast(),
    );
    addTearDown(container.dispose);
    return container;
  }

  test('all Insights providers resolve against an empty database', () async {
    final container = await makeContainer();

    // Every non-family Insights provider is read here. On an empty database
    // each returns an empty/zero aggregate, but crucially the provider body
    // and its repository call both execute.
    expect(
      (await container.read(filteredDiveStatisticsProvider.future)).totalDives,
      0,
    );
    expect(
      (await container.read(filteredDiveRecordsProvider.future)).deepestDive,
      isNull,
    );
    expect(await container.read(gasMixDistributionProvider.future), isEmpty);
    expect(await container.read(diveTypeDistributionProvider.future), isEmpty);
    expect(await container.read(diverRoleDistributionProvider.future), isEmpty);
    expect(await container.read(depthProgressionTrendProvider.future), isEmpty);
    expect(await container.read(bottomTimeTrendProvider.future), isEmpty);
    expect(await container.read(runtimeTrendProvider.future), isEmpty);
    expect(await container.read(divesPerYearProvider.future), isEmpty);
    expect(await container.read(cumulativeDiveCountProvider.future), isEmpty);
    expect(
      await container.read(visibilityDistributionProvider.future),
      isEmpty,
    );
    expect(await container.read(waterTypeDistributionProvider.future), isEmpty);
    expect(
      await container.read(entryMethodDistributionProvider.future),
      isEmpty,
    );
    expect(await container.read(temperatureByMonthProvider.future), isEmpty);
    expect(await container.read(waterTempTrendProvider.future), isEmpty);
    expect(
      await container.read(waterTempBandDistributionProvider.future),
      isEmpty,
    );
    expect(await container.read(waterTempBandMetricsProvider.future), isEmpty);
    expect(await container.read(topBuddiesProvider.future), isEmpty);
    final soloVsBuddy = await container.read(soloVsBuddyCountProvider.future);
    expect(soloVsBuddy.solo, 0);
    expect(soloVsBuddy.buddy, 0);
    expect(soloVsBuddy.notRecorded, 0);
    expect(await container.read(topDiveCentersProvider.future), isEmpty);
    expect(await container.read(countriesVisitedProvider.future), isEmpty);
    expect(await container.read(countryCrossingsProvider.future), isEmpty);
    expect(await container.read(regionsExploredProvider.future), isEmpty);
    expect(await container.read(bodiesOfWaterProvider.future), isEmpty);
    expect(await container.read(divesPerTripProvider.future), isEmpty);
    expect(await container.read(uniqueSpeciesCountProvider.future), 0);
    expect(await container.read(mostCommonSightingsProvider.future), isEmpty);
    expect(
      await container.read(bestSitesForMarineLifeProvider.future),
      isEmpty,
    );
    expect(await container.read(divesByDayOfWeekProvider.future), isEmpty);
    expect(
      (await container.read(divesByTimeOfDayProvider.future)).segments,
      isEmpty,
    );
    expect(await container.read(divesBySeasonProvider.future), isEmpty);
    expect(
      (await container.read(divesByCalendarDayProvider.future)).isEmpty,
      isTrue,
    );
    final surfaceInterval = await container.read(
      surfaceIntervalStatsProvider.future,
    );
    expect(surfaceInterval.avgMinutes, isNull);
    expect(await container.read(mostUsedGearProvider.future), isEmpty);
    expect(await container.read(weightTrendProvider.future), isEmpty);
    final ascentDescent = await container.read(
      ascentDescentRatesProvider.future,
    );
    expect(ascentDescent.avgAscent, isNull);
    expect(await container.read(timeAtDepthRangesProvider.future), isEmpty);
    final suits = await container.read(divesBySuitTypeProvider.future);
    expect(suits, isEmpty);
    final deco = await container.read(decoObligationStatsProvider.future);
    expect(deco.decoCount, 0);
    expect(deco.noDecoCount, 0);
    expect(deco.unknownCount, 0);
  });

  test('the consumption providers read the SAC lane by default', () async {
    // The default display is both, whose first lane is SAC.
    final container = await makeContainer();
    expect(await container.read(sacTrendProvider.future), isEmpty);
    final records = await container.read(sacRecordsProvider.future);
    expect(records.best, isNull);
    final byRole = await container.read(roleConsumptionTrendProvider.future);
    expect(byRole.forLane(GasConsumptionLane.sac), isEmpty);
  });

  test('the consumption providers read the RMV lane when selected', () async {
    final container = await makeContainer(lane: GasConsumptionLane.rmv);
    expect(await container.read(sacTrendProvider.future), isEmpty);
    final records = await container.read(sacRecordsProvider.future);
    expect(records.best, isNull);
    final byRole = await container.read(roleConsumptionTrendProvider.future);
    expect(byRole.forLane(GasConsumptionLane.rmv), isEmpty);
  });

  test('the rebreather gas use provider is empty with no dives', () async {
    final container = await makeContainer();
    expect(
      (await container.read(ccrGasUseTrendProvider.future)).isEmpty,
      isTrue,
    );
  });

  test('the rebreather gas use provider honours an active filter', () async {
    final container = await makeContainer(
      filter: const DiveFilterState(favoritesOnly: true, minDepth: 5),
    );
    expect(
      (await container.read(ccrGasUseTrendProvider.future)).isEmpty,
      isTrue,
    );
  });

  test('an active filter still resolves every aggregate', () async {
    // Drives the filter-threading path (non-empty DiveFilterState) through the
    // same providers so the filtered SQL branch is exercised too.
    final container = await makeContainer(
      filter: const DiveFilterState(favoritesOnly: true, minDepth: 5),
    );
    expect(
      (await container.read(filteredDiveStatisticsProvider.future)).totalDives,
      0,
    );
    expect(
      (await container.read(filteredDiveRecordsProvider.future)).deepestDive,
      isNull,
    );
    expect(await container.read(topBuddiesProvider.future), isEmpty);
    expect(await container.read(divesPerYearProvider.future), isEmpty);
  });
}
