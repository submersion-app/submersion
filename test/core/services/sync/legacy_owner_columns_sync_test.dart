import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/owner_link_identity.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';

import '../../../helpers/test_database.dart';

/// Issue #5272. From v433 a photo's or document's owners are link rows, but
/// a peer below v433 still names the one owner in the old columns, under
/// the same JSON keys. Applying what it sends folds them into links, and
/// never one a tombstone says this device removed.
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;

  setUp(() async {
    SyncClock.instance.reset();
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    await db.customStatement(
      'INSERT INTO divers (id, name, is_default, created_at, updated_at) '
      "VALUES ('diver', 'Ana', 1, 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO dives (id, dive_date_time, created_at, updated_at) VALUES ('d1', 0, 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO dive_sites (id, name, created_at, updated_at) VALUES ('s1', 's1', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO media (id, file_path, created_at, updated_at) '
      "VALUES ('m1', '/p/m1.jpg', 1, 1)",
    );
    await db.customStatement(
      'INSERT INTO documents (id, diver_id, type, created_at, updated_at) '
      "VALUES ('x1', 'diver', 'permit', 1, 1)",
    );
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  SyncService buildService() =>
      SyncService(syncRepository: SyncRepository(), serializer: serializer);

  SyncPayload payloadOf(SyncData data) => SyncPayload(
    version: syncFormatVersion,
    exportedAt: 9000,
    deviceId: 'peer-dev',
    checksum: sha256.convert(utf8.encode(jsonEncode(data.toJson()))).toString(),
    data: data,
    deletions: const {},
  );

  /// [table]'s row [id] as a peer below v433 publishes it, naming its one
  /// owner in [owner].
  Future<Map<String, dynamic>> legacyRow(
    String table,
    String id,
    Map<String, dynamic> owner,
  ) async {
    final local = (await serializer.fetchRecord(table, id))!;
    final updatedAt = DateTime.now().millisecondsSinceEpoch + 60000;
    return {
      ...local,
      ...owner,
      'updatedAt': updatedAt,
      'hlc': Hlc(updatedAt, 0, 'peer-dev').toString(),
    };
  }

  Future<List<Map<String, Object?>>> rows(String sql) async => [
    for (final r in await db.customSelect(sql).get()) r.data,
  ];

  test("a v429 peer's media row with diveId becomes a dive link", () async {
    final payload = payloadOf(
      SyncData(
        media: [
          await legacyRow('media', 'm1', {'diveId': 'd1'}),
        ],
      ),
    );

    await buildService().debugApplyPayload(payload);

    expect(await rows('SELECT id, dive_id FROM media_owner_links'), [
      {'id': mediaOwnerLinkId('m1', 'dive', 'd1'), 'dive_id': 'd1'},
    ]);
    expect(await rows("SELECT dive_id FROM media WHERE id = 'm1'"), [
      {'dive_id': null},
    ]);
  });

  test('a base file from an older peer is folded too', () async {
    final payload = payloadOf(
      SyncData(
        media: [
          await legacyRow('media', 'm1', {'siteId': 's1'}),
        ],
      ),
    );
    final dir = await Directory.systemTemp.createTemp('legacy_owner_columns');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'base.json'));
    await file.writeAsBytes(utf8.encode(jsonEncode(payload.toJson())));

    await buildService().debugApplyBaseFile(file.path);

    expect(await rows('SELECT id FROM media_owner_links'), [
      {'id': mediaOwnerLinkId('m1', 'site', 's1')},
    ]);
  });

  test(
    'a link removed here stays removed when an older peer re-sends the column',
    () async {
      await SyncRepository().logDeletion(
        entityType: 'mediaOwnerLinks',
        recordId: mediaOwnerLinkId('m1', 'dive', 'd1'),
      );
      final payload = payloadOf(
        SyncData(
          media: [
            await legacyRow('media', 'm1', {'diveId': 'd1'}),
          ],
        ),
      );

      await buildService().debugApplyPayload(payload);

      expect(await rows('SELECT id FROM media_owner_links'), isEmpty);
    },
  );

  // Issue #5727. An adopted library is authoritative, so a filing this
  // device removed before the adopt does not keep the library's older peer
  // from filing the item there.
  test(
    'adopting a library folds a column whose link was removed here',
    () async {
      await SyncRepository().logDeletion(
        entityType: 'documentOwnerLinks',
        recordId: documentOwnerLinkId('x1', 'site', 's1'),
      );
      final library = {
        ...(await serializer.exportData(
          deviceId: 'peer-dev',
          deletions: const [],
        )).data.toJson(),
        'documents': [
          await legacyRow('documents', 'x1', {'siteId': 's1'}),
        ],
      };

      await buildService().debugAdoptStreaming(const [], const [], [
        payloadOf(SyncData.fromJson(library)),
      ]);

      expect(await rows('SELECT id, site_id FROM document_owner_links'), [
        {'id': documentOwnerLinkId('x1', 'site', 's1'), 'site_id': 's1'},
      ]);
    },
  );

  test(
    'the in-memory adopt folds a column whose link was removed here',
    () async {
      await SyncRepository().logDeletion(
        entityType: 'mediaOwnerLinks',
        recordId: mediaOwnerLinkId('m1', 'dive', 'd1'),
      );
      final library = {
        ...(await serializer.exportData(
          deviceId: 'peer-dev',
          deletions: const [],
        )).data.toJson(),
        'media': [
          await legacyRow('media', 'm1', {'diveId': 'd1'}),
        ],
      };

      await buildService().debugAdoptInMemory([
        payloadOf(SyncData.fromJson(library)),
      ]);

      expect(await rows('SELECT id, dive_id FROM media_owner_links'), [
        {'id': mediaOwnerLinkId('m1', 'dive', 'd1'), 'dive_id': 'd1'},
      ]);
    },
  );

  test('an adopt that fails keeps the tombstones it would replace', () async {
    final tombstone = documentOwnerLinkId('x1', 'site', 's1');
    await SyncRepository().logDeletion(
      entityType: 'documentOwnerLinks',
      recordId: tombstone,
    );
    final dir = await Directory.systemTemp.createTemp('legacy_owner_columns');
    addTearDown(() => dir.delete(recursive: true));

    await expectLater(
      buildService().debugAdoptStreaming(
        [p.join(dir.path, 'missing.json')],
        const [9000],
        const [],
      ),
      // Raised reading the base, after the clear: the rollback restores it.
      throwsA(isA<FileSystemException>()),
    );

    expect(await rows('SELECT record_id FROM deletion_log'), [
      {'record_id': tombstone},
    ]);
  });

  test("a v429 peer's document row with siteId becomes a site link", () async {
    final payload = payloadOf(
      SyncData(
        documents: [
          await legacyRow('documents', 'x1', {'siteId': 's1'}),
        ],
      ),
    );

    await buildService().debugApplyPayload(payload);

    expect(await rows('SELECT id, site_id FROM document_owner_links'), [
      {'id': documentOwnerLinkId('x1', 'site', 's1'), 'site_id': 's1'},
    ]);
  });

  // Issue #5719. The fold triggers' INSERT OR IGNORE gives way to the
  // conflict policy of the statement that fires them, and the upsert's
  // update branch aborts, so a row already folded once failed the next
  // time an older peer sent it.
  group('an older peer re-sending a row already folded', () {
    setUp(() async {
      await db.customStatement(
        'INSERT INTO trips (id, name, created_at, updated_at) '
        "VALUES ('t1', 'Bonaire', 0, 0)",
      );
    });

    test('applies a document filed under a trip again', () async {
      final service = buildService();
      Future<SyncPayload> resend() async => payloadOf(
        SyncData(
          documents: [
            await legacyRow('documents', 'x1', {'tripId': 't1'}),
          ],
        ),
      );

      await service.debugApplyPayload(await resend());
      final again = await service.debugApplyPayload(await resend());

      expect(again.recordsFailed, 0);
      expect(await rows('SELECT id FROM document_owner_links'), [
        {'id': documentOwnerLinkId('x1', 'trip', 't1')},
      ]);
      expect(await rows("SELECT trip_id FROM documents WHERE id = 'x1'"), [
        {'trip_id': null},
      ]);
    });

    test('applies a photo filed under a dive again', () async {
      final service = buildService();
      Future<SyncPayload> resend() async => payloadOf(
        SyncData(
          media: [
            await legacyRow('media', 'm1', {'diveId': 'd1'}),
          ],
        ),
      );

      await service.debugApplyPayload(await resend());
      final again = await service.debugApplyPayload(await resend());

      expect(again.recordsFailed, 0);
      expect(await rows('SELECT id FROM media_owner_links'), [
        {'id': mediaOwnerLinkId('m1', 'dive', 'd1')},
      ]);
    });

    /// Writes [data] as a base file and returns its path.
    Future<String> baseFile(SyncData data) async {
      final dir = await Directory.systemTemp.createTemp('adopt_owner_fold');
      addTearDown(() => dir.delete(recursive: true));
      final file = File(p.join(dir.path, 'base.json'));
      await file.writeAsBytes(
        utf8.encode(jsonEncode(payloadOf(data).toJson())),
      );
      return file.path;
    }

    // The library of the issue: one device past v433 publishes the link,
    // and a later base from a device below it names the trip in the old
    // column, so its document updates the row the first base made.
    test('adopts a library mixing a v433 base with an older one', () async {
      final link = documentOwnerLinkId('x1', 'trip', 't1');
      final upgraded = await baseFile(
        SyncData(
          divers: [(await serializer.fetchRecord('divers', 'diver'))!],
          trips: [(await serializer.fetchRecord('trips', 't1'))!],
          documents: [(await serializer.fetchRecord('documents', 'x1'))!],
          documentOwnerLinks: [
            {
              'id': link,
              'documentId': 'x1',
              'tripId': 't1',
              'createdAt': 5,
              'hlc': const Hlc(5, 0, 'peer-dev').toString(),
            },
          ],
        ),
      );
      final older = await baseFile(
        SyncData(
          divers: [(await serializer.fetchRecord('divers', 'diver'))!],
          trips: [(await serializer.fetchRecord('trips', 't1'))!],
          documents: [
            await legacyRow('documents', 'x1', {'tripId': 't1'}),
          ],
        ),
      );

      await buildService().debugAdoptStreaming(
        [upgraded, older],
        [9000, 9500],
        const [],
      );

      expect(await rows('SELECT id FROM document_owner_links'), [
        {'id': link},
      ]);
      expect(await rows('SELECT trip_id FROM documents'), [
        {'trip_id': null},
      ]);
    });

    // A base lists media and documents before trips, so the trigger runs
    // before the trip is there.
    test(
      "adopting an older peer's base keeps what is filed under a trip",
      () async {
        final base = await baseFile(
          SyncData(
            divers: [(await serializer.fetchRecord('divers', 'diver'))!],
            trips: [(await serializer.fetchRecord('trips', 't1'))!],
            media: [
              await legacyRow('media', 'm1', {'tripId': 't1'}),
            ],
            documents: [
              await legacyRow('documents', 'x1', {'tripId': 't1'}),
            ],
          ),
        );

        await buildService().debugAdoptStreaming([base], [9000], const []);

        expect(await rows('SELECT id FROM media_owner_links'), [
          {'id': mediaOwnerLinkId('m1', 'trip', 't1')},
        ]);
        expect(await rows('SELECT id FROM document_owner_links'), [
          {'id': documentOwnerLinkId('x1', 'trip', 't1')},
        ]);
        expect(await rows('SELECT trip_id FROM documents'), [
          {'trip_id': null},
        ]);
        expect(await rows('SELECT trip_id FROM media'), [
          {'trip_id': null},
        ]);
      },
    );

    // Adopt applies the restored library while the replaced one's
    // tombstones are still in the log. A trip deleted here that the
    // restore brings back, after the rows filed under it, keeps them.
    test('adopting past a stale trip tombstone keeps the filing', () async {
      final base = await baseFile(
        SyncData(
          divers: [(await serializer.fetchRecord('divers', 'diver'))!],
          trips: [(await serializer.fetchRecord('trips', 't1'))!],
          media: [
            await legacyRow('media', 'm1', {'tripId': 't1'}),
          ],
          documents: [
            await legacyRow('documents', 'x1', {'tripId': 't1'}),
          ],
        ),
      );
      await SyncRepository().logDeletion(entityType: 'trips', recordId: 't1');

      await buildService().debugAdoptStreaming([base], [9000], const []);

      expect(await rows('SELECT id FROM media_owner_links'), [
        {'id': mediaOwnerLinkId('m1', 'trip', 't1')},
      ]);
      expect(await rows('SELECT id FROM document_owner_links'), [
        {'id': documentOwnerLinkId('x1', 'trip', 't1')},
      ]);
    });

    // A trip this device's log says was deleted, and no apply brings back,
    // will not arrive: the column it names goes at the end of the apply.
    test('a column naming a deleted trip is cleared after the apply', () async {
      await SyncRepository().logDeletion(entityType: 'trips', recordId: 'gone');

      await buildService().debugApplyPayload(
        payloadOf(
          SyncData(
            documents: [
              await legacyRow('documents', 'x1', {'tripId': 'gone'}),
            ],
          ),
        ),
      );

      expect(await rows('SELECT id FROM document_owner_links'), isEmpty);
      expect(await rows('SELECT trip_id FROM documents'), [
        {'trip_id': null},
      ]);
    });

    // An owner the apply does not bring is not kept dangling: the repair
    // holds it, and writes it back once the owner arrives.
    test(
      'a document whose trip comes in a later sync is filed under it then',
      () async {
        final trip = (await serializer.fetchRecord('trips', 't1'))!;
        final base = await baseFile(
          SyncData(
            divers: [(await serializer.fetchRecord('divers', 'diver'))!],
            documents: [
              await legacyRow('documents', 'x1', {'tripId': 't1'}),
            ],
          ),
        );

        await buildService().debugAdoptStreaming([base], [9000], const []);

        expect(await rows('SELECT id FROM document_owner_links'), isEmpty);
        expect(await rows('SELECT trip_id FROM documents'), [
          {'trip_id': null},
        ]);

        // The trip arrives in a later sync: the held column is written back
        // and folds.
        await buildService().debugApplyPayload(
          payloadOf(
            SyncData(
              trips: [
                {
                  ...trip,
                  'updatedAt': 9600,
                  'hlc': const Hlc(9600, 0, 'peer-dev').toString(),
                },
              ],
            ),
          ),
        );

        expect(await rows('SELECT id FROM document_owner_links'), [
          {'id': documentOwnerLinkId('x1', 'trip', 't1')},
        ]);
        expect(await rows('SELECT trip_id FROM documents'), [
          {'trip_id': null},
        ]);
      },
    );
  });

  // A conflict resolution writes one row and runs the per-row repair. An
  // owner it writes folds an old column an earlier apply kept for it, as a
  // batch apply does (an upgraded install's media.trip_id has no foreign
  // key, so no hold writes it back).
  test('a conflict resolution writing the owner folds its column', () async {
    await serializer.applyInDeferredFkTransaction(() async {
      await db.customStatement(
        'INSERT INTO media (id, file_path, trip_id, created_at, updated_at) '
        "VALUES ('m2', '/p/m2.jpg', 't9', 1, 1)",
      );
      await db.customStatement(
        'INSERT INTO trips (id, name, created_at, updated_at) '
        "VALUES ('t9', 'Coron', 0, 0)",
      );
      await serializer.repairAfterRowWrite('trips');
    });

    expect(
      await rows("SELECT id FROM media_owner_links WHERE media_id = 'm2'"),
      [
        {'id': mediaOwnerLinkId('m2', 'trip', 't9')},
      ],
    );
    expect(await rows("SELECT trip_id FROM media WHERE id = 'm2'"), [
      {'trip_id': null},
    ]);
  });

  // A photo whose owner a sync has not brought yet has no link, but it is
  // not an orphan: the daily sweep leaves it for the owner to arrive.
  group('the orphan sweep and a photo awaiting its owner', () {
    Future<List<String>> sweepable() => MediaRepository().getSweepableOrphanIds(
      olderThan: DateTime.now().add(const Duration(days: 1)),
    );

    setUp(() async {
      await db.customStatement(
        'INSERT INTO media (id, file_path, created_at, updated_at) '
        "VALUES ('loose', '/p/loose.jpg', 1, 1)",
      );
    });

    test('keeps one whose trip the repair holds', () async {
      await buildService().debugApplyPayload(
        payloadOf(
          SyncData(
            media: [
              await legacyRow('media', 'm1', {'tripId': 'later'}),
            ],
          ),
        ),
      );

      expect(await sweepable(), isNot(contains('m1')));
      expect(await sweepable(), contains('loose'));
    });

    // An upgraded install's media.trip_id has no foreign key, so the
    // column itself is kept rather than held.
    test('keeps one whose old trip column is kept', () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement(
        "UPDATE media SET trip_id = 'later' WHERE id = 'm1'",
      );
      await db.customStatement('PRAGMA foreign_keys = ON');

      expect(await sweepable(), isNot(contains('m1')));
      expect(await sweepable(), contains('loose'));
    });
  });

  test('a media owner link travels as its own record', () async {
    final id = mediaOwnerLinkId('m1', 'dive', 'd1');
    final payload = payloadOf(
      SyncData(
        mediaOwnerLinks: [
          {
            'id': id,
            'mediaId': 'm1',
            'diveId': 'd1',
            'createdAt': 5,
            'hlc': const Hlc(5, 0, 'peer-dev').toString(),
          },
        ],
      ),
    );

    await buildService().debugApplyPayload(payload);

    expect(
      (await serializer.fetchRecord('mediaOwnerLinks', id))?['diveId'],
      'd1',
    );
  });

  // A link names its record and nothing else: to a record this device
  // deleted, it is dropped, never kept naming nothing.
  test('a link to a record deleted here is not applied', () async {
    await db.customStatement(
      "INSERT INTO dives (id, dive_date_time, created_at, updated_at) VALUES ('d2', 0, 0, 0)",
    );
    await db.customStatement("DELETE FROM dives WHERE id = 'd2'");
    await SyncRepository().logDeletion(entityType: 'dives', recordId: 'd2');
    final id = mediaOwnerLinkId('m1', 'dive', 'd2');
    final payload = payloadOf(
      SyncData(
        mediaOwnerLinks: [
          {
            'id': id,
            'mediaId': 'm1',
            'diveId': 'd2',
            'createdAt': 5,
            'hlc': const Hlc(5, 0, 'peer-dev').toString(),
          },
        ],
      ),
    );

    await buildService().debugApplyPayload(payload);

    expect(await rows('SELECT id FROM media_owner_links'), isEmpty);
  });
}
