import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/visibility/visibility_filter.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/marine_life/data/repositories/species_gallery_repository.dart';
import 'package:submersion/features/media/data/repositories/media_library_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_media_repository.dart';

import '../../../helpers/test_database.dart';

/// A photo on a trip itself (issue #1746) shows to a profile only where its
/// trip does: owned, shared with everyone or with that profile, and not
/// hidden. Every other row passes. Both forms, Drift and raw SQL, agree.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      'INSERT INTO divers (id, name, created_at, updated_at) VALUES '
      "('a', 'Ana', 0, 0), ('b', 'Ben', 0, 0), ('c', 'Cy', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO trips (id, name, start_date, end_date, diver_id, '
      'is_shared, created_at, updated_at) VALUES '
      "('own', 'Own', 0, 1, 'a', 0, 0, 0), "
      "('all', 'All', 0, 1, 'a', 1, 0, 0), "
      "('hid', 'Hidden', 0, 1, 'b', 0, 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO trip_shares (id, trip_id, diver_id, created_at) '
      "VALUES ('s', 'own', 'c', 0)",
    );
    await db.customStatement(
      'INSERT INTO trip_hides (id, trip_id, diver_id, created_at) '
      "VALUES ('h', 'hid', 'b', 0)",
    );
    await db.customStatement(
      'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
      "VALUES ('dv', 0, 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO media (id, file_path, file_type, created_at, updated_at, '
      'trip_id, dive_id) VALUES '
      "('m-own', 'a', 'photo', 1, 1, 'own', NULL), "
      "('m-all', 'b', 'photo', 1, 1, 'all', NULL), "
      "('m-hid', 'c', 'photo', 1, 1, 'hid', NULL), "
      "('m-loose', 'd', 'photo', 1, 1, NULL, NULL), "
      "('m-dive', 'e', 'photo', 1, 1, NULL, 'dv')",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<Set<String>> drift(String? diverId) async {
    final m = db.media;
    final rows =
        await (db.selectOnly(m)
              ..addColumns([m.id])
              ..where(VisibilityFilter.tripMediaVisibleTo(db, m, diverId)))
            .get();
    return {for (final r in rows) r.read(m.id)!};
  }

  Future<Set<String>> sql(String diverId) async {
    final rows = await db
        .customSelect(
          'SELECT m.id AS id FROM media m '
          'WHERE ${VisibilityFilter.tripMediaVisibleSql('m', '?')}',
          variables: [Variable.withString(diverId)],
        )
        .get();
    return {for (final r in rows) r.read<String>('id')};
  }

  const everyone = {'m-loose', 'm-dive', 'm-all'};

  for (final (name, read) in [
    ('Drift', (String d) => drift(d)),
    ('SQL', (String d) => sql(d)),
  ]) {
    group(name, () {
      test('the owner sees its trip photos', () async {
        expect(await read('a'), {...everyone, 'm-own'});
      });

      test('a profile it is shared with sees them', () async {
        expect(await read('c'), {...everyone, 'm-own'});
      });

      test('a profile that hid the trip does not', () async {
        expect(await read('b'), everyone);
      });
    });
  }

  test('no profile sees everything', () async {
    expect(await drift(null), {...everyone, 'm-own', 'm-hid'});
  });

  test(
    "a site's photos leave out one on a trip the profile cannot see",
    () async {
      await db.customStatement(
        'INSERT INTO dive_sites (id, name, created_at, updated_at) '
        "VALUES ('s1', 'Reef', 0, 0)",
      );
      await db.customStatement(
        'INSERT INTO media (id, file_path, file_type, created_at, updated_at, '
        'site_id, trip_id) VALUES '
        "('s-hid', 'f', 'photo', 1, 1, 's1', 'hid'), "
        "('s-own', 'g', 'photo', 1, 1, 's1', 'own'), "
        "('s-plain', 'h', 'photo', 1, 1, 's1', NULL)",
      );
      final repo = MediaRepository();
      Future<Set<String>> site(String? diverId) async => {
        for (final m in await repo.getMediaForSiteVisibleTo(
          's1',
          diverId: diverId,
        ))
          m.id,
      };

      expect(await site('a'), {'s-own', 's-plain'});
      expect(await site('b'), {'s-plain'});
      expect(await site('c'), {'s-own', 's-plain'});
      expect(await site(null), {'s-hid', 's-own', 's-plain'});
      expect(await repo.getMediaCountForSiteVisibleTo('s1', diverId: 'b'), 1);
      expect(await repo.getMediaCountForSiteVisibleTo('s1', diverId: null), 3);
    },
  );

  // A share given, a hide set or a trip's sharing switched changes which trip
  // photos show without a media row being written, so every reader of them
  // must tick: the site card, trip gallery, buddy and species photos re-read
  // on watchMediaChanges, the trip previews on watchPreviewChanges.
  for (final (name, watch) in [
    ('watchMediaChanges', () => MediaRepository().watchMediaChanges()),
    (
      'trip watchPreviewChanges',
      () => TripMediaRepository().watchPreviewChanges(),
    ),
    (
      'watchLibraryChanges',
      () => MediaLibraryRepository().watchLibraryChanges(),
    ),
    ('watchMapChanges', () => MediaLibraryRepository().watchMapChanges()),
    (
      'species gallery watchChanges',
      () => SpeciesGalleryRepository().watchChanges(),
    ),
  ]) {
    for (final (change, write) in [
      (
        'a trip share',
        () => db
            .into(db.tripShares)
            .insert(
              TripSharesCompanion.insert(
                id: 's2',
                tripId: 'hid',
                diverId: 'a',
                createdAt: 0,
              ),
            ),
      ),
      (
        "a trip's sharing",
        () => (db.update(db.trips)..where((t) => t.id.equals('own'))).write(
          const TripsCompanion(isShared: Value(true)),
        ),
      ),
      (
        'a trip hide',
        () => db
            .into(db.tripHides)
            .insert(
              TripHidesCompanion.insert(
                id: 'h2',
                tripId: 'all',
                diverId: 'c',
                createdAt: 0,
              ),
            ),
      ),
    ]) {
      test('$name ticks on $change', () async {
        var ticks = 0;
        final sub = watch().listen((_) => ticks++);
        addTearDown(sub.cancel);
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final before = ticks;

        await write();
        await Future<void>.delayed(const Duration(milliseconds: 400));

        expect(ticks, greaterThan(before));
      });
    }
  }
}
