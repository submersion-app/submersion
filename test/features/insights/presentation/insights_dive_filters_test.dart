import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_stats_scope.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration.dart';
import 'package:submersion/features/insights/presentation/insights_dive_filters.dart';

import '../../../helpers/test_database.dart';

/// Issue #2623: a country or region row opens the dives behind it, and the
/// dive list it opens holds exactly the dives the row counted.
void main() {
  ConditionNode site(String column, QueryOp op, [QueryValue? value]) =>
      ConditionNode(FieldPath(['site', column]), op, value);

  group('the filters', () {
    test('a country keeps the Insights scope and adds the country', () {
      final filter = countryDivesFilter(
        const DiveFilterState(minDepth: 20, favoritesOnly: true),
        'Bonaire',
      );

      expect(filter.minDepth, 20);
      expect(filter.favoritesOnly, isTrue);
      expect(
        filter.query,
        site('country', QueryOp.eq, const StringValue('Bonaire')),
      );
    });

    test('an advanced query in the scope is ANDed, not replaced', () {
      final scopeQuery = ConditionNode(
        FieldPath(const ['maxDepth']),
        QueryOp.gt,
        const NumberValue(30, null),
      );

      final filter = countryDivesFilter(
        DiveFilterState(query: scopeQuery),
        'Mexico',
      );

      expect(
        filter.query,
        AndNode([
          scopeQuery,
          site('country', QueryOp.eq, const StringValue('Mexico')),
        ]),
      );
    });

    test('a region pins its country', () {
      final filter = regionDivesFilter(
        const DiveFilterState(),
        region: 'Yucatan',
        country: 'Mexico',
      );

      expect(
        filter.query,
        AndNode([
          site('region', QueryOp.eq, const StringValue('Yucatan')),
          site('country', QueryOp.eq, const StringValue('Mexico')),
        ]),
      );
    });

    test('a region with no country keeps only sites without one', () {
      final filter = regionDivesFilter(
        const DiveFilterState(),
        region: 'Red Sea',
        country: null,
      );

      expect(
        filter.query,
        AndNode([
          site('region', QueryOp.eq, const StringValue('Red Sea')),
          site('country', QueryOp.isEmpty),
        ]),
      );
    });

    // Issue #5580: a body of water is counted on its own, not per country,
    // so the row adds the body of water alone.
    test('a body of water keeps the scope and adds the body of water', () {
      final filter = bodyOfWaterDivesFilter(
        const DiveFilterState(minDepth: 20),
        'Red Sea',
      );

      expect(filter.minDepth, 20);
      expect(
        filter.query,
        site('bodyOfWater', QueryOp.eq, const StringValue('Red Sea')),
      );
    });

    test('a calendar day keeps the scope and adds month and day', () {
      final filter = calendarDayDivesFilter(
        const DiveFilterState(minDepth: 20),
        month: 5,
        day: 6,
      );

      expect(filter.minDepth, 20);
      expect(
        filter.query,
        AndNode([
          ConditionNode(
            FieldPath(const ['month']),
            QueryOp.eq,
            const NumberValue(5, null),
          ),
          ConditionNode(
            FieldPath(const ['day']),
            QueryOp.eq,
            const NumberValue(6, null),
          ),
        ]),
      );
    });
  });

  group('the tank configuration filters (#3804)', () {
    ConditionNode field(String key, QueryValue value) =>
        ConditionNode(FieldPath([key]), QueryOp.eq, value);
    final counted = [
      field('planned', const BoolValue(false)),
      field('draft', const BoolValue(false)),
      field('excludedFromStats', const BoolValue(false)),
    ];

    test('a configuration keeps the scope and matches what the bar counts', () {
      final filter = tankConfigDivesFilter(
        const DiveFilterState(minDepth: 20),
        TankBaseConfiguration.sidemount,
      );

      expect(filter.minDepth, 20);
      expect(
        filter.query,
        AndNode([
          field('tankConfig', const EnumValue('sidemount')),
          ...counted,
        ]),
      );
    });

    // The two conditions restate this predicate, so a new clause there has to
    // be added to them too, or a bar and its list stop agreeing.
    test('the conditions cover the whole statistics scope', () {
      expect(
        DiveStatsScope.predicate(alias: 'd'),
        'd.excluded_from_stats = 0 AND d.is_planned = 0 AND '
        "d.is_draft = 0 AND d.recording_validity <> 'nonExposure'",
      );
    });

    test('an extra is a yes on its own field', () {
      final filter = tankExtraDivesFilter(
        const DiveFilterState(),
        TankConfigurationExtra.decoGas,
      );

      expect(
        filter.query,
        AndNode([field('decoGas', const BoolValue(true)), ...counted]),
      );
    });

    test('a query in the scope comes first and stays', () {
      final scopeQuery = field('rating', const NumberValue(4, null));
      final filter = tankConfigDivesFilter(
        DiveFilterState(query: scopeQuery),
        TankBaseConfiguration.other,
      );

      expect(
        filter.query,
        AndNode([
          scopeQuery,
          field('tankConfig', const EnumValue('other')),
          ...counted,
        ]),
      );
    });

    test('an extras scope stays on its axis, so the tap ANDs with it', () {
      final filter = tankExtraDivesFilter(
        const DiveFilterState(tankExtras: [TankConfigurationExtra.stages]),
        TankConfigurationExtra.decoGas,
      );

      expect(filter.tankExtras, [TankConfigurationExtra.stages]);
      expect(
        filter.query,
        AndNode([field('decoGas', const BoolValue(true)), ...counted]),
      );
    });
  });

  group('each row opens exactly the dives it counted', () {
    late AppDatabase db;
    late InsightsRepository repository;
    final now = DateTime(2026, 6, 1).millisecondsSinceEpoch;
    var diveSeq = 0;

    setUp(() async {
      db = await setUpTestDatabase();
      repository = InsightsRepository();
    });
    tearDown(() async {
      await tearDownTestDatabase();
    });

    Future<void> siteWithDives(
      String id, {
      String? country,
      String? region,
      String? bodyOfWater,
      required int dives,
      double maxDepth = 10,
    }) async {
      await db
          .into(db.diveSites)
          .insert(
            DiveSitesCompanion(
              id: Value(id),
              name: Value('Site $id'),
              country: Value(country),
              region: Value(region),
              bodyOfWater: Value(bodyOfWater),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      for (var i = 0; i < dives; i++) {
        await db
            .into(db.dives)
            .insert(
              DivesCompanion(
                id: Value('dive-${diveSeq++}'),
                siteId: Value(id),
                maxDepth: Value(maxDepth),
                diveDateTime: Value(now),
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
            );
      }
    }

    Future<int> divesOpenedBy(DiveFilterState filter) async =>
        (await repository.getCountedDiveIds(filter: filter)).length;

    Future<void> addUncountedDives(String siteId) async {
      for (final uncounted in [
        const DivesCompanion(excludedFromStats: Value(true)),
        const DivesCompanion(isPlanned: Value(true)),
      ]) {
        await db
            .into(db.dives)
            .insert(
              uncounted.copyWith(
                id: Value('dive-${diveSeq++}'),
                siteId: Value(siteId),
                diveDateTime: Value(now),
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
            );
      }
    }

    test('countries, including a spelling with stray whitespace', () async {
      await siteWithDives('a', country: 'Mexico', dives: 3);
      await addUncountedDives('a');
      // Imported with a trailing no-break space: the same country to the
      // location chips and the dive query, so the same row here too.
      await siteWithDives('b', country: 'Mexico ', dives: 2);
      // Differently cased: the dive query matches text case-insensitively,
      // so the ranking counts it in the same row.
      await siteWithDives('f', country: 'mexico', dives: 1);
      await siteWithDives('c', country: 'Bonaire', dives: 1);
      await siteWithDives('d', country: '   ', dives: 4);
      await siteWithDives('e', dives: 5);

      final rows = await repository.getCountriesVisited();

      expect(
        [for (final r in rows) (r.name, r.count)],
        [('Mexico', 6), ('Bonaire', 1)],
      );
      for (final row in rows) {
        expect(
          await divesOpenedBy(
            countryDivesFilter(const DiveFilterState(), row.name),
          ),
          row.count,
          reason: row.name,
        );
      }
    });

    test('regions, split by country and with no country', () async {
      await siteWithDives('a', region: 'North', country: 'Fiji', dives: 3);
      await addUncountedDives('a');
      await siteWithDives('b', region: 'North ', country: 'Fiji', dives: 1);
      await siteWithDives('c', region: 'North', country: 'Palau', dives: 2);
      await siteWithDives('g', region: 'north', country: 'FIJI', dives: 2);
      await siteWithDives('d', region: 'North', dives: 2);
      await siteWithDives('e', region: 'North', country: ' ', dives: 1);

      final rows = await repository.getRegionsExplored();

      expect(
        [for (final r in rows) (r.name, r.subtitle, r.count)],
        unorderedEquals([
          ('North', 'FIJI', 6),
          ('North', 'Palau', 2),
          ('North', null, 3),
        ]),
      );
      for (final row in rows) {
        expect(
          await divesOpenedBy(
            regionDivesFilter(
              const DiveFilterState(),
              region: row.name,
              country: row.subtitle,
            ),
          ),
          row.count,
          reason: '${row.name} / ${row.subtitle}',
        );
      }
    });

    test('bodies of water, across countries and spellings (#5580)', () async {
      // One sea in two countries is one row: the ranking counts dives per
      // body of water, not per country.
      await siteWithDives(
        'a',
        bodyOfWater: 'Red Sea',
        country: 'Egypt',
        dives: 3,
      );
      await addUncountedDives('a');
      await siteWithDives(
        'b',
        bodyOfWater: 'Red Sea ',
        country: 'Sudan',
        dives: 2,
      );
      await siteWithDives('c', bodyOfWater: 'red sea', dives: 1);
      await siteWithDives('d', bodyOfWater: 'Lake Zurich', dives: 3);
      await siteWithDives('e', bodyOfWater: '  ', dives: 4);
      await siteWithDives('f', dives: 5);
      await siteWithDives('g', bodyOfWater: 'Lac Léman', dives: 1);
      await siteWithDives('h', bodyOfWater: 'LAC LÉMAN', dives: 1);
      // Tied with Lac Léman: a tie ranks by name, so the order is stable.
      await siteWithDives('i', bodyOfWater: 'Lake Wohlen', dives: 2);

      final rows = await repository.getBodiesOfWater();

      expect(
        [for (final r in rows) (r.name, r.subtitle, r.count)],
        [
          ('Red Sea', null, 6),
          ('Lake Zurich', null, 3),
          ('LAC LÉMAN', null, 2),
          ('Lake Wohlen', null, 2),
        ],
      );
      for (final row in rows) {
        expect(
          await divesOpenedBy(
            bodyOfWaterDivesFilter(const DiveFilterState(), row.name),
          ),
          row.count,
          reason: row.name,
        );
      }
    });

    test('an accented capital in any case is one country (#3032)', () async {
      // LOWER() folds ASCII only, so these were three rows here, and the
      // dive list a row opened missed the other spellings.
      await siteWithDives('a', country: 'Égypte', dives: 3);
      await siteWithDives('b', country: 'égypte', dives: 2);
      await siteWithDives('c', country: 'ÉGYPTE', dives: 1);
      await siteWithDives('d', region: 'Île', country: 'Égypte', dives: 1);
      await siteWithDives('e', region: 'île', country: 'égypte', dives: 1);

      final countries = await repository.getCountriesVisited();
      expect([for (final r in countries) r.count], [8]);
      expect(
        await divesOpenedBy(
          countryDivesFilter(const DiveFilterState(), countries.single.name),
        ),
        8,
      );

      final regions = await repository.getRegionsExplored();
      expect([for (final r in regions) r.count], [2]);
      expect(
        await divesOpenedBy(
          regionDivesFilter(
            const DiveFilterState(),
            region: regions.single.name,
            country: regions.single.subtitle,
          ),
        ),
        2,
      );
    });

    test('under an Insights filter, the scope carries through', () async {
      await siteWithDives('a', country: 'Fiji', dives: 2, maxDepth: 40);
      await siteWithDives('b', country: 'Fiji', dives: 3, maxDepth: 12);
      const scope = DiveFilterState(minDepth: 30);

      final rows = await repository.getCountriesVisited(filter: scope);

      expect([for (final r in rows) (r.name, r.count)], [('Fiji', 2)]);
      expect(await divesOpenedBy(countryDivesFilter(scope, 'Fiji')), 2);
    });

    test('a calendar day cell opens exactly the dives it counted', () async {
      // Wall clocks flagged as UTC, the way dive_date_time stores them; the
      // 23:30 and 00:10 dives sit either side of midnight.
      for (final (id, at) in [
        ('a', DateTime.utc(2019, 5, 6, 9)),
        ('b', DateTime.utc(2024, 5, 6, 23, 30)),
        ('c', DateTime.utc(2024, 5, 7, 0, 10)),
        ('d', DateTime.utc(2024, 2, 29, 8)),
      ]) {
        await db
            .into(db.dives)
            .insert(
              DivesCompanion(
                id: Value(id),
                diveDateTime: Value(at.millisecondsSinceEpoch),
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
            );
      }

      final m = await repository.getCalendarDayMatrix();

      expect(m.count(5, 6), 2);
      for (final (month, day) in [(5, 6), (5, 7), (2, 29), (1, 1)]) {
        expect(
          await divesOpenedBy(
            calendarDayDivesFilter(
              const DiveFilterState(),
              month: month,
              day: day,
            ),
          ),
          m.count(month, day),
          reason: '$month/$day',
        );
      }
    });
  });
}
