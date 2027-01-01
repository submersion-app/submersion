import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/map/map_safety_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_safety_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';

/// The Near-misses and Safety findings providers read the real repository
/// for the current diver under the Insights filter (issue #6306). Every
/// widget test overrides them with fixtures, so this is where their own
/// wiring runs.
void main() {
  late MapTestSeed seed;

  setUp(() async {
    seed = MapTestSeed(await setUpTestDatabase());
  });

  tearDown(tearDownTestDatabase);

  Future<ProviderContainer> containerFor(
    String diverId, {
    AppSettings settings = const AppSettings(),
  }) async {
    final container = ProviderContainer(
      overrides: await getBaseOverrides(
        settingsNotifier: MockSettingsNotifier(settings),
      ),
    );
    addTearDown(container.dispose);
    await container
        .read(currentDiverIdProvider.notifier)
        .setCurrentDiver(diverId);
    return container;
  }

  /// Polls until [read] gives [expected], or gives up: a refresh follows a
  /// table tick, so it is never immediate.
  Future<T> settle<T>(Future<T> Function() read, T expected) async {
    var value = await read();
    for (var i = 0; i < 200 && value != expected; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      value = await read();
    }
    return value;
  }

  test("the diver's near-misses are read under the filter, by site", () async {
    final me = await seed.diver();
    final other = await seed.diver(name: 'Other');
    final site = await seed.site(name: 'Karpata', diverId: me);
    final deep = await seed.dive(siteId: site, diverId: me, maxDepth: 30);
    final shallow = await seed.dive(siteId: site, diverId: me, maxDepth: 10);
    final theirs = await seed.dive(siteId: site, diverId: other, maxDepth: 30);
    final atDepth = await seed.incident(diverId: me, diveId: deep);
    await seed.incident(diverId: me, diveId: shallow);
    await seed.incident(diverId: other, diveId: theirs);
    final container = await containerFor(me);
    final sub = container.listen(mapIncidentsProvider, (_, _) {});
    addTearDown(sub.close);

    final all = await container.read(mapIncidentsProvider.future);
    expect(all.sites.single.name, 'Karpata');
    expect(all.sites.single.count, 2);
    expect(all.unplaced, 0);

    container.read(insightsFilterProvider.notifier).state =
        const DiveFilterState(minDepth: 20);

    final narrowed = await container.read(mapIncidentsProvider.future);
    expect(narrowed.sites.single.incidents.single.id, atDepth);
  });

  test('a near-miss reported while the map is open is counted', () async {
    final me = await seed.diver();
    final site = await seed.site(diverId: me);
    final dive = await seed.dive(siteId: site, diverId: me);
    await seed.incident(diverId: me, diveId: dive);
    final container = await containerFor(me);
    final sub = container.listen(mapIncidentsProvider, (_, _) {});
    addTearDown(sub.close);
    final before = await container.read(mapIncidentsProvider.future);
    expect(before.sites.single.count, 1);

    // The incidents table is not one Insights follows: only the layer's
    // own change stream can bring this in.
    await seed.incident(diverId: me, diveId: dive);

    final count = await settle(
      () async => (await container.read(
        mapIncidentsProvider.future,
      )).sites.single.count,
      2,
    );
    expect(count, 2);
  });

  test("after a diver switch nothing of the previous diver's near-misses "
      'is shown, at any moment', () async {
    final a = await seed.diver(name: 'A');
    final b = await seed.diver(name: 'B');
    final siteA = await seed.site(name: 'A site', diverId: a);
    final siteB = await seed.site(name: 'B site', diverId: b, lat: 13);
    await seed.incident(
      diverId: a,
      diveId: await seed.dive(siteId: siteA, diverId: a),
    );
    await seed.incident(
      diverId: b,
      diveId: await seed.dive(siteId: siteB, diverId: b),
    );
    final container = await containerFor(a);
    final sub = container.listen(mapIncidentsShownProvider, (_, _) {});
    addTearDown(sub.close);
    String? shownSites() => container
        .read(mapIncidentsShownProvider)
        .value
        ?.sites
        .map((s) => s.name)
        .join(',');
    expect(await settle(() async => shownSites(), 'A site'), 'A site');

    await container.read(currentDiverIdProvider.notifier).setCurrentDiver(b);
    // From the switch itself until B's reports have loaded.
    final seen = <String?>[];
    for (var i = 0; i < 300; i++) {
      seen.add(shownSites());
      if (seen.last != null) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(seen.first, isNull);
    expect(seen.where((s) => s != null), ['B site']);
  });

  test('a read that fails after a diver switch shows no reports, not the '
      'ones it held', () async {
    final who = StateProvider<String>((ref) => 'a');
    final container = ProviderContainer(
      overrides: [
        ...await getBaseOverrides(),
        validatedCurrentDiverIdProvider.overrideWith(
          (ref) async => ref.watch(who),
        ),
        mapIncidentsProvider.overrideWith((ref) async {
          final diver = ref.watch(who);
          if (diver == 'b') throw StateError('read failed');
          return MapIncidents(
            [
              const MapIncidentSite(
                siteId: 's',
                name: 'A site',
                position: LatLng(12, -68),
                incidents: [],
              ),
            ],
            0,
            diverId: diver,
          );
        }),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(mapIncidentsShownProvider, (_, _) {});
    addTearDown(sub.close);
    expect(
      await settle(
        () async => container.read(mapIncidentsShownProvider).value != null,
        true,
      ),
      isTrue,
    );

    container.read(who.notifier).state = 'b';
    expect(
      await settle(
        () async => container.read(mapIncidentsProvider).hasError,
        true,
      ),
      isTrue,
    );
    // The failed read still holds diver A's reports.
    expect(container.read(mapIncidentsProvider).value, isNotNull);
    final shown = container.read(mapIncidentsShownProvider);
    expect(shown.value, isNull);
    expect(shown.hasError, isTrue);
  });

  test('a diver lookup that fails after a switch shows no reports, though '
      'the lookup still holds the previous diver', () async {
    final who = StateProvider<String>((ref) => 'a');
    final container = ProviderContainer(
      overrides: [
        ...await getBaseOverrides(),
        validatedCurrentDiverIdProvider.overrideWith((ref) async {
          final diver = ref.watch(who);
          if (diver == 'b') throw StateError('lookup failed');
          return diver;
        }),
        // Never re-read: what the map holds stays diver A's.
        mapIncidentsProvider.overrideWith(
          (ref) async => const MapIncidents(
            [
              MapIncidentSite(
                siteId: 's',
                name: 'A site',
                position: LatLng(12, -68),
                incidents: [],
              ),
            ],
            0,
            diverId: 'a',
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(mapIncidentsShownProvider, (_, _) {});
    addTearDown(sub.close);
    expect(
      await settle(
        () async => container.read(mapIncidentsShownProvider).value != null,
        true,
      ),
      isTrue,
    );

    container.read(who.notifier).state = 'b';
    expect(
      await settle(
        () async => container.read(validatedCurrentDiverIdProvider).hasError,
        true,
      ),
      isTrue,
    );
    // The failed lookup still answers with diver A, and is not loading.
    final lookup = container.read(validatedCurrentDiverIdProvider);
    expect(lookup.value, 'a');
    expect(lookup.isLoading, isFalse);
    expect(container.read(mapIncidentsShownProvider).value, isNull);
  });

  test('open findings are read under the filter, without the rules the '
      'diver switched off', () async {
    final me = await seed.diver();
    final site = await seed.site(name: 'Karpata', diverId: me);
    final dive = await seed.dive(siteId: site, diverId: me, maxDepth: 30);
    await seed.profile(dive);
    await seed.review(dive);
    await seed.finding(dive, rule: 'rapidAscent', severity: 'caution');
    await seed.finding(dive, rule: 'gasSharing', severity: 'significant');
    final container = await containerFor(
      me,
      settings: const AppSettings(safetyReviewDisabledRules: {'gasSharing'}),
    );
    final sub = container.listen(mapSafetyFindingsProvider, (_, _) {});
    addTearDown(sub.close);

    final all = await container.read(mapSafetyFindingsProvider.future);
    final only = all.sites.single;
    expect(only.name, 'Karpata');
    expect(only.counts.map((c) => c.ruleId), ['rapidAscent']);
    expect(only.total(includeInfo: false), 1);

    container.read(insightsFilterProvider.notifier).state =
        const DiveFilterState(minDepth: 40);

    final narrowed = await container.read(mapSafetyFindingsProvider.future);
    expect(narrowed.sites, isEmpty);
  });

  test('a finding raised while the map is open is counted', () async {
    final me = await seed.diver();
    final site = await seed.site(diverId: me);
    final dive = await seed.dive(siteId: site, diverId: me);
    await seed.profile(dive);
    await seed.review(dive);
    await seed.finding(dive);
    final container = await containerFor(me);
    final sub = container.listen(mapSafetyFindingsProvider, (_, _) {});
    addTearDown(sub.close);
    final before = await container.read(mapSafetyFindingsProvider.future);
    expect(before.sites.single.total(includeInfo: false), 1);

    await seed.finding(dive, rule: 'gasSharing', severity: 'significant');

    final total = await settle(
      () async => (await container.read(
        mapSafetyFindingsProvider.future,
      )).sites.single.total(includeInfo: false),
      2,
    );
    expect(total, 2);
  });

  test('info-level findings are left out until the diver asks', () async {
    final me = await seed.diver();
    final container = await containerFor(me);

    expect(container.read(mapFindingsIncludeInfoProvider), isFalse);
  });
}
