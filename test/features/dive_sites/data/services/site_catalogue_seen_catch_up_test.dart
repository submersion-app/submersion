import 'dart:async';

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

  test('a site whose stored answers are not JSON is still seeded', () async {
    await linked('s1');
    await db.customStatement(
      "UPDATE dive_sites SET catalogue_answers = 'not json' WHERE id = 's1'",
    );
    expect(await catchUp().run(diverId: 'd1'), 1);
    expect((await answersOf('s1')).seen.keys, ['r1']);
  });

  test('a link whose remembered entry is malformed is seeded again', () async {
    await linked('s1');
    await db.customStatement(
      'UPDATE dive_sites SET catalogue_answers = '
      """'{"seen":{"r1":{"at":"2026-05-01T00:00:00.000Z","v":5}}}' """
      "WHERE id = 's1'",
    );
    expect(await catchUp().run(diverId: 'd1'), 1);
    expect((await answersOf('s1')).seen['r1']!.asOf, date);
  });

  test('an edit made while it runs is still in the change log', () async {
    await linked('s1');
    await linked('s2');
    await sites.createSite(
      const DiveSite(id: 'mine', diverId: 'd1', name: 'Mine'),
    );
    final changeLog = ChangeLogRepository();
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');
    await db.customStatement('DELETE FROM change_log_events');
    final mine = (await sites.getSiteById('mine'))!;
    // The diver renames a site from another screen while the catch-up is
    // writing: outside its zone, as an unrelated save is.
    final racing = _Racing(
      () => Zone.root.run(
        () => sites.updateSite(mine.copyWith(name: 'Mine renamed')),
      ),
    );
    await SiteCatalogueSeenCatchUp(
      catalogue: catalogue,
      fills: racing,
    ).run(diverId: 'd1');
    await racing.edit;
    await changeLog.settleAll();
    final events = await db
        .customSelect(
          "SELECT id FROM change_log_events WHERE record_id = 'mine'",
        )
        .get();
    expect(events, isNotEmpty);
  });
}

/// Starts [edit] when the catch-up makes its first answers write.
class _Racing extends SiteCatalogueFillRepository {
  _Racing(this._start) : super(stamper: _Stamper(true));

  final Future<void> Function() _start;
  Future<void> edit = Future.value();
  var _started = false;

  @override
  Future<bool> updateAnswers(
    String siteId,
    SiteCatalogueAnswers Function(SiteCatalogueAnswers current) change, {
    String? actingDiverId,
    String? whenLinkedTo,
  }) {
    if (!_started) {
      _started = true;
      edit = _start();
    }
    return super.updateAnswers(
      siteId,
      change,
      actingDiverId: actingDiverId,
      whenLinkedTo: whenLinkedTo,
    );
  }
}
