import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/species_id/data/repositories/diver_track_repository.dart';
import 'package:submersion/features/species_id/data/services/video_diver_tracking.dart';
import 'package:submersion/features/species_id/domain/entities/diver_track.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/scanned_ranges.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/entities/video_diver_check.dart';
import 'package:submersion/features/species_id/domain/services/video_diver_rules.dart';

/// A diver 0.15 wide whose box starts at [x].
IdentificationBox _narrow(double x) =>
    IdentificationBox(x: x, y: 0.3, width: 0.15, height: 0.4);

/// A sampled frame whose people are [boxes].
FrameDetections _frame(int ms, List<IdentificationBox> boxes) =>
    FrameDetections(
      ms: ms,
      boxes: const [],
      people: [for (final b in boxes) DetectedBox(box: b, score: 0.9)],
    );

/// How one video's divers are linked across the runs of a scan and the
/// stretches scanned earlier (issue #5887).
void main() {
  late LocalCacheDatabase db;
  late DiverTrackRepository repository;
  var ids = 0;

  setUp(() {
    db = LocalCacheDatabase(NativeDatabase.memory());
    repository = DiverTrackRepository(database: db);
    ids = 0;
  });
  tearDown(() => db.close());

  Future<VideoDiverTracking> tracking() async => VideoDiverTracking(
    repository: repository,
    mediaId: 'v1',
    peopleDetectorId: 'people-1',
    sampleIntervalMs: 250,
    resumeFrom: await repository.checkFor('v1'),
    stored: await repository.tracksFor('v1'),
    newId: () => 'd-${ids++}',
    now: () => DateTime.utc(2026, 12, 23),
  );

  /// No stored track runs through [ms].
  Future<void> expectNoneThrough(int ms) async {
    for (final t in await repository.tracksFor('v1')) {
      expect(
        t.startMs < ms && t.endMs > ms,
        isFalse,
        reason: 'a track from ${t.startMs} to ${t.endMs}',
      );
    }
  }

  test('a track ended at a crossing is not taken up by the next run', () async {
    // Two divers at 0.20 and 0.40 merge into one detection at 750 ms, and
    // the scan stops at 1 s. When it comes back, one diver shows at 0.48:
    // either could have swum there, so neither old track takes it.
    final first = await tracking();
    first.startRun(0);
    first.feed(
      [
        for (var k = 0; k < 3; k++)
          _frame(k * 250, [_narrow(0.20), _narrow(0.40)]),
        _frame(750, [_narrow(0.30)]),
      ],
      to: 1000,
      duration: 5000,
    );
    await first.store(0, 1000, 5000);
    await first.finish(5000);
    expect(
      (await repository.tracksFor('v1')).where((t) => t.endedInDoubt),
      hasLength(2),
    );

    final second = await tracking();
    second.startRun(1000);
    second.feed(
      [
        for (var k = 4; k < 8; k++) _frame(k * 250, [_narrow(0.48)]),
      ],
      to: 2000,
      duration: 5000,
    );
    await second.store(1000, 2000, 5000);

    await expectNoneThrough(750);
  });

  test('a seam joins no track across video never scanned', () async {
    // Scanned earlier: 1000 to 1250 ms (nobody seen) and from 1500 ms,
    // where a diver is followed. The gap between was never scanned, so
    // a diver seen up to 750 ms may not be the one at 1500 ms.
    final box = _narrow(0.30);
    await repository.storeChunk(
      VideoDiverCheck(
        mediaId: 'v1',
        peopleDetectorId: 'people-1',
        trackerVersion: diverTrackerVersion,
        durationMs: 5000,
        scanned: ScannedRanges.of([
          (startMs: 1000, endMs: 1250),
          (startMs: 1500, endMs: 5000),
        ]),
        checkedAt: DateTime.utc(2026, 12, 23),
      ),
      upsert: [
        DiverTrack(
          id: 'later',
          mediaId: 'v1',
          startMs: 1500,
          endMs: 2000,
          score: 0.9,
          path: [
            for (var ms = 1500; ms <= 2000; ms += 250)
              TrackSample(ms: ms, box: box),
          ],
        ),
      ],
      deleteIds: const [],
    );

    final scan = await tracking();
    scan.startRun(0);
    scan.feed(
      [
        for (var k = 0; k < 4; k++) _frame(k * 250, [box]),
      ],
      to: 1000,
      duration: 5000,
    );
    await scan.store(0, 1000, 5000);

    final tracks = await repository.tracksFor('v1');
    expect(tracks, hasLength(2));
    await expectNoneThrough(1000);
  });

  test('a seam still joins a track across scanned video', () async {
    final box = _narrow(0.30);
    await repository.storeChunk(
      VideoDiverCheck(
        mediaId: 'v1',
        peopleDetectorId: 'people-1',
        trackerVersion: diverTrackerVersion,
        durationMs: 5000,
        scanned: ScannedRanges.of([(startMs: 1000, endMs: 5000)]),
        checkedAt: DateTime.utc(2026, 12, 23),
      ),
      upsert: [
        DiverTrack(
          id: 'later',
          mediaId: 'v1',
          startMs: 1500,
          endMs: 2000,
          score: 0.9,
          path: [
            for (var ms = 1500; ms <= 2000; ms += 250)
              TrackSample(ms: ms, box: box),
          ],
        ),
      ],
      deleteIds: const [],
    );

    final scan = await tracking();
    scan.startRun(0);
    scan.feed(
      [
        for (var k = 0; k < 4; k++) _frame(k * 250, [box]),
      ],
      to: 1000,
      duration: 5000,
    );
    await scan.store(0, 1000, 5000);

    final tracks = await repository.tracksFor('v1');
    expect(tracks.map((t) => (t.id, t.startMs, t.endMs)), [('later', 0, 2000)]);
  });
}
