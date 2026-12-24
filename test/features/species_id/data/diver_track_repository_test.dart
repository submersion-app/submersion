import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/species_id/data/repositories/diver_mark_repository.dart';
import 'package:submersion/features/species_id/data/repositories/diver_track_repository.dart';
import 'package:submersion/features/species_id/domain/entities/diver_track.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/scanned_ranges.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';
import 'package:submersion/features/species_id/domain/entities/video_diver_check.dart';

VideoDiverCheck _check(String mediaId, {int scannedTo = 10000}) =>
    VideoDiverCheck(
      mediaId: mediaId,
      peopleDetectorId: 'people-1',
      trackerVersion: 1,
      durationMs: 20000,
      scanned: ScannedRanges.of([
        (startMs: 0, endMs: scannedTo),
        (startMs: 15000, endMs: 18000),
      ]),
      checkedAt: DateTime.utc(2026, 12, 21, 9),
    );

DiverTrack _track(String id, {String mediaId = 'v1', int startMs = 1000}) =>
    DiverTrack(
      id: id,
      mediaId: mediaId,
      startMs: startMs,
      endMs: startMs + 500,
      score: 0.8,
      path: [
        for (var k = 0; k < 3; k++)
          TrackSample(
            ms: startMs + k * 250,
            box: IdentificationBox(
              x: 0.25 + k * 0.01,
              y: 0.5,
              width: 0.125,
              height: 0.25,
            ),
          ),
      ],
    );

void main() {
  late LocalCacheDatabase db;
  late DiverTrackRepository repository;

  setUp(() {
    db = LocalCacheDatabase(NativeDatabase.memory());
    repository = DiverTrackRepository(database: db);
  });
  tearDown(() => db.close());

  group('DiverTrackRepository (issue #5887)', () {
    test('storeChunk then reads back the check and tracks', () async {
      await repository.storeChunk(
        _check('v1'),
        upsert: [_track('a'), _track('b', startMs: 3000)],
        deleteIds: const [],
      );

      expect(await repository.checkFor('v1'), _check('v1'));
      final tracks = await repository.tracksFor('v1');
      expect(tracks.map((t) => t.id), ['a', 'b']);
      final a = tracks.first;
      expect(a.startMs, 1000);
      expect(a.endMs, 1500);
      expect(a.score, closeTo(0.8, 1e-6));
      expect(a.path.map((s) => s.ms), [1000, 1250, 1500]);
      for (final (k, s) in a.path.indexed) {
        expect(s.box.x, closeTo(0.25 + k * 0.01, 1e-4));
        expect(s.box.width, closeTo(0.125, 1e-4));
      }
    });

    test('a track ended in doubt reads back as ended in doubt', () async {
      await repository.storeChunk(
        _check('v1'),
        upsert: [
          _track('a'),
          _track('b', startMs: 3000).copyWith(endedInDoubt: true),
        ],
        deleteIds: const [],
      );

      final tracks = await repository.tracksFor('v1');
      expect(tracks.map((t) => (t.id, t.endedInDoubt)), [
        ('a', false),
        ('b', true),
      ]);
    });

    test('storeChunk replaces and deletes by id', () async {
      await repository.storeChunk(
        _check('v1', scannedTo: 5000),
        upsert: [_track('a'), _track('b', startMs: 3000)],
        deleteIds: const [],
      );
      await repository.storeChunk(
        _check('v1'),
        upsert: [_track('a', startMs: 2000)],
        deleteIds: const ['b'],
      );

      final tracks = await repository.tracksFor('v1');
      expect(tracks.map((t) => (t.id, t.startMs)), [('a', 2000)]);
      expect(await repository.checkFor('v1'), _check('v1'));
    });

    test('clear removes the video\'s rows only', () async {
      await repository.storeChunk(
        _check('v1'),
        upsert: [_track('a')],
        deleteIds: const [],
      );
      await repository.storeChunk(
        _check('v2'),
        upsert: [_track('b', mediaId: 'v2')],
        deleteIds: const [],
      );

      await repository.clear('v1');

      expect(await repository.checkFor('v1'), isNull);
      expect(await repository.tracksFor('v1'), isEmpty);
      expect(await repository.checkFor('v2'), isNotNull);
      expect(await repository.tracksFor('v2'), hasLength(1));
    });

    test('deleteForMedia removes video diver rows', () async {
      await repository.storeChunk(
        _check('v1'),
        upsert: [_track('a')],
        deleteIds: const [],
      );

      await DiverMarkRepository(database: db).deleteForMedia(['v1']);

      expect(await repository.checkFor('v1'), isNull);
      expect(await repository.tracksFor('v1'), isEmpty);
    });

    test('a write ticks watchChanges', () async {
      final ticks = repository.watchChanges().first;
      await repository.storeChunk(
        _check('v1'),
        upsert: const [],
        deleteIds: const [],
      );
      await expectLater(ticks, completes);
    });
    test('checksFor reads many videos\' checks at once', () async {
      await repository.storeChunk(
        _check('v1'),
        upsert: const [],
        deleteIds: const [],
      );
      await repository.storeChunk(
        _check('v2', scannedTo: 5000),
        upsert: const [],
        deleteIds: const [],
      );

      expect(await repository.checksFor(['v1', 'v2', 'v3']), {
        'v1': _check('v1'),
        'v2': _check('v2', scannedTo: 5000),
      });
      final many = [for (var i = 0; i < 2100; i++) 'x$i', 'v1'];
      expect((await repository.checksFor(many)).keys, ['v1']);
    });
  });
}
