import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/trips/data/repositories/trip_media_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_media_preview.dart';

import '../../../../helpers/test_database.dart';

/// The trip reads include the photos on the trip itself (issue #1746), for
/// the trip and its side trips, for every profile that sees the trip.
void main() {
  late AppDatabase db;
  late TripMediaRepository repository;

  const day = 24 * 60 * 60 * 1000;
  // 2026-04-12 00:00 as wall-clock-as-UTC milliseconds.
  final apr12 = DateTime.utc(2026, 4, 12).millisecondsSinceEpoch;

  Future<void> trip(String id, {String? parent}) => db.customStatement(
    'INSERT INTO trips (id, name, start_date, end_date, parent_trip_id, '
    'created_at, updated_at) VALUES (?, ?, 0, 0, ?, 0, 0)',
    [id, id, parent],
  );

  Future<void> diver(String id) => db.customStatement(
    'INSERT INTO divers (id, name, created_at, updated_at) '
    'VALUES (?, ?, 0, 0)',
    [id, id],
  );

  Future<void> dive(String id, String tripId, {String? diverId}) =>
      db.customStatement(
        'INSERT INTO dives (id, diver_id, dive_date_time, trip_id, '
        'created_at, updated_at) VALUES (?, ?, 0, ?, 0, 0)',
        [id, diverId, tripId],
      );

  Future<void> media(
    String id, {
    String? diveId,
    String? tripId,
    required int takenAt,
  }) => db.customStatement(
    'INSERT INTO media (id, dive_id, trip_id, file_path, file_type, '
    "taken_at, created_at, updated_at) VALUES (?, ?, ?, ?, 'photo', ?, 0, 0)",
    [id, diveId, tripId, '/photos/$id.jpg', takenAt],
  );

  setUp(() async {
    db = await setUpTestDatabase();
    repository = TripMediaRepository();
    await trip('T');
  });
  tearDown(tearDownTestDatabase);

  test(
    'getMediaForTrip returns trip rows and dive rows in time order',
    () async {
      await dive('d1', 'T');
      await media('dinner', tripId: 'T', takenAt: apr12 + 20 * 3600000);
      await media('reef', diveId: 'd1', takenAt: apr12 + 10 * 3600000);
      await media('airport', tripId: 'T', takenAt: apr12 + 6 * 3600000);

      final items = await repository.getMediaForTrip('T');

      expect(items.map((m) => m.id), ['airport', 'reef', 'dinner']);
      expect(items.first.tripId, 'T');
      expect(items.first.diveId, isNull);
    },
  );

  test("a side trip's own rows show in the parent", () async {
    await trip('C', parent: 'T');
    await media('boat', tripId: 'C', takenAt: apr12);

    expect((await repository.getMediaForTrip('T')).map((m) => m.id), ['boat']);
    final preview = await repository.getPreview('T');
    expect(preview.mediaCount, 1);
  });

  test("a shared trip's own rows show to every profile on it", () async {
    await diver('a');
    await diver('b');
    await db.customStatement(
      "UPDATE trips SET diver_id = 'a', is_shared = 1 WHERE id = 'T'",
    );
    await dive('da', 'T', diverId: 'a');
    await media('dive-a', diveId: 'da', takenAt: apr12);
    await media('dinner', tripId: 'T', takenAt: apr12 + 1);

    final forB = await repository.getMediaForTrip('T', diverId: 'b');
    expect(forB.map((m) => m.id), ['dinner']);
    final preview = await repository.getPreview('T', diverId: 'b');
    expect(preview.byDiveId, isEmpty);
    expect(preview.mediaCount, 1);
  });

  test("a private trip's own rows stay with its owner", () async {
    await diver('a');
    await diver('b');
    await db.customStatement("UPDATE trips SET diver_id = 'a' WHERE id = 'T'");
    await media('dinner', tripId: 'T', takenAt: apr12);

    expect(
      (await repository.getMediaForTrip('T', diverId: 'a')).map((m) => m.id),
      ['dinner'],
    );
    expect(await repository.getMediaForTrip('T', diverId: 'b'), isEmpty);
    expect((await repository.getPreview('T', diverId: 'b')).mediaCount, 0);
  });

  test(
    "a side trip the profile hid keeps its rows out of the parent",
    () async {
      await diver('a');
      await db.customStatement(
        "UPDATE trips SET diver_id = 'a' WHERE id = 'T'",
      );
      await trip('C', parent: 'T');
      await db.customStatement(
        "UPDATE trips SET diver_id = 'a' WHERE id = 'C'",
      );
      await db.customStatement(
        'INSERT INTO trip_hides (id, trip_id, diver_id, created_at) '
        "VALUES ('h', 'C', 'a', 0)",
      );
      await media('boat', tripId: 'C', takenAt: apr12);
      await media('dinner', tripId: 'T', takenAt: apr12 + 1);

      expect(
        (await repository.getMediaForTrip('T', diverId: 'a')).map((m) => m.id),
        ['dinner'],
      );
      expect((await repository.getPreview('T', diverId: 'a')).mediaCount, 1);
    },
  );

  test('getPreview caps trip rows per day at tripMediaPreviewLimit and counts '
      'all', () async {
    for (var i = 0; i < tripMediaPreviewLimit + 3; i++) {
      await media('a$i', tripId: 'T', takenAt: apr12 + 1000 * (20 - i));
    }
    await media('next', tripId: 'T', takenAt: apr12 + day);

    final preview = await repository.getPreview('T');

    final first = preview.byDay[DateTime.utc(2026, 4, 12)]!;
    expect(first.items, hasLength(tripMediaPreviewLimit));
    expect(first.mediaCount, tripMediaPreviewLimit + 3);
    expect(first.items.first.id, 'a${tripMediaPreviewLimit + 2}');
    expect(preview.byDay[DateTime.utc(2026, 4, 13)]!.mediaCount, 1);
    expect(preview.mediaCount, tripMediaPreviewLimit + 4);
    expect(preview.earliest(1).single.id, 'a${tripMediaPreviewLimit + 2}');
  });

  test('a trip with no dives still previews its trip rows', () async {
    await media('dinner', tripId: 'T', takenAt: apr12);
    final preview = await repository.getPreview('T');
    expect(preview.byDiveId, isEmpty);
    expect(preview.byDay.keys, [DateTime.utc(2026, 4, 12)]);
  });

  test('the trip rows are found through the trip index', () async {
    // The plan, not the rows: a query that walks every media row with no
    // dive returns the same answer, only slower on a big library.
    final plan = await db
        .customSelect(
          'EXPLAIN QUERY PLAN SELECT m.id FROM media m '
          'WHERE ${TripMediaRepository.tripRowsSql}',
          variables: [Variable.withString('T')],
        )
        .get();
    final steps = [for (final r in plan) r.read<String>('detail')];
    expect(steps.join('\n'), contains('idx_media_owner_links_trip_id'));
  });

  test('undatedMediaIds names the rows with no capture time', () async {
    await db.customStatement(
      'INSERT INTO media (id, file_path, file_type, taken_at, created_at, '
      'updated_at) VALUES '
      "('dated', 'a', 'photo', 5, 1, 1), ('undated', 'b', 'photo', NULL, 1, 1)",
    );

    expect(await repository.undatedMediaIds(['dated', 'undated', 'missing']), {
      'undated',
    });
    expect(await repository.undatedMediaIds(const []), isEmpty);
  });
}
