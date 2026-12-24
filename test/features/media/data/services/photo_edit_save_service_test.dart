import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/entities/site_attachment_category.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/repositories/media_color_adjustment_repository.dart';
import 'package:submersion/features/media/data/repositories/media_gear_repository.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/repositories/media_people_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/repositories/site_attachment_repository.dart';
import 'package:submersion/features/media/data/services/photo_edit_save_service.dart';
import 'package:submersion/features/media/data/services/photo_record_reader.dart';
import 'package:submersion/features/media/data/services/repair/media_repair_service.dart';
import 'package:submersion/features/media/data/services/species_tagging_service.dart';
import 'package:submersion/features/media/domain/color/color_adjustment.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/domain/entities/species_tag_chip.dart';
import 'package:submersion/features/media/domain/services/media_repair_types.dart';
import 'package:submersion/features/media/domain/value_objects/media_owner_edits.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/media/domain/value_objects/photo_tag_edits.dart';
import 'package:submersion/features/media/domain/value_objects/sighting_timing.dart';
import 'package:submersion/features/media/presentation/editing/photo_edit_fields.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/media/domain/entities/diver_dismissal.dart';
import 'package:submersion/features/media/presentation/editing/photo_held_writes.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/tags/data/repositories/tag_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';

import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import '../../../../helpers/test_database.dart';
import '../../../species_id/data/identification_fixtures.dart'
    show identification, run;
import '../repositories/species_photo_fixtures.dart';

/// Dives whose media time shift cannot be written.
class _NoShift implements DiveRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<void> setMediaTimeOffsetSeconds(String diveId, int seconds) async =>
      throw StateError('the shift could not be written');
}

