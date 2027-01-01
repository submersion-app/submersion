import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/features/media/data/repositories/media_library_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/trip_media_scanner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/media/domain/entities/media_library_grouping.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

import '../../../helpers/test_database.dart';

/// The scrubber index lists the library in exactly the grid's page order,
/// so its labels never disagree with the grid (issue #5449).
void main() {
  late AppDatabase db;
  late MediaRepository mediaRepo;
  late MediaLibraryRepository repo;

  final epoch = DateTime(2026, 1, 1).millisecondsSinceEpoch;

  Future<void> insertDiver(String id) => db
      .into(db.divers)
      .insert(
        DiversCompanion(
          id: Value(id),
          name: Value(id),
          createdAt: Value(epoch),
          updatedAt: Value(epoch),
        ),
      );

  Future<void> insertSite(String id, String name) => db
      .into(db.diveSites)
      .insert(
        DiveSitesCompanion(
          id: Value(id),
          name: Value(name),
          createdAt: Value(epoch),
          updatedAt: Value(epoch),
        ),
      );

  Future<void> insertEquipment(String id, String name) => db
      .into(db.equipment)
      .insert(
        EquipmentCompanion(
          id: Value(id),
          name: Value(name),
          type: const Value('camera'),
          createdAt: Value(epoch),
          updatedAt: Value(epoch),
        ),
      );

  Future<void> insertDive(
    String id, {
    required int number,
    required DateTime dateTime,
    String? siteId,
  }) => db
      .into(db.dives)
      .insert(
        DivesCompanion(
          id: Value(id),
          diverId: const Value('d1'),
          diveNumber: Value(number),
          siteId: Value(siteId),
          diveDateTime: Value(
            TripMediaScanner.toWallClockUtc(dateTime).millisecondsSinceEpoch,
          ),
          createdAt: Value(epoch),
          updatedAt: Value(epoch),
        ),
      );

  Future<void> insertMedia(
    String id,
    DateTime takenAt, {
    String? name,
    int? size,
    bool favorite = false,
    String? diveId,
    String? siteId,
    String? equipmentId,
    String? tripId,
  }) async {
    await mediaRepo.createMedia(
      MediaItem(
        id: id,
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.localFile,
        filePath: p.join(Directory.systemTemp.path, id),
        localPath: p.join(Directory.systemTemp.path, id),
        originalFilename: name,
        diveId: diveId,
        siteId: siteId,
        equipmentId: equipmentId,
        tripId: tripId,
        isFavorite: favorite,
        takenAt: TripMediaScanner.toWallClockUtc(takenAt),
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
    );
    if (size != null) {
      await (db.update(db.media)..where((m) => m.id.equals(id))).write(
        MediaCompanion(contentSizeBytes: Value(size)),
      );
    }
  }

  setUp(() async {
    db = await setUpTestDatabase();
    mediaRepo = MediaRepository();
    repo = MediaLibraryRepository();

    await insertDiver('d1');
    await insertSite('site-1', 'Blue Hole');
    await insertSite('site-2', 'Salt Pier');
    await insertEquipment('gear-1', 'Housing');
    for (var n = 1; n <= 6; n++) {
      await insertDive(
        'dive-$n',
        number: n,
        dateTime: DateTime(2025, n * 2, 10),
        siteId: n.isEven ? 'site-1' : null,
      );
    }
    // 30 dive photos with ties in time, name and size.
    var i = 0;
    for (var n = 1; n <= 6; n++) {
      for (var k = 0; k < 5; k++) {
        await insertMedia(
          'm${(i++).toString().padLeft(2, '0')}',
          DateTime(2025, n * 2, 10, 9, k < 2 ? 0 : k),
          name: k == 4 ? null : (k.isEven ? 'IMG_$k.jpg' : 'img_$n$k.jpg'),
          size: k == 3 ? null : (k + 1) * 1000000,
          favorite: (n + k) % 4 == 0,
          diveId: 'dive-$n',
        );
      }
    }
    await insertMedia('site-a', DateTime(2025, 5, 1), siteId: 'site-2');
    await insertMedia('site-b', DateTime(2025, 5, 1), siteId: 'site-2');
    await insertMedia('gear-a', DateTime(2025, 3, 3), equipmentId: 'gear-1');
    await db
        .into(db.trips)
        .insert(
          TripsCompanion(
            id: const Value('trip-1'),
            diverId: const Value('d1'),
            name: const Value('Bonaire 2025'),
            startDate: Value(epoch),
            endDate: Value(epoch),
            createdAt: Value(epoch),
            updatedAt: Value(epoch),
          ),
        );
    await insertMedia('trip-a', DateTime(2025, 4, 2), tripId: 'trip-1');
    await insertMedia('loose-a', DateTime(2024, 12, 31, 23, 59));
    await insertMedia('loose-b', DateTime(2026, 1, 1), name: '9 lives.jpg');
  });

  tearDown(tearDownTestDatabase);

  for (final field in MediaSortField.values) {
    for (final direction in SortDirection.values) {
      for (final grouping in MediaLibraryGrouping.values) {
        test(
          'index order matches getPage: $field $direction $grouping',
          () async {
            final sort = SortState(field: field, direction: direction);
            final page = await repo.getPage(
              diverId: 'd1',
              sort: sort,
              grouping: grouping,
              limit: 1000,
            );
            final index = await repo.getScrubberIndex(
              diverId: 'd1',
              sort: sort,
              grouping: grouping,
            );
            expect(
              [for (final e in index) e.id],
              [for (final e in page.entries) e.item.id],
            );
          },
        );
      }
    }
  }

  test('a filter limits the index as it limits the pages', () async {
    const filter = MediaLibraryFilter(diveId: 'dive-3');
    final page = await repo.getPage(diverId: 'd1', filter: filter, limit: 1000);
    final index = await repo.getScrubberIndex(diverId: 'd1', filter: filter);
    expect(index, hasLength(5));
    expect(
      [for (final e in index) e.id],
      [for (final e in page.entries) e.item.id],
    );
  });

  test('the index carries what the labels read', () async {
    final index = await repo.getScrubberIndex(diverId: 'd1');
    final byId = {for (final e in index) e.id: e};

    final photo = byId['m10']!; // dive 3, k 0
    expect(photo.diveId, 'dive-3');
    expect(photo.diveNumber, 3);
    expect(photo.diveDateTime, DateTime.utc(2025, 6, 10));
    expect(photo.siteName, isNull);
    expect(photo.takenAt, DateTime.utc(2025, 6, 10, 9));
    expect(photo.fileName, 'IMG_0.jpg');
    expect(photo.fileSize, 1000000);

    expect(byId['m05']!.siteName, 'Blue Hole'); // dive 2
    expect(byId['m00']!.isFavorite, isFalse);
    expect(byId['m03']!.isFavorite, isTrue); // n 1, k 3
    expect(byId['m03']!.fileSize, isNull);
    // No stored name: the file path, as the name sort reads it.
    expect(byId['m04']!.fileName, p.join(Directory.systemTemp.path, 'm04'));

    expect(byId['site-a']!.siteId, 'site-2');
    expect(byId['site-a']!.attachedSiteName, 'Salt Pier');
    expect(byId['trip-a']!.tripId, 'trip-1');
    expect(byId['trip-a']!.attachedTripName, 'Bonaire 2025');
    // A gear-only photo is not a library row without the Attached facet.
    expect(byId.containsKey('gear-a'), isFalse);
    expect(byId['loose-a']!.diveId, isNull);
    expect(byId['loose-a']!.siteId, isNull);
  });
}
