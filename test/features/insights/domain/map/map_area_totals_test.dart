import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/map/map_area_totals.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';

void main() {
  test('a point is in view inside the part of the map nothing covers', () {
    bool seen(double x, double y, {double covered = 0}) =>
        isInView(x, y, width: 400, height: 300, coveredBottom: covered);
    expect(seen(200, 150), isTrue);
    expect(seen(0, 0), isTrue);
    expect(seen(400, 300), isTrue);
    expect(seen(-1, 150), isFalse);
    expect(seen(401, 150), isFalse);
    expect(seen(200, -1), isFalse);
    expect(seen(200, 250), isTrue);
    expect(seen(200, 250, covered: 100), isFalse);
    expect(seen(200, 200, covered: 100), isTrue);
  });

  group('the totals', () {
    SiteMapAggregate site(String id, int dives, double? deepest) =>
        SiteMapAggregate(
          siteId: id,
          name: id,
          latitude: 0,
          longitude: 0,
          values: SiteMapValues(
            diveCount: dives,
            runtimeSeconds: dives * 60,
            deepestMeters: deepest,
          ),
        );

    test('put the sites together', () {
      final totals = AreaTotals.of([
        site('a', 3, 20),
        site('b', 5, 42),
        site('c', 1, null),
      ]);
      expect(totals.siteIds, ['a', 'b', 'c']);
      expect(totals.values.diveCount, 9);
      expect(totals.values.runtimeSeconds, 540);
      expect(totals.values.deepestMeters, 42);
    });

    test('of nothing are nothing', () {
      final totals = AreaTotals.of(const []);
      expect(totals.siteIds, isEmpty);
      expect(totals.values.diveCount, 0);
    });
  });
}
