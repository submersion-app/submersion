import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/dive_center_media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/media_unlink_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

import '../../../helpers/test_database.dart';

/// A dive center photo (`media.dive_center_id`, issue #1744) is linked to
/// the logbook: the orphan sweep never takes it, and a dive, site or gear
/// deletion or unlink that reaches it keeps it for the center.
void main() {
  late AppDatabase db;
  late MediaRepository repo;
  const t = 1000;

  setUp(() async {
    db = await setUpTestDatabase();
    repo = MediaRepository();
    await db
        .into(db.diveCenters)
        .insert(
          DiveCentersCompanion.insert(
            id: 'c1',
            name: 'Reef Divers',
            createdAt: t,
            updatedAt: t,
          ),
        );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd1',
            diveDateTime: t,
            createdAt: t,
            updatedAt: t,
          ),
        );
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion.insert(
            id: 's1',
            name: 's1',
            createdAt: t,
            updatedAt: t,
          ),
        );
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: 'g1',
            name: 'g1',
            type: 'regulator',
            createdAt: t,
            updatedAt: t,
          ),
        );
  });
  tearDown(tearDownTestDatabase);

  Future<String> photo({
    String? dive,
    String? site,
    String? gear,
    String? center = 'c1',
  }) async => (await repo.createMedia(
    MediaItem(
      id: '',
      mediaType: MediaType.photo,
      sourceType: MediaSourceType.localFile,
      localPath: p.join('photos', 'p.jpg'),
      originalFilename: 'p.jpg',
      diveId: dive,
      siteId: site,
      equipmentId: gear,
      diveCenterId: center,
      takenAt: DateTime(2026, 1, 1),
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    ),
  )).id;

  test('a center photo round-trips through the center link', () async {
    final id = await photo();
    expect((await repo.getMediaById(id))!.diveCenterId, 'c1');
  });

  test(
    'getSweepableOrphanIds spares a row linked only to a dive center',
    () async {
      final centerOnly = await photo();
      final orphan = await photo(center: null);
      final ids = await repo.getSweepableOrphanIds(
        olderThan: DateTime.now().add(const Duration(days: 1)),
      );
      expect(ids, contains(orphan));
      expect(ids, isNot(contains(centerOnly)));
    },
  );

  test('a dive deletion keeps a photo its center still links', () async {
    final id = await photo(dive: 'd1');
    final split = await repo.partitionMediaForDiveDeletion(['d1']);
    expect(split.unlinkIds, [id]);
    expect(split.doomed, isEmpty);
  });

  test('a site deletion keeps a photo its center still links', () async {
    final id = await photo(site: 's1');
    final split = await repo.partitionMediaForSiteDeletion(['s1']);
    expect(split.unlinkIds, [id]);
    expect(split.doomed, isEmpty);
  });

  test('a gear deletion keeps a photo its center still links', () async {
    final id = await photo(gear: 'g1');
    final split = await repo.partitionMediaForEquipmentDeletion(['g1']);
    expect(split.unlinkIds, [id]);
    expect(split.doomed, isEmpty);
  });

  test('dive, site and gear unlinks keep a photo the center links', () async {
    final onDive = await photo(dive: 'd1');
    final onSite = await photo(site: 's1');
    final onGear = await photo(gear: 'g1');
    expect((await repo.partitionForDiveUnlink([onDive], 'd1')).keptIds, [
      onDive,
    ]);
    expect((await repo.partitionForSiteUnlink([onSite], 's1')).keptIds, [
      onSite,
    ]);
    expect((await repo.partitionForEquipmentUnlink([onGear], 'g1')).keptIds, [
      onGear,
    ]);
  });

  test('unlinkFromDiveCenter deletes a center-only row and clears the link '
      'on a dive photo', () async {
    final centerOnly = await photo();
    final onDive = await photo(dive: 'd1');
    final deleted = <String>[];
    final service = MediaUnlinkService(
      repository: repo,
      deleteMedia: (ids) async => deleted.addAll(ids),
    );

    final outcome = await service.unlinkFromDiveCenter([
      centerOnly,
      onDive,
    ], centerId: 'c1');

    expect(outcome.deleted, 1);
    expect(outcome.keptLinked, 1);
    expect(deleted, [centerOnly]);
    final kept = await repo.getMediaById(onDive);
    expect(kept!.diveCenterId, isNull);
    expect(kept.diveId, 'd1');
  });

  test('an unlink held for one center leaves a photo moved to another '
      'center since', () async {
    await db
        .into(db.diveCenters)
        .insert(
          DiveCentersCompanion.insert(
            id: 'c2',
            name: 'Blue Water',
            createdAt: t,
            updatedAt: t,
          ),
        );
    final moved = await photo();
    final stays = await photo(dive: 'd1');
    // Relinked to c2 (by sync, say) after the c1 sitting held the unlink.
    await db.customStatement(
      "UPDATE media SET dive_center_id = 'c2' WHERE id IN (?, ?)",
      [moved, stays],
    );
    // A move: off c1 as well as on c2 (issue #5272).
    await db.customStatement(
      "DELETE FROM media_owner_links WHERE dive_center_id = 'c1' "
      'AND media_id IN (?, ?)',
      [moved, stays],
    );
    final deleted = <String>[];
    final service = MediaUnlinkService(
      repository: repo,
      deleteMedia: (ids) async => deleted.addAll(ids),
    );

    final outcome = await service.unlinkFromDiveCenter([
      moved,
      stays,
    ], centerId: 'c1');

    expect(outcome.total, 0);
    expect(deleted, isEmpty);
    expect((await repo.getMediaById(moved))!.diveCenterId, 'c2');
    expect((await repo.getMediaById(stays))!.diveCenterId, 'c2');
  });

  test('a center lists its photos oldest first and counts them', () async {
    final first = await photo();
    final second = await photo(dive: 'd1');
    await photo(center: null);
    await repo.updateMedia(
      (await repo.getMediaById(
        second,
      ))!.copyWith(takenAt: DateTime(2025, 1, 1)),
    );
    final centers = DiveCenterMediaRepository();

    final items = await centers.getMediaForDiveCenter('c1');

    expect(items.map((m) => m.id), [second, first]);
    expect(await centers.countForDiveCenters(['c1']), 2);
  });
}
