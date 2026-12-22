import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';

import '../../../../helpers/test_database.dart';
import 'map_test_seed.dart';

void main() {
  late InsightsRepository repository;
  late MapTestSeed seed;

  setUp(() async {
    final db = await setUpTestDatabase();
    repository = InsightsRepository();
    seed = MapTestSeed(db);
  });

  tearDown(tearDownTestDatabase);

  DateTime day(int d) => DateTime.utc(2025, 3, d, 9);

  Future<List<SiteJourneyPair>> pairs({String? diverId}) =>
      repository.getSiteJourneyPairs(diverId: diverId);

  (String, String) ids(SiteJourneyPair p) => (p.siteAId, p.siteBId);

  test(
    'a back-and-forth between two sites is one pair, counted per hop',
    () async {
      final a = await seed.site();
      final b = await seed.site();
      await seed.dive(siteId: a, at: day(1));
      await seed.dive(siteId: a, at: day(2));
      await seed.dive(siteId: b, at: day(3));
      await seed.dive(siteId: a, at: day(4));

      final result = await pairs();
      expect(result, hasLength(1));
      expect(result.single.trips, 2);
      expect(result.single.lastTravelled, day(4));
    },
  );

  test('a chain of sites gives one pair per hop, oldest first', () async {
    final a = await seed.site();
    final b = await seed.site();
    final c = await seed.site();
    await seed.dive(siteId: a, at: day(1));
    await seed.dive(siteId: b, at: day(2));
    await seed.dive(siteId: c, at: day(3));

    final result = await pairs();
    expect(result.map(ids), [(a, b), (b, c)]);
  });

  test('repeat dives at one site make no pair', () async {
    final a = await seed.site();
    await seed.dive(siteId: a, at: day(1));
    await seed.dive(siteId: a, at: day(2));

    expect(await pairs(), isEmpty);
  });

  test('a dive with no site, or an off-map site, is skipped and its '
      'neighbours are joined', () async {
    final a = await seed.site();
    final b = await seed.site();
    final c = await seed.site();
    final offMap = await seed.site(lat: null);
    await seed.dive(siteId: a, at: day(1));
    await seed.dive(siteId: null, at: day(2));
    await seed.dive(siteId: b, at: day(3));
    await seed.dive(siteId: offMap, at: day(4));
    await seed.dive(siteId: c, at: day(5));

    final result = await pairs();
    expect(result.map(ids), [(a, b), (b, c)]);
  });

  test('planned, excluded and other divers\' dives neither make nor break '
      'a pair', () async {
    final me = await seed.diver();
    final other = await seed.diver();
    final a = await seed.site();
    final b = await seed.site();
    final c = await seed.site();
    await seed.dive(siteId: a, diverId: me, at: day(1));
    await seed.dive(siteId: c, diverId: me, at: day(2), planned: true);
    await seed.dive(siteId: c, diverId: me, at: day(3), excluded: true);
    await seed.dive(siteId: c, diverId: other, at: day(4));
    await seed.dive(siteId: b, diverId: me, at: day(5));

    final result = await pairs(diverId: me);
    expect(result.map(ids), [(a, b)]);
  });

  test('the first site id is always the smaller', () async {
    final a = await seed.site();
    final b = await seed.site();
    await seed.dive(siteId: b, at: day(1));
    await seed.dive(siteId: a, at: day(2));

    final pair = (await pairs()).single;
    expect(pair.siteAId.compareTo(pair.siteBId), lessThan(0));
  });

  test('a pair carries both sites\' coordinates', () async {
    final a = await seed.site(lat: 10, lon: 179);
    final b = await seed.site(lat: -3, lon: -179);
    await seed.dive(siteId: a, at: day(1));
    await seed.dive(siteId: b, at: day(2));

    final pair = (await pairs()).single;
    final first = pair.siteAId == a;
    expect(pair.latitudeA, first ? 10 : -3);
    expect(pair.longitudeA, first ? 179 : -179);
    expect(pair.latitudeB, first ? -3 : 10);
    expect(pair.longitudeB, first ? -179 : 179);
  });
}
