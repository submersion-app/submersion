import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_gas_class.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/query/dive_filter_query.dart';
import 'package:submersion/features/equipment/domain/models/equipment_attr_condition.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration.dart';

void main() {
  group('DiveFilterState', () {
    group('constructor defaults', () {
      test('all fields default to null or empty', () {
        const filter = DiveFilterState();

        expect(filter.startDate, isNull);
        expect(filter.endDate, isNull);
        expect(filter.diveTypeId, isNull);
        expect(filter.siteId, isNull);
        expect(filter.tripId, isNull);
        expect(filter.diveCenterId, isNull);
        expect(filter.minDepth, isNull);
        expect(filter.maxDepth, isNull);
        expect(filter.favoritesOnly, isNull);
        expect(filter.decoOnly, isNull);
        expect(filter.noBuddyOnly, isNull);
        expect(filter.tagIds, isEmpty);
        expect(filter.weekdays, isEmpty);
        expect(filter.equipmentIds, isEmpty);
        expect(filter.buddyNameFilter, isNull);
        expect(filter.buddyId, isNull);
        expect(filter.diveIds, isEmpty);
        expect(filter.gasClass, isNull);
        expect(filter.minRating, isNull);
        expect(filter.minBottomTimeMinutes, isNull);
        expect(filter.maxBottomTimeMinutes, isNull);
        expect(filter.computerId, isNull);
        expect(filter.customFieldKey, isNull);
        expect(filter.customFieldValue, isNull);
      });
    });

    group('hasActiveFilters', () {
      test('returns false for default empty state', () {
        const filter = DiveFilterState();

        expect(filter.hasActiveFilters, isFalse);
      });

      test('returns true when computerId is set', () {
        const filter = DiveFilterState(computerId: 'computer-a');

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns true when startDate is set', () {
        final filter = DiveFilterState(startDate: DateTime(2026, 1, 1));

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns true when minRating is set', () {
        const filter = DiveFilterState(minRating: 3);

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns true when minBottomTimeMinutes is set', () {
        const filter = DiveFilterState(minBottomTimeMinutes: 30);

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns true when maxBottomTimeMinutes is set', () {
        const filter = DiveFilterState(maxBottomTimeMinutes: 60);

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns true when customFieldKey is set and non-empty', () {
        const filter = DiveFilterState(customFieldKey: 'visibility');

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns false when customFieldKey is empty string', () {
        const filter = DiveFilterState(customFieldKey: '');

        expect(filter.hasActiveFilters, isFalse);
      });

      test('returns true when favoritesOnly is true', () {
        const filter = DiveFilterState(favoritesOnly: true);

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns false when favoritesOnly is false', () {
        const filter = DiveFilterState(favoritesOnly: false);

        expect(filter.hasActiveFilters, isFalse);
      });

      test('returns true when decoOnly is true', () {
        const filter = DiveFilterState(decoOnly: true);

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns true when decoOnly is false', () {
        const filter = DiveFilterState(decoOnly: false);

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns true when noBuddyOnly is true', () {
        const filter = DiveFilterState(noBuddyOnly: true);

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns false when noBuddyOnly is false', () {
        const filter = DiveFilterState(noBuddyOnly: false);

        expect(filter.hasActiveFilters, isFalse);
      });

      test('returns true when noRoleOnly is true', () {
        const filter = DiveFilterState(noRoleOnly: true);

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns true when noEntryMethodOnly is true', () {
        const filter = DiveFilterState(noEntryMethodOnly: true);

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns true when noWaterType is true', () {
        const filter = DiveFilterState(noWaterType: true);

        expect(filter.hasActiveFilters, isTrue);
      });

      test('water types and noWaterType count as one axis', () {
        const filter = DiveFilterState(
          waterTypes: [WaterType.salt],
          noWaterType: true,
        );

        expect(filter.activeAxisCount, 1);
      });

      test('returns false when noRoleOnly is false', () {
        const filter = DiveFilterState(noRoleOnly: false);

        expect(filter.hasActiveFilters, isFalse);
      });

      test('returns true when diveIds is non-empty', () {
        const filter = DiveFilterState(diveIds: ['d1', 'd2']);

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns true when weekdays is non-empty', () {
        const filter = DiveFilterState(weekdays: [1, 3]);

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns true when buddyNameFilter is set and non-empty', () {
        const filter = DiveFilterState(buddyNameFilter: 'John');

        expect(filter.hasActiveFilters, isTrue);
      });

      test('returns false when buddyNameFilter is empty string', () {
        const filter = DiveFilterState(buddyNameFilter: '');

        expect(filter.hasActiveFilters, isFalse);
      });
    });

    group('copyWith', () {
      test('sets computerId', () {
        const original = DiveFilterState();

        final updated = original.copyWith(computerId: 'computer-a');

        expect(updated.computerId, 'computer-a');
      });

      test('preserves computerId when not specified', () {
        const original = DiveFilterState(computerId: 'computer-a');

        final updated = original.copyWith(minRating: 3);

        expect(updated.computerId, 'computer-a');
        expect(updated.minRating, 3);
      });

      test('clears computerId with clearComputerId', () {
        const original = DiveFilterState(computerId: 'computer-a');

        final updated = original.copyWith(clearComputerId: true);

        expect(updated.computerId, isNull);
      });

      test('clearComputerId takes precedence over new value', () {
        const original = DiveFilterState(computerId: 'computer-a');

        final updated = original.copyWith(
          computerId: 'computer-b',
          clearComputerId: true,
        );

        expect(updated.computerId, isNull);
      });

      test('sets decoOnly', () {
        const original = DiveFilterState();

        final updated = original.copyWith(decoOnly: true);

        expect(updated.decoOnly, isTrue);
      });

      test('clears decoOnly with clearDecoOnly', () {
        const original = DiveFilterState(decoOnly: false);

        final updated = original.copyWith(clearDecoOnly: true);

        expect(updated.decoOnly, isNull);
      });

      test('sets noBuddyOnly', () {
        const original = DiveFilterState();

        final updated = original.copyWith(noBuddyOnly: true);

        expect(updated.noBuddyOnly, isTrue);
      });

      test('clears noBuddyOnly with clearNoBuddyOnly', () {
        const original = DiveFilterState(noBuddyOnly: true);

        final updated = original.copyWith(clearNoBuddyOnly: true);

        expect(updated.noBuddyOnly, isNull);
      });

      test('sets noRoleOnly', () {
        const original = DiveFilterState();

        final updated = original.copyWith(noRoleOnly: true);

        expect(updated.noRoleOnly, isTrue);
      });

      test('clears noRoleOnly with clearNoRoleOnly', () {
        const original = DiveFilterState(noRoleOnly: true);

        final updated = original.copyWith(clearNoRoleOnly: true);

        expect(updated.noRoleOnly, isNull);
      });

      test('sets and clears noWaterType', () {
        const original = DiveFilterState();

        final updated = original.copyWith(noWaterType: true);

        expect(updated.noWaterType, isTrue);
        expect(updated.copyWith(clearNoWaterType: true).noWaterType, isNull);
      });

      test('sets and clears noEntryMethodOnly', () {
        const original = DiveFilterState();

        final updated = original.copyWith(noEntryMethodOnly: true);

        expect(updated.noEntryMethodOnly, isTrue);
        expect(
          updated.copyWith(clearNoEntryMethodOnly: true).noEntryMethodOnly,
          isNull,
        );
      });

      test('copyWith keeps noRoleOnly when another axis changes', () {
        const original = DiveFilterState(noRoleOnly: true);

        expect(original.copyWith(minDepth: 10).noRoleOnly, isTrue);
      });

      test('sets weekdays', () {
        const original = DiveFilterState();

        final updated = original.copyWith(weekdays: [1, 2]);

        expect(updated.weekdays, [1, 2]);
      });

      test('clears weekdays with clearWeekdays', () {
        const original = DiveFilterState(weekdays: [1, 2]);

        final updated = original.copyWith(clearWeekdays: true);

        expect(updated.weekdays, isEmpty);
      });

      test('sets and clears multiple fields simultaneously', () {
        const original = DiveFilterState(
          minRating: 3,
          computerId: 'computer-a',
          minBottomTimeMinutes: 30,
        );

        final updated = original.copyWith(
          clearMinRating: true,
          maxBottomTimeMinutes: 60,
          clearComputerId: true,
        );

        expect(updated.minRating, isNull);
        expect(updated.computerId, isNull);
        expect(updated.minBottomTimeMinutes, 30);
        expect(updated.maxBottomTimeMinutes, 60);
      });
    });

    group('equality', () {
      test('two filters with the same axes are equal', () {
        DiveFilterState make() => DiveFilterState(
          startDate: DateTime(2025, 1, 1),
          tagIds: const ['a', 'b'],
          weekdays: const [1],
          minDepth: 18,
          noBuddyOnly: true,
          query: ConditionNode(FieldPath(['weights']), QueryOp.isEmpty, null),
        );
        expect(make(), equals(make()));
        expect(make().hashCode, make().hashCode);
        expect(make(), isNot(equals(make().copyWith(minDepth: 19))));
        expect(
          make(),
          isNot(equals(make().copyWith(tagIds: const ['b', 'a']))),
          reason: 'list order is part of the value',
        );
        expect(const DiveFilterState(), const DiveFilterState());
      });
    });

    group('diveIdsLabel (#3805)', () {
      test('takes part in equality', () {
        const named = DiveFilterState(diveIds: ['a'], diveIdsLabel: 'One');
        const other = DiveFilterState(diveIds: ['a'], diveIdsLabel: 'Two');
        expect(named, isNot(equals(other)));
        expect(named.hashCode, isNot(other.hashCode));
      });

      test('clearing the dive ids clears the label', () {
        const named = DiveFilterState(diveIds: ['a'], diveIdsLabel: 'One');
        final cleared = named.copyWith(clearDiveIds: true);
        expect(cleared.diveIds, isEmpty);
        expect(cleared.diveIdsLabel, isNull);
      });

      test('a label alone is no axis', () {
        const labelled = DiveFilterState(diveIdsLabel: 'One');
        expect(labelled.hasActiveFilters, isFalse);
      });
    });

    group('query (#2365)', () {
      test('copyWith sets and clears the advanced query', () {
        final node = ConditionNode(
          FieldPath(['weights']),
          QueryOp.isEmpty,
          null,
        );
        final withQuery = const DiveFilterState().copyWith(query: node);
        expect(withQuery.query, node);
        expect(withQuery.hasActiveFilters, isTrue);
        expect(withQuery.copyWith(clearQuery: true).query, isNull);
        expect(withQuery.copyWith(clearQuery: true).hasActiveFilters, isFalse);
      });
    });

    group('explore axes (#2195)', () {
      // Behaviour against real rows lives in
      // dive_repository_explore_axes_filter_test, which runs every axis
      // through Statistics, the list and its count. These pin what each
      // axis lowers to, since toQuery() is now the only evaluator.
      ConditionNode c(List<String> path, QueryOp op, QueryValue v) =>
          ConditionNode(FieldPath(path), op, v);

      test('each axis lowers to its registry field', () {
        const f = DiveFilterState(
          minWaterTemp: 20,
          maxWaterTemp: 28,
          minVisibility: 15,
          maxVisibility: 40,
          waterTypes: [WaterType.salt, WaterType.fresh],
          speciesIds: ['sp_green_turtle'],
          siteIds: ['s1', 's2'],
        );
        final q = f.toQuery()! as AndNode;
        expect(
          q.children,
          containsAll(<QueryNode>[
            c(['waterTemp'], QueryOp.gte, const NumberValue(20, null)),
            c(['waterTemp'], QueryOp.lte, const NumberValue(28, null)),
            c(['visibility'], QueryOp.gte, const NumberValue(15, null)),
            c(['visibility'], QueryOp.lte, const NumberValue(40, null)),
            c(
              ['waterType'],
              QueryOp.inList,
              ListValue([const EnumValue('salt'), const EnumValue('fresh')]),
            ),
            c(
              ['sightings', 'species'],
              QueryOp.inList,
              ListValue([const RefValue('sp_green_turtle', 'sp_green_turtle')]),
            ),
            c(
              ['site'],
              QueryOp.inList,
              ListValue([
                const RefValue('s1', 's1'),
                const RefValue('s2', 's2'),
              ]),
            ),
          ]),
        );
      });

      test('a species filter makes the list follow the sightings table', () {
        // Replaces the retired per-axis sightings tick: a sighting is written
        // without a dives write, so the compiled query must name the table.
        const f = DiveFilterState(speciesIds: ['x']);
        expect(diveFilterTablesTouched(f), contains('sightings'));
        expect(
          diveFilterTablesTouched(const DiveFilterState(minDepth: 1)),
          isNot(contains('sightings')),
        );
      });

      test('an altitude filter follows site edits (#5783)', () {
        // A dive reads its site's altitude, so raising a site to 900 m must
        // refresh a list filtered on 800 m and over.
        expect(
          diveFilterTablesTouched(const DiveFilterState(minAltitude: 800)),
          contains('dive_sites'),
        );
      });

      test('two filters differing only in an explore axis are unequal', () {
        // The id-set family is keyed on filter equality, so a missing field
        // here would serve one filter's cached dives for another.
        expect(
          const DiveFilterState(minWaterTemp: 10),
          isNot(const DiveFilterState(minWaterTemp: 20)),
        );
        expect(
          const DiveFilterState(speciesIds: ['a']),
          isNot(const DiveFilterState(speciesIds: ['b'])),
        );
        expect(
          const DiveFilterState(siteIds: ['s1']),
          const DiveFilterState(siteIds: ['s1']),
        );
        expect(
          const DiveFilterState(waterTypes: [WaterType.salt]).hashCode,
          const DiveFilterState(waterTypes: [WaterType.salt]).hashCode,
        );
      });

      test('tank configuration axes compare by value', () {
        expect(
          const DiveFilterState(
            tankConfigurations: [TankBaseConfiguration.sidemount],
          ),
          const DiveFilterState(
            tankConfigurations: [TankBaseConfiguration.sidemount],
          ),
        );
        expect(
          const DiveFilterState(
            tankConfigurations: [TankBaseConfiguration.sidemount],
          ).hashCode,
          const DiveFilterState(
            tankConfigurations: [TankBaseConfiguration.sidemount],
          ).hashCode,
        );
        expect(
          const DiveFilterState(tankExtras: [TankConfigurationExtra.stages]),
          isNot(
            const DiveFilterState(tankExtras: [TankConfigurationExtra.decoGas]),
          ),
        );
      });

      test('tank configuration axes set and clear through copyWith', () {
        final set = const DiveFilterState().copyWith(
          tankConfigurations: [TankBaseConfiguration.rebreather],
          tankExtras: [TankConfigurationExtra.multiGas],
        );
        expect(set.tankConfigurations, [TankBaseConfiguration.rebreather]);
        expect(set.tankExtras, [TankConfigurationExtra.multiGas]);
        expect(set.activeAxisCount, 2);

        final cleared = set.copyWith(
          clearTankConfigurations: true,
          clearTankExtras: true,
        );
        expect(cleared.hasActiveFilters, isFalse);
        expect(cleared.toQuery(), isNull);
      });

      test('the axes count as active and clear through copyWith', () {
        const f = DiveFilterState(
          minWaterTemp: 1,
          maxVisibility: 2,
          waterTypes: [WaterType.salt],
          speciesIds: ['x'],
          siteIds: ['s'],
        );
        expect(f.hasActiveFilters, isTrue);
        final cleared = f.copyWith(
          clearMinWaterTemp: true,
          clearMaxVisibility: true,
          clearWaterTypes: true,
          clearSpeciesIds: true,
          clearSiteIds: true,
        );
        expect(cleared.hasActiveFilters, isFalse);
        expect(cleared.toQuery(), isNull);
      });
    });
  });

  group('activeAxisCount', () {
    test('an empty filter has no active axes', () {
      expect(const DiveFilterState().activeAxisCount, 0);
    });

    test('a range counts once, separate axes count each', () {
      expect(
        DiveFilterState(
          startDate: DateTime(2021),
          endDate: DateTime(2024),
        ).activeAxisCount,
        1,
      );
      expect(
        const DiveFilterState(minDepth: 10, maxDepth: 30).activeAxisCount,
        1,
      );
      expect(
        const DiveFilterState(
          minRating: 3,
          weekdays: [6, 7],
          computerId: 'c1',
        ).activeAxisCount,
        3,
      );
    });

    test('an altitude pair counts once, apart from depth (#5783)', () {
      expect(
        const DiveFilterState(
          minAltitude: 800,
          maxAltitude: 2000,
        ).activeAxisCount,
        1,
      );
      expect(
        const DiveFilterState(minDepth: 10, minAltitude: 800).activeAxisCount,
        2,
      );
    });

    test('altitude bounds copy, clear and compare (#5783)', () {
      const base = DiveFilterState(minAltitude: 800, maxAltitude: 2000);
      expect(base.copyWith(minDepth: 5).minAltitude, 800);
      final cleared = base.copyWith(clearMinAltitude: true);
      expect((cleared.minAltitude, cleared.maxAltitude), (null, 2000.0));
      expect(base.copyWith(clearMaxAltitude: true).maxAltitude, isNull);
      expect(base, isNot(equals(base.copyWith(maxAltitude: 2100))));
      expect(
        base,
        equals(const DiveFilterState(minAltitude: 800, maxAltitude: 2000)),
      );
      expect(base.hashCode, isNot(const DiveFilterState().hashCode));
    });

    test('an explore bound pair counts once, like depth', () {
      expect(
        const DiveFilterState(
          minWaterTemp: 10,
          maxWaterTemp: 20,
        ).activeAxisCount,
        1,
      );
      expect(
        const DiveFilterState(
          minVisibility: 5,
          maxVisibility: 30,
          waterTypes: [WaterType.salt],
        ).activeAxisCount,
        2,
      );
    });

    test('every axis hasActiveFilters knows counts', () {
      final singles = <DiveFilterState>[
        DiveFilterState(startDate: DateTime(2021)),
        DiveFilterState(endDate: DateTime(2021)),
        const DiveFilterState(diveTypeId: 't'),
        const DiveFilterState(siteId: 's'),
        const DiveFilterState(tripId: 't'),
        const DiveFilterState(diveCenterId: 'c'),
        const DiveFilterState(minDepth: 1),
        const DiveFilterState(maxDepth: 1),
        const DiveFilterState(minAltitude: 1),
        const DiveFilterState(maxAltitude: 1),
        const DiveFilterState(favoritesOnly: true),
        const DiveFilterState(excludedFromStatsOnly: true),
        const DiveFilterState(decoOnly: false),
        const DiveFilterState(noBuddyOnly: true),
        const DiveFilterState(noRoleOnly: true),
        const DiveFilterState(noWaterType: true),
        const DiveFilterState(noEntryMethodOnly: true),
        const DiveFilterState(tagIds: ['t']),
        const DiveFilterState(weekdays: [1]),
        const DiveFilterState(equipmentIds: ['e']),
        const DiveFilterState(buddyNameFilter: 'a'),
        const DiveFilterState(buddyId: 'b'),
        const DiveFilterState(diveIds: ['d']),
        const DiveFilterState(gasClass: DiveGasClass.nitrox),
        const DiveFilterState(minRating: 1),
        const DiveFilterState(minBottomTimeMinutes: 1),
        const DiveFilterState(maxBottomTimeMinutes: 1),
        const DiveFilterState(computerId: 'c'),
        const DiveFilterState(customFieldKey: 'k'),
        const DiveFilterState(
          equipmentAttrConditions: [
            EquipmentAttrCondition(
              key: 'hose_type',
              choices: {'hp'},
              types: {EquipmentType.hose},
            ),
          ],
        ),
        const DiveFilterState().copyWith(
          query: ConditionNode(FieldPath(['weights']), QueryOp.isEmpty, null),
        ),
        // Explore's axes (#2195).
        const DiveFilterState(minWaterTemp: 10),
        const DiveFilterState(maxWaterTemp: 20),
        const DiveFilterState(minVisibility: 10),
        const DiveFilterState(maxVisibility: 20),
        const DiveFilterState(waterTypes: [WaterType.salt]),
        const DiveFilterState(
          tankConfigurations: [TankBaseConfiguration.sidemount],
        ),
        const DiveFilterState(tankExtras: [TankConfigurationExtra.stages]),
        const DiveFilterState(speciesIds: ['sp']),
        const DiveFilterState(siteIds: ['s']),
      ];
      for (final f in singles) {
        expect(f.hasActiveFilters, isTrue);
        expect(f.activeAxisCount, 1, reason: f.toString());
      }
    });
  });

  group('axesSuspended (#2773)', () {
    final q = TextNode(['manta']);

    test('defaults off and joins value equality', () {
      const a = DiveFilterState(minDepth: 30);
      expect(a.axesSuspended, isFalse);
      expect(a, isNot(a.copyWith(axesSuspended: true)));
      expect(a.copyWith(axesSuspended: true).hashCode, isNot(a.hashCode));
    });

    test('copyWith keeps it unless told otherwise', () {
      final s = const DiveFilterState(
        minDepth: 30,
      ).copyWith(axesSuspended: true);
      expect(s.copyWith(maxDepth: 40).axesSuspended, isTrue);
      expect(s.copyWith(axesSuspended: false).axesSuspended, isFalse);
    });

    test('suspended axes still count, so the search stays open', () {
      final s = DiveFilterState(minDepth: 30, query: q, axesSuspended: true);
      expect(s.activeAxisCount, 2);
      expect(s.hasActiveFilters, isTrue);
    });

    test('panelAxisCount leaves the query out', () {
      expect(DiveFilterState(query: q).panelAxisCount, 0);
      expect(DiveFilterState(minDepth: 30, query: q).panelAxisCount, 1);
      expect(const DiveFilterState(minDepth: 30).panelAxisCount, 1);
    });

    test('effective is the query alone while suspended', () {
      final s = DiveFilterState(minDepth: 30, query: q, axesSuspended: true);
      expect(s.effective, DiveFilterState(query: q));
      final live = DiveFilterState(minDepth: 30, query: q);
      expect(identical(live.effective, live), isTrue);
    });
  });
}
