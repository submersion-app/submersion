import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/site_dive_media_repository.dart';
import 'package:submersion/features/media/domain/value_objects/dive_media_scope.dart';

import '../../../../helpers/test_database.dart';

/// A dive center's "Media from dives" card (issue #1744) reads the media of
/// the dives logged with the center, as a site's card reads its dives'.
void main() {
  late AppDatabase db;
  late SiteDiveMediaRepository repository;
  const center = DiveMediaScope.diveCenter('C');

  Future<void> dive(String id, String? centerId) => db.customStatement(
    'INSERT INTO dives (id, dive_date_time, dive_center_id, created_at, '
    'updated_at) VALUES (?, 0, ?, 0, 0)',
    [id, centerId],
  );

  Future<void> media(
    String id, {
    String? diveId,
    String? centerId,
    int takenAt = 1000,
    String fileType = 'photo',
  }) => db.customStatement(
    'INSERT INTO media (id, dive_id, dive_center_id, file_path, file_type, '
    'taken_at, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, 0, 0)',
    [id, diveId, centerId, '/photos/$id.jpg', fileType, takenAt],
  );

  setUp(() async {
    db = await setUpTestDatabase();
    repository = SiteDiveMediaRepository();
    for (final id in ['C', 'other']) {
      await db.customStatement(
        'INSERT INTO dive_centers (id, name, notes, created_at, updated_at) '
        "VALUES (?, ?, '', 0, 0)",
        [id, id],
      );
    }
  });
  tearDown(tearDownTestDatabase);

  test('counts and lists media from dives with the center, leaving out '
      'documents and signatures', () async {
    await dive('d1', 'C');
    await dive('d2', 'C');
    await dive('elsewhere', 'other');
    await media('a', diveId: 'd1', takenAt: 1000);
    await media('b', diveId: 'd2', takenAt: 2000, fileType: 'video');
    await media('pdf', diveId: 'd1', takenAt: 3000, fileType: 'document');
    await media(
      'sig',
      diveId: 'd1',
      takenAt: 4000,
      fileType: 'instructor_signature',
    );
    await media('not-ours', diveId: 'elsewhere', takenAt: 5000);
    // The center's own photo is the Photos card's, not this one's.
    await media('shop', centerId: 'C', takenAt: 6000);

    expect(await repository.countMediaFromDives(center), 2);
    expect((await repository.getMediaFromDives(center)).map((m) => m.id), [
      'a',
      'b',
    ]);
  });

  test('recent is capped and newest first', () async {
    await dive('d1', 'C');
    for (var i = 1; i <= 5; i++) {
      await media('m$i', diveId: 'd1', takenAt: i * 1000);
    }

    final recent = await repository.getRecentMediaFromDives(center, limit: 3);

    expect(recent.map((m) => m.id), ['m5', 'm4', 'm3']);
  });

  test('a center with no dives has none', () async {
    expect(await repository.countMediaFromDives(center), 0);
    expect(await repository.getMediaFromDives(center), isEmpty);
  });
}
