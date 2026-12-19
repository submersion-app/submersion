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
}
