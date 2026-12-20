import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';
import '../../../media/data/repositories/species_photo_fixtures.dart';
import '../../../species_id/data/identification_fixtures.dart';

/// A tag's species change undone from History takes the photo's accepted
/// animals back with it (issue #5884).
void main() {
  late AppDatabase db;
  late MediaSpeciesRepository tags;
  late MediaIdentificationRepository identifications;
  final repository = ChangeLogRepository();

  setUp(() async {
    db = await setUpTestDatabase();
    SyncClock.instance.configure(nodeId: 'node-test', now: () => 5000);
    tags = MediaSpeciesRepository();
    identifications = MediaIdentificationRepository();
    await insertTestSpecies(id: 'moray', name: 'Moray');
    await insertTestSpecies(id: 'turtle', name: 'Turtle');
    await insertTestMedia(id: 'p1');
    await tags.addTag(mediaId: 'p1', speciesId: 'moray');
    await identifications.storeRun(
      run(mediaId: 'p1'),
      insert: [
        identification(
          'fish',
          mediaId: 'p1',
          decision: IdentificationDecision.accepted,
          decidedSpeciesId: 'moray',
          decidedAt: fixtureT0,
        ),
      ],
      deleteIds: [],
    );
    await repository.settleAll();
    await clearLog(db);
    await db.customStatement('DELETE FROM change_log_operations');
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  test('undoing the change names the old species again, so reconcile keeps '
      'the animal accepted', () async {
    final tag = (await tags.findTag('p1', 'moray'))!;
    await tags.changeTagSpecies(tagId: tag.id, speciesId: 'turtle');
    await identifications.renameDecided('p1', {'moray': 'turtle'});
    expect(
      (await identifications.forMedia('p1')).single.decidedSpeciesId,
      'turtle',
    );
    await repository.settleAll();
    final event = (await logEvents(
      db,
    )).lastWhere((e) => e['table_name'] == 'media_species');

    final service = ChangeLogRevertService();
    await service.execute(
      await service.planField(event['id']! as int, 'species_id'),
    );

    expect((await tags.findTag('p1', 'moray'))!.id, tag.id);
    final fish = (await identifications.forMedia('p1')).single;
    expect(fish.decision, IdentificationDecision.accepted);
    expect(fish.decidedSpeciesId, 'moray');
  });
}
