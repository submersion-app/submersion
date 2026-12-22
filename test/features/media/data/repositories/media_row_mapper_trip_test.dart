import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

import '../../../../helpers/test_database.dart';

/// A photo's home on a trip (issue #1746): media.trip_id reads and writes
/// through the entity.
void main() {
  late MediaRepository media;

  setUp(() async {
    await setUpTestDatabase();
    media = MediaRepository();
    await DatabaseService.instance.database.customStatement(
      'INSERT INTO trips (id, name, start_date, end_date, created_at, '
      "updated_at) VALUES ('t1', 'Bonaire', 0, 1, 0, 0)",
    );
  });

  tearDown(tearDownTestDatabase);

  MediaItem photo({String? tripId}) => MediaItem(
    id: '',
    tripId: tripId,
    filePath: '/photos/dinner.jpg',
    mediaType: MediaType.photo,
    takenAt: DateTime.utc(2026, 4, 12, 19),
    createdAt: DateTime.utc(2026, 4, 12),
    updatedAt: DateTime.utc(2026, 4, 12),
  );

  test('createMedia keeps tripId', () async {
    final saved = await media.createMedia(photo(tripId: 't1'));
    final read = await media.getMediaById(saved.id);
    expect(read!.tripId, 't1');
    expect(read.diveId, isNull);
  });

  // Issue #5272: a trip is a link; updateMedia writes the row, never its
  // owners, and an unlink takes the photo off the trip.
  test('updateMedia leaves the trip alone; an unlink clears it', () async {
    final saved = await media.createMedia(photo(tripId: 't1'));
    await media.updateMedia(saved.copyWith(tripId: null));
    expect((await media.getMediaById(saved.id))!.tripId, 't1');

    await MediaOwnerLinkRepository().unlink(
      saved.id,
      const MediaOwnerRef(MediaOwnerKind.trip, 't1'),
    );
    expect((await media.getMediaById(saved.id))!.tripId, isNull);
  });

  test('copyWith keeps tripId unless told otherwise', () {
    final item = photo(tripId: 't1');
    expect(item.copyWith(caption: 'Dinner').tripId, 't1');
    expect(item.copyWith(tripId: null).tripId, isNull);
    expect(item, isNot(item.copyWith(tripId: 't2')));
  });
}
