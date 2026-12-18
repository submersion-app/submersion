import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';

import '../../../../helpers/test_database.dart';
import 'species_photo_fixtures.dart';

void main() {
  late MediaSpeciesRepository tags;

  Future<void> setNotes(String tagId, String notes) async {
    final db = DatabaseService.instance.database;
    await (db.update(db.mediaSpecies)..where((t) => t.id.equals(tagId))).write(
      MediaSpeciesCompanion(notes: Value(notes)),
    );
  }

  setUp(() async {
    await setUpTestDatabase();
    tags = MediaSpeciesRepository();
    await insertTestDive(id: 'd1', at: DateTime(2024, 1, 10));
    await insertTestSpecies(id: 'a', name: 'Angelfish');
    await insertTestSpecies(id: 'b', name: 'Barracuda');
    await insertTestMedia(id: 'p1', diveId: 'd1');
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  test('rewrites the same row and keeps notes and confirmed state', () async {
    final tag = await tags.addTag(mediaId: 'p1', speciesId: 'a');
    await setNotes(tag.id, 'seen at dusk');
    await SyncRepository().clearPendingRecords();

    final changed = await tags.changeTagSpecies(tagId: tag.id, speciesId: 'b');

    expect(changed!.id, tag.id);
    expect(changed.speciesId, 'b');
    expect(changed.notes, 'seen at dusk');
    expect(changed.unconfirmed, isFalse);
    final pending = await SyncRepository().getPendingRecords();
    expect(
      pending.map((r) => '${r.entityType}:${r.recordId}'),
      contains('mediaSpecies:${tag.id}'),
    );
  });

  test(
    'an unconfirmed tag stays unconfirmed; its created-species mark goes',
    () async {
      final tag = await tags.addTag(
        mediaId: 'p1',
        speciesId: 'a',
        unconfirmed: true,
        createdSpecies: true,
      );

      final changed = (await tags.changeTagSpecies(
        tagId: tag.id,
        speciesId: 'b',
      ))!;

      expect(changed.unconfirmed, isTrue);
      expect(changed.createdSpecies, isFalse);
    },
  );

  test('merging into the photo\'s tag of the species joins the notes, and '
      'confirms when either was confirmed', () async {
    final moved = await tags.addTag(
      mediaId: 'p1',
      speciesId: 'a',
      unconfirmed: true,
    );
    final stays = await tags.addTag(mediaId: 'p1', speciesId: 'b');
    await setNotes(moved.id, 'one');
    await setNotes(stays.id, 'two');

    final result = (await tags.changeTagSpecies(
      tagId: moved.id,
      speciesId: 'b',
    ))!;

    expect(result.id, stays.id);
    expect(result.notes, 'two\none');
    expect(result.unconfirmed, isFalse);
    expect(await tags.findTagById(moved.id), isNull);
    final log = await DatabaseService.instance.database
        .customSelect('SELECT record_id FROM deletion_log')
        .get();
    expect(log.map((r) => r.read<String>('record_id')), contains(moved.id));
  });

  test('an unknown tag is a no-op', () async {
    expect(await tags.changeTagSpecies(tagId: 'x', speciesId: 'b'), isNull);
  });

  test('a merge that adopts the absorbed tag\'s sighting carries its '
      'created-sighting mark', () async {
    await insertTestSpecies(id: 'c', name: 'Cod');
    await insertTestMedia(id: 'p2', diveId: 'd1');
    final sighting = await SpeciesRepository().addSighting(
      diveId: 'd1',
      speciesId: 'a',
    );
    final survivor = await tags.addTag(mediaId: 'p2', speciesId: 'b');
    final absorbed = await tags.addTag(
      mediaId: 'p2',
      speciesId: 'a',
      sightingId: sighting.id,
      createdSighting: true,
    );

    final kept = await tags.changeTagSpecies(
      tagId: absorbed.id,
      speciesId: 'b',
    );

    expect(kept!.id, survivor.id);
    expect(kept.sightingId, sighting.id);
    expect(kept.createdSighting, isTrue);
  });
}
