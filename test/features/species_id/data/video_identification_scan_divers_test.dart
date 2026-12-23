import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/repositories/diver_track_repository.dart';
import 'package:submersion/features/species_id/data/repositories/identification_embedding_repository.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/data/services/video_diver_tracking.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/services/species_namer.dart';
import 'package:submersion/features/species_id/domain/services/video_scan_order.dart';

import '../../../helpers/temp_dir.dart';
import 'fake_vision_engine.dart';
import 'pack_fixture.dart';

/// Finding the divers in a video with the scan that finds its fish (issue
/// #5887).
MediaItem _video() => MediaItem(
  id: 'v1',
  mediaType: MediaType.video,
  takenAt: DateTime.utc(2026, 5, 7, 12),
  createdAt: DateTime.utc(2026, 5, 7, 12),
  updatedAt: DateTime.utc(2026, 5, 7, 12),
);

/// One box seen every sample from [fromMs] until before [toMs], drifting
/// slowly right; [skip] leaves out the samples in it.
Map<int, List<DetectedBox>> _seen(
  int fromMs,
  int toMs, {
  double x = 0.1,
  bool Function(int ms)? skip,
}) => {
  for (var ms = fromMs; ms < toMs; ms += 250)
    if (!(skip?.call(ms) ?? false))
      ms: [
        DetectedBox(
          box: IdentificationBox(
            x: x + ms / 1000000,
            y: 0.3,
            width: 0.2,
            height: 0.4,
          ),
          score: 0.8,
        ),
      ],
};

