import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/geocoding/sea_area.dart';
import 'package:submersion/core/services/geocoding/sea_area_index.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

import '../../../../helpers/test_database.dart';

SeaArea _sea(String name, Map<String, String> names) => SeaArea(
  name: name,
  minLon: 0,
  minLat: 0,
  maxLon: 0,
  maxLat: 0,
  areaSquareDegrees: 1,
  polygons: const [],
  localizedNames: names,
);

final _table = SeaAreaIndex([
  _sea('Mediterranean Sea', {'fr': 'mer Méditerranée'}),
  _sea('Adriatic Sea', {'fr': 'mer Adriatique'}),
  _sea('Red Sea', {'fr': 'mer Rouge'}),
  _sea('North Sea', {'fr': 'mer du Nord'}),
  _sea('Black Sea', {'fr': 'mer Noire'}),
]);

/// The diver's own sites keep their sea in the language it was named in.
/// A search that names a sea finds them by it, and by the seas inside it,
/// as the built-in catalogue's search does (#4990).
void main() {
  late SiteRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = SiteRepository(seaAreas: () async => _table);
    for (final site in const [
      DiveSite(
        id: 'malta',
        name: 'Blue Hole',
        bodyOfWater: 'Mediterranean Sea',
      ),
      DiveSite(
        id: 'croatia',
        name: 'Baron Gautsch',
        bodyOfWater: 'Adriatic Sea',
      ),
      DiveSite(id: 'french', name: 'Cathedral', bodyOfWater: 'mer Adriatique'),
      DiveSite(id: 'egypt', name: 'Thistlegorm', bodyOfWater: 'mer Rouge'),
      DiveSite(id: 'none', name: 'Quarry'),
    ]) {
      await repository.createSite(site);
    }
  });

  tearDown(tearDownTestDatabase);

  Future<Set<String>> idsFor(String query) async => {
    for (final site in await repository.searchSites(query)) site.id,
  };

  test('a search for a sea finds the sites in the seas inside it', () async {
    expect(await idsFor('Mediterranean'), {'malta', 'croatia', 'french'});
  });

  test('finds a sea stored in another language by its English name and '
      'the other way round', () async {
    expect(await idsFor('Red Sea'), {'egypt'});
    expect(await idsFor('Méditerranée'), {'malta', 'croatia', 'french'});
  });

  test('a sea inside another does not bring in the larger one', () async {
    expect(await idsFor('Adriatic'), {'croatia', 'french'});
  });

  test(
    'without the sea table a sea is found by its stored words only',
    () async {
      repository = SiteRepository(seaAreas: () async => null);

      expect(await idsFor('Mediterranean'), {'malta'});
    },
  );
}
