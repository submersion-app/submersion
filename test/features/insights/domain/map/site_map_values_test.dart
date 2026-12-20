import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';

void main() {
  group('SumCount', () {
    test('mean is the sum over the count', () {
      expect(const SumCount(42, 2).mean, 21);
    });

    test('mean of nothing is null, not zero', () {
      expect(SumCount.zero.mean, isNull);
    });

    test('adding two adds both parts', () {
      expect(
        const SumCount(10, 1) + const SumCount(5, 2),
        const SumCount(15, 3),
      );
    });
  });

  group('SiteMapValues.combine', () {
    test('adds counts and time', () {
      final c = SiteMapValues.combine([
        const SiteMapValues(diveCount: 3, runtimeSeconds: 600),
        const SiteMapValues(diveCount: 2, runtimeSeconds: 300),
      ]);
      expect(c.diveCount, 5);
      expect(c.runtimeSeconds, 900);
    });

    test('takes the deepest and skips nulls', () {
      final c = SiteMapValues.combine([
        const SiteMapValues(diveCount: 1, runtimeSeconds: 0, deepestMeters: 18),
        const SiteMapValues(diveCount: 1, runtimeSeconds: 0),
        const SiteMapValues(diveCount: 1, runtimeSeconds: 0, deepestMeters: 42),
      ]);
      expect(c.deepestMeters, 42);
    });

    test('weights a mean by the dives that have a value', () {
      // 200 dives averaging 10, 2 dives averaging 30: (2000 + 60) / 202.
      final c = SiteMapValues.combine([
        const SiteMapValues(
          diveCount: 200,
          runtimeSeconds: 0,
          waterTemperature: SumCount(2000, 200),
        ),
        const SiteMapValues(
          diveCount: 5,
          runtimeSeconds: 0,
          waterTemperature: SumCount(60, 2),
        ),
      ]);
      expect(
        c.measure(SiteMapMeasure.waterTemperature),
        closeTo(10.198, 0.001),
      );
    });

    test('combines average depth and rating the same way', () {
      final c = SiteMapValues.combine([
        const SiteMapValues(
          diveCount: 1,
          runtimeSeconds: 0,
          averageDepth: SumCount(12, 1),
          rating: SumCount(4, 1),
        ),
        const SiteMapValues(
          diveCount: 1,
          runtimeSeconds: 0,
          averageDepth: SumCount(18, 1),
          rating: SumCount(2, 1),
        ),
      ]);
      expect(c.measure(SiteMapMeasure.averageDepth), 15);
      expect(c.measure(SiteMapMeasure.rating), 3);
    });

    test('of nothing is an empty value', () {
      final c = SiteMapValues.combine(const []);
      expect(c.diveCount, 0);
      expect(c.runtimeSeconds, 0);
      expect(c.measure(SiteMapMeasure.averageDepth), isNull);
      expect(c.measure(SiteMapMeasure.deepest), isNull);
    });
  });

  group('SiteMapValues', () {
    test('a measure nobody recorded is null, not zero', () {
      const v = SiteMapValues(diveCount: 4, runtimeSeconds: 0);
      expect(v.measure(SiteMapMeasure.rating), isNull);
      expect(v.measure(SiteMapMeasure.deepest), isNull);
      expect(v.measure(SiteMapMeasure.waterTemperature), isNull);
    });

    test('size reads dives, seconds, or one', () {
      const v = SiteMapValues(diveCount: 7, runtimeSeconds: 1200);
      expect(v.size(SiteMapSizeBy.dives), 7);
      expect(v.size(SiteMapSizeBy.time), 1200);
      expect(v.size(SiteMapSizeBy.same), 1);
    });

    test('copyWith replaces only what it is given', () {
      const v = SiteMapValues(diveCount: 7, runtimeSeconds: 1200);
      final w = v.copyWith(deepestMeters: 30);
      expect(w.diveCount, 7);
      expect(w.runtimeSeconds, 1200);
      expect(w.deepestMeters, 30);
    });
  });

  group('SiteMapAggregate', () {
    test('two aggregates for one site are equal', () {
      const values = SiteMapValues(diveCount: 1, runtimeSeconds: 0);
      expect(
        const SiteMapAggregate(
          siteId: 's1',
          name: 'A',
          latitude: 1,
          longitude: 2,
          values: values,
        ),
        const SiteMapAggregate(
          siteId: 's1',
          name: 'A',
          latitude: 1,
          longitude: 2,
          values: values,
        ),
      );
    });
  });

  group('SiteMapColorBy', () {
    test('choices compare by value', () {
      expect(
        const SiteMapColorMeasure(SiteMapMeasure.rating),
        const SiteMapColorMeasure(SiteMapMeasure.rating),
      );
      expect(
        const SiteMapColorCategory(SiteMapCategory.gas),
        isNot(const SiteMapColorCategory(SiteMapCategory.entry)),
      );
      expect(const SiteMapColorNone(), const SiteMapColorNone());
      expect(
        const SiteMapColorNone(),
        isNot(const SiteMapColorMeasure(SiteMapMeasure.rating)),
      );
    });

    test('equal choices hash alike', () {
      expect(
        const SiteMapColorCategory(SiteMapCategory.gas).hashCode,
        const SiteMapColorCategory(SiteMapCategory.gas).hashCode,
      );
    });
  });

  group('step 2 values', () {
    final first = DateTime.utc(2014, 3, 1);
    final last = DateTime.utc(2025, 6, 1);

    test('measure reads the new values', () {
      final v = SiteMapValues(
        diveCount: 4,
        runtimeSeconds: 0,
        speciesIds: const {'a', 'b', 'c'},
        money: const SumCount(300, 2),
        firstDive: first,
        lastDive: last,
        recentDives: 5,
        priorDives: 2,
        gearDives: 3,
      );
      expect(v.measure(SiteMapMeasure.species), 3);
      expect(v.measure(SiteMapMeasure.spentPerDive), 150);
      expect(
        v.measure(SiteMapMeasure.firstVisit),
        first.millisecondsSinceEpoch.toDouble(),
      );
      expect(
        v.measure(SiteMapMeasure.lastVisit),
        last.millisecondsSinceEpoch.toDouble(),
      );
      expect(v.measure(SiteMapMeasure.yearChange), 3);
      expect(v.measure(SiteMapMeasure.gearShare), 75);
    });

    test('measure is null without the new values', () {
      const v = SiteMapValues(diveCount: 4, runtimeSeconds: 0);
      for (final m in [
        SiteMapMeasure.species,
        SiteMapMeasure.spentPerDive,
        SiteMapMeasure.firstVisit,
        SiteMapMeasure.lastVisit,
        SiteMapMeasure.yearChange,
        SiteMapMeasure.gearShare,
      ]) {
        expect(v.measure(m), isNull, reason: m.name);
      }
      expect(
        const SiteMapValues(
          diveCount: 1,
          runtimeSeconds: 0,
          recentDives: 0,
          priorDives: 0,
        ).measure(SiteMapMeasure.yearChange),
        isNull,
      );
    });

    test('combine treats empty extras as zero', () {
      final c = SiteMapValues.combine([
        const SiteMapValues(
          diveCount: 1,
          runtimeSeconds: 0,
          speciesIds: {'a'},
          recentDives: 2,
        ),
        const SiteMapValues(diveCount: 1, runtimeSeconds: 0, priorDives: 1),
      ]);
      expect(c.speciesIds, {'a'});
      expect(c.recentDives, 2);
      expect(c.priorDives, 1);
      expect(c.measure(SiteMapMeasure.yearChange), 1);
      expect(c.gearDives, isNull);
    });

    test('combine takes earliest first visit, latest last visit, union of '
        'species, summed money', () {
      final c = SiteMapValues.combine([
        SiteMapValues(
          diveCount: 1,
          runtimeSeconds: 0,
          firstDive: DateTime.utc(2016),
          lastDive: DateTime.utc(2020),
          speciesIds: const {'a', 'b'},
          money: const SumCount(100, 1),
          gearDives: 1,
        ),
        SiteMapValues(
          diveCount: 1,
          runtimeSeconds: 0,
          firstDive: DateTime.utc(2012),
          lastDive: DateTime.utc(2024),
          speciesIds: const {'b', 'c'},
          money: const SumCount(50, 1),
        ),
      ]);
      expect(c.firstDive, DateTime.utc(2012));
      expect(c.lastDive, DateTime.utc(2024));
      expect(c.speciesIds, {'a', 'b', 'c'});
      expect(c.money, const SumCount(150, 2));
      expect(c.gearDives, 1);
    });

    test('size reads species and money', () {
      const v = SiteMapValues(
        diveCount: 1,
        runtimeSeconds: 0,
        speciesIds: {'a', 'b'},
        money: SumCount(80, 1),
      );
      expect(v.size(SiteMapSizeBy.species), 2);
      expect(v.size(SiteMapSizeBy.money), 80);
    });
  });
}
