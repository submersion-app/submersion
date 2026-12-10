import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/held_media_export.dart';
import 'package:submersion/core/services/sync/held_media_releaser.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/data/immich/immich_links.dart';
import 'package:submersion/features/media/data/immich/immich_media.dart';
import 'package:submersion/features/media/data/immich/immich_settings.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/photo_record_reader.dart';
import 'package:submersion/features/media/data/services/species_tagging_service.dart';
import 'package:submersion/features/media/data/repositories/media_people_repository.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

import '../../../../helpers/test_database.dart';
import '../repositories/species_photo_fixtures.dart';

/// Species results on an Immich photo stay on this device until the diver
/// accepts a species on it; the photo is then stored and the results sync.
void main() {
  final api = ImmichApi(
    client: MockClient((_) async => http.Response('', 404)),
    settings: const ImmichSettings(
      serverUrl: 'https://immich.example',
      apiKey: 'REPLACE_ME',
    ),
  );
  late String diveId;
  late MediaItem photo;

  setUp(() async {
    await setUpTestDatabase();
    diveId = (await DiveRepository().createDive(
      Dive(id: '', dateTime: DateTime.utc(2026, 5, 1, 9, 45)),
    )).id;
    photo = immichMediaItem(
      ImmichAsset(
        id: 'a1',
        takenAt: DateTime.utc(2026, 5, 1, 10),
        isVideo: false,
        width: 4000,
        height: 3000,
      ),
      api,
      diveId: diveId,
    );
  });
  tearDown(() => tearDownTestDatabase());

  Future<void> addRun(String mediaId) =>
      DatabaseService.instance.database.customStatement(
        'INSERT INTO media_identification_runs (media_id, pack_version, '
        'detector_id, classifier_id, analysed_at, image_width, image_height, '
        "detection_count) VALUES (?, 'p', 'd', 'c', 0, 4000, 3000, 1)",
        [mediaId],
      );

  ImmichLinker linker(ImmichShown shown) => ImmichLinker(
    shown: shown,
    media: MediaRepository(),
    releaser: HeldMediaReleaser(
      db: DatabaseService.instance.database,
      sync: SyncRepository(),
    ),
  );

  test('results of a photo not stored stay out of every export', () async {
    await addRun(photo.id);
    final db = DatabaseService.instance.database;
    expect(await heldMediaIdsForExport(db, holding: false), {photo.id});
    expect(await unstoredImmichResultIds(db), {photo.id});
  });

  test('accepting stores the shown photo and releases its results', () async {
    await addRun(photo.id);
    final shown = ImmichShown()..remember([photo]);

    final stored = await linker(shown).link(photo.id);

    expect(stored?.id, photo.id);
    expect(isImmichItem(stored!), isTrue);
    expect(stored.remoteAssetId, 'a1');
    final row = await MediaRepository().getMediaById(photo.id);
    expect(row?.diveId, diveId);
    final db = DatabaseService.instance.database;
    expect(await unstoredImmichResultIds(db), isEmpty);
    final run = await db
        .customSelect(
          'SELECT hlc FROM media_identification_runs WHERE media_id = ?',
          variables: [Variable.withString(photo.id)],
        )
        .getSingle();
    expect(run.read<String?>('hlc'), isNotNull);
  });

  test('an id not shown here is not stored', () async {
    expect(await linker(ImmichShown()).link('immich:other'), isNull);
    expect(await MediaRepository().getMediaById('immich:other'), isNull);
  });

  test('saving a species on a shown photo stores it with the tag', () async {
    await insertTestSpecies(id: 'sp_a', name: 'Queen Parrotfish');
    final shown = ImmichShown()..remember([photo]);
    final tagging = SpeciesTaggingService(
      tags: MediaSpeciesRepository(),
      media: MediaRepository(),
      species: SpeciesRepository(),
      link: linker(shown).link,
    );

    await tagging.tagPhoto(mediaId: photo.id, speciesId: 'sp_a');

    expect(await MediaRepository().getMediaById(photo.id), isNotNull);
    final chips = await MediaSpeciesRepository().getTagChipsForMedia(photo.id);
    expect(chips.single.speciesId, 'sp_a');
    expect(await SpeciesRepository().getSightingsForDive(diveId), hasLength(1));
  });

  test('a shown photo reads with no tags until it is stored', () async {
    final shown = ImmichShown()..remember([photo]);
    PhotoRecordReader reader({bool withShown = true}) => PhotoRecordReader(
      media: MediaRepository(),
      species: MediaSpeciesRepository(),
      people: MediaPeopleRepository(),
      tags: TagLinkRepository(TagScope.media),
      unstored: withShown ? (id) => shown[id] : null,
    );

    final record = await reader().read(photo.id, diverId: null);
    expect(record?.item.id, photo.id);
    expect(record?.species, isEmpty);
    expect(
      await reader(withShown: false).read(photo.id, diverId: null),
      isNull,
    );
  });
}
