import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/repositories/media_diver_dismissal_repository.dart';
import 'package:submersion/features/media/data/repositories/media_people_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/manifest_duplicate_merger.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';

import '../../../../helpers/test_database.dart';
import '../../../species_id/data/identification_fixtures.dart';
import '../repositories/species_photo_fixtures.dart';

final _share = SynologyShareLink.tryParseShareUrl(
  'https://nas.example.com/mo/sharing/code1',
)!;

/// The URL of the share's item [item] under the row's own cache key, as a
/// poll lists it.
String _itemUrl(int item, String rowId) =>
    _share.originalUri(id: item, cacheKey: '${item}_$rowId').toString();

/// Merging a row an earlier poll duplicated into its active twin (issue
/// #5404).
void main() {
  late AppDatabase db;
  late MediaRepository media;
  late MediaSpeciesRepository species;
  late MediaIdentificationRepository identifications;
  late ManifestDuplicateMerger merger;
  final changeLog = ChangeLogRepository();

  setUp(() async {
    db = await setUpTestDatabase();
    media = MediaRepository();
    species = MediaSpeciesRepository();
    identifications = MediaIdentificationRepository();
    merger = ManifestDuplicateMerger(
      unlink: (ids) => MediaRepository().deleteMultipleMedia(ids),
    );
    await insertTestDive(id: 'd1', at: DateTime(2024, 1, 10));
    await insertTestDive(id: 'd2', at: DateTime(2024, 1, 11));
    await insertTestSpecies(id: 'sp_tang', name: 'Blue Tang');
    await insertTestSpecies(id: 'sp_grouper', name: 'Grouper');
    await insertTestBuddy(id: 'alex', name: 'Alex');
  });
  tearDown(tearDownTestDatabase);

  MediaItem row(
    String id, {
    required String diveId,
    bool missing = false,
    String? caption,
    bool favourite = false,
    bool video = false,
  }) => MediaItem(
    id: id,
    diveId: diveId,
    mediaType: video ? MediaType.video : MediaType.photo,
    sourceType: MediaSourceType.manifestEntry,
    // Both rows of a pair are the share's item 42 in one subscription, as
    // the poll pairs them.
    url: _itemUrl(42, id),
    subscriptionId: 'sub1',
    entryKey: 'k-$id',
    isOrphaned: missing,
    caption: caption,
    isFavorite: favourite,
    takenAt: DateTime.utc(2024, 1, 10, 10),
    createdAt: DateTime.utc(2024),
    updatedAt: DateTime.utc(2024),
  );

  Future<({MediaItem missing, MediaItem twin})> pair({
    String missingDive = 'd1',
    String twinDive = 'd2',
    String? missingCaption,
    String? twinCaption,
    bool missingFavourite = false,
    bool video = false,
  }) async {
    final missing = row(
      'old',
      diveId: missingDive,
      missing: true,
      caption: missingCaption,
      favourite: missingFavourite,
      video: video,
    );
    final twin = row(
      'new',
      diveId: twinDive,
      caption: twinCaption,
      video: video,
    );
    await media.createMedia(missing);
    await media.createMedia(twin);
    return (
      missing: (await media.getMediaById('old'))!,
      twin: (await media.getMediaById('new'))!,
    );
  }

  Future<List<String?>> operationLabels() async {
    await changeLog.settleAll();
    final rows = await db
        .customSelect('SELECT label FROM change_log_operations')
        .get();
    return [for (final r in rows) r.read<String?>('label')];
  }

  test('carries the species tags over and removes the missing row, as one '
      'History entry', () async {
    final p = await pair();
    await species.addTag(mediaId: 'old', speciesId: 'sp_tang');
    await species.addTag(
      mediaId: 'old',
      speciesId: 'sp_grouper',
      unconfirmed: true,
    );
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');

    expect(await merger.merge([p]), 1);

    expect(await media.getMediaById('old'), isNull);
    final tags = {
      for (final t in await species.getTagsForMedia('new'))
        t.speciesId: t.unconfirmed,
    };
    expect(tags, {'sp_tang': false, 'sp_grouper': true});
    expect(await operationLabels(), [ChangeLogLabels.mediaRepair]);
    // The twin keeps its own dive.
    expect((await media.getMediaById('new'))!.diveId, 'd2');
  });

  test(
    'a confirmed tag confirms the twin\'s app tag of that species',
    () async {
      final p = await pair();
      await species.addTag(mediaId: 'old', speciesId: 'sp_tang');
      await species.addTag(
        mediaId: 'new',
        speciesId: 'sp_tang',
        unconfirmed: true,
      );

      await merger.merge([p]);

      final tag = (await species.getTagsForMedia('new')).single;
      expect(tag.unconfirmed, isFalse);
    },
  );

  test('two app tags of a species: the missing row\'s created mark goes to '
      'the twin\'s, so rejecting it there takes what the app made', () async {
    final p = await pair();
    await species.addTag(
      mediaId: 'old',
      speciesId: 'sp_tang',
      unconfirmed: true,
      createdSpecies: true,
    );
    await species.addTag(
      mediaId: 'new',
      speciesId: 'sp_tang',
      unconfirmed: true,
    );

    await merger.merge([p]);

    final tag = (await species.getTagsForMedia('new')).single;
    expect(tag.unconfirmed, isTrue);
    expect(tag.createdSpecies, isTrue);
  });

  test('a caption fills an empty one, never replaces one', () async {
    final filled = await pair(
      missingCaption: 'From the old row',
      missingFavourite: true,
    );
    await merger.merge([filled]);
    final twin = (await media.getMediaById('new'))!;
    expect(twin.caption, 'From the old row');
    expect(twin.isFavorite, isTrue);
  });

  test('the twin\'s own caption stays', () async {
    final kept = await pair(missingCaption: 'Old', twinCaption: 'Mine');
    await merger.merge([kept]);
    expect((await media.getMediaById('new'))!.caption, 'Mine');
  });

  test('a decision goes to the twin\'s identification of the same animal, '
      'so it is not asked again', () async {
    final p = await pair();
    await identifications.storeRun(
      run(mediaId: 'old'),
      insert: [
        identification(
          'i-old',
          mediaId: 'old',
          decision: IdentificationDecision.rejected,
        ),
      ],
      deleteIds: const [],
    );
    await identifications.storeRun(
      run(mediaId: 'new'),
      insert: [identification('i-new', mediaId: 'new')],
      deleteIds: const [],
    );

    await merger.merge([p]);

    final twin = (await identifications.forMedia('new')).single;
    expect(twin.decision, IdentificationDecision.rejected);
  });

  test('a carried species tag gets the same id on every device', () async {
    final p = await pair();
    await species.addTag(mediaId: 'old', speciesId: 'sp_tang');

    await merger.merge([p]);

    final tag = (await species.getTagsForMedia('new')).single;
    expect(tag.id, mergedSpeciesTagId('new', 'sp_tang'));
    expect(
      mergedSpeciesTagId('new', 'sp_tang'),
      isNot(mergedSpeciesTagId('new', 'sp_grouper')),
    );
  });

  test(
    'the moment set on the profile goes with a twin on the same dive',
    () async {
      final p = await pair(twinDive: 'd1');
      await media.updateMedia(p.missing.copyWith(manualElapsedSeconds: 600));

      await merger.merge([
        (missing: (await media.getMediaById('old'))!, twin: p.twin),
      ]);

      expect((await media.getMediaById('new'))!.manualElapsedSeconds, 600);
    },
  );

  test('the moment stays behind for a twin on another dive', () async {
    final p = await pair();
    await media.updateMedia(p.missing.copyWith(manualElapsedSeconds: 600));

    await merger.merge([
      (missing: (await media.getMediaById('old'))!, twin: p.twin),
    ]);

    expect((await media.getMediaById('new'))!.manualElapsedSeconds, isNull);
  });

  test('a caption the twin got after the poll read it stays', () async {
    final p = await pair(missingCaption: 'Old');
    // Written between the poll's read and the merge.
    await media.updateMedia(p.twin.copyWith(caption: 'Typed meanwhile'));

    await merger.merge([p]);

    expect((await media.getMediaById('new'))!.caption, 'Typed meanwhile');
  });

  group('people', () {
    final people = MediaPeopleRepository();
    const box = FaceBox(x: 0.1, y: 0.1, width: 0.2, height: 0.2);
    const otherBox = FaceBox(x: 0.6, y: 0.6, width: 0.2, height: 0.2);

    Future<List<MediaPeopleData>> onTwin() => (db.select(
      db.mediaPeople,
    )..where((t) => t.mediaId.equals('new'))).get();

    test('a person the twin lacks is carried with the same id on every '
        'device', () async {
      final p = await pair();
      await people.addTag(mediaId: 'old', buddyId: 'alex', box: box);

      await merger.merge([p]);

      final tag = (await onTwin()).single;
      expect(tag.id, mergedPersonTagId('new', 'alex', null));
      expect(tag.bboxX, box.x);
    });

    test('the twin\'s own box stays', () async {
      final p = await pair();
      await people.addTag(mediaId: 'old', buddyId: 'alex', box: box);
      await people.addTag(mediaId: 'new', buddyId: 'alex', box: otherBox);

      await merger.merge([p]);

      final tag = (await onTwin()).single;
      expect(tag.bboxX, otherBox.x);
    });

    test('a box fills the twin\'s tag of that person without one', () async {
      final p = await pair();
      await people.addTag(mediaId: 'old', buddyId: 'alex', box: box);
      await people.addTag(mediaId: 'new', buddyId: 'alex');

      await merger.merge([p]);

      final tag = (await onTwin()).single;
      expect(tag.bboxX, box.x);
    });

    test('another moment of a person on a video is carried beside the '
        'twin\'s', () async {
      final p = await pair(video: true);
      await people.addTag(
        mediaId: 'old',
        buddyId: 'alex',
        box: box,
        videoPosition: const Duration(seconds: 20),
      );
      await people.addTag(
        mediaId: 'new',
        buddyId: 'alex',
        box: otherBox,
        videoPosition: const Duration(seconds: 3),
      );

      await merger.merge([p]);

      final moments = {for (final t in await onTwin()) t.videoPositionMs};
      expect(moments, {3000, 20000});
    });
  });

  group('diver dismissals (issue #5887)', () {
    final dismissals = MediaDiverDismissalRepository();
    const mark = IdentificationBox(x: 0.2, y: 0.1, width: 0.3, height: 0.6);
    const beside = IdentificationBox(x: 0.6, y: 0.1, width: 0.3, height: 0.6);

    test('a dismissal the twin lacks is carried with the same id on every '
        'device', () async {
      final p = await pair();
      final d = await dismissals.add('old', mark);

      await merger.merge([p]);

      final carried = (await dismissals.forMedia('new')).single;
      expect(carried.id, mergedDismissalId('new', d.id));
      expect(carried.box, mark);
    });

    test(
      'one the twin already has is not doubled; another is carried',
      () async {
        final p = await pair();
        await dismissals.add('old', mark);
        await dismissals.add('old', beside);
        await dismissals.add('new', mark);

        await merger.merge([p]);

        final boxes = [for (final d in await dismissals.forMedia('new')) d.box];
        expect(boxes, hasLength(2));
        expect(boxes, containsAll([mark, beside]));
      },
    );
  });

  test('a dismissed app tag is taken from the twin too, with the '
      'identification it accepted', () async {
    final p = await pair();
    await identifications.storeRun(
      run(mediaId: 'old'),
      insert: [
        identification(
          'i-old',
          mediaId: 'old',
          decision: IdentificationDecision.rejected,
          decidedSpeciesId: 'sp_tang',
        ),
      ],
      deleteIds: const [],
    );
    await identifications.storeRun(
      run(mediaId: 'new'),
      insert: [
        identification(
          'i-new',
          mediaId: 'new',
          decision: IdentificationDecision.accepted,
          decidedSpeciesId: 'sp_tang',
        ),
      ],
      deleteIds: const [],
    );
    await species.addTag(
      mediaId: 'new',
      speciesId: 'sp_tang',
      unconfirmed: true,
    );

    await merger.merge([p]);

    expect(await species.getTagsForMedia('new'), isEmpty);
    final twin = (await identifications.forMedia('new')).single;
    expect(twin.decision, IdentificationDecision.rejected);
  });

  test('a tag the diver confirmed on the twin is not taken by a dismissal '
      'on the missing row', () async {
    final p = await pair();
    await identifications.storeRun(
      run(mediaId: 'old'),
      insert: [
        identification(
          'i-old',
          mediaId: 'old',
          decision: IdentificationDecision.rejected,
          decidedSpeciesId: 'sp_tang',
        ),
      ],
      deleteIds: const [],
    );
    await identifications.storeRun(
      run(mediaId: 'new'),
      insert: [
        identification(
          'i-new',
          mediaId: 'new',
          decision: IdentificationDecision.accepted,
          decidedSpeciesId: 'sp_tang',
        ),
      ],
      deleteIds: const [],
    );
    await species.addTag(mediaId: 'new', speciesId: 'sp_tang');

    await merger.merge([p]);

    expect((await species.getTagsForMedia('new')).single.unconfirmed, false);
    final twin = (await identifications.forMedia('new')).single;
    expect(twin.decision, IdentificationDecision.accepted);
  });

  test('the crops of the twin\'s identifications named by a carried '
      'decision are moved to sync', () async {
    final promoted = <String, List<String>>{};
    final withCrops = ManifestDuplicateMerger(
      unlink: (ids) => MediaRepository().deleteMultipleMedia(ids),
      promoteCrops: (mediaId, ids) async => promoted[mediaId] = ids,
    );
    final p = await pair();
    await identifications.storeRun(
      run(mediaId: 'old'),
      insert: [
        identification(
          'i-old',
          mediaId: 'old',
          decision: IdentificationDecision.rejected,
        ),
      ],
      deleteIds: const [],
    );
    await identifications.storeRun(
      run(mediaId: 'new'),
      insert: [identification('i-new', mediaId: 'new')],
      deleteIds: const [],
    );

    await withCrops.merge([p]);

    expect(promoted, {
      'new': ['i-new'],
    });
  });

  test('a missing row that came back since the poll read it is left '
      'alone', () async {
    final p = await pair();
    await media.markOrphaned('old', false);

    expect(await merger.merge([p]), 0);

    expect(await media.getMediaById('old'), isNotNull);
  });

  test('the missing row is merged as it is now, not as the poll read '
      'it', () async {
    final p = await pair(missingCaption: 'Read by the poll');
    await media.updateMedia(p.missing.copyWith(caption: 'Edited since'));

    await merger.merge([p]);

    expect((await media.getMediaById('new'))!.caption, 'Edited since');
  });

  test('a pair whose removal fails keeps both rows as they were', () async {
    final failing = ManifestDuplicateMerger(
      unlink: (ids) async => throw StateError('no'),
    );
    final p = await pair(missingCaption: 'Old');
    await species.addTag(mediaId: 'old', speciesId: 'sp_tang');

    expect(await failing.merge([p]), 0);

    expect(await media.getMediaById('old'), isNotNull);
    expect(await species.getTagsForMedia('new'), isEmpty);
    expect((await media.getMediaById('new'))!.caption, isNull);
  });

  group('sighting links on the same dive', () {
    setUp(
      () => insertTestSighting(id: 's1', diveId: 'd1', speciesId: 'sp_tang'),
    );

    test('fill the twin\'s confirmed tag that has none', () async {
      final p = await pair(twinDive: 'd1');
      await species.addTag(
        mediaId: 'old',
        speciesId: 'sp_tang',
        sightingId: 's1',
      );
      await species.addTag(mediaId: 'new', speciesId: 'sp_tang');

      await merger.merge([p]);

      expect((await species.findTag('new', 'sp_tang'))!.sightingId, 's1');
    });

    test('fill the twin\'s app tag that has none, with the mark of the '
        'sighting the app made', () async {
      final p = await pair(twinDive: 'd1');
      await species.addTag(
        mediaId: 'old',
        speciesId: 'sp_tang',
        sightingId: 's1',
        unconfirmed: true,
        createdSighting: true,
      );
      await species.addTag(
        mediaId: 'new',
        speciesId: 'sp_tang',
        unconfirmed: true,
      );

      await merger.merge([p]);

      final tag = (await species.findTag('new', 'sp_tang'))!;
      expect(tag.sightingId, 's1');
      expect(tag.createdSighting, isTrue);
    });

    // Issue #5845: a confirmed or hand tag that logged the sighting hands
    // its mark on with the link, so removing the twin's tag takes it.
    test('fill the twin\'s confirmed tag with the mark of the sighting the '
        'missing row\'s tag logged', () async {
      final p = await pair(twinDive: 'd1');
      await species.addTag(
        mediaId: 'old',
        speciesId: 'sp_tang',
        sightingId: 's1',
        createdSighting: true,
      );
      await species.addTag(mediaId: 'new', speciesId: 'sp_tang');

      await merger.merge([p]);

      expect(
        (await species.findTag('new', 'sp_tang'))!.createdSighting,
        isTrue,
      );
    });

    test('confirm the twin\'s app tag with the mark of the sighting the '
        'missing row\'s confirmed tag logged', () async {
      final p = await pair(twinDive: 'd1');
      await species.addTag(
        mediaId: 'old',
        speciesId: 'sp_tang',
        sightingId: 's1',
        createdSighting: true,
      );
      await species.addTag(
        mediaId: 'new',
        speciesId: 'sp_tang',
        unconfirmed: true,
      );

      await merger.merge([p]);

      final tag = (await species.findTag('new', 'sp_tang'))!;
      expect(tag.unconfirmed, isFalse);
      expect(tag.sightingId, 's1');
      expect(tag.createdSighting, isTrue);
    });

    test('leave a link the twin has', () async {
      await insertTestSighting(id: 's2', diveId: 'd1', speciesId: 'sp_tang');
      final p = await pair(twinDive: 'd1');
      await species.addTag(
        mediaId: 'old',
        speciesId: 'sp_tang',
        sightingId: 's1',
      );
      await species.addTag(
        mediaId: 'new',
        speciesId: 'sp_tang',
        sightingId: 's2',
        unconfirmed: true,
      );

      await merger.merge([p]);

      final tag = (await species.findTag('new', 'sp_tang'))!;
      expect(tag.sightingId, 's2');
      expect(tag.unconfirmed, isFalse);
    });
  });

  group('a confirmed tag on another dive', () {
    Future<List<String>> speciesOnDive(String diveId) async => [
      for (final s in await SpeciesRepository().getSightingsForDive(diveId))
        s.speciesId,
    ];

    test(
      'links a sighting of the twin\'s dive, as tagging by hand does',
      () async {
        final p = await pair();
        await species.addTag(mediaId: 'old', speciesId: 'sp_tang');

        await merger.merge([p]);

        final tag = (await species.findTag('new', 'sp_tang'))!;
        expect(tag.unconfirmed, isFalse);
        expect(tag.sightingId, isNotNull);
        // Issue #5845: the sighting logged for the tag goes with it.
        expect(tag.createdSighting, isTrue);
        expect(await speciesOnDive('d2'), ['sp_tang']);
      },
    );

    test('marks nothing when the twin\'s dive has the sighting', () async {
      await insertTestSighting(id: 's2', diveId: 'd2', speciesId: 'sp_tang');
      final p = await pair();
      await species.addTag(mediaId: 'old', speciesId: 'sp_tang');

      await merger.merge([p]);

      final tag = (await species.findTag('new', 'sp_tang'))!;
      expect(tag.sightingId, 's2');
      expect(tag.createdSighting, isFalse);
    });

    test('confirms the twin\'s app tag with a sighting of its dive', () async {
      final p = await pair();
      await species.addTag(mediaId: 'old', speciesId: 'sp_tang');
      await species.addTag(
        mediaId: 'new',
        speciesId: 'sp_tang',
        unconfirmed: true,
      );

      await merger.merge([p]);

      final tag = (await species.findTag('new', 'sp_tang'))!;
      expect(tag.unconfirmed, isFalse);
      expect(tag.sightingId, isNotNull);
      expect(tag.createdSighting, isTrue);
      expect(await speciesOnDive('d2'), ['sp_tang']);
    });

    test('logs the sighting under the same id on every polling device, so '
        'sync keeps one', () async {
      final p = await pair();
      await species.addTag(mediaId: 'old', speciesId: 'sp_tang');

      await merger.merge([p]);

      final tag = (await species.findTag('new', 'sp_tang'))!;
      expect(tag.sightingId, mergedSightingId('d2', 'sp_tang'));
      expect(
        mergedSightingId('d2', 'sp_tang'),
        isNot(mergedSightingId('d1', 'sp_tang')),
      );
    });
  });

  group('a pair that stopped being one since the poll read it', () {
    test('a twin that now names another item takes nothing', () async {
      final p = await pair(missingCaption: 'Old');
      await species.addTag(mediaId: 'old', speciesId: 'sp_tang');
      await media.updateMedia(p.twin.copyWith(url: _itemUrl(43, 'new')));

      expect(await merger.merge([p]), 0);

      expect(await media.getMediaById('old'), isNotNull);
      expect(await species.findTag('new', 'sp_tang'), isNull);
      expect((await media.getMediaById('new'))!.caption, isNull);
    });

    test('a row now in another subscription takes nothing', () async {
      final p = await pair();
      await species.addTag(mediaId: 'old', speciesId: 'sp_tang');
      await media.updateMedia(p.twin.copyWith(subscriptionId: 'sub2'));

      expect(await merger.merge([p]), 0);

      expect(await media.getMediaById('old'), isNotNull);
      expect(await species.findTag('new', 'sp_tang'), isNull);
    });

    test('a twin whose file name now disagrees takes nothing', () async {
      final p = await pair();
      await species.addTag(mediaId: 'old', speciesId: 'sp_tang');
      await media.updateMedia(
        (await media.getMediaById('old'))!.copyWith(originalFilename: 'a.jpg'),
      );
      await media.updateMedia(p.twin.copyWith(originalFilename: 'b.jpg'));

      expect(await merger.merge([p]), 0);

      expect(await media.getMediaById('old'), isNotNull);
      expect(await species.findTag('new', 'sp_tang'), isNull);
    });
  });

  test('the sighting an app tag made on the missing row\'s dive goes when '
      'the photo is now on another dive', () async {
    final sighting = await SpeciesRepository().addSighting(
      diveId: 'd1',
      speciesId: 'sp_tang',
    );
    final p = await pair();
    await species.addTag(
      mediaId: 'old',
      speciesId: 'sp_tang',
      sightingId: sighting.id,
      unconfirmed: true,
      createdSighting: true,
    );

    await merger.merge([p]);

    expect(await SpeciesRepository().getSightingsForDive('d1'), isEmpty);
    final tag = (await species.findTag('new', 'sp_tang'))!;
    expect(tag.unconfirmed, isTrue);
    expect(tag.sightingId, isNull);
  });

  test('a species cover of the missing row moves to the twin, with its '
      'crop on the same animal', () async {
    await insertTestDiver('me');
    final p = await pair();
    await identifications.storeRun(
      run(mediaId: 'old'),
      insert: [identification('i-old', mediaId: 'old')],
      deleteIds: const [],
    );
    await identifications.storeRun(
      run(mediaId: 'new'),
      insert: [identification('i-new', mediaId: 'new')],
      deleteIds: const [],
    );
    final covers = SpeciesCoverRepository();
    await covers.setCover(
      diverId: 'me',
      speciesId: 'sp_tang',
      mediaId: 'old',
      identificationId: 'i-old',
    );

    await merger.merge([p]);

    final cover = (await covers.coversFor('me'))['sp_tang']!;
    expect(cover.mediaId, 'new');
    expect(cover.identificationId, 'i-new');
  });

  test('the missing row\'s site goes to a twin with none', () async {
    await insertTestSite('reef', 'Reef');
    final p = await pair();
    await db.customStatement(
      "UPDATE media SET site_id = 'reef' WHERE id = 'old'",
    );

    await merger.merge([p]);

    expect((await media.getMediaById('new'))!.siteId, 'reef');
  });

  group('another name the diver gave an animal the app accepted', () {
    Future<void> renamedOnTheMissingRow() async {
      await identifications.storeRun(
        run(mediaId: 'old'),
        insert: [
          identification(
            'i-old',
            mediaId: 'old',
            decision: IdentificationDecision.accepted,
            decidedSpeciesId: 'sp_grouper',
          ),
        ],
        deleteIds: const [],
      );
      await species.addTag(mediaId: 'old', speciesId: 'sp_grouper');
      await species.addTag(
        mediaId: 'new',
        speciesId: 'sp_tang',
        unconfirmed: true,
      );
    }

    test('goes to the twin, and the app\'s tag of its guess with it', () async {
      final p = await pair();
      await renamedOnTheMissingRow();
      await identifications.storeRun(
        run(mediaId: 'new'),
        insert: [
          identification(
            'i-new',
            mediaId: 'new',
            decision: IdentificationDecision.accepted,
            decidedSpeciesId: 'sp_tang',
          ),
        ],
        deleteIds: const [],
      );

      await merger.merge([p]);

      final tags = {
        for (final t in await species.getTagsForMedia('new'))
          t.speciesId: t.unconfirmed,
      };
      expect(tags, {'sp_grouper': false});
      final twin = (await identifications.forMedia('new')).single;
      expect(twin.decision, IdentificationDecision.accepted);
      expect(twin.decidedSpeciesId, 'sp_grouper');
    });

    test('keeps the app\'s tag while another animal on the twin is still '
        'accepted as its guess', () async {
      final p = await pair();
      await renamedOnTheMissingRow();
      await identifications.storeRun(
        run(mediaId: 'new'),
        insert: [
          identification(
            'i-new',
            mediaId: 'new',
            decision: IdentificationDecision.accepted,
            decidedSpeciesId: 'sp_tang',
          ),
          identification(
            'i-other',
            mediaId: 'new',
            decision: IdentificationDecision.accepted,
            decidedSpeciesId: 'sp_tang',
          ).copyWith(
            box: const IdentificationBox(
              x: 0.6,
              y: 0.6,
              width: 0.2,
              height: 0.2,
            ),
          ),
        ],
        deleteIds: const [],
      );

      await merger.merge([p]);

      expect((await species.findTag('new', 'sp_tang'))?.unconfirmed, isTrue);
    });
  });

  test('a dismissal carried to the twin\'s other identifications keeps its '
      'own time', () async {
    const otherBox = IdentificationBox(x: 0.6, y: 0.6, width: 0.2, height: 0.2);
    final p = await pair();
    await identifications.storeRun(
      run(mediaId: 'old'),
      insert: [
        identification(
          'i-1',
          mediaId: 'old',
          decision: IdentificationDecision.accepted,
          decidedSpeciesId: 'sp_tang',
          decidedAt: fixtureT0,
        ).copyWith(box: otherBox),
        identification(
          'i-2',
          mediaId: 'old',
          decision: IdentificationDecision.rejected,
          decidedSpeciesId: 'sp_tang',
          decidedAt: fixtureT1,
        ),
      ],
      deleteIds: const [],
    );
    await identifications.storeRun(
      run(mediaId: 'new'),
      insert: [
        identification(
          'n-1',
          mediaId: 'new',
          decision: IdentificationDecision.accepted,
          decidedSpeciesId: 'sp_tang',
        ),
        identification(
          'n-2',
          mediaId: 'new',
          decision: IdentificationDecision.accepted,
          decidedSpeciesId: 'sp_tang',
        ).copyWith(box: otherBox),
      ],
      deleteIds: const [],
    );
    await species.addTag(
      mediaId: 'new',
      speciesId: 'sp_tang',
      unconfirmed: true,
    );

    await merger.merge([p]);

    final twin = {
      for (final i in await identifications.forMedia('new')) i.id: i,
    };
    expect(twin['n-2']!.decision, IdentificationDecision.rejected);
    expect(twin['n-2']!.decidedAt!.isAtSameMomentAs(fixtureT1), isTrue);
  });

  test('the held deletes are drained once, after the merges commit', () async {
    final events = <String>[];
    final draining = ManifestDuplicateMerger(
      unlink: (ids) async {
        events.add('unlink ${ids.join()}');
        await MediaRepository().deleteMultipleMedia(ids);
      },
      afterCommit: () async => events.add('drain'),
    );
    final p = await pair();

    expect(await draining.merge([p]), 1);
    expect(events, ['unlink old', 'drain']);

    events.clear();
    expect(await draining.merge(const []), 0);
    expect(events, isEmpty);
  });

  test('nothing to merge writes nothing', () async {
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');
    expect(await merger.merge(const []), 0);
    expect(await operationLabels(), isEmpty);
  });
}
