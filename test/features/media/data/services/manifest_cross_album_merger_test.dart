import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/data/repositories/media_color_adjustment_repository.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/manifest_duplicate_merger.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/color/color_adjustment.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';

import '../../../../helpers/test_database.dart';
import '../../../species_id/data/identification_fixtures.dart';
import '../repositories/species_photo_fixtures.dart';

SynologyShareLink _album(String code) => SynologyShareLink.tryParseShareUrl(
  'https://nas.example.com/mo/sharing/$code',
)!;

/// Merging copies of one photo that two albums of a NAS hold (issue #5983).
void main() {
  late AppDatabase db;
  late MediaRepository media;
  late MediaSpeciesRepository species;
  late ManifestDuplicateMerger merger;

  setUp(() async {
    db = await setUpTestDatabase();
    expect(db, isNotNull);
    media = MediaRepository();
    species = MediaSpeciesRepository();
    merger = ManifestDuplicateMerger(
      unlink: (ids) => MediaRepository().deleteMultipleMedia(ids),
    );
    await insertTestDive(id: 'd1', at: DateTime(2024, 1, 10));
    await insertTestSpecies(id: 'sp_tang', name: 'Blue Tang');
  });
  tearDown(tearDownTestDatabase);

  MediaItem row(
    String id, {
    required String code,
    required String subscriptionId,
    int item = 42,
    bool missing = false,
    String? caption,
    bool favourite = false,
  }) => MediaItem(
    id: id,
    diveId: 'd1',
    mediaType: MediaType.photo,
    sourceType: MediaSourceType.manifestEntry,
    url: _album(code).originalUri(id: item, cacheKey: '${item}_1').toString(),
    subscriptionId: subscriptionId,
    entryKey: 'k-$item',
    isOrphaned: missing,
    caption: caption,
    isFavorite: favourite,
    width: 800,
    height: 600,
    takenAt: DateTime.utc(2024, 1, 10, 10),
    createdAt: DateTime.utc(2024),
    updatedAt: DateTime.utc(2024),
  );

  test('an active copy of another album goes into the keeper with what the '
      'user gave it', () async {
    await media.createMedia(
      row(
        'copy',
        code: 'codeB',
        subscriptionId: 'subB',
        caption: 'Frogfish',
        favourite: true,
      ),
    );
    await media.createMedia(row('keep', code: 'codeA', subscriptionId: 'subA'));
    await species.addTag(mediaId: 'copy', speciesId: 'sp_tang');

    final merged = await merger.mergeAcrossAlbums([
      (
        missing: (await media.getMediaById('copy'))!,
        twin: (await media.getMediaById('keep'))!,
        keeperMoves: false,
      ),
    ]);

    expect(merged, 1);
    expect(await media.getMediaById('copy'), isNull);
    final keep = (await media.getMediaById('keep'))!;
    expect(keep.caption, 'Frogfish');
    expect(keep.isFavorite, isTrue);
    expect(
      [for (final t in await species.getTagsForMedia('keep')) t.speciesId],
      ['sp_tang'],
    );
  });

  test('two rows of one album are no cross-album pair', () async {
    await media.createMedia(row('copy', code: 'codeA', subscriptionId: 'subA'));
    await media.createMedia(row('keep', code: 'codeA', subscriptionId: 'subA'));

    final merged = await merger.mergeAcrossAlbums([
      (
        missing: (await media.getMediaById('copy'))!,
        twin: (await media.getMediaById('keep'))!,
        keeperMoves: false,
      ),
    ]);

    expect(merged, 0);
    expect(await media.getMediaById('copy'), isNotNull);
  });

  test('a keeper that went missing meanwhile keeps both rows', () async {
    await media.createMedia(row('copy', code: 'codeB', subscriptionId: 'subB'));
    await media.createMedia(
      row('keep', code: 'codeA', subscriptionId: 'subA', missing: true),
    );

    final merged = await merger.mergeAcrossAlbums([
      (
        missing: (await media.getMediaById('copy'))!,
        twin: (await media.getMediaById('keep'))!,
        keeperMoves: false,
      ),
    ]);

    expect(merged, 0);
    expect(await media.getMediaById('copy'), isNotNull);
  });

  test('another photo is no copy', () async {
    await media.createMedia(
      row('copy', code: 'codeB', subscriptionId: 'subB', item: 7),
    );
    await media.createMedia(row('keep', code: 'codeA', subscriptionId: 'subA'));

    final merged = await merger.mergeAcrossAlbums([
      (
        missing: (await media.getMediaById('copy'))!,
        twin: (await media.getMediaById('keep'))!,
        keeperMoves: false,
      ),
    ]);

    expect(merged, 0);
  });

  test('a keeper that takes two copies moves the crops both name', () async {
    final promoted = <String, List<String>>{};
    final withCrops = ManifestDuplicateMerger(
      unlink: (ids) => MediaRepository().deleteMultipleMedia(ids),
      promoteCrops: (mediaId, ids) async => promoted[mediaId] = ids,
    );
    final identifications = MediaIdentificationRepository();
    await media.createMedia(row('keep', code: 'codeA', subscriptionId: 'subA'));
    await media.createMedia(row('c1', code: 'codeB', subscriptionId: 'subB'));
    await media.createMedia(row('c2', code: 'codeC', subscriptionId: 'subC'));
    // Two animals on the keeper; each copy decided one of them.
    const left = IdentificationBox(x: 0.05, y: 0.1, width: 0.3, height: 0.3);
    const right = IdentificationBox(x: 0.6, y: 0.5, width: 0.3, height: 0.3);
    await identifications.storeRun(
      run(mediaId: 'keep', count: 2),
      insert: [
        identification('k-left', mediaId: 'keep').copyWith(box: left),
        identification('k-right', mediaId: 'keep').copyWith(box: right),
      ],
      deleteIds: const [],
    );
    await identifications.storeRun(
      run(mediaId: 'c1'),
      insert: [
        identification(
          'c1-left',
          mediaId: 'c1',
          decision: IdentificationDecision.rejected,
        ).copyWith(box: left),
      ],
      deleteIds: const [],
    );
    await identifications.storeRun(
      run(mediaId: 'c2'),
      insert: [
        identification(
          'c2-right',
          mediaId: 'c2',
          decision: IdentificationDecision.rejected,
        ).copyWith(box: right),
      ],
      deleteIds: const [],
    );
    final keep = (await media.getMediaById('keep'))!;

    final merged = await withCrops.mergeAcrossAlbums([
      (
        missing: (await media.getMediaById('c1'))!,
        twin: keep,
        keeperMoves: false,
      ),
      (
        missing: (await media.getMediaById('c2'))!,
        twin: keep,
        keeperMoves: false,
      ),
    ]);

    expect(merged, 2);
    expect(promoted['keep'], unorderedEquals(['k-left', 'k-right']));
  });

  Future<int> mergeCopy({bool keeperMoves = false}) async =>
      merger.mergeAcrossAlbums([
        (
          missing: (await media.getMediaById('copy'))!,
          twin: (await media.getMediaById('keep'))!,
          keeperMoves: keeperMoves,
        ),
      ]);

  Future<void> createPair() async {
    await media.createMedia(row('keep', code: 'codeA', subscriptionId: 'subA'));
    await media.createMedia(row('copy', code: 'codeB', subscriptionId: 'subB'));
  }

  test('a cover the diver chose moves to the keeper', () async {
    await createPair();
    await CoverPhotoRepository().setCover(CoverOwner.dive, 'd1', 'copy');

    expect(await mergeCopy(), 1);

    expect(
      await CoverPhotoRepository().ownersShowing(CoverOwner.dive, 'keep'),
      ['d1'],
    );
  });

  test('colours adjusted on the copy move to a keeper without any', () async {
    const onCopy = ColorAdjustment(brightness: 0.25);
    await createPair();
    await MediaColorAdjustmentRepository().setColorAdjustment('copy', onCopy);

    expect(await mergeCopy(), 1);

    expect((await media.getMediaById('keep'))!.colorAdjustment, onCopy);
  });

  test('the keeper keeps its own colours', () async {
    const onKeeper = ColorAdjustment(brightness: 0.5);
    final colors = MediaColorAdjustmentRepository();
    await createPair();
    await colors.setColorAdjustment(
      'copy',
      const ColorAdjustment(brightness: 0.25),
    );
    await colors.setColorAdjustment('keep', onKeeper);

    expect(await mergeCopy(), 1);

    expect((await media.getMediaById('keep'))!.colorAdjustment, onKeeper);
  });

  test('the keeper joins every other record the copy is on', () async {
    await insertTestDive(id: 'd2', at: DateTime(2024, 1, 11));
    await createPair();
    await MediaOwnerLinkRepository().link(
      'copy',
      const MediaOwnerRef(MediaOwnerKind.dive, 'd2'),
    );

    expect(await mergeCopy(), 1);

    final keep = (await media.getMediaById('keep'))!;
    expect(keep.owners.idsOf(MediaOwnerKind.dive), ['d1', 'd2']);
  });

  test('a keeper that moves takes the copy\'s album, key and file', () async {
    await createPair();
    final url = (await media.getMediaById('copy'))!.url;

    expect(await mergeCopy(keeperMoves: true), 1);

    expect(await media.getMediaById('copy'), isNull);
    final keep = (await media.getMediaById('keep'))!;
    expect(keep.subscriptionId, 'subB');
    expect(keep.entryKey, 'k-42');
    expect(keep.url, url);
  });
}
