import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/families/species_cover_writes.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/data/writes/write_catalog.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/marine_life/domain/species_revamp_ids.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

import '../../../../helpers/test_database.dart';
import '../../../media/data/repositories/species_photo_fixtures.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';

/// The picture that stands for a species (issue #5694), chosen from the
/// photos already tagged with it.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;
  late List<String> queued;

  const entity = 'species_covers';
  final octopusCover = speciesCoverId(kDiverA, 'octopus');

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    queued = [];
    h = ChildWriteHarness(
      db,
      catalog: (repositories) => WriteCatalog(
        repositories,
        queueCoverUpload: (mediaId) async {
          // Outside the transaction the cover is already readable.
          final cover = await SpeciesCoverRepository().coversFor(kDiverA);
          expect(cover.values.map((c) => c.mediaId), contains(mediaId));
          queued.add(mediaId);
        },
      ),
    );
    await h.seed();
    await insertTestSpecies(id: 'octopus', name: 'Common Octopus');
    await insertTestSpecies(id: 'turtle', name: 'Green Turtle');
  });
  tearDown(() => tearDownTestDatabase());

  var counter = 0;
  Future<String> photo({
    String? dive,
    String? species = 'octopus',
    MediaType type = MediaType.photo,
  }) async {
    final at = DateTime.utc(2024, 3, 14, 9, 40);
    counter++;
    final id = (await MediaRepository().createMedia(
      MediaItem(
        id: '',
        diveId: dive,
        filePath: '/photos/species-$counter.jpg',
        originalFilename: 'IMG_$counter.jpg',
        mediaType: type,
        retainInLibrary: dive == null,
        takenAt: at,
        createdAt: at,
        updatedAt: at,
      ),
    )).id;
    if (species != null) {
      await MediaSpeciesRepository().addTag(mediaId: id, speciesId: species);
    }
    return id;
  }

  Map<String, Object?> choose(String? media, {String species = 'octopus'}) =>
      createOp(entity, {'species_id': species, 'media_id': media});

  Future<PlanBlock?> blockOf(Map<String, Object?> op) async =>
      (await h.preview([op])).items.single.block;

  Future<SpeciesCoverRow?> row(String id) => (db.select(
    db.speciesCovers,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  test('a create makes a tagged photo the cover', () async {
    final media = await photo(dive: 'd1');

    final result = await h.run([choose(media)]);

    expect(result.created.single.id, octopusCover);
    expect(await h.one(entity, octopusCover), {
      'id': octopusCover,
      'species_id': 'octopus',
      'species_name': 'Common Octopus',
      'media_id': media,
      'identification_id': null,
    });
  });

  test('a photo kept with no place may stand for its species', () async {
    final media = await photo();

    await h.run([choose(media)]);

    expect((await h.one(entity, octopusCover))!['media_id'], media);
  });

  test('an update changes the photo and drops the crop, and says so', () async {
    final first = await photo(dive: 'd1');
    final second = await photo(dive: 'd1');
    await SpeciesCoverRepository().setCover(
      diverId: kDiverA,
      speciesId: 'octopus',
      mediaId: first,
      identificationId: 'crop-1',
    );

    final plan = await h.preview([
      updateOp(entity, octopusCover, {'media_id': second}),
    ]);
    expect(plan.items.single.title, 'Common Octopus');
    expect(plan.items.single.fields['identification_id']?.oldValue, 'crop-1');
    expect(plan.items.single.fields['identification_id']?.newValue, isNull);
    await h.apply(plan);

    final saved = (await row(octopusCover))!;
    expect((saved.mediaId, saved.identificationId), (second, null));
  });

  test('naming the photo a crop is from shows the whole photo', () async {
    final media = await photo(dive: 'd1');
    await SpeciesCoverRepository().setCover(
      diverId: kDiverA,
      speciesId: 'octopus',
      mediaId: media,
      identificationId: 'crop-1',
    );

    final plan = await h.preview([
      updateOp(entity, octopusCover, {'media_id': media}),
    ]);
    expect(plan.items.single.fields.keys, ['identification_id']);
    await h.apply(plan);

    final saved = (await row(octopusCover))!;
    expect((saved.mediaId, saved.identificationId), (media, null));

    // With no crop left to drop, naming it again changes nothing.
    final again = await h.preview([
      updateOp(entity, octopusCover, {'media_id': media}),
    ]);
    expect(again.items, isEmpty);
    expect(again.unchanged, hasLength(1));
  });

  test('null clears the cover and keeps the row', () async {
    await h.run([choose(await photo(dive: 'd1'))]);

    await h.run([
      updateOp(entity, octopusCover, {'media_id': null}),
    ]);

    expect((await row(octopusCover))!.mediaId, isNull);
    expect((await h.one(entity, octopusCover))!['media_id'], isNull);
  });

  test('a cleared cover takes a photo again', () async {
    await h.run([choose(await photo(dive: 'd1'))]);
    await h.run([
      updateOp(entity, octopusCover, {'media_id': null}),
    ]);
    final next = await photo(dive: 'd1');

    await h.run([
      updateOp(entity, octopusCover, {'media_id': next}),
    ]);

    expect((await row(octopusCover))!.mediaId, next);
  });

  group('is refused', () {
    const rule = 'a photo tagged with the species';

    test('a photo without the species\' tag', () async {
      final block = await blockOf(
        choose(await photo(dive: 'd1', species: 'turtle')),
      );
      expect(block?.reason, BlockReason.invalidValue);
      expect(block?.detail, contains(rule));
    });

    test('a video', () async {
      final block = await blockOf(
        choose(await photo(dive: 'd1', type: MediaType.video)),
      );
      expect(block?.reason, BlockReason.invalidValue);
      expect(block?.detail, contains(rule));
    });

    test('a photo on another diver\'s dive', () async {
      expect(await blockOf(choose(await photo(dive: 'd2'))), isNotNull);
    });

    test('an update to a photo that may not stand', () async {
      await h.run([choose(await photo(dive: 'd1'))]);
      final block = await blockOf(
        updateOp(entity, octopusCover, {
          'media_id': await photo(dive: 'd1', species: null),
        }),
      );
      expect(block?.detail, contains(rule));
    });

    test('a create that names no photo', () async {
      final block = await blockOf(choose(null));
      expect(block?.detail, contains('media_id'));
      final missing = await blockOf(
        createOp(entity, {'species_id': 'octopus'}),
      );
      expect(missing?.reason, BlockReason.missingField);
    });

    test('a create over a cover that exists, naming it', () async {
      await h.run([choose(await photo(dive: 'd1'))]);
      final block = await blockOf(choose(await photo(dive: 'd1')));
      expect(block?.reason, BlockReason.duplicateRecord);
      expect(block?.detail, contains(octopusCover));
    });

    test('a second cover for one species in one set', () async {
      final plan = await h.preview([
        choose(await photo(dive: 'd1')),
        choose(await photo(dive: 'd1')),
      ]);
      expect(plan.items.first.block, isNull);
      expect(plan.items.last.block, isNotNull);
    });

    test('a change of species', () async {
      await h.run([choose(await photo(dive: 'd1'))]);
      expect(
        await blockOf(updateOp(entity, octopusCover, {'species_id': 'turtle'})),
        isNotNull,
      );
    });

    test('a delete, which says how to clear instead', () async {
      await h.run([choose(await photo(dive: 'd1'))]);
      final block = await blockOf(deleteOp(entity, octopusCover));
      expect(block?.reason, BlockReason.notPermitted);
      expect(block?.detail, contains('set media_id to null'));
      // Were a delete to get past the preview, it still takes nothing away.
      expect(
        () => h.writes.named(entity)!.delete(octopusCover, kDiverA),
        throwsUnsupportedError,
      );
      expect(await row(octopusCover), isNotNull);
    });
  });

  test('each diver has their own cover, seen by no other', () async {
    final mine = await photo(dive: 'd1');
    await h.run([choose(mine)]);
    final theirs = await photo(dive: 'd2');
    await h.run([
      createOp(entity, {
        'species_id': 'octopus',
        'media_id': theirs,
      }, diver: kDiverB),
    ]);
    final other = speciesCoverId(kDiverB, 'octopus');

    expect(await h.one(entity, other), isNull);
    expect(await h.one(entity, octopusCover, diverId: kDiverB), isNull);
    expect((await h.one(entity, octopusCover))!['media_id'], mine);
    // Their cover takes their photos, never mine.
    expect(
      await blockOf(updateOp(entity, other, {'media_id': mine})),
      isNotNull,
    );
  });

  // The dialog can stay open for minutes, and a create has no version that
  // would tell the apply something changed.
  test('a cover the diver chose since the preview is kept', () async {
    final media = await photo(dive: 'd1');
    final own = await photo(dive: 'd1');
    final plan = await h.preview([choose(media)]);
    await SpeciesCoverRepository().setCover(
      diverId: kDiverA,
      speciesId: 'octopus',
      mediaId: own,
      identificationId: 'crop-1',
    );

    await expectLater(
      h.apply(plan),
      throwsA(
        isA<AgentToolException>()
            .having((e) => e.code, 'code', AgentToolErrorCode.writeRefused)
            .having((e) => e.message, 'message', contains(octopusCover)),
      ),
    );

    final saved = (await row(octopusCover))!;
    expect((saved.mediaId, saved.identificationId), (own, 'crop-1'));
    expect(queued, isEmpty);
  });

  test('a cover is written only while its photo keeps the tag', () async {
    final media = await photo(dive: 'd1');
    final plan = await h.preview([choose(media)]);
    await (db.delete(
      db.mediaSpecies,
    )..where((t) => t.mediaId.equals(media))).go();

    await expectLater(h.apply(plan), throwsA(anything));

    expect(await row(octopusCover), isNull);
    expect(queued, isEmpty);
  });

  test('the upload is asked for once per photo chosen, never on a '
      'clear', () async {
    final shared = await photo();
    await MediaSpeciesRepository().addTag(mediaId: shared, speciesId: 'turtle');

    await h.run([choose(shared), choose(shared, species: 'turtle')]);
    expect(queued, [shared]);

    await h.run([
      updateOp(entity, octopusCover, {'media_id': null}),
    ]);
    expect(queued, [shared]);

    final next = await photo();
    await h.run([
      updateOp(entity, octopusCover, {'media_id': next}),
    ]);
    expect(queued, [shared, next]);
  });

  // The id is derived, so a cover chosen again takes the id whose deletion
  // the revert logged; left there, that deletion would take the new cover
  // off every other device.
  test('a cover chosen after its create was reverted lives', () async {
    final result = await h.run([choose(await photo(dive: 'd1'))]);
    await h.revert(result);
    expect(await row(octopusCover), isNull);

    final next = await photo(dive: 'd1');
    await h.run([choose(next)]);

    expect((await row(octopusCover))!.mediaId, next);
    final pending = await (db.select(
      db.syncRecords,
    )..where((t) => t.recordId.equals(octopusCover))).get();
    expect(pending, isNotEmpty);
    final deleted = [
      for (final d in await SyncRepository().getAllDeletions())
        if (d.entityType == SpeciesCoverRepository.entityType) d.recordId,
    ];
    expect(deleted, isEmpty);
  });

  test('the writer names the species it is about', () {
    final entry = h.writes.named(entity)! as SpeciesCoverWrites;
    expect(entry.titleOf({'species_name': 'Common Octopus'}), 'Common Octopus');
    expect(entry.createOnly, {'species_id'});
    expect(entry.fields.keys, {'species_id', 'media_id'});
  });
}
