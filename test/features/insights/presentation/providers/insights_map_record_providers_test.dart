import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_record_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';

/// The entry and exit, records and planned providers read the real
/// repository under the Insights filter (issue #6086). Every widget test
/// overrides them with fixtures, so this is where their own wiring runs.
void main() {
  late MapTestSeed seed;

  setUp(() async {
    seed = MapTestSeed(await setUpTestDatabase());
  });

  tearDown(tearDownTestDatabase);

  DateTime day(int d) => DateTime.utc(2025, 3, d, 9);

  Future<ProviderContainer> containerWith([
    List<Object> overrides = const [],
  ]) async {
    final container = ProviderContainer(
      overrides: [...await getBaseOverrides(), ...overrides].cast(),
    );
    addTearDown(container.dispose);
    return container;
  }

  test('the fixes are read under the filter, with every dive in scope '
      'counted', () async {
    final site = await seed.site(name: 'Salt Pier');
    final deep = await seed.dive(
      siteId: site,
      maxDepth: 30,
      entryFix: (12.08, -68.28),
      exitFix: (12.09, -68.29),
    );
    await seed.dive(siteId: site, maxDepth: 10, entryFix: (12.2, -68.4));
    await seed.dive(siteId: site, maxDepth: 12);
    final container = await containerWith();
    final sub = container.listen(mapDiveFixesProvider, (_, _) {});
    addTearDown(sub.close);

    final all = await container.read(mapDiveFixesProvider.future);
    expect(all.fixes, hasLength(2));
    expect(all.divesInScope, 3);

    container.read(insightsFilterProvider.notifier).state =
        const DiveFilterState(minDepth: 20);

    final narrowed = await container.read(mapDiveFixesProvider.future);
    expect(narrowed.divesInScope, 1);
    final fix = narrowed.fixes.single;
    expect(fix.diveId, deep);
    expect(fix.siteName, 'Salt Pier');
    expect(fix.entry, const LatLng(12.08, -68.28));
    expect(fix.exit, const LatLng(12.09, -68.29));
  });

  test('the seven records follow the time range, and with none are the '
      "Records page's own", () async {
    final site = await seed.site();
    final old = await seed.dive(
      siteId: site,
      maxDepth: 20,
      at: DateTime.utc(2019, 5, 1, 9),
    );
    final recent = await seed.dive(
      siteId: site,
      maxDepth: 40,
      at: DateTime.utc(2023, 5, 1, 9),
    );
    final container = await containerWith();
    final sub = container.listen(mapRecordEntriesProvider, (_, _) {});
    addTearDown(sub.close);
    Future<String> deepest() async => [
      for (final e in await container.read(mapRecordEntriesProvider.future))
        if (e.kind == MapRecordKind.deepest) e.diveId,
    ].single;

    expect(await deepest(), recent);
    final page = await container.read(filteredDiveRecordsProvider.future);
    expect(page.deepestDive?.diveId, recent);

    container.read(insightsMapTimeRangeProvider.notifier).state = MapTimeRange(
      DateTime.utc(2019),
      DateTime.utc(2019, 12, 31),
    );
    expect(await deepest(), old);
    final still = await container.read(filteredDiveRecordsProvider.future);
    expect(still.deepestDive?.diveId, recent);
  });

  test("each record sits at its dive's site with its value, followed by "
      'the extremes', () async {
    final north = await seed.site(name: 'North wall', lat: 13, lon: -68);
    final south = await seed.site(name: 'South reef', lat: 11, lon: -68.5);
    final deepCold = await seed.dive(
      siteId: north,
      maxDepth: 40,
      waterTemp: 18,
      runtime: 1800,
    );
    final shallowWarm = await seed.dive(
      siteId: south,
      maxDepth: 8,
      waterTemp: 27,
      runtime: 3000,
    );
    final container = await containerWith();

    final entries = await container.read(mapRecordEntriesProvider.future);
    final byKind = {for (final e in entries) e.kind: e};

    final deepest = byKind[MapRecordKind.deepest]!;
    expect(deepest.diveId, deepCold);
    expect(deepest.value, 40);
    expect(deepest.siteName, 'North wall');
    expect(deepest.position, const LatLng(13, -68));

    final shallowest = byKind[MapRecordKind.shallowest]!;
    expect(shallowest.diveId, shallowWarm);
    expect(shallowest.value, 8);
    expect(shallowest.position, const LatLng(11, -68.5));

    expect(byKind[MapRecordKind.coldest]!.diveId, deepCold);
    expect(byKind[MapRecordKind.coldest]!.value, 18);
    expect(byKind[MapRecordKind.warmest]!.diveId, shallowWarm);
    expect(byKind[MapRecordKind.warmest]!.value, 27);
    expect(byKind[MapRecordKind.longest]!.diveId, shallowWarm);

    // First and last are dates, not measurements.
    expect(byKind[MapRecordKind.first]!.diveId, deepCold);
    expect(byKind[MapRecordKind.first]!.value, isNull);
    expect(byKind[MapRecordKind.last]!.diveId, shallowWarm);

    // The extremes come from the repository, after the Records page's own.
    expect(byKind[MapRecordKind.northernmost]!.diveId, deepCold);
    expect(byKind[MapRecordKind.southernmost]!.diveId, shallowWarm);
    expect(
      entries.indexOf(byKind[MapRecordKind.northernmost]!),
      greaterThan(entries.indexOf(byKind[MapRecordKind.last]!)),
    );
  });

  test('a record held by a dive with no site has no position', () async {
    final dive = await seed.dive(siteId: null, maxDepth: 40);
    final container = await containerWith();

    final entries = await container.read(mapRecordEntriesProvider.future);
    final deepest = entries.firstWhere((e) => e.kind == MapRecordKind.deepest);
    expect(deepest.diveId, dive);
    expect(deepest.position, isNull);
  });

  test("a planned site's next dive is counted from the map's clock", () async {
    final site = await seed.site(name: 'Hilma Hooker');
    await seed.dive(siteId: site, at: day(10), planned: true);
    await seed.dive(siteId: site, at: day(20), planned: true);
    final container = await containerWith([
      siteMapClockProvider.overrideWithValue(() => day(15)),
    ]);

    final planned = await container.read(mapPlannedSitesProvider.future);
    final only = planned.sites.single;
    expect(only.name, 'Hilma Hooker');
    expect(only.count, 2);
    // The 10th is already past on the 15th, so the 20th is next.
    expect(only.next, day(20));
  });

  test("a planned site's next dive is counted again once the day has "
      'turned', () async {
    final site = await seed.site(name: 'Hilma Hooker');
    await seed.dive(siteId: site, at: day(15), planned: true);
    await seed.dive(siteId: site, at: day(20), planned: true);
    // Late on the 15th: that morning's plan is still the next one.
    var now = DateTime.utc(2025, 3, 15, 23, 59, 59, 700);
    final container = await containerWith([
      siteMapClockProvider.overrideWithValue(() => now),
    ]);
    final before = await container.read(mapPlannedSitesProvider.future);
    expect(before.sites.single.next, day(15));

    // Nothing is written; only the date changes. The map is opened again
    // on the 16th and must not still call the 15th's plan the next one.
    now = DateTime.utc(2025, 3, 16, 0, 0, 2);
    await Future<void>.delayed(const Duration(milliseconds: 1700));
    final after = await container.read(mapPlannedSitesProvider.future);
    expect(after.sites.single.next, day(20));
  });
}
