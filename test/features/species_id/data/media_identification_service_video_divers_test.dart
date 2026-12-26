import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/data/repositories/diver_mark_repository.dart';
import 'package:submersion/features/species_id/data/repositories/diver_track_repository.dart';
import 'package:submersion/features/species_id/data/repositories/identification_embedding_repository.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/original_scan_record.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';

import '../../../helpers/temp_dir.dart';
import 'fake_vision_engine.dart';
import 'media_identification_service_fixtures.dart';

/// One diver seen every sample from [fromMs] until before [toMs].
Map<int, List<DetectedBox>> _diver(int fromMs, int toMs) => {
  for (var ms = fromMs; ms < toMs; ms += 250)
    ms: [
      DetectedBox(
        box: IdentificationBox(
          x: 0.2 + ms / 1000000,
          y: 0.2,
          width: 0.2,
          height: 0.5,
        ),
        score: 0.8,
      ),
    ],
};

/// Videos and runs checked for divers without being scanned for fish
/// again (issue #5887).
void main() {
  late AppDatabase library;
  late LocalCacheDatabase local;
  late Directory support;
  late FakeEngine engine;
  late DiverMarkRepository marks;
  late DiverTrackRepository tracks;
  late MediaIdentificationRepository identifications;
  late MediaIdentificationService service;
  late LoadedPack installed;
  var generation = 0;
  var ids = 0;
  // Reads of a video's species tags: each fish reconcile and crop cap
  // makes them.
  var tagReads = 0;

  /// Whether a part scan nothing was recorded of may have read an original.
  var originalPlayable = false;

  Future<VideoFileReader?> reader(MediaItem item) async =>
      <T>(Future<T> Function(String path) read) =>
          read('/videos/${item.id}.mp4');

  setUp(() async {
    library = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    local = LocalCacheDatabase(NativeDatabase.memory());
    support = await Directory.systemTemp.createTemp('video_divers_service');
    engine = FakeEngine();
    marks = DiverMarkRepository(database: local);
    tracks = DiverTrackRepository(database: local);
    identifications = MediaIdentificationRepository(database: library);
    installed = pack(people: true);
    generation = 0;
    ids = 0;
    tagReads = 0;
    originalPlayable = false;
    diverDetectionEnabled = true;
    addTearDown(resetDiverDetectionEnabled);
    service = MediaIdentificationService(
      engine: engine,
      loadPack: () async => installed,
      identifications: identifications,
      embeddings: IdentificationEmbeddingRepository(database: local),
      crops: IdentificationCropStore(supportPath: () async => support.path),
      divers: marks,
      diverTracks: tracks,
      originalScans: OriginalScanRecord.unstored(),
      originalPlayable: (_) => originalPlayable,
      resolveImage: (item) async =>
          IdentificationImage.path('/photos/${item.id}.jpeg'),
      resolveVideo: reader,
      taggedSpecies: (_) async {
        tagReads++;
        return const [];
      },
      enabled: () => true,
      databaseGeneration: () => generation,
      now: () => DateTime.utc(2026, 12, 21),
      newId: () => 'id-${ids++}',
      deviceId: () async => 'this-device',
      idleUnload: const Duration(minutes: 5),
      firstVideoChunkMs: 10000,
    );
  });
  tearDown(() async {
    await service.dispose();
    await library.close();
    await local.close();
    await deleteTempDir(support);
  });

  MediaItem video([String id = 'v1']) => photo(id, type: MediaType.video);

  /// The video's fish run made whole, with diver finding off.
  Future<MediaIdentificationRun> fishOnly([String id = 'v1']) async {
    diverDetectionEnabled = false;
    await service.request(video(id));
    diverDetectionEnabled = true;
    final run = (await identifications.runFor(id))!;
    expect(run.scanComplete, isTrue);
    expect(await tracks.checkFor(id), isNull);
    engine.videoCalls.clear();
    return run;
  }

  test('a current video with no diver check gets a divers-only scan', () async {
    final run = await fishOnly();
    final rows = await identifications.forMedia('v1');
    engine.videoPeople = _diver(2000, 6000);

    await service.request(video());

    expect(engine.videoCalls, isNotEmpty);
    expect(engine.videoCalls.every((c) => !c.animals && c.people), isTrue);
    expect(await identifications.runFor('v1'), run);
    expect(await identifications.forMedia('v1'), rows);
    expect((await tracks.checkFor('v1'))!.scanned.isComplete(25000), isTrue);
    expect(await tracks.tracksFor('v1'), hasLength(1));
  });

  test('a divers-only scan reconciles and caps no fish as it goes', () async {
    // One fish, so the video has fish rows a reconcile or cap would read.
    engine.videoFrames = _diver(1000, 4000);
    await fishOnly();
    expect(await identifications.forMedia('v1'), isNotEmpty);
    engine.videoPeople = _diver(2000, 6000);

    tagReads = 0;
    await service.request(video());
    final scanning = tagReads;
    expect(engine.videoCalls, isNotEmpty);
    // The same video opened again, with nothing left to scan: the reads
    // every opening makes.
    engine.videoCalls.clear();
    tagReads = 0;
    await service.request(video());
    expect(engine.videoCalls, isEmpty);

    expect(scanning, tagReads);
  });

  test(
    'a video whose diver model fails stops diver scans of the next',
    () async {
      engine.videoPeopleFailure = 'the people model stopped';
      await service.request(video());
      expect(engine.videoCalls.any((c) => c.people), isTrue);
      engine.videoCalls.clear();

      await service.request(video('v2'));

      expect(engine.videoCalls, isNotEmpty);
      expect(engine.videoCalls.every((c) => !c.people), isTrue);
      expect(await tracks.checkFor('v2'), isNull);
    },
  );

  test('a fresh video finds its fish and divers in one pass', () async {
    engine.videoPeople = _diver(2000, 6000);

    await service.request(video());

    expect(engine.videoCalls.every((c) => c.animals && c.people), isTrue);
    expect(await tracks.tracksFor('v1'), hasLength(1));
  });

  test('divers-only leaves another device\'s run untouched', () async {
    final mine = await fishOnly();
    final theirs = mine.copyWith(
      analysedBy: () => 'other-device',
      runId: () => 'r-9',
    );
    await identifications.storeRun(theirs, insert: const [], deleteIds: []);
    final stored = (await identifications.runFor('v1'))!;
    engine.videoPeople = _diver(2000, 6000);

    await service.request(video());

    expect(engine.videoCalls.every((c) => !c.animals), isTrue);
    expect(await identifications.runFor('v1'), stored);
    expect((await tracks.checkFor('v1'))!.scanned.isComplete(25000), isTrue);
  });

  test('Analyse again clears and finds divers again', () async {
    engine.videoPeople = _diver(1000, 4000);
    await service.request(video());
    expect((await tracks.tracksFor('v1')).single.startMs, 1000);

    engine.videoPeople = _diver(12000, 15000);
    await service.request(video(), fresh: true);

    final found = await tracks.tracksFor('v1');
    expect(found.map((t) => t.startMs), [12000]);
  });

  test('a run job finds divers in a current video', () async {
    await fishOnly();
    engine.videoPeople = _diver(2000, 6000);

    await service.requestFromRun(
      video(),
      resolveImage: (item) async =>
          IdentificationImage.path('/photos/${item.id}.jpeg'),
      resolveVideo: reader,
    );

    expect(engine.videoCalls.every((c) => !c.animals && c.people), isTrue);
    expect(await tracks.tracksFor('v1'), hasLength(1));
  });

  test('deleted during a divers-only scan leaves no rows', () async {
    await fishOnly();
    engine.videoPeople = _diver(2000, 14000);
    var deleting = false;
    engine.beforeVideoFrame = (ms) {
      if (ms == 12000 && !deleting) {
        deleting = true;
        identifications.deleteForMedia(['v1'], publish: false);
      }
    };

    await service.request(video());

    expect(await tracks.checkFor('v1'), isNull);
    expect(await tracks.tracksFor('v1'), isEmpty);
  });

  test('a scan without divers logs why (issue #5887)', () async {
    installed = pack(people: true, peopleModel: false);
    final lines = <String>[];
    final sub = LoggerService.logStream.listen((e) {
      if (e.message.startsWith('Divers not looked for')) lines.add(e.message);
    });
    addTearDown(sub.cancel);

    await service.request(video());
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(lines, [
      'Divers not looked for in v1: no diver model on this device',
    ]);
  });

  group('diversNeeded', () {
    test('lists photos and videos needing divers', () async {
      engine.analysisPeople = null;
      await service.request(photo('m1'));
      await fishOnly();

      expect(await service.diversNeeded([photo('m1'), video()]), {'m1', 'v1'});

      engine.peopleReply = const PeopleAnalysis(
        imageWidth: 4000,
        imageHeight: 3000,
        people: [],
      );
      await service.request(photo('m1'));
      await service.request(video());
      expect(await service.diversNeeded([photo('m1'), video()]), isEmpty);
    });

    test('leaves out a video scanned from its original, which a run leaves '
        'alone (issue #6158)', () async {
      await fishOnly('v2');
      diverDetectionEnabled = false;
      await service.requestOriginal(
        video(),
        again: false,
        onScreen: true,
        resolveVideo: (item) async => markOriginalReader((await reader(item))!),
      );
      diverDetectionEnabled = true;
      expect(await tracks.checkFor('v1'), isNull);

      expect(await service.diversNeeded([video(), video('v2')]), {'v2'});
    });

    test('leaves out a part scan that may have read an original, made on '
        'this device', () async {
      originalPlayable = true;
      for (final (id, maker) in [
        ('v1', 'this-device'),
        ('v2', 'other-device'),
      ]) {
        await identifications.storeRun(
          MediaIdentificationRun(
            mediaId: id,
            packVersion: '1',
            detectorId: 'det',
            classifierId: 'clf',
            analysedAt: DateTime.utc(2026),
            imageWidth: 0,
            imageHeight: 0,
            detectionCount: 0,
            scannedMs: 1000,
            videoDurationMs: 9000,
            analysedBy: maker,
            runId: 'run-$id',
          ),
          insert: const [],
          deleteIds: const [],
        );
      }
      // One another device made is never carried on, so it mixes nothing.
      expect(await service.diversNeeded([video(), video('v2')]), {'v2'});
    });

    test('is empty without a detector', () async {
      await fishOnly();
      diverDetectionEnabled = false;

      expect(await service.diversNeeded([photo('m1'), video()]), isEmpty);
    });
  });
}
