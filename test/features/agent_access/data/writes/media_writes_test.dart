import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/families/media_writes.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/data/writes/write_catalog.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';
import '../../../../helpers/media_owner_test_helpers.dart';

/// A photo's edits, as the media viewer makes them: its moment on the dive,
/// the dive it is on, who and what is in it, its colour, and its delete.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;

  Future<void> photo(String id, {String? dive = 'd1'}) => db
      .into(db.media)
      .insert(
        MediaCompanion.insert(
          id: id,
          filePath: '$id.jpg',
          takenAt: const Value(kSeedTime),
          createdAt: kSeedTime,
          updatedAt: kSeedTime,
          legacyDiveId: Value(dive),
        ),
      );

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(
      db,
      catalog: (repos) => WriteCatalog.of([
        MediaWrites(repos, profileLength: (_) async => 3000),
      ]),
    );
    await h.seed();
    await photo('m1');
  });
  tearDown(() => tearDownTestDatabase());

  test(
    'a photo is pinned to a moment, moved to another dive and deleted',
    () async {
      await h.run([
        updateOp('media', 'm1', {'manual_elapsed_s': 600}),
      ]);
      expect((await h.one('media', 'm1'))!['manual_elapsed_s'], 600);

      await h.dive('d3');
      await h.run([
        updateOp('media', 'm1', {'dive_id': 'd3'}),
      ]);
      expect((await h.one('media', 'm1'))!['dive_id'], 'd3');

      await h.run([deleteOp('media', 'm1')]);
      expect(await h.one('media', 'm1'), isNull);
    },
  );

  test('a pin past the dive\'s end is refused', () async {
    await photo('loose', dive: null);

    final plan = await h.preview([
      updateOp('media', 'm1', {'manual_elapsed_s': 3001}),
    ]);
    expect(plan.items.single.block!.reason, BlockReason.invalidValue);
    final loose = await h.preview([
      updateOp('media', 'loose', {'manual_elapsed_s': 10}),
    ]);
    expect(loose.items.single.block!.reason, BlockReason.invalidValue);
  });

  test('a person is tagged once per photo', () async {
    final rui = await ChildWriteHarness(db)
        .run([
          createOp('buddies', {'name': 'Rui'}),
        ])
        .then((r) => r.created.single.id);

    await h.run([
      updateOp('media', 'm1', {
        'people': [
          {
            'buddy_id': rui,
            'box': {'x': 0.1, 'y': 0.2, 'width': 0.3, 'height': 0.3},
          },
          {'diver_id': kDiverA},
        ],
      }),
    ]);
    final tags = await db.select(db.mediaPeople).get();
    expect({for (final t in tags) t.buddyId ?? t.diverId}, {rui, kDiverA});

    final twice = await h.preview([
      updateOp('media', 'm1', {
        'people': [
          {'buddy_id': rui},
          {'buddy_id': rui},
        ],
      }),
    ]);
    expect(twice.items.single.block!.reason, BlockReason.invalidValue);

    await h.run([
      updateOp('media', 'm1', {
        'people': [
          {'diver_id': kDiverA},
        ],
      }),
    ]);
    expect(await db.select(db.mediaPeople).get(), hasLength(1));
  });

  // The people picker lists the photo's own profile's buddies.
  test('a photo cannot tag another profile\'s buddy', () async {
    final theirs = await ChildWriteHarness(db)
        .run([
          createOp('buddies', {'name': 'Ana'}, diver: kDiverB),
        ])
        .then((r) => r.created.single.id);

    final plan = await h.preview([
      updateOp('media', 'm1', {
        'people': [
          {'buddy_id': theirs},
        ],
      }),
    ]);

    expect(plan.items.single.block!.reason, BlockReason.otherProfileReference);
  });

  // A photo on no dive belongs to the profile in use, whose buddies the
  // people picker lists.
  test('a photo on no dive tags the profile\'s own buddy', () async {
    await photo('loose', dive: null);
    final rui = await ChildWriteHarness(db)
        .run([
          createOp('buddies', {'name': 'Rui'}),
        ])
        .then((r) => r.created.single.id);

    final plan = await h.preview([
      updateOp('media', 'loose', {
        'people': [
          {'buddy_id': rui},
        ],
      }),
    ]);

    expect(plan.items.single.block, isNull);
  });

  test('a species tag on a dive photo lists the sighting it adds', () async {
    final fish = await ChildWriteHarness(db)
        .run([
          createOp('species', {'common_name': 'Clownfish', 'category': 'fish'}),
        ])
        .then((r) => r.created.single.id);

    final plan = await h.preview([
      {
        ...updateOp('media', 'm1', {}),
        'relations': {
          'species_ids': {
            'add': [fish],
          },
        },
      },
    ]);
    expect(plan.items.single.alsoCreates, {'sightings': 1});
    await h.apply(plan);

    expect(await db.select(db.mediaSpecies).get(), hasLength(1));
    expect(await db.select(db.sightings).get(), hasLength(1));
  });

  // Issue #5845: removing a tag, or the photo, takes the sighting the tag
  // logged, so the preview lists it.
  group('the sighting a species tag logged', () {
    late String fish;

    setUp(() async {
      fish = await ChildWriteHarness(db)
          .run([
            createOp('species', {
              'common_name': 'Clownfish',
              'category': 'fish',
            }),
          ])
          .then((r) => r.created.single.id);
      await h.run([
        {
          ...updateOp('media', 'm1', {}),
          'relations': {
            'species_ids': {
              'add': [fish],
            },
          },
        },
      ]);
    });

    test('is listed and deleted when the tag is removed', () async {
      final plan = await h.preview([
        {
          ...updateOp('media', 'm1', {}),
          'relations': {
            'species_ids': {
              'remove': [fish],
            },
          },
        },
      ]);
      expect(plan.items.single.reach.records, {'sightings': 1});
      await h.apply(plan);

      expect(await db.select(db.sightings).get(), isEmpty);
    });

    test('is listed and deleted with the photo', () async {
      final plan = await h.preview([deleteOp('media', 'm1')]);
      expect(plan.items.single.reach.records, {'sightings': 1});
      await h.apply(plan);

      expect(await db.select(db.sightings).get(), isEmpty);
    });

    group('with a second photo of the same sighting', () {
      setUp(() async {
        await photo('m2');
        await h.run([
          {
            ...updateOp('media', 'm2', {}),
            'relations': {
              'species_ids': {
                'add': [fish],
              },
            },
          },
        ]);
      });

      test('deleting both lists it once, on the last by id', () async {
        final plan = await h.preview([
          deleteOp('media', 'm2'),
          deleteOp('media', 'm1'),
        ]);
        final byId = {
          for (final item in plan.items) item.id: item.reach.records,
        };
        expect(byId, {
          'm1': isEmpty,
          'm2': {'sightings': 1},
        });
        await h.apply(plan);

        expect(await db.select(db.sightings).get(), isEmpty);
      });

      test('untagging both lists it once, on the last of them', () async {
        Map<String, Object?> untag(String id) => {
          ...updateOp('media', id, {}),
          'relations': {
            'species_ids': {
              'remove': [fish],
            },
          },
        };
        final plan = await h.preview([untag('m1'), untag('m2')]);
        expect(plan.items.first.reach.records, isEmpty);
        expect(plan.items.last.reach.records, {'sightings': 1});
        await h.apply(plan);

        expect(await db.select(db.sightings).get(), isEmpty);
      });

      test(
        'untagging one and deleting the other lists it on the untag',
        () async {
          final plan = await h.preview([
            {
              ...updateOp('media', 'm1', {}),
              'relations': {
                'species_ids': {
                  'remove': [fish],
                },
              },
            },
            deleteOp('media', 'm2'),
          ]);
          expect(plan.items.first.reach.records, {'sightings': 1});
          expect(plan.items.last.reach.records, isEmpty);
          await h.apply(plan);

          expect(await db.select(db.sightings).get(), isEmpty);
        },
      );

      test('deleting one lists nothing and keeps it', () async {
        final plan = await h.preview([deleteOp('media', 'm1')]);
        expect(plan.items.single.reach.records, isEmpty);
        await h.apply(plan);

        expect(await db.select(db.sightings).get(), hasLength(1));
      });
    });

    test(
      'a sighting the diver changed is neither listed nor deleted',
      () async {
        await db.customStatement("UPDATE sightings SET notes = 'Anemone'");

        final plan = await h.preview([deleteOp('media', 'm1')]);
        expect(plan.items.single.reach.records, isEmpty);
        await h.apply(plan);

        expect(await db.select(db.sightings).get(), hasLength(1));
      },
    );
  });

  test('gear is linked to a photo and unlinked (issue #5046)', () async {
    await db.customStatement(
      'INSERT INTO equipment (id, name, type, created_at, updated_at, '
      "diver_id) VALUES ('e1', 'Drysuit', 'drysuit', 0, 0, '$kDiverA')",
    );
    final plan = await h.preview([
      {
        ...updateOp('media', 'm1', {}),
        'relations': {
          'equipment_ids': {
            'add': ['e1'],
          },
        },
      },
    ]);
    expect(plan.items.single.block, isNull);
    await h.apply(plan);
    final linked = await db.select(db.mediaEquipment).get();
    expect(
      [for (final l in linked) (l.mediaId, l.equipmentId)],
      [('m1', 'e1')],
    );
    expect(
      await mediaOwner(db, 'm1', 'equipment_id'),
      isNull,
      reason: 'not a gear photo',
    );

    await h.run([
      {
        ...updateOp('media', 'm1', {}),
        'relations': {
          'equipment_ids': {
            'remove': ['e1'],
          },
        },
      },
    ]);
    expect(await db.select(db.mediaEquipment).get(), isEmpty);
  });

  test('gear is not linked to a document (issue #5046)', () async {
    await db.customStatement(
      'INSERT INTO equipment (id, name, type, created_at, updated_at, '
      "diver_id) VALUES ('e1', 'Drysuit', 'drysuit', 0, 0, '$kDiverA')",
    );
    await db.customStatement(
      "UPDATE media SET file_type = 'document' WHERE id = 'm1'",
    );
    final plan = await h.preview([
      {
        ...updateOp('media', 'm1', {}),
        'relations': {
          'equipment_ids': {
            'add': ['e1'],
          },
        },
      },
    ]);
    expect(plan.items.single.block!.reason, BlockReason.invalidValue);
  });

  test('a colour slider of 2 is refused', () async {
    final plan = await h.preview([
      updateOp('media', 'm1', {
        'color_adjustment': {'warmth': 2},
      }),
    ]);
    expect(plan.items.single.block!.reason, BlockReason.invalidValue);

    await h.run([
      updateOp('media', 'm1', {
        'color_adjustment': {'warmth': 0.4, 'strength': 0.8},
      }),
    ]);
    final adjusted = (await h.one('media', 'm1'))!['color_adjustment']! as Map;
    expect([adjusted['warmth'], adjusted['strength']], [0.4, 0.8]);
  });

  test(
    'a delete holds the cloud delete and lists the links it drops',
    () async {
      await db
          .into(db.mediaPeople)
          .insert(
            MediaPeopleCompanion.insert(
              id: 'p1',
              mediaId: 'm1',
              diverId: const Value(kDiverA),
              createdAt: kSeedTime,
              updatedAt: kSeedTime,
            ),
          );

      final plan = await h.preview([deleteOp('media', 'm1')]);
      expect(plan.items.single.reach.parts, {'media_people': 1});
      await h.apply(plan);

      expect(await db.select(db.mediaPeople).get(), isEmpty);
    },
  );

  // The delete waits with the cloud copy's delete, as the viewer's does, so
  // a revert can still find the copy.
  test('a delete lists the cloud copy and never starts the worker', () async {
    var kicks = 0;
    final cache = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(cache.close);
    final queue = MediaTransferQueueRepository(database: cache);
    h = ChildWriteHarness(
      db,
      catalog: (repos) => WriteCatalog.of([
        MediaWrites(
          repos,
          profileLength: (_) async => 3000,
          kickWorker: () async => kicks++,
          transferQueue: () => queue,
        ),
      ]),
    );
    await (db.update(db.media)..where((m) => m.id.equals('m1'))).write(
      const MediaCompanion(
        contentHash: Value('hash-1'),
        remoteUploadedAt: Value(kSeedTime),
      ),
    );

    final plan = await h.preview([deleteOp('media', 'm1')]);
    expect(plan.items.single.reach.records, {'cloud_copies': 1});
    await h.apply(plan);

    expect(await h.one('media', 'm1'), isNull);
    expect(await queue.hasHeldDelete('hash-1'), isTrue);
    expect(kicks, 0);
  });

  // FaceBox takes all four, so a partial box is the op's refusal, not a
  // failed apply.
  test('a person box names all four of its sides', () async {
    final plan = await h.preview([
      updateOp('media', 'm1', {
        'people': [
          {
            'diver_id': kDiverA,
            'box': {'x': 0.1},
          },
        ],
      }),
    ]);

    expect(plan.items.single.block!.reason, BlockReason.invalidValue);
  });

  // The picker offers the photo's own profile as Me.
  test('a photo cannot tag another profile as Me', () async {
    final plan = await h.preview([
      updateOp('media', 'm1', {
        'people': [
          {'diver_id': kDiverB},
        ],
      }),
    ]);

    expect(plan.items.single.block!.reason, BlockReason.otherProfileReference);
  });

  // A video tags one person at each moment they appear.
  test('a video keeps every moment a person is tagged at', () async {
    await db
        .into(db.media)
        .insert(
          MediaCompanion.insert(
            id: 'v1',
            filePath: 'v1.mp4',
            fileType: const Value('video'),
            takenAt: const Value(kSeedTime),
            createdAt: kSeedTime,
            updatedAt: kSeedTime,
            legacyDiveId: const Value('d1'),
          ),
        );

    await h.run([
      updateOp('media', 'v1', {
        'people': [
          {'diver_id': kDiverA, 'video_position_ms': 1000},
          {'diver_id': kDiverA, 'video_position_ms': 5000},
        ],
      }),
    ]);

    final tags = await db.select(db.mediaPeople).get();
    expect({for (final t in tags) t.videoPositionMs}, {1000, 5000});
  });
}
