import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

import '../../../../helpers/test_database.dart';

/// A site's bearing to shore (issue #5686) is stored, changed, cleared and
/// survives a merge and its undo.
void main() {
  late SiteRepository sites;

  setUp(() async {
    await setUpTestDatabase();
    sites = SiteRepository();
  });

  tearDown(tearDownTestDatabase);

  test('create round-trips the bearing', () async {
    await sites.createSite(
      const DiveSite(id: 's1', name: 'Octopus Hole', shoreBearingDeg: 275),
    );
    expect((await sites.getSiteById('s1'))!.shoreBearingDeg, 275);
  });

  test('a site made without one reads null', () async {
    await sites.createSite(const DiveSite(id: 's1', name: 'Octopus Hole'));
    expect((await sites.getSiteById('s1'))!.shoreBearingDeg, isNull);
  });

  test('update changes it and clears it', () async {
    await sites.createSite(
      const DiveSite(id: 's1', name: 'Octopus Hole', shoreBearingDeg: 275),
    );
    var site = (await sites.getSiteById('s1'))!;

    await sites.updateSite(site.copyWith(shoreBearingDeg: 90));
    site = (await sites.getSiteById('s1'))!;
    expect(site.shoreBearingDeg, 90);

    await sites.updateSite(site.copyWith(clearShoreBearingDeg: true));
    expect((await sites.getSiteById('s1'))!.shoreBearingDeg, isNull);
  });

  test('north is a bearing, not an empty value', () async {
    await sites.createSite(
      const DiveSite(id: 's1', name: 'Octopus Hole', shoreBearingDeg: 0),
    );
    final site = (await sites.getSiteById('s1'))!;
    expect(site.shoreBearingDeg, 0);
    expect(site.hasAccessInfo, isTrue);
  });

  test('a site with only a bearing has access information', () {
    expect(const DiveSite(id: 's', name: 'S').hasAccessInfo, isFalse);
    expect(
      const DiveSite(id: 's', name: 'S', shoreBearingDeg: 275).hasAccessInfo,
      isTrue,
    );
  });

  test('two sites differing only in bearing are not equal', () {
    const a = DiveSite(id: 's', name: 'S', shoreBearingDeg: 275);
    expect(a, isNot(a.copyWith(shoreBearingDeg: 90)));
    expect(a, a.copyWith());
  });

  test('a merge keeps the chosen bearing and its undo restores both', () async {
    final keep = await sites.createSite(
      const DiveSite(id: 'keep', name: 'Octopus Hole', shoreBearingDeg: 275),
    );
    await sites.createSite(
      const DiveSite(id: 'lose', name: 'Octopus Hol', shoreBearingDeg: 90),
    );

    final snapshot = await sites.mergeSites(
      mergedSite: keep.copyWith(shoreBearingDeg: 90),
      siteIds: ['keep', 'lose'],
    );
    expect(snapshot, isNotNull);
    expect((await sites.getSiteById('keep'))!.shoreBearingDeg, 90);

    await sites.undoMerge(snapshot!);
    expect((await sites.getSiteById('keep'))!.shoreBearingDeg, 275);
    expect((await sites.getSiteById('lose'))!.shoreBearingDeg, 90);
  });
}