void main() {
  late AppDatabase library;
  late LocalCacheDatabase local;
  late Directory support;
  late MediaIdentificationRepository identifications;
  late DiverTrackRepository divers;
  late IdentificationCropStore crops;
  late FakeEngine engine;
  var generation = 0;
  var ids = 0;
  PlayheadReport? report;

  setUp(() async {
    library = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    local = LocalCacheDatabase(NativeDatabase.memory());
    support = await Directory.systemTemp.createTemp('video_divers');
    identifications = MediaIdentificationRepository(database: library);
    divers = DiverTrackRepository(database: local);
    crops = IdentificationCropStore(supportPath: () async => support.path);
    engine = FakeEngine()..loaded = true;
    generation = 0;
    ids = 0;
    report = null;
  });
  tearDown(() async {
    await crops.dispose();
    await library.close();
    await local.close();
    await deleteTempDir(support);
  });

  Future<List<NamingResult>> name(
    List<({Float32List embedding, int shorterSide})> crops,
  ) async => [
    for (final _ in crops)
      const NamingResult(
        openScore: 0.9,
        candidates: [NamedCandidate(candidate: fixtureParrotfish, score: 0.9)],
        locationLimited: true,
        suggestable: true,
      ),
  ];

  Future<VideoDiverTracking> tracking() async => VideoDiverTracking(
    repository: divers,
    mediaId: 'v1',
    peopleDetectorId: 'people-1',
    sampleIntervalMs: 250,
    resumeFrom: await divers.checkFor('v1'),
    stored: await divers.tracksFor('v1'),
    newId: () => 'd-${ids++}',
    now: () => DateTime.utc(2026, 12, 21),
  );

  Future<VideoIdentificationScan> scan({
    MediaIdentificationRun? resumeFrom,
    bool withDivers = true,
    bool fishWanted = true,
    void Function(String failure)? onPeopleOff,
  }) async => VideoIdentificationScan(
    engine: engine,
    pack: fixturePack(),
    identifications: identifications,
    embeddings: IdentificationEmbeddingRepository(database: local),
    crops: crops,
    item: _video(),
    cell: 1462,
    reader: <T>(read) async => read('/videos/v1.mp4'),
    name: name,
    now: () => DateTime.utc(2026, 11, 17),
    newId: () => 'id-${ids++}',
    databaseGeneration: () => generation,
    resumeFrom: resumeFrom,
    firstChunkMs: 10000,
    playhead: () => report,
    divers: withDivers ? await tracking() : null,
    fishWanted: fishWanted,
    onPeopleOff: onPeopleOff,
  );

  Future<void> runAll(VideoIdentificationScan s) async {
    while (await s.runChunk()) {}
  }

  /// A fish run covering the whole 25 s video, as a fresh scan stores it.
  Future<MediaIdentificationRun> fishDone() async {
    engine.videoFrames = _seen(1000, 4000);
    await runAll(await scan(withDivers: false));
    engine.videoCalls.clear();
    engine.detectCalls.clear();
    return (await identifications.runFor('v1'))!;
  }

  test('a fresh video runs both detectors in one call per chunk', () async {
    engine.videoPeople = _seen(0, 6000);
    await runAll(await scan());

    expect(engine.detectCalls, [(0, 10000), (10000, 20000), (20000, 25000)]);
    expect(engine.videoCalls.every((c) => c.animals && c.people), isTrue);
    final check = (await divers.checkFor('v1'))!;
    expect(check.scanned.isComplete(25000), isTrue);
    expect(check.peopleDetectorId, 'people-1');
    expect(await divers.tracksFor('v1'), hasLength(1));
  });

  test('divers only runs people and writes no fish', () async {
    final run = await fishDone();
    final rowsBefore = await identifications.forMedia('v1');
    engine.videoPeople = _seen(2000, 8000);

    await runAll(await scan(resumeFrom: run, fishWanted: false));

    expect(engine.videoCalls, isNotEmpty);
    expect(engine.videoCalls.every((c) => !c.animals && c.people), isTrue);
    expect(await identifications.runFor('v1'), run);
    expect(await identifications.forMedia('v1'), rowsBefore);
    expect(engine.embedCalls, hasLength(1)); // the fish scan's, only
    expect((await divers.checkFor('v1'))!.scanned.isComplete(25000), isTrue);
    expect(await divers.tracksFor('v1'), hasLength(1));
  });

  test('a partly scanned video runs each kind only where missing', () async {
    engine.videoDurationMs = 25000;
    // Fish scanned over the first 4 s only: a scan stopped there.
    final first = await scan(withDivers: false);
    await first.runChunk();
    engine.videoCalls.clear();
    final partial = (await identifications.runFor('v1'))!.copyWith();
    final s = await scan(resumeFrom: partial);
    await runAll(s);

    final firstCall = engine.videoCalls.first;
    expect(firstCall.startMs, 0);
    expect(firstCall.animals, isFalse);
    expect(firstCall.people, isTrue);
    expect(
      engine.videoCalls.skip(1).every((c) => c.animals && c.people),
      isTrue,
    );
  });

  test('a people failure stores fish and leaves divers unscanned', () async {
    engine.videoPeopleFailure = 'the people model stopped';
    engine.videoFrames = _seen(1000, 4000);
    await runAll(await scan());

    expect((await identifications.runFor('v1'))!.scanComplete, isTrue);
    expect(await divers.checkFor('v1'), isNull);
    expect(await divers.tracksFor('v1'), isEmpty);
  });

  test('a people failure is passed on once, for the service', () async {
    engine.videoPeopleFailure = 'the people model stopped';
    engine.videoFrames = _seen(1000, 4000);
    final failures = <String>[];
    await runAll(await scan(onPeopleOff: failures.add));

    expect(failures, ['the people model stopped']);
  });

  test('frames the people detector skipped report no failure', () async {
    engine.videoPeopleMissing = true;
    engine.videoFrames = _seen(1000, 4000);
    final failures = <String>[];
    await runAll(await scan(onPeopleOff: failures.add));

    expect(failures, isEmpty);
  });

  test('diver tracks continue across a chunk seam', () async {
    engine.videoPeople = _seen(0, 14000);
    await runAll(await scan());

    final tracks = await divers.tracksFor('v1');
    expect(tracks, hasLength(1));
    expect(tracks.single.startMs, 0);
    expect(tracks.single.endMs, 13750);
  });

  test('diver tracks join a stretch scanned earlier', () async {
    engine.videoPeople = _seen(5000, 15000);
    // The diver watches from 10 s first; the scan then fills the start,
    // meeting that stretch at 10 s.
    report = const PlayheadReport(ms: 10000, seek: true, sequence: 1);
    await runAll(await scan());

    expect(engine.detectCalls.first, (10000, 20000));
    final tracks = await divers.tracksFor('v1');
    expect(tracks, hasLength(1));
    expect(tracks.single.startMs, 5000);
    expect(tracks.single.endMs, 14750);
  });

  test('a diver out of sight for 2 s at a seam keeps one track', () async {
    // Seen until 9 s and again from 11 s; 10 s to 20 s is watched first.
    // Scanned in order, the 2 s gap is bridged within the 3 s lost reach:
    // the seam joins it as well.
    engine.videoPeople = {..._seen(5000, 9000), ..._seen(11000, 15000)};
    report = const PlayheadReport(ms: 10000, seek: true, sequence: 1);
    await runAll(await scan());

    final tracks = await divers.tracksFor('v1');
    expect(tracks, hasLength(1));
    expect(tracks.single.startMs, 5000);
    expect(tracks.single.endMs, 14750);
  });

  test('two divers meeting one at a seam join neither', () async {
    // Two divers side by side until 10 s; one diver between them from 10 s,
    // watched first. Either could be that one, so neither track takes it.
    final before = _seen(5000, 10000, x: 0.14);
    final beside = _seen(5000, 10000, x: 0.26);
    engine.videoPeople = {
      for (final ms in before.keys) ms: [...before[ms]!, ...beside[ms]!],
      ..._seen(10000, 20000, x: 0.20),
    };
    report = const PlayheadReport(ms: 10000, seek: true, sequence: 1);
    await runAll(await scan());

    final tracks = await divers.tracksFor('v1');
    expect(tracks, hasLength(3));
    for (final t in tracks) {
      expect(
        t.startMs < 10000 && t.endMs >= 10000,
        isFalse,
        reason: 'a track from ${t.startMs} to ${t.endMs}',
      );
    }
  });

  test('diver tracks continue across a 3 s gap', () async {
    engine.videoPeople = _seen(0, 9000, skip: (ms) => ms >= 3000 && ms < 5750);
    await runAll(await scan());

    expect(await divers.tracksFor('v1'), hasLength(1));
  });

  test('diver tracks end across a 4 s gap', () async {
    engine.videoPeople = _seen(0, 9000, skip: (ms) => ms >= 3000 && ms < 7000);
    await runAll(await scan());

    expect(await divers.tracksFor('v1'), hasLength(2));
  });

  test('another logbook stores no divers', () async {
    engine.videoPeople = _seen(0, 6000);
    engine.beforeVideoFrame = (ms) {
      if (ms == 5000) generation++;
    };
    await runAll(await scan());

    expect(await divers.checkFor('v1'), isNull);
    expect(await divers.tracksFor('v1'), isEmpty);
  });

  test('without divers the scan is unchanged', () async {
    engine.videoFrames = _seen(1000, 4000);
    await runAll(await scan(withDivers: false));

    expect(engine.videoCalls.every((c) => c.animals && !c.people), isTrue);
    expect(await divers.checkFor('v1'), isNull);
    expect(await identifications.forMedia('v1'), hasLength(1));
  });

  /// Runs [s] to the end, failing the test after [cap] chunks: a scan that
  /// never finishes would hang it.
  Future<void> runCapped(VideoIdentificationScan s, {int cap = 20}) async {
    var chunks = 0;
    while (await s.runChunk()) {
      if (++chunks > cap) fail('the scan never finishes');
    }
  }

  /// A fish run covering the first 10 s of the 25 s video only, with a
  /// fish in view when it stopped: kept unnamed, to be named later.
  Future<MediaIdentificationRun> fishPartial() async {
    // In view for under [earlyNamingMs] when the scan stops: kept unnamed.
    engine.videoFrames = _seen(9500, 14000);
    final first = await scan(withDivers: false);
    await first.runChunk();
    await first.finish(naming: false);
    engine.videoCalls.clear();
    engine.detectCalls.clear();
    final run = (await identifications.runFor('v1'))!;
    expect(run.scanComplete, isFalse);
    expect(
      (await identifications.forMedia('v1')).any((i) => i.isPending),
      isTrue,
    );
    return run;
  }

  test('a divers-only scan whose diver model fails still finishes', () async {
    final run = await fishPartial();
    engine.videoPeopleFailure = 'the people model will not load';

    await runCapped(await scan(resumeFrom: run, fishWanted: false));

    expect(
      engine.videoCalls.every((c) => c.animals || c.people),
      isTrue,
      reason: 'no chunk decodes the video with both detectors off',
    );
    expect(await divers.checkFor('v1'), isNull);
  });

  test(
    'a divers-only scan never writes the fish run, pending rows and all',
    () async {
      final run = await fishPartial();
      final rows = await identifications.forMedia('v1');
      engine.videoPeople = _seen(10000, 14000);
      // Watched from 10 s: the run starts where the fish run's pending row
      // ends, which a fish scan would take up and name.
      report = const PlayheadReport(ms: 10000, seek: true, sequence: 1);

      final s = await scan(resumeFrom: run, fishWanted: false);
      await runCapped(s);
      await s.finish();

      expect(await identifications.runFor('v1'), run);
      expect(await identifications.forMedia('v1'), rows);
      expect(engine.embedCalls, isEmpty);
    },
  );

  test(
    'a chunk whose frames carry no people result stores no divers',
    () async {
      engine.videoPeopleMissing = true;
      engine.videoFrames = _seen(1000, 4000);

      await runCapped(await scan());

      expect((await identifications.runFor('v1'))!.scanComplete, isTrue);
      expect(await divers.checkFor('v1'), isNull);
    },
  );
}
