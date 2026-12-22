import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

import '../../../../helpers/test_database.dart';

/// A site's own dive type list (issue #2026) is stored, changed and
/// cleared; null and an empty list stay distinct.
void main() {
  late SiteRepository sites;

  setUp(() async {
    await setUpTestDatabase();
    sites = SiteRepository();
  });

  tearDown(tearDownTestDatabase);

  test('a site without a list reads back null', () async {
    await sites.createSite(const DiveSite(id: 's1', name: 'Reef'));
    expect((await sites.getSiteById('s1'))!.diveTypeIds, isNull);
    final raw = await DatabaseService.instance.database
        .customSelect("SELECT dive_type_ids FROM dive_sites WHERE id = 's1'")
        .getSingle();
    expect(raw.data['dive_type_ids'], isNull);
  });

  test('create round-trips a list', () async {
    await sites.createSite(
      const DiveSite(id: 's1', name: 'Dos Ojos', diveTypeIds: ['cave']),
    );
    expect((await sites.getSiteById('s1'))!.diveTypeIds, ['cave']);
  });

  test('an empty list stays empty, not null', () async {
    await sites.createSite(
      const DiveSite(id: 's1', name: 'Pool', diveTypeIds: []),
    );
    final read = (await sites.getSiteById('s1'))!.diveTypeIds;
    expect(read, isNotNull);
    expect(read, isEmpty);
  });

  test('update changes and clears it', () async {
    await sites.createSite(
      const DiveSite(id: 's1', name: 'Dos Ojos', diveTypeIds: ['cave']),
    );
    final site = (await sites.getSiteById('s1'))!;
    await sites.updateSite(site.copyWith(diveTypeIds: ['cavern', 'cave']));
    expect((await sites.getSiteById('s1'))!.diveTypeIds, ['cavern', 'cave']);
    await sites.updateSite(
      (await sites.getSiteById('s1'))!.copyWith(clearDiveTypeIds: true),
    );
    expect((await sites.getSiteById('s1'))!.diveTypeIds, isNull);
  });
}
