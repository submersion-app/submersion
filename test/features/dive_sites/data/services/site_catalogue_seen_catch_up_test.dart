import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_catalogue_fill_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/data/services/site_catalogue_seen_catch_up.dart';
import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_updates.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_catalogue_answers.dart';

import '../../../../helpers/fake_site_catalogue.dart';
import '../../../../helpers/shared_items_fixture.dart';
import '../../../../helpers/test_database.dart';

/// The one-time catch-up for sites (issue #5218): links made before
/// catalogue values were remembered get the catalogue's current values.
const _record = CatalogueSite(
  id: 'r1',
  name: 'SS Thistlegorm',
  location: GeoPoint(27.8138, 33.92),
  maxDepth: 32,
  country: 'Egypt',
  source: 'ukho',
);

/// A stamper that lets the profile edit, or not.
class _Stamper extends LibraryEditStamper {
  _Stamper(this.allow);

  final bool allow;

  @override
  Future<bool> mayEdit(String siteId, {String? actingDiverId}) async => allow;
}

void main() {
  late AppDatabase db;
  late SiteRepository sites;
  late FakeSiteCatalogue catalogue;
  final date = DateTime.utc(2026, 11, 17);

  setUp(() async {
    db = await setUpTestDatabase();
    sites = SiteRepository();
    catalogue = FakeSiteCatalogue(const [_record])..generated = date;
    await seedDivers(db, ['d1']);
  });
  tearDown(tearDownTestDatabase);

  SiteCatalogueSeenCatchUp catchUp({bool allow = true}) =>
      SiteCatalogueSeenCatchUp(
        catalogue: catalogue,
        sites: sites,
        fills: SiteCatalogueFillRepository(stamper: _Stamper(allow)),
      );

  Future<void> linked(
    String id, {
    String? link = 'r1',
    SiteCatalogueAnswers answers = SiteCatalogueAnswers.empty,
  }) => sites.createSite(
    DiveSite(
      id: id,
      diverId: 'd1',
      name: 'Thistlegorm',
      maxDepth: 30,
      catalogueId: link,
      catalogueAnswers: answers,
    ),
  );

  Future<SiteCatalogueAnswers> answersOf(String id) async =>
      (await sites.getSiteById(id))!.catalogueAnswers;

  test('seeds a link that has no seen', () async {
    await linked('s1');
    expect(await catchUp().run(diverId: 'd1'), 1);
    final seen = (await answersOf('s1')).seen['r1']!;
    expect(seen.asOf, date);
    expect(seen.values, siteCatalogueSeenValues(_record));
    expect(await catchUp().run(diverId: 'd1'), 0);
  });

  test('leaves seen that exists', () async {
    final remembered = SiteCatalogueAnswers.empty.withSeen(
      'r1',
      DateTime.utc(2026, 5, 1),
      {
        'depth': [null, 30.0],
      },
    );
    await linked('s1', answers: remembered);
    expect(await catchUp().run(diverId: 'd1'), 0);
    expect(await answersOf('s1'), remembered);
  });

  test('skips a site whose record the catalogue lacks, or unlinked', () async {
    await linked('s1', link: 'gone');
    await linked('s2', link: null);
    expect(await catchUp().run(diverId: 'd1'), 0);
    expect((await answersOf('s1')).seen, isEmpty);
  });

  test('skips a site the diver may not edit', () async {
    await linked('s1');
    expect(await catchUp(allow: false).run(diverId: 'd1'), 0);
    expect((await answersOf('s1')).seen, isEmpty);
  });

  test('an undated catalogue writes nothing', () async {
    await linked('s1');
    catalogue.generated = null;
    expect(await catchUp().run(diverId: 'd1'), 0);
    expect((await answersOf('s1')).seen, isEmpty);
  });

  test('records no diver change', () async {
    await linked('s1');
    final changeLog = ChangeLogRepository();
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');
    await db.customStatement('DELETE FROM change_log_events');
    await catchUp().run(diverId: 'd1');
    await changeLog.settleAll();
    expect(
      await db.customSelect('SELECT id FROM change_log_operations').get(),
      isEmpty,
    );
    expect(
      await db.customSelect('SELECT id FROM change_log_events').get(),
      isEmpty,
    );
  });
}
