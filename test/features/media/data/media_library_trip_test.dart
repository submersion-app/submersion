import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_library_repository.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/media/domain/entities/media_library_grouping.dart';
import 'package:submersion/features/media/presentation/widgets/media_library_groupers.dart';

import '../../../helpers/test_database.dart';

/// Photos on a trip itself in the Media library (issue #1746): a Trip kind
/// in the Attached to facet, the trip filter's own rows, and a group per
/// trip in the By dive view.
void main() {
  late AppDatabase db;
  final repo = MediaLibraryRepository();

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      'INSERT INTO trips (id, name, start_date, end_date, created_at, '
      "updated_at) VALUES ('t1', 'Bonaire', 0, 1, 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO dives (id, dive_date_time, trip_id, created_at, '
      "updated_at) VALUES ('dive', 1, 't1', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO media (id, file_path, file_type, taken_at, created_at, '
      'updated_at, dive_id, trip_id) VALUES '
      "('dive-photo', 'a', 'photo', 5, 1, 1, 'dive', NULL), "
      "('dinner', 'b', 'photo', 4, 1, 1, NULL, 't1'), "
      "('loose', 'c', 'photo', 3, 1, 1, NULL, NULL)",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<List<String>> ids(MediaLibraryFilter filter) async => [
    for (final e in (await repo.getPage(diverId: null, filter: filter)).entries)
      e.item.id,
  ];

  test('Attached to Trip returns trip rows only', () async {
    expect(
      await ids(
        const MediaLibraryFilter(attachedTo: {MediaAttachmentKind.trip}),
      ),
      ['dinner'],
    );
  });

  test('Not linked no longer returns trip rows', () async {
    expect(
      await ids(
        const MediaLibraryFilter(attachedTo: {MediaAttachmentKind.unlinked}),
      ),
      ['loose'],
    );
  });

  test("the trip filter returns the trip's own rows", () async {
    expect(await ids(const MediaLibraryFilter(tripId: 't1')), [
      'dive-photo',
      'dinner',
    ]);
  });

  test('By dive groups trip rows under the trip name', () async {
    final page = await repo.getPage(
      diverId: null,
      grouping: MediaLibraryGrouping.dive,
    );
    final groups = groupByDive(page.entries);
    final trip = groups
        .map((g) => g.header)
        .whereType<TripGroupHeader>()
        .single;
    expect(trip.tripId, 't1');
    expect(trip.tripName, 'Bonaire');
    // Dive first, then the trip, then the pinned Not linked group.
    expect(groups.map((g) => g.header.runtimeType).toList(), [
      DiveGroupHeader,
      TripGroupHeader,
      DiveGroupHeader,
    ]);
  });

  test('a trip photo that also shows gear stays in the library', () async {
    await db.customStatement(
      'INSERT INTO equipment (id, name, type, created_at, updated_at) '
      "VALUES ('reg', 'Regulator', 'regulator', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO media (id, file_path, file_type, taken_at, created_at, '
      'updated_at, trip_id, equipment_id) VALUES '
      "('boat-gear', 'd', 'photo', 2, 1, 1, 't1', 'reg')",
    );

    expect(await ids(MediaLibraryFilter.none), contains('boat-gear'));
    expect(
      await ids(const MediaLibraryFilter(tripId: 't1')),
      contains('boat-gear'),
    );
  });

  group('profiles', () {
    setUp(() async {
      await db.customStatement(
        'INSERT INTO divers (id, name, created_at, updated_at) VALUES '
        "('a', 'Ana', 0, 0), ('b', 'Ben', 0, 0)",
      );
      await db.customStatement("UPDATE trips SET diver_id = 'a'");
    });

    Future<List<String>> idsFor(String diverId) async => [
      for (final e in (await repo.getPage(diverId: diverId)).entries) e.item.id,
    ];

    test("another profile's private trip keeps its photos to itself", () async {
      expect(await idsFor('a'), contains('dinner'));
      expect(await idsFor('b'), isNot(contains('dinner')));
      // A row with no trip is still everyone's.
      expect(await idsFor('b'), contains('loose'));
    });

    test(
      'a trip shared with a profile shows that profile its photos',
      () async {
        await db.customStatement(
          'INSERT INTO trip_shares (id, trip_id, diver_id, created_at) '
          "VALUES ('s1', 't1', 'b', 0)",
        );
        expect(await idsFor('b'), contains('dinner'));
      },
    );

    test('a trip the profile hid hides its photos too', () async {
      await db.customStatement(
        'INSERT INTO trip_hides (id, trip_id, diver_id, created_at) '
        "VALUES ('h1', 't1', 'a', 0)",
      );
      expect(await idsFor('a'), isNot(contains('dinner')));
    });
  });

  test('a smart album naming an unknown kind loads', () {
    final filter = MediaLibraryFilter.fromJson({
      'attachedTo': ['trip', 'somethingNew'],
    });
    expect(filter.attachedTo, {MediaAttachmentKind.trip});
  });
}