/// A photo's editing sitting is saved in one transaction and one change log
/// operation, and writes only what the diver changed onto the photo as it is
/// stored at that moment (issue #4527).
void main() {
  late AppDatabase db;
  late PhotoRecordReader reader;
  late MediaPeopleRepository people;
  late MediaColorAdjustmentRepository colors;
  late MediaRepository media;
  late SpeciesRepository species;
  late BuddyRepository buddies;
  final changeLog = ChangeLogRepository();

  PhotoEditSaveService serviceWith({DiveRepository? dives}) =>
      PhotoEditSaveService(
        reader: reader,
        tagging: SpeciesTaggingService(
          tags: MediaSpeciesRepository(),
          media: media,
          species: species,
        ),
        people: people,
        media: media,
        colors: colors,
        attachments: SiteAttachmentRepository(),
        dives: dives ?? DiveRepository(),
        tags: TagLinkRepository(TagScope.media),
      );

  Future<List<Map<String, Object?>>> operations() async {
    await changeLog.settleAll();
    final rows = await db
        .customSelect(
          'SELECT id, source, label, root_table, root_id '
          'FROM change_log_operations',
        )
        .get();
    return [for (final row in rows) row.data];
  }

  Future<PhotoRecord> stored(String id) async =>
      (await reader.read(id, diverId: 'me'))!;

  Future<EditSession<PhotoRecord>> sitting(String id) async =>
      EditSession<PhotoRecord>(await stored(id));

  Future<({PhotoRecord before, PhotoRecord after})?> save(
    EditSession<PhotoRecord> session, {
    PhotoEditSaveService? service,
  }) => (service ?? serviceWith()).save(
    mediaId: session.stored.item.id,
    diverId: 'me',
    apply: session.applyTo,
    changedCardIds: session.changedCardIds,
    alsoWrite: session.hasHeldWrites ? session.runHeldWrites : null,
    alsoWriteIsAChange: session.hasHeldChanges,
  );

  const turtle = SpeciesTagChip(
    speciesId: 'sp_turtle',
    storedName: 'Turtle',
    category: SpeciesCategory.turtle,
    isBuiltIn: false,
  );

  MediaPersonChip personChip(String id, {String? buddyId, String? diverId}) =>
      MediaPersonChip(
        tag: MediaPersonTag(
          id: id,
          mediaId: 'p1',
          buddyId: buddyId,
          diverId: diverId,
          box: const FaceBox(x: 0.2, y: 0.2, width: 0.2, height: 0.2),
          createdAt: DateTime.utc(2026, 11, 1),
          updatedAt: DateTime.utc(2026, 11, 1),
        ),
      );

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    media = MediaRepository();
    species = SpeciesRepository();
    people = MediaPeopleRepository();
    colors = MediaColorAdjustmentRepository();
    buddies = BuddyRepository();
    reader = PhotoRecordReader(
      media: media,
      species: MediaSpeciesRepository(),
      people: people,
      tags: TagLinkRepository(TagScope.media),
    );
    await insertTestDiver('me');
    await insertTestSite('s1', 'Blue Hole');
    await insertTestDive(
      id: 'd1',
      at: DateTime(2024, 1, 10),
      siteId: 's1',
      diverId: 'me',
    );
    await insertTestSpecies(
      id: 'sp_turtle',
      name: 'Turtle',
      category: SpeciesCategory.turtle,
    );
    await insertTestSpecies(id: 'sp_ray', name: 'Ray');
    await insertTestBuddy(id: 'b1', name: 'Ann', diverId: 'me');
    await insertTestBuddy(id: 'b2', name: 'Bo', diverId: 'me');
    await insertTestMedia(id: 'p1', diveId: 'd1');
    await insertTestMedia(id: 'p2', diveId: 'd1');
    await insertTestMedia(id: 'site-photo', siteId: 's1');
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');
  });

  tearDown(tearDownTestDatabase);

  test(
    'a held video dismissal is saved with its moment (issue #5887)',
    () async {
      final session = await sitting('p1');
      session.set(
        photoDiverDismissalsField,
        session
            .valueOf(photoDiverDismissalsField)
            .add(
              const DiverDismissal(
                id: 'dd-1',
                mediaId: 'p1',
                box: IdentificationBox(x: 0.4, y: 0.2, width: 0.2, height: 0.5),
                videoPosition: Duration(milliseconds: 12250),
              ),
            ),
      );

      await save(session);

      final row = await db.select(db.mediaDiverDismissals).getSingle();
      expect(row.id, 'dd-1');
      expect(row.videoPositionMs, 12250);
    },
  );

  test('a sitting that tags a species, a person and a colour is one '
      'operation, labelled', () async {
    final session = await sitting('p1');
    session
      ..set(
        photoSpeciesField,
        SpeciesTagEdits.none.toggled(turtle, tagged: true, stored: const []),
      )
      ..set(
        photoPeopleField,
        PersonTagEdits.none.add(
          personChip('local1', buddyId: 'b1'),
          stored: const [],
          isVideo: false,
        ),
      )
      ..set(photoColorField, const ColorAdjustment(warmth: 0.4));

    final result = await save(session);

    expect(result, isNotNull);
    final ops = await operations();
    expect(ops, hasLength(1));
    expect(ops.single['label'], 'record_edit:media:color,people,species');
    expect(ops.single['source'], 'manual');
    // A dive photo's rows belong to its dive.
    expect(ops.single['root_table'], 'dives');
    expect(ops.single['root_id'], 'd1');
    final after = await stored('p1');
    expect(after.species.map((c) => c.speciesId), ['sp_turtle']);
    expect(after.people.single.tag.buddyId, 'b1');
    expect(after.item.colorAdjustment, const ColorAdjustment(warmth: 0.4));
    // The tag logged the species on the dive.
    final sightings = await species.getSightingsForDive('d1');
    expect(sightings.single.speciesId, 'sp_turtle');
  });

  test('a species changed in the sitting rewrites the same tag row, and its '
      'sighting follows (issue #5884)', () async {
    final tagging = SpeciesTaggingService(
      tags: MediaSpeciesRepository(),
      media: media,
      species: species,
    );
    final tag = await tagging.tagPhoto(mediaId: 'p1', speciesId: 'sp_turtle');
    final session = await sitting('p1');
    session.set(
      photoSpeciesField,
      SpeciesTagEdits.none.changing(
        session.stored.species.single,
        const SpeciesTagChip(
          speciesId: 'sp_ray',
          storedName: 'Ray',
          category: SpeciesCategory.fish,
          isBuiltIn: false,
        ),
      ),
    );

    await save(session);

    final after = await stored('p1');
    expect(after.species.map((c) => c.speciesId), ['sp_ray']);
    final row = (await MediaSpeciesRepository().findTag('p1', 'sp_ray'))!;
    expect(row.id, tag.id, reason: 'the row is rewritten, not re-created');
    final sightings = await species.getSightingsForDive('d1');
    expect(sightings.single.id, tag.sightingId);
    expect(sightings.single.speciesId, 'sp_ray');
  });

  test('a changed tag moves the animals accepted as its species to the new '
      'one, so the label names it after Save (issue #5884)', () async {
    final tagging = SpeciesTaggingService(
      tags: MediaSpeciesRepository(),
      media: media,
      species: species,
    );
    await tagging.tagPhoto(mediaId: 'p1', speciesId: 'sp_turtle');
    final identifications = MediaIdentificationRepository();
    await identifications.storeRun(
      run(mediaId: 'p1', count: 2),
      insert: [
        identification(
          'i1',
          mediaId: 'p1',
          decision: IdentificationDecision.accepted,
          decidedSpeciesId: 'sp_turtle',
        ),
        identification(
          'i2',
          mediaId: 'p1',
          decision: IdentificationDecision.accepted,
          decidedSpeciesId: 'sp_other',
        ),
      ],
      deleteIds: const [],
    );
    final session = await sitting('p1');
    session.set(
      photoSpeciesField,
      SpeciesTagEdits.none.changing(
        session.stored.species.single,
        const SpeciesTagChip(
          speciesId: 'sp_ray',
          storedName: 'Ray',
          category: SpeciesCategory.fish,
          isBuiltIn: false,
        ),
      ),
    );

    await save(session);

    final rows = {
      for (final i in await identifications.forMedia('p1')) i.id: i,
    };
    expect(rows['i1']!.decidedSpeciesId, 'sp_ray');
    expect(rows['i1']!.decision, IdentificationDecision.accepted);
    expect(rows['i2']!.decidedSpeciesId, 'sp_other');
  });

  group('several species changes in one sitting (issue #5884)', () {
    const ray = SpeciesTagChip(
      speciesId: 'sp_ray',
      storedName: 'Ray',
      category: SpeciesCategory.fish,
      isBuiltIn: false,
    );
    const eel = SpeciesTagChip(
      speciesId: 'sp_eel',
      storedName: 'Eel',
      category: SpeciesCategory.fish,
      isBuiltIn: false,
    );
    late SpeciesTaggingService tagging;

    setUp(() async {
      await insertTestSpecies(id: 'sp_eel', name: 'Eel');
      tagging = SpeciesTaggingService(
        tags: MediaSpeciesRepository(),
        media: media,
        species: species,
      );
    });

    test('a chain keeps both tags: B to C, then A to B', () async {
      final turtleTag = await tagging.tagPhoto(
        mediaId: 'p1',
        speciesId: 'sp_turtle',
      );
      final rayTag = await tagging.tagPhoto(mediaId: 'p1', speciesId: 'sp_ray');
      final session = await sitting('p1');
      session.set(
        photoSpeciesField,
        SpeciesTagEdits(
          changed: {
            'sp_ray': eel.copyWith(changedFrom: 'sp_ray'),
            'sp_turtle': ray.copyWith(changedFrom: 'sp_turtle'),
          },
        ),
      );

      await save(session);

      final repo = MediaSpeciesRepository();
      expect((await repo.findTag('p1', 'sp_ray'))!.id, turtleTag.id);
      expect((await repo.findTag('p1', 'sp_eel'))!.id, rayTag.id);
      expect(await repo.getTagsForMedia('p1'), hasLength(2));
    });

    test(
      'a chain renames each accepted animal once: B to C, then A to B',
      () async {
        await tagging.tagPhoto(mediaId: 'p1', speciesId: 'sp_turtle');
        await tagging.tagPhoto(mediaId: 'p1', speciesId: 'sp_ray');
        final identifications = MediaIdentificationRepository();
        await identifications.storeRun(
          run(mediaId: 'p1', count: 2),
          insert: [
            identification(
              'i_turtle',
              mediaId: 'p1',
              decision: IdentificationDecision.accepted,
              decidedSpeciesId: 'sp_turtle',
            ),
            identification(
              'i_ray',
              mediaId: 'p1',
              decision: IdentificationDecision.accepted,
              decidedSpeciesId: 'sp_ray',
            ),
          ],
          deleteIds: const [],
        );
        final session = await sitting('p1');
        session.set(
          photoSpeciesField,
          SpeciesTagEdits(
            changed: {
              'sp_ray': eel.copyWith(changedFrom: 'sp_ray'),
              'sp_turtle': ray.copyWith(changedFrom: 'sp_turtle'),
            },
          ),
        );

        await save(session);

        final rows = {
          for (final i in await identifications.forMedia('p1')) i.id: i,
        };
        expect(rows['i_turtle']!.decidedSpeciesId, 'sp_ray');
        expect(rows['i_ray']!.decidedSpeciesId, 'sp_eel');
      },
    );

    test('two tags changed to one species merge into one: notes joined, '
        'confirmed if either', () async {
      final turtleTag = await tagging.tagPhoto(
        mediaId: 'p1',
        speciesId: 'sp_turtle',
      );
      final rayTag = await tagging.tagPhoto(mediaId: 'p1', speciesId: 'sp_ray');
      await db.customStatement(
        "UPDATE media_species SET notes = 'turtle note', unconfirmed = 1 "
        'WHERE id = ?',
        [turtleTag.id],
      );
      await db.customStatement(
        "UPDATE media_species SET notes = 'ray note' WHERE id = ?",
        [rayTag.id],
      );
      final session = await sitting('p1');
      session.set(
        photoSpeciesField,
        SpeciesTagEdits.none
            .changing(turtle.copyWith(unconfirmed: true), eel)
            .changing(ray, eel),
      );

      await save(session);

      final tags = await MediaSpeciesRepository().getTagsForMedia('p1');
      expect(tags, hasLength(1));
      expect(tags.single.speciesId, 'sp_eel');
      expect(tags.single.notes?.split('\n').toSet(), {
        'turtle note',
        'ray note',
      });
      expect(tags.single.unconfirmed, isFalse);
      final gone = await db
          .customSelect(
            'SELECT record_id FROM deletion_log '
            "WHERE entity_type = 'mediaSpecies'",
          )
          .get();
      expect(gone, hasLength(1));
    });

    test('a swap ends with the two tags swapped, not merged', () async {
      final turtleTag = await tagging.tagPhoto(
        mediaId: 'p1',
        speciesId: 'sp_turtle',
      );
      final rayTag = await tagging.tagPhoto(mediaId: 'p1', speciesId: 'sp_ray');
      final session = await sitting('p1');
      session.set(
        photoSpeciesField,
        SpeciesTagEdits(
          changed: {
            'sp_turtle': ray.copyWith(changedFrom: 'sp_turtle'),
            'sp_ray': turtle.copyWith(changedFrom: 'sp_ray'),
          },
        ),
      );

      await save(session);

      final repo = MediaSpeciesRepository();
      expect((await repo.findTag('p1', 'sp_ray'))!.id, turtleTag.id);
      expect((await repo.findTag('p1', 'sp_turtle'))!.id, rayTag.id);
      expect(await repo.getTagsForMedia('p1'), hasLength(2));
    });

    test('a tag removed in the sitting does not survive a change to its '
        'species: the changed tag renames in place', () async {
      final turtleTag = await tagging.tagPhoto(
        mediaId: 'p1',
        speciesId: 'sp_turtle',
      );
      await tagging.tagPhoto(mediaId: 'p1', speciesId: 'sp_ray');
      final session = await sitting('p1');
      session.set(
        photoSpeciesField,
        SpeciesTagEdits(
          removed: const {'sp_ray'},
          changed: {'sp_turtle': ray.copyWith(changedFrom: 'sp_turtle')},
        ),
      );

      await save(session);

      final repo = MediaSpeciesRepository();
      final tags = await repo.getTagsForMedia('p1');
      expect(tags.single.id, turtleTag.id);
      expect(tags.single.speciesId, 'sp_ray');
      // The removed tag's own sighting went with it; the changed tag's
      // sighting follows to ray.
      final sightings = await species.getSightingsForDive('d1');
      expect(sightings.single.speciesId, 'sp_ray');
    });

    test('a tag added of a species whose stored tag changed away is written '
        'next to the changed tag', () async {
      final turtleTag = await tagging.tagPhoto(
        mediaId: 'p1',
        speciesId: 'sp_turtle',
      );
      final session = await sitting('p1');
      session.set(
        photoSpeciesField,
        SpeciesTagEdits(
          added: const {'sp_turtle': turtle},
          changed: {'sp_turtle': ray.copyWith(changedFrom: 'sp_turtle')},
        ),
      );

      await save(session);

      final repo = MediaSpeciesRepository();
      final tags = await repo.getTagsForMedia('p1');
      expect({for (final t in tags) t.speciesId}, {'sp_ray', 'sp_turtle'});
      expect((await repo.findTag('p1', 'sp_ray'))!.id, turtleTag.id);
      expect((await repo.findTag('p1', 'sp_turtle'))!.unconfirmed, isFalse);
    });
  });

  test('only what changed is written: a colour stored meanwhile survives a '
      'sitting that changed the pin', () async {
    final session = await sitting('p1');
    session.set(photoPinField, 120);
    await colors.setColorAdjustment('p1', const ColorAdjustment(tint: 0.2));

    await save(session);

    final after = await stored('p1');
    expect(after.item.manualElapsedSeconds, 120);
    expect(after.item.colorAdjustment, const ColorAdjustment(tint: 0.2));
  });

  test('a tag added on another device during the sitting survives a Save '
      'that removed another', () async {
    final first = await people.addTag(mediaId: 'p1', buddyId: 'b1');
    final session = await sitting('p1');
    session.set(
      photoPeopleField,
      PersonTagEdits.none.remove(first.id, stored: session.stored.people),
    );
    final synced = await people.addTag(mediaId: 'p1', diverId: 'me');

    await save(session);

    final after = await stored('p1');
    expect(after.people.map((c) => c.tag.id), [synced.id]);
  });

  test('a pin and a dive shift are written; the photo is not re-placed by '
      'the save', () async {
    final session = await sitting('p1');
    session
      ..set(photoDiveShiftField, 45)
      ..set(photoPinField, 300);

    await save(session);

    final after = await stored('p1');
    expect(after.diveShiftSeconds, 45);
    expect(after.item.manualElapsedSeconds, 300);
    // The enrichment pass runs after the save, not in it.
    expect(after.item.enrichment, isNull);
  });

  test('a save whose dive shift throws leaves no tag, sighting, colour or '
      'pin', () async {
    final session = await sitting('p1');
    session
      ..set(
        photoSpeciesField,
        SpeciesTagEdits.none.toggled(turtle, tagged: true, stored: const []),
      )
      ..set(
        photoPeopleField,
        PersonTagEdits.none.add(
          personChip('local1', buddyId: 'b1'),
          stored: const [],
          isVideo: false,
        ),
      )
      ..set(photoColorField, const ColorAdjustment(warmth: 0.4))
      ..set(photoPinField, 60)
      ..set(photoDiveShiftField, 30);

    await expectLater(
      save(session, service: serviceWith(dives: _NoShift())),
      throwsStateError,
    );

    final after = await stored('p1');
    expect(after.species, isEmpty);
    expect(after.people, isEmpty);
    expect(after.item.colorAdjustment, isNull);
    expect(after.item.manualElapsedSeconds, isNull);
    expect(after.diveShiftSeconds, 0);
    expect(await species.getSightingsForDive('d1'), isEmpty);
  });

  test('a photo with no dive: the species tag adds no sighting; the label '
      'names species', () async {
    final session = await sitting('site-photo');
    expect(session.stored.diveShiftSeconds, isNull);
    session.set(
      photoSpeciesField,
      SpeciesTagEdits.none.toggled(turtle, tagged: true, stored: const []),
    );

    await save(session);

    final ops = await operations();
    expect(ops.single['label'], 'record_edit:media:species');
    expect(ops.single['root_table'], 'media');
    expect((await stored('site-photo')).species, hasLength(1));
    expect(await species.getSightingsForDive('d1'), isEmpty);
  });

  test('Apply to this dive held: the other photos get the saved sliders at '
      'Save, in the same operation', () async {
    final session = await sitting('p1');
    session.set(photoColorField, const ColorAdjustment(warmth: 0.6));
    holdColorToDive(session, diveId: 'd1', repository: colors);

    await save(session);

    expect((await stored('p2')).item.colorAdjustment?.warmth, 0.6);
    expect((await stored('p1')).item.colorAdjustment?.warmth, 0.6);
    expect(await operations(), hasLength(1));
  });

  test('add buddy held: added at Save', () async {
    final session = await sitting('p1');
    holdAddBuddyToDive(
      session,
      diveId: 'd1',
      buddyId: 'b2',
      repository: buddies,
    );
    expect(session.isDirty, isTrue);

    await save(session);

    final onDive = await buddies.getBuddiesForDive('d1');
    expect(onDive.map((b) => b.buddy.id), ['b2']);
    expect(await operations(), hasLength(1));
  });

  test(
    'add buddy held, already on the dive by then: nothing written',
    () async {
      final session = await sitting('p1');
      holdAddBuddyToDive(
        session,
        diveId: 'd1',
        buddyId: 'b2',
        repository: buddies,
      );
      await buddies.addBuddyToDiveWithRoles('d1', 'b2', const []);

      await save(session);

      expect(await buddies.getBuddiesForDive('d1'), hasLength(1));
    },
  );

  test('a photo moved to another dive since the sitting started: refused, '
      'nothing written', () async {
    await insertTestDive(id: 'd2', at: DateTime(2024, 1, 11), diverId: 'me');
    final session = await sitting('p1');
    session
      ..set(photoPinField, 90)
      ..set(photoDiveShiftField, 30);
    holdAddBuddyToDive(
      session,
      diveId: 'd1',
      buddyId: 'b2',
      repository: buddies,
    );
    await MediaOwnerLinkRepository().replaceKind(
      'p1',
      MediaOwnerKind.dive,
      'd2',
    );

    await expectLater(
      serviceWith().save(
        mediaId: 'p1',
        diverId: 'me',
        apply: session.applyTo,
        changedCardIds: session.changedCardIds,
        alsoWrite: session.runHeldWrites,
        alsoWriteIsAChange: true,
        diveAtStart: (id: 'd1'),
      ),
      throwsA(isA<PhotoMovedError>()),
    );

    final after = await stored('p1');
    expect(after.item.manualElapsedSeconds, isNull);
    expect(after.diveShiftSeconds, 0);
    expect(await buddies.getBuddiesForDive('d1'), isEmpty);
  });

  // A site attachment's sitting (issue #4527, phase 2): one unlinked from
  // its site before Save, and kept for a dive, is no longer the site's, so
  // its held details are not written to it.
  test(
    'a site attachment unlinked before Save: gone, nothing written',
    () async {
      await insertTestMedia(id: 'a1', siteId: 's1', fileType: 'document');
      final session = await sitting('a1');
      session.set(photoSiteCategoryField, SiteAttachmentCategory.siteMap);
      await db.customStatement(
        "DELETE FROM media_owner_links WHERE media_id = 'a1' "
        'AND site_id IS NOT NULL',
      );

      await expectLater(
        serviceWith().save(
          mediaId: 'a1',
          diverId: 'me',
          apply: session.applyTo,
          changedCardIds: session.changedCardIds,
          siteAtStart: 's1',
        ),
        throwsA(isA<PhotoGoneError>()),
      );

      expect((await stored('a1')).item.siteCategory, isNull);
    },
  );

  // A gear photo's sitting in a viewer whose Unlink unlinks from its gear
  // item (issue #5126): one moved to another item before Save is no longer
  // that item's, so nothing is written to it.
  test('a gear photo moved to another item before Save: gone', () async {
    final repo = EquipmentRepository();
    final reg = await repo.createEquipment(
      const EquipmentItem(id: '', name: 'Reg', type: EquipmentType.regulator),
    );
    final bcd = await repo.createEquipment(
      const EquipmentItem(id: '', name: 'BCD', type: EquipmentType.bcd),
    );
    await insertTestMedia(id: 'g1');
    await db.customStatement('UPDATE media SET equipment_id = ? WHERE id = ?', [
      reg.id,
      'g1',
    ]);
    final session = await sitting('g1');
    session.set(photoColorField, const ColorAdjustment(warmth: 0.3));
    // Moved: off the regulator, onto the BCD (issue #5272).
    await MediaOwnerLinkRepository().replaceKind(
      'g1',
      MediaOwnerKind.equipment,
      bcd.id,
    );

    await expectLater(
      serviceWith().save(
        mediaId: 'g1',
        diverId: 'me',
        apply: session.applyTo,
        changedCardIds: session.changedCardIds,
        equipmentAtStart: reg.id,
      ),
      throwsA(isA<PhotoGoneError>()),
    );

    expect((await stored('g1')).item.colorAdjustment, isNull);
  });

  // A dive center photo's sitting in a viewer whose Unlink unlinks from its
  // center (issue #1744): one moved to another center before Save is no
  // longer that center's, so nothing is written to it.
  test('a center photo moved to another center before Save: gone', () async {
    for (final id in ['c1', 'c2']) {
      await db.customStatement(
        'INSERT INTO dive_centers (id, name, created_at, updated_at) '
        'VALUES (?, ?, 0, 0)',
        [id, id],
      );
    }
    await insertTestMedia(id: 'cp1');
    await db.customStatement(
      "UPDATE media SET dive_center_id = 'c1' WHERE id = 'cp1'",
    );
    final session = await sitting('cp1');
    session.set(photoColorField, const ColorAdjustment(warmth: 0.3));
    await db.customStatement(
      "UPDATE media_owner_links SET dive_center_id = 'c2', "
      "id = 'cp1:diveCenter:c2' WHERE media_id = 'cp1'",
    );

    await expectLater(
      serviceWith().save(
        mediaId: 'cp1',
        diverId: 'me',
        apply: session.applyTo,
        changedCardIds: session.changedCardIds,
        diveCenterAtStart: 'c1',
      ),
      throwsA(isA<PhotoGoneError>()),
    );

    expect((await stored('cp1')).item.colorAdjustment, isNull);
  });

  test('a site attachment still the site\'s saves its details', () async {
    await insertTestMedia(id: 'a1', siteId: 's1', fileType: 'document');
    final session = await sitting('a1');
    session.set(photoSiteCategoryField, SiteAttachmentCategory.siteMap);

    await serviceWith().save(
      mediaId: 'a1',
      diverId: 'me',
      apply: session.applyTo,
      changedCardIds: session.changedCardIds,
      siteAtStart: 's1',
    );

    expect(
      (await stored('a1')).item.siteCategory,
      SiteAttachmentCategory.siteMap,
    );
  });

  test('nothing changed: null, and no operation left behind', () async {
    final session = await sitting('p1');

    expect(await save(session), isNull);
    expect(await operations(), isEmpty);
  });

  test(
    'a media row deleted before Save: StateError, nothing written',
    () async {
      final session = await sitting('p1');
      session.set(photoPinField, 90);
      await media.deleteMedia('p1');

      await expectLater(save(session), throwsA(isA<PhotoGoneError>()));
      expect(await reader.read('p1', diverId: 'me'), isNull);
    },
  );

  test('photo tags held: written at Save; a tag added elsewhere meanwhile '
      'is kept; the label names tags', () async {
    final tags = TagRepository();
    final wreck = await tags.getOrCreateTag(
      'Wreck',
      diverId: 'me',
      scope: TagScope.media,
    );
    final macro = await tags.getOrCreateTag(
      'Macro',
      diverId: 'me',
      scope: TagScope.media,
    );
    final night = await tags.getOrCreateTag(
      'Night',
      diverId: 'me',
      scope: TagScope.media,
    );
    final links = TagLinkRepository(TagScope.media);
    await links.replaceTags('p1', [wreck.id]);
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');
    final session = await sitting('p1');
    session.set(
      photoTagsField,
      MediaTagEdits.between(session.stored.tags, [macro]),
    );
    await links.replaceTags('p1', [wreck.id, night.id]);

    await save(session);

    final after = await stored('p1');
    expect(after.tags.map((t) => t.id).toSet(), {night.id, macro.id});
    final labelled = [
      for (final op in await operations())
        if (op['label'] != null) op['label'],
    ];
    expect(labelled, ['record_edit:media:tags']);
  });
  test('gear links held: written at Save; a link made elsewhere meanwhile '
      'is kept; the label names gear (issue #5046)', () async {
    for (final id in ['e1', 'e2', 'e3']) {
      await db.customStatement(
        'INSERT INTO equipment (id, name, type, created_at, updated_at, '
        "diver_id) VALUES ('$id', '$id', 'other', 0, 0, 'me')",
      );
    }
    final gear = MediaGearRepository();
    await gear.replaceGear('p1', ['e1']);
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');
    final session = await sitting('p1');
    expect(session.stored.gearIds, ['e1']);
    session.set(
      photoGearField,
      MediaGearEdits.between(session.stored.gearIds, ['e2']),
    );
    await gear.addGear(['p1'], ['e3']);

    await save(session);

    expect((await gear.gearIdsFor('p1')).toSet(), {'e2', 'e3'});
    final labelled = [
      for (final op in await operations())
        if (op['label'] != null) op['label'],
    ];
    expect(labelled, ['record_edit:media:gear']);
  });

  // Issue #5272: the records a photo is attached to, held until Save.
  test('owner links held: written at Save; a link made elsewhere meanwhile '
      'is kept; the label names them', () async {
    await insertTestSite('s2', 'Steinwand');
    await insertTestSite('s3', 'Schwarzindien');
    final links = MediaOwnerLinkRepository();
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');
    final session = await sitting('p1');
    expect(session.stored.item.owners.idsOf(MediaOwnerKind.dive), ['d1']);
    session.set(
      photoOwnersField,
      MediaOwnerEdits.none.adding(
        const MediaOwnerRef(MediaOwnerKind.site, 's2'),
      ),
    );
    await links.link('p1', const MediaOwnerRef(MediaOwnerKind.site, 's3'));

    await save(session);

    final owners = await links.ownersOf('p1');
    expect(owners.idsOf(MediaOwnerKind.dive), ['d1']);
    expect(owners.idsOf(MediaOwnerKind.site).toSet(), {'s2', 's3'});
    final labelled = [
      for (final op in await operations())
        if (op['label'] != null) op['label'],
    ];
    expect(labelled, ['record_edit:media:owners']);
  });

  test('taking a photo off a dive is History of the dive it left', () async {
    await insertTestDive(id: 'd2', at: DateTime(2024, 1, 11), diverId: 'me');
    await MediaOwnerLinkRepository().link(
      'p1',
      const MediaOwnerRef(MediaOwnerKind.dive, 'd2'),
    );
    await changeLog.settleAll();
    await db.customStatement('DELETE FROM change_log_operations');
    final session = await sitting('p1');
    session.set(
      photoOwnersField,
      MediaOwnerEdits.none.removing(
        const MediaOwnerRef(MediaOwnerKind.dive, 'd1'),
      ),
    );

    await save(session);
    await changeLog.settleAll();

    final roots = await db
        .customSelect(
          'SELECT root_table, root_id FROM change_log_operations '
          'WHERE label IS NOT NULL',
        )
        .get();
    expect(roots.map((r) => (r.data['root_table'], r.data['root_id'])), [
      ('dives', 'd1'),
    ]);
  });

  test('an owner removed in the sitting is taken off at Save', () async {
    await insertTestSite('s2', 'Steinwand');
    final links = MediaOwnerLinkRepository();
    await links.link('p1', const MediaOwnerRef(MediaOwnerKind.site, 's2'));
    final session = await sitting('p1');
    session.set(
      photoOwnersField,
      MediaOwnerEdits.none.removing(
        const MediaOwnerRef(MediaOwnerKind.site, 's2'),
      ),
    );

    await save(session);

    expect((await links.ownersOf('p1')).idsOf(MediaOwnerKind.site), isEmpty);
    expect((await links.ownersOf('p1')).idsOf(MediaOwnerKind.dive), ['d1']);
  });

  test('saving a sitting with no gear edits writes no link', () async {
    final session = await sitting('p1');
    session.set(photoPinField, 60);

    await save(session);

    expect(await db.select(db.mediaEquipment).get(), isEmpty);
  });

  group('Locate held (Task 13)', () {
    late LocalCacheDatabase cacheDb;
    late MediaTransferQueueRepository queue;
    final relinkedPath = p.join(Directory.systemTemp.path, 'relinked.jpg');

    /// Reads every file as holding [hash], as the found file still does at
    /// Save unless a test says otherwise.
    Future<({String hash, int sizeBytes})> Function(File) hashAs(String hash) =>
        (_) async => (hash: hash, sizeBytes: 9);

    setUp(() {
      cacheDb = LocalCacheDatabase(
        NativeDatabase.memory(setup: registerAppSqlFunctions),
      );
      queue = MediaTransferQueueRepository(database: cacheDb);
    });
    tearDown(() => cacheDb.close());

    Future<List<String>> uploads() async => [
      for (final row
          in await cacheDb
              .customSelect(
                "SELECT media_id FROM media_transfer_queue "
                "WHERE direction = 'upload'",
              )
              .get())
        row.read<String>('media_id'),
    ];

    /// Different bytes from the row's (stamped OLD-HASH by [sittingWithHash]),
    /// so the relink re-uploads.
    RepairProposal locate(EditSession<PhotoRecord> session) => RepairProposal(
      item: session.stored.item,
      confidence: RepairConfidence.edited,
      candidate: RepairCandidate.file(
        path: relinkedPath,
        sizeBytes: 9,
        hash: 'NEW-HASH',
      ),
    );

    /// A sitting on p1, whose row has the content hash [hash].
    Future<EditSession<PhotoRecord>> sittingWithHash(String hash) async {
      await media.stampContentIdentity('p1', contentHash: hash, sizeBytes: 9);
      await changeLog.settleAll();
      await db.customStatement('DELETE FROM change_log_operations');
      return sitting('p1');
    }

    test('a relink held with a tag: one operation; the upload is queued '
        'after the commit', () async {
      final repair = MediaRepairService(
        repository: media,
        queue: queue,
        createBookmark: null,
        writeBookmark: null,
      );
      final session = await sittingWithHash('OLD-HASH');
      session.set(
        photoSpeciesField,
        SpeciesTagEdits.none.toggled(turtle, tagged: true, stored: const []),
      );
      holdRelink(
        session,
        locate(session),
        service: repair,
        hashFile: hashAs('NEW-HASH'),
      );
      expect(session.changedCardIds, {photoFileCardId, photoSpeciesCardId});

      await undoRelinkOnFailure(session, () => save(session));

      final after = await stored('p1');
      expect(after.item.localPath, relinkedPath);
      expect(after.species.map((c) => c.speciesId), ['sp_turtle']);
      final labelled = [
        for (final op in await operations())
          if (op['label'] != null) op['label'],
      ];
      expect(labelled, ['record_edit:media:file,species']);
      expect(await operations(), hasLength(1));
      // Queued only once the write has committed.
      expect(await uploads(), isEmpty);
      final steps = relinkAfterCommit(session);
      expect(steps, isNotEmpty);
      for (final step in steps) {
        await step();
      }
      expect(await uploads(), ['p1']);
    });

    test('a save that fails after the relink: the link is as it was, no '
        'upload is owed, and the new bookmark is taken away', () async {
      final written = <String>[];
      final deleted = <String>[];
      final repair = MediaRepairService(
        repository: media,
        queue: queue,
        createBookmark: (path) async => Uint8List(1),
        writeBookmark: (ref, blob) async => written.add(ref),
        deleteBookmark: (ref) async => deleted.add(ref),
      );
      final session = await sitting('p1');
      holdRelink(
        session,
        locate(session),
        service: repair,
        hashFile: hashAs('NEW-HASH'),
      );
      // A held write after the relink fails (the buddy could not be added).
      session.holdChange(
        'photo:addBuddyToDive:b1',
        cardId: photoPeopleCardId,
        write: () async => throw StateError('the buddy could not be added'),
      );

      await expectLater(
        undoRelinkOnFailure(session, () => save(session)),
        throwsStateError,
      );

      expect((await stored('p1')).item.localPath, isNull);
      expect(written, hasLength(1));
      expect(deleted, written);
      expect(relinkAfterCommit(session), isEmpty);
      expect(await uploads(), isEmpty);
    });

    test('a relink the repair cannot make fails the save: nothing is '
        'written, and the photo stays as it was', () async {
      final repair = MediaRepairService(
        repository: media,
        queue: queue,
        createBookmark: null,
        writeBookmark: null,
      );
      final session = await sittingWithHash('ROW-HASH');
      session.set(
        photoSpeciesField,
        SpeciesTagEdits.none.toggled(turtle, tagged: true, stored: const []),
      );
      // Found as the same bytes, but they are not: the repair skips it.
      holdRelink(
        session,
        RepairProposal(
          item: session.stored.item,
          confidence: RepairConfidence.exact,
          candidate: RepairCandidate.file(
            path: relinkedPath,
            sizeBytes: 9,
            hash: 'OTHER-HASH',
          ),
        ),
        service: repair,
        hashFile: hashAs('OTHER-HASH'),
      );

      await expectLater(
        undoRelinkOnFailure(session, () => save(session)),
        throwsStateError,
      );

      final after = await stored('p1');
      expect(after.item.localPath, isNull);
      expect(after.species, isEmpty);
      expect(relinkAfterCommit(session), isEmpty);
    });

    test('the relink is checked against the photo as stored at Save, not '
        'as it was when the file was found', () async {
      final repair = MediaRepairService(
        repository: media,
        queue: queue,
        createBookmark: null,
        writeBookmark: null,
      );
      await media.stampContentIdentity(
        'p1',
        contentHash: 'FOUND-HASH',
        sizeBytes: 9,
      );
      final session = await sitting('p1');
      // Found with the row's own bytes.
      holdRelink(
        session,
        RepairProposal(
          item: session.stored.item,
          confidence: RepairConfidence.exact,
          candidate: RepairCandidate.file(
            path: relinkedPath,
            sizeBytes: 9,
            hash: 'FOUND-HASH',
          ),
        ),
        service: repair,
        hashFile: hashAs('FOUND-HASH'),
      );
      // Another device stamps other bytes on the row meanwhile.
      await media.stampContentIdentity(
        'p1',
        contentHash: 'RESTAMPED',
        sizeBytes: 12,
      );
      session.rebase(await stored('p1'));

      await expectLater(
        undoRelinkOnFailure(session, () => save(session)),
        throwsStateError,
      );
      expect((await stored('p1')).item.localPath, isNull);
    });

    test('the relink is checked against the row read inside the save, even '
        'when the sitting has not caught up with it', () async {
      final repair = MediaRepairService(
        repository: media,
        queue: queue,
        createBookmark: null,
        writeBookmark: null,
      );
      final session = await sittingWithHash('FOUND-HASH');
      holdRelink(
        session,
        RepairProposal(
          item: session.stored.item,
          confidence: RepairConfidence.exact,
          candidate: RepairCandidate.file(
            path: relinkedPath,
            sizeBytes: 9,
            hash: 'FOUND-HASH',
          ),
        ),
        service: repair,
        hashFile: hashAs('FOUND-HASH'),
      );
      // Another device stamps other bytes on the row, and the sitting has not
      // followed it yet (no rebase).
      await media.stampContentIdentity(
        'p1',
        contentHash: 'RESTAMPED',
        sizeBytes: 12,
      );

      await expectLater(
        undoRelinkOnFailure(session, () => save(session)),
        throwsStateError,
      );
      expect((await stored('p1')).item.localPath, isNull);
    });

    test('Cancel after Locate: nothing is written', () async {
      final repair = MediaRepairService(
        repository: media,
        queue: queue,
        createBookmark: null,
        writeBookmark: null,
      );
      final session = await sitting('p1');
      holdRelink(
        session,
        locate(session),
        service: repair,
        hashFile: hashAs('NEW-HASH'),
      );
      session.dispose();

      expect((await stored('p1')).item.localPath, isNull);
      expect(await operations(), isEmpty);
    });

    // Copilot's review of PR #4658: the file Locate found can change or
    // go between Locate and Save. The diver saw that file, so Save relinks
    // only to the bytes found, and otherwise fails with nothing written.
    test('a file gone between Locate and Save fails the save: nothing is '
        'written', () async {
      final repair = MediaRepairService(
        repository: media,
        queue: queue,
        createBookmark: null,
        writeBookmark: null,
      );
      final session = await sittingWithHash('OLD-HASH');
      session.set(
        photoSpeciesField,
        SpeciesTagEdits.none.toggled(turtle, tagged: true, stored: const []),
      );
      holdRelink(
        session,
        locate(session),
        service: repair,
        hashFile: (file) async =>
            throw FileSystemException('No such file', file.path),
      );

      await expectLater(
        undoRelinkOnFailure(session, () => save(session)),
        throwsA(isA<LocatedFileChangedError>()),
      );

      final after = await stored('p1');
      expect(after.item.localPath, isNull);
      expect(after.species, isEmpty);
      expect(relinkAfterCommit(session), isEmpty);
      expect(await uploads(), isEmpty);
    });

    test('a file changed between Locate and Save fails the save: nothing is '
        'written', () async {
      final repair = MediaRepairService(
        repository: media,
        queue: queue,
        createBookmark: null,
        writeBookmark: null,
      );
      final session = await sittingWithHash('OLD-HASH');
      session.set(
        photoSpeciesField,
        SpeciesTagEdits.none.toggled(turtle, tagged: true, stored: const []),
      );
      // Found as NEW-HASH, edited on disk since.
      holdRelink(
        session,
        locate(session),
        service: repair,
        hashFile: hashAs('EDITED-SINCE'),
      );

      await expectLater(
        undoRelinkOnFailure(session, () => save(session)),
        throwsA(isA<LocatedFileChangedError>()),
      );

      final after = await stored('p1');
      expect(after.item.localPath, isNull);
      expect(after.item.contentHash, 'OLD-HASH');
      expect(after.species, isEmpty);
      expect(await uploads(), isEmpty);
    });
  });

  group('tags the app applied (issue #4727)', () {
    Future<void> appTag(String mediaId, String speciesId) =>
        SpeciesTaggingService(
          tags: MediaSpeciesRepository(),
          media: media,
          species: species,
        ).applyAppTag(
          mediaId: mediaId,
          speciesId: speciesId,
          timing: SightingTiming.straightAway,
          createdSpecies: false,
        );

    test('confirming in a sitting confirms on save', () async {
      await appTag('p1', 'sp_turtle');
      final session = await sitting('p1');
      session.set(
        photoSpeciesField,
        SpeciesTagEdits.none.confirming('sp_turtle'),
      );

      await save(session);

      final tag = await MediaSpeciesRepository().findTag('p1', 'sp_turtle');
      expect(tag!.unconfirmed, isFalse);
    });

    test('changed onto a species tagged by hand in the sitting, the tag is '
        'saved confirmed', () async {
      await appTag('p1', 'sp_turtle');
      final session = await sitting('p1');
      final app = (await stored('p1')).species.single;
      const ray = SpeciesTagChip(
        speciesId: 'sp_ray',
        storedName: 'Ray',
        category: SpeciesCategory.fish,
        isBuiltIn: false,
      );
      session.set(
        photoSpeciesField,
        SpeciesTagEdits.none
            .toggled(ray, tagged: true, stored: [app])
            .changing(app, ray, stored: [app]),
      );

      await save(session);

      final tags = await MediaSpeciesRepository().getTagsForMedia('p1');
      expect(tags.single.speciesId, 'sp_ray');
      expect(tags.single.unconfirmed, isFalse);
    });

    test('untagging an unconfirmed tag in a sitting rejects it, '
        'taking the sighting it created', () async {
      await appTag('p1', 'sp_turtle');
      final session = await sitting('p1');
      final chip = (await stored('p1')).species.single;
      session.set(
        photoSpeciesField,
        SpeciesTagEdits.none.toggled(chip, tagged: false, stored: [chip]),
      );

      await save(session);

      expect(await MediaSpeciesRepository().findTag('p1', 'sp_turtle'), isNull);
      expect(await species.getSightingsForDive('d1'), isEmpty);
    });

    test(
      'a tag the app writes under an open sitting survives its save',
      () async {
        final session = await sitting('p1');
        session.set(
          photoSpeciesField,
          SpeciesTagEdits.none.toggled(
            const SpeciesTagChip(
              speciesId: 'sp_ray',
              storedName: 'Ray',
              category: SpeciesCategory.fish,
              isBuiltIn: false,
            ),
            tagged: true,
            stored: const [],
          ),
        );
        await appTag('p1', 'sp_turtle');

        await save(session);

        final tags = MediaSpeciesRepository();
        expect((await tags.findTag('p1', 'sp_turtle'))!.unconfirmed, isTrue);
        expect((await tags.findTag('p1', 'sp_ray'))!.unconfirmed, isFalse);
      },
    );
  });
}
