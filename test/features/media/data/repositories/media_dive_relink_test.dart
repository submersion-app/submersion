import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_dive_relink.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

import '../../../../helpers/test_database.dart';

/// A dive merge moves its photos' dive links to the merged dive, and its
/// undo moves them back (issue #5272).
void main() {
  late AppDatabase db;
  final links = MediaOwnerLinkRepository();

  setUp(() async {
    db = await setUpTestDatabase();
    for (final id in ['d1', 'd2', 'merged']) {
      await db.customStatement(
        'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
        "VALUES ('$id', 0, 0, 0)",
      );
    }
    // A signature belongs to its one dive for good.
    await db.customStatement(
      'INSERT INTO media (id, file_path, file_type, created_at, updated_at) '
      "VALUES ('sig', '', 'instructor_signature', 0, 0)",
    );
    await links.link('sig', const MediaOwnerRef(MediaOwnerKind.dive, 'd1'));
  });

  tearDown(tearDownTestDatabase);

  test('a signature moves to the merged dive, and back on undo', () async {
    await moveMediaDiveLinks(db, SyncRepository(), {
      'sig': {'d1'},
    }, 'merged');
    expect((await links.ownersOf('sig')).idsOf(MediaOwnerKind.dive), [
      'merged',
    ]);

    await restoreMediaDiveLinks(db, SyncRepository(), {
      'sig': {'d1'},
    }, 'merged');
    expect((await links.ownersOf('sig')).idsOf(MediaOwnerKind.dive), ['d1']);
  });
}
