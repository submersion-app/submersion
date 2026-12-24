import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/media/data/repositories/media_diver_dismissal_repository.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';

import '../../../features/media/data/repositories/species_photo_fixtures.dart';
import '../../../helpers/test_database.dart';

/// Dismissed diver marks ride sync as `mediaDiverDismissals` (issue
/// #5887): a child of media, written once and never edited.
void main() {
  late SyncDataSerializer serializer;

  setUp(() async {
    await setUpTestDatabase();
    serializer = SyncDataSerializer();
    await insertTestDiver('A');
    await insertTestDive(id: 'd1', at: DateTime(2024, 1, 10), diverId: 'A');
    await insertTestMedia(id: 'p1', diveId: 'd1');
  });

  tearDown(tearDownTestDatabase);

  test('a dismissal written through the repository is fetchable', () async {
    final added = await MediaDiverDismissalRepository().add(
      'p1',
      const IdentificationBox(x: 0.2, y: 0.1, width: 0.2, height: 0.6),
    );

    final record = await serializer.fetchRecord(
      'mediaDiverDismissals',
      added.id,
    );

    expect(record, isNotNull);
    expect(record!['mediaId'], 'p1');
    expect(record['boxX'], 0.2);
    expect(record['hlc'], isNotNull);
  });

  test('upsertRecord and deleteRecord round-trip a remote dismissal', () async {
    await serializer.upsertRecord('mediaDiverDismissals', {
      'id': 'dd-remote',
      'mediaId': 'p1',
      'boxX': 0.1,
      'boxY': 0.2,
      'boxWidth': 0.3,
      'boxHeight': 0.4,
      'createdAt': 1000,
      'updatedAt': 1000,
    });
    final record = await serializer.fetchRecord(
      'mediaDiverDismissals',
      'dd-remote',
    );
    expect(record!['boxHeight'], 0.4);

    await serializer.deleteRecord('mediaDiverDismissals', 'dd-remote');

    expect(
      await serializer.fetchRecord('mediaDiverDismissals', 'dd-remote'),
      isNull,
    );
  });

  test('a video dismissal\'s moment round-trips (issue #5887)', () async {
    await serializer.upsertRecord('mediaDiverDismissals', {
      'id': 'dd-video',
      'mediaId': 'p1',
      'boxX': 0.1,
      'boxY': 0.2,
      'boxWidth': 0.3,
      'boxHeight': 0.4,
      'videoPositionMs': 12250,
      'createdAt': 1000,
      'updatedAt': 1000,
    });
    final record = await serializer.fetchRecord(
      'mediaDiverDismissals',
      'dd-video',
    );
    expect(record!['videoPositionMs'], 12250);
  });

  test('SyncData carries mediaDiverDismissals through JSON', () {
    const data = SyncData(
      mediaDiverDismissals: [
        {'id': 'dd-1', 'mediaId': 'p1'},
      ],
    );

    final restored = SyncData.fromJson(data.toJson());

    expect(restored.mediaDiverDismissals.single['id'], 'dd-1');
  });

  test('it merges on its own clock as a child of media', () {
    expect(SyncService.entityHasUpdatedAt['mediaDiverDismissals'], isFalse);
    expect(
      SyncDataSerializer.clockGuardedEntities,
      contains('mediaDiverDismissals'),
    );
    final refs = SyncService.parentRefs['mediaDiverDismissals']!;
    expect(refs.map((r) => (r.field, r.parent, r.nullable)).toSet(), {
      ('mediaId', 'media', false),
    });
  });
}
