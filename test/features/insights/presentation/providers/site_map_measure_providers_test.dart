import 'dart:async';

import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/dive_spending_repository.dart';
import 'package:submersion/features/insights/domain/dive_spending.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/providers/dive_spending_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';

/// The step 2 map providers (issue #5896) against the real repository.
void main() {
  late AppDatabase db;
  late MapTestSeed seed;

  setUp(() async {
    db = await setUpTestDatabase();
    seed = MapTestSeed(db);
  });

  tearDown(tearDownTestDatabase);

  Future<ProviderContainer> containerWith([
    List<Object> extra = const [],
  ]) async {
    final c = ProviderContainer(
      overrides: [...await getBaseOverrides(), ...extra].cast(),
    );
    addTearDown(c.dispose);
    return c;
  }

  /// The enriched sites once every part has loaded.
  Future<List<SiteMapAggregate>> sitesOf(ProviderContainer c) async {
    final sub = c.listen(siteMapSitesProvider, (_, _) {});
    addTearDown(sub.close);
    for (var i = 0; i < 50 && !c.read(siteMapSitesProvider).hasValue; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    return c.read(siteMapSitesProvider).requireValue;
  }

  test('sites carry only the extras the choices need', () async {
    final s = await seed.site();
    final grouper = await seed.species('Grouper');
    final d = await seed.dive(siteId: s);
    await seed.sighting(d, grouper);
    final c = await containerWith();
    c.read(siteMapColorByProvider.notifier).state = const SiteMapColorMeasure(
      SiteMapMeasure.species,
    );

    final sites = await sitesOf(c);
    expect(sites.single.values.speciesIds, {grouper});
    expect(sites.single.values.money, SumCount.zero);
    expect(c.exists(siteMapMoneyByCurrencyProvider), isFalse);
    expect(c.exists(siteMapYearChangeProvider), isFalse);
  });

  test('currency defaults to the largest when the default has none', () async {
    final s = await seed.site();
    await seed.dive(siteId: s);
    final c = await containerWith([
      defaultCurrencyProvider.overrideWithValue('USD'),
      siteMapMoneyByCurrencyProvider.overrideWith(
        (ref) async => {
          'EUR': {s: const SumCount(100, 1)},
          'AUD': {s: const SumCount(300, 1)},
        },
      ),
    ]);
    expect(await c.read(siteMapCurrencyProvider.future), 'AUD');
  });

  test('currencies come only from sites that have a bubble', () async {
    final shown = await seed.site();
    await seed.dive(siteId: shown);
    final c = await containerWith([
      defaultCurrencyProvider.overrideWithValue('USD'),
      siteMapMoneyByCurrencyProvider.overrideWith(
        (ref) async => {
          // USD only at a site with no bubble (its dives all excluded).
          'USD': {'hidden': const SumCount(900, 3)},
          'EUR': {shown: const SumCount(120, 1)},
        },
      ),
    ]);
    expect(await c.read(siteMapCurrenciesProvider.future), ['EUR']);
    expect(await c.read(siteMapCurrencyProvider.future), 'EUR');
  });

  test('currency prefers the default while it has money', () async {
    final s = await seed.site();
    await seed.dive(siteId: s);
    final c = await containerWith([
      defaultCurrencyProvider.overrideWithValue('EUR'),
      siteMapMoneyByCurrencyProvider.overrideWith(
        (ref) async => {
          'EUR': {s: const SumCount(100, 1)},
          'AUD': {s: const SumCount(300, 1)},
        },
      ),
    ]);
    expect(await c.read(siteMapCurrencyProvider.future), 'EUR');
  });

  test('a vanished choice falls back to the first present', () async {
    final c = await containerWith([
      siteMapGearItemsProvider.overrideWith(
        (ref) async => [
          (id: 'a', name: 'Fins', dives: 4),
          (id: 'b', name: 'Mask', dives: 2),
        ],
      ),
    ]);
    c.read(siteMapGearItemChoiceProvider.notifier).state = 'x';
    expect(await c.read(siteMapGearItemProvider.future), 'a');
    c.read(siteMapGearItemChoiceProvider.notifier).state = 'b';
    expect(await c.read(siteMapGearItemProvider.future), 'b');
  });

  test(
    'gear share stays without a value when there is no gear to read',
    () async {
      final s = await seed.site();
      await seed.dive(siteId: s);
      final c = await containerWith([
        siteMapGearItemsProvider.overrideWith((ref) async => const []),
      ]);
      c.read(siteMapColorByProvider.notifier).state = const SiteMapColorMeasure(
        SiteMapMeasure.gearShare,
      );
      final site = (await sitesOf(c)).single;
      expect(site.values.gearDives, isNull);
      expect(site.values.measure(SiteMapMeasure.gearShare), isNull);
    },
  );

  test(
    'a failed extra read fails the sites, so the legend can say so',
    () async {
      final s = await seed.site();
      await seed.dive(siteId: s);
      final c = await containerWith([
        siteMapSpeciesProvider.overrideWith(
          (ref) async => throw StateError('x'),
        ),
      ]);
      c.read(siteMapColorByProvider.notifier).state = const SiteMapColorMeasure(
        SiteMapMeasure.species,
      );
      final sub = c.listen(siteMapSitesProvider, (_, _) {});
      addTearDown(sub.close);
      for (var i = 0; i < 50 && !c.read(siteMapSitesProvider).hasError; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(c.read(siteMapSitesProvider).hasError, isTrue);
    },
  );

  test('money and the money check are empty with no diver', () async {
    final c = await containerWith([
      validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
    ]);
    expect(await c.read(siteMapMoneyByCurrencyProvider.future), isEmpty);
    expect(await c.read(siteMapHasMoneyProvider.future), isFalse);
  });

  test('money size and spent per dive read one currency', () async {
    final s = await seed.site();
    await seed.dive(siteId: s);
    final c = await containerWith([
      defaultCurrencyProvider.overrideWithValue('USD'),
      siteMapMoneyByCurrencyProvider.overrideWith(
        (ref) async => {
          'USD': {s: const SumCount(200, 2)},
          'EUR': {s: const SumCount(90, 1)},
        },
      ),
    ]);
    c.read(siteMapSizeByProvider.notifier).state = SiteMapSizeBy.money;
    c.read(siteMapColorByProvider.notifier).state = const SiteMapColorMeasure(
      SiteMapMeasure.spentPerDive,
    );
    expect((await sitesOf(c)).single.values.money, const SumCount(200, 2));

    c.read(siteMapCurrencyChoiceProvider.notifier).state = 'EUR';
    await c.read(siteMapCurrencyProvider.future);
    expect((await sitesOf(c)).single.values.money, const SumCount(90, 1));
  });

  test('a burst of money writes reloads money once it settles', () async {
    final spending = _CountingSpending();
    addTearDown(spending.close);
    final c = await containerWith([
      validatedCurrentDiverIdProvider.overrideWith((ref) async => 'diver'),
      diveSpendingRepositoryProvider.overrideWithValue(spending),
    ]);
    final sub = c.listen(siteMapMoneyByCurrencyProvider, (_, _) {});
    addTearDown(sub.close);
    await c.read(siteMapMoneyByCurrencyProvider.future);
    expect(spending.loads, 1);

    for (var i = 0; i < 5; i++) {
      spending.tick();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await c.read(siteMapMoneyByCurrencyProvider.future);
    expect(spending.loads, 2);
  });

  test('whether there is money reads only whether a cost exists', () async {
    final diver = await seed.diver();
    final s = await seed.site();
    final c = await containerWith([
      validatedCurrentDiverIdProvider.overrideWith((ref) async => diver),
    ]);
    expect(await c.read(siteMapHasMoneyProvider.future), isFalse);
    expect(c.exists(siteMapMoneyByCurrencyProvider), isFalse);

    final d = await seed.dive(siteId: s, diverId: diver);
    await (db.update(db.dives)..where((t) => t.id.equals(d))).write(
      const DivesCompanion(cost: Value(40)),
    );
    final c2 = await containerWith([
      validatedCurrentDiverIdProvider.overrideWith((ref) async => diver),
    ]);
    expect(await c2.read(siteMapHasMoneyProvider.future), isTrue);
  });

  test('money and categories refresh when their own tables change', () async {
    final diver = await seed.diver();
    final s = await seed.site();
    final t = await seed.trip();
    final d = await seed.dive(siteId: s, diverId: diver, tripId: t);
    final c = await containerWith([
      validatedCurrentDiverIdProvider.overrideWith((ref) async => diver),
      defaultCurrencyProvider.overrideWithValue('USD'),
    ]);
    final money = c.listen(siteMapMoneyByCurrencyProvider, (_, _) {});
    addTearDown(money.close);
    final tags = c.listen(
      siteMapCategoryCountsProvider(SiteMapCategory.tag),
      (_, _) {},
    );
    addTearDown(tags.close);
    expect(await c.read(siteMapMoneyByCurrencyProvider.future), isEmpty);
    expect(
      (await c.read(
        siteMapCategoryCountsProvider(SiteMapCategory.tag).future,
      ))[s],
      {'': 1},
    );

    await db
        .into(db.tripCosts)
        .insert(
          TripCostsCompanion(
            id: const Value('cost-1'),
            tripId: Value(t),
            diverId: Value(diver),
            kind: const Value('package'),
            unitAmount: const Value(500),
            currency: const Value('USD'),
            status: const Value('paid'),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    await seed.diveTag(d, await seed.tag('Night'));

    Future<T> settled<T>(
      Future<T> Function() read,
      bool Function(T) done,
    ) async {
      for (var i = 0; i < 100; i++) {
        final v = await read();
        if (done(v)) return v;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      return read();
    }

    final refreshedMoney = await settled(
      () => c.read(siteMapMoneyByCurrencyProvider.future),
      (m) => m.isNotEmpty,
    );
    expect(refreshedMoney['USD']?[s], const SumCount(500, 1));
    final refreshedTags = await settled(
      () => c.read(siteMapCategoryCountsProvider(SiteMapCategory.tag).future),
      (m) => m[s]?.containsKey('Night') ?? false,
    );
    expect(refreshedTags[s], {'Night': 1});
  });
}

/// A spending store whose change stream the test drives, counting loads.
class _CountingSpending extends DiveSpendingRepository {
  final _changes = StreamController<void>.broadcast();
  var loads = 0;

  void tick() => _changes.add(null);

  Future<void> close() => _changes.close();

  @override
  Stream<void> watchChanges() => _changes.stream;

  @override
  Future<
    ({
      List<SpendingSource> sources,
      Map<String, int> loggedDivesByTrip,
      Map<String, String> parentOfTrip,
    })
  >
  load(String diverId) async {
    loads++;
    return (
      sources: const <SpendingSource>[],
      loggedDivesByTrip: const <String, int>{},
      parentOfTrip: const <String, String>{},
    );
  }
}
