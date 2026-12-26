import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/repositories/diver_track_repository.dart';
import 'package:submersion/features/species_id/data/repositories/identification_embedding_repository.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/background_holds.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/original_scan_record.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/services/vision_engine.dart';

import '../../../helpers/temp_dir.dart';
import '../../../helpers/wait_until.dart';
import 'fake_vision_engine.dart';
import 'media_identification_service_fixtures.dart';

/// Records which videos' divers were forgotten.
class _Tracks extends DiverTrackRepository {
  _Tracks(LocalCacheDatabase database) : super(database: database);

  final cleared = <String>[];

  @override
  Future<void> clear(String mediaId) {
    cleared.add(mediaId);
    return super.clear(mediaId);
  }
}

/// A scan that starts over takes the place of what is stored only once it
/// can begin (issue #6158).
void main() {
  late AppDatabase library;
  late LocalCacheDatabase local;
  late Directory support;
  late MediaIdentificationRepository identifications;
  late _Tracks tracks;
  late FakeEngine engine;
  late OriginalScanRecord record;
  late BackgroundHolds holds;
  late MediaIdentificationService service;
  late int logbook;

  /// What the player holds, and so what an ordinary scan reads.
  late bool playerHoldsOriginal;
  var ids = 0;
  var runs = 0;

  Future<T?> smaller<T>(Future<T> Function(String path) read) =>
      read('/smaller.mp4');
  Future<T?> whole<T>(Future<T> Function(String path) read) =>
      read('/original.mp4');
  Future<VideoFileReader?> theOriginal(MediaItem _) async =>
      markOriginalReader(whole);

  setUp(() async {
    library = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    local = LocalCacheDatabase(NativeDatabase.memory());
    support = await Directory.systemTemp.createTemp('identification_over_');
    identifications = MediaIdentificationRepository(database: library);
    tracks = _Tracks(local);
    engine = FakeEngine();
    record = OriginalScanRecord.unstored();
    holds = BackgroundHolds();
    logbook = 0;
    playerHoldsOriginal = false;
    ids = 0;
    runs = 0;
    service = MediaIdentificationService(
      engine: engine,
      loadPack: () async => pack(),
      identifications: identifications,
      embeddings: IdentificationEmbeddingRepository(database: local),
      crops: IdentificationCropStore(supportPath: () async => support.path),
      diverTracks: tracks,
      resolveImage: (_) async => null,
      resolveVideo: (_) async =>
          playerHoldsOriginal ? markOriginalReader(whole) : smaller,
      resolveStoredVideo: (_) async => null,
      holds: holds,
      holdQuiet: Duration.zero,
      originalScans: record,
      taggedSpecies: (_) async => const [],
      enabled: () => true,
      databaseGeneration: () => logbook,
      now: () => DateTime.utc(2026, 12, 25),
      newId: () => 'id-${ids++}',
      newRunId: () => 'run-${runs++}',
      firstVideoChunkMs: 10000,
    );
    // A fish in view from 1 s to 4 s.
    engine.videoFrames = {
      for (var ms = 1000; ms < 4000; ms += 250)
        ms: [
          const DetectedBox(
            box: IdentificationBox(x: 0.1, y: 0.4, width: 0.2, height: 0.1),
            score: 0.9,
          ),
        ],
    };
  });
  tearDown(() async {
    await service.dispose();
    holds.dispose();
    await library.close();
    await local.close();
    await deleteTempDir(support);
  });

  final v1 = photo('v1', type: MediaType.video);

  Future<({String? runId, List<String> rows})> stored() async => (
    runId: (await identifications.runFor('v1'))?.runId,
    rows: [for (final i in await identifications.forMedia('v1')) i.id],
  );

  /// The video analysed in full from what the player holds.
  Future<({String? runId, List<String> rows})> analysed() async {
    await service.request(v1);
    final now = await stored();
    expect(now.runId, 'run-0');
    expect(now.rows, isNotEmpty);
    tracks.cleared.clear();
    return now;
  }

  Future<void> scanOriginal({bool onScreen = true}) => service.requestOriginal(
    v1,
    again: true,
    onScreen: onScreen,
    resolveVideo: theOriginal,
  );

  group('the smaller copy asked for again', () {
    /// Read through a download that [comes], or not.
    Future<void> scanSmaller({
      required bool comes,
      FutureOr<void> Function()? meanwhile,
    }) => service.request(
      v1,
      byHand: true,
      fresh: true,
      resolveVideo: (_) async =>
          <T>(Future<T> Function(String path) read) async {
            await meanwhile?.call();
            return comes ? await read('/smaller.mp4') : null;
          },
    );

    test('leaves the video as it was when it cannot be downloaded', () async {
      final before = await analysed();
      await scanSmaller(comes: false);
      final after = await stored();
      expect(after.runId, before.runId);
      expect(after.rows, before.rows);
      expect(tracks.cleared, isEmpty);
      expect(service.isBusy('v1'), isFalse);
    });

    test('keeps what is stored until it is here', () async {
      final before = await analysed();
      final seen = <String?>[];
      await scanSmaller(
        comes: true,
        meanwhile: () async => seen.add((await stored()).runId),
      );
      expect(seen.first, before.runId);
      expect((await stored()).runId, 'run-1');
    });

    test('clears nothing in a logbook opened while it downloaded', () async {
      await analysed();
      await scanSmaller(comes: true, meanwhile: () => logbook++);
      expect(tracks.cleared, isEmpty);
      expect((await stored()).runId, 'run-0');
    });
  });

  group('an original refused before its scan began', () {
    void refuse(String code) =>
        engine.videoFailureAt = (_) => VisionEngineException(code);

    test('with the app away keeps the results, and is scanned when the app '
        'is back', () async {
      final before = await analysed();
      refuse(VisionEngineException.notForeground);
      await scanOriginal();
      expect((await stored()).runId, before.runId);
      expect((await stored()).rows, before.rows);
      expect(service.scansOriginal('v1'), isTrue);

      engine.videoFailureAt = null;
      service.appResumed();
      await waitUntil(() async => !service.isBusy('v1'));
      expect((await stored()).runId, 'run-1');
      expect(record.contains('run-1'), isTrue);
    });

    test('is taken up by the viewer the diver comes back to', () async {
      await analysed();
      refuse(VisionEngineException.notForeground);
      await scanOriginal();
      engine.videoFailureAt = null;
      await service.request(v1);
      expect((await stored()).runId, 'run-1');
      expect(record.contains('run-1'), isTrue);
      expect((await identifications.runFor('v1'))!.scanComplete, isTrue);
    });

    test('off screen too', () async {
      final before = await analysed();
      refuse(VisionEngineException.notForeground);
      unawaited(scanOriginal(onScreen: false));
      await waitUntil(() async => engine.detectCalls.length > 1);
      await pumpEventQueue();
      expect((await stored()).runId, before.runId);
      expect(service.scansOriginal('v1'), isTrue);
      engine.videoFailureAt = null;
      service.appResumed();
      await waitUntil(() async => !service.isBusy('v1'));
      expect((await stored()).runId, 'run-1');
    });

    test('that the player holds waits as well', () async {
      playerHoldsOriginal = true;
      final before = await analysed();
      refuse(VisionEngineException.notForeground);
      await service.request(v1, byHand: true, fresh: true);
      expect((await stored()).runId, before.runId);
      engine.videoFailureAt = null;
      await service.request(v1);
      expect((await stored()).runId, 'run-1');
      expect(record.contains('run-1'), isTrue);
    });

    test('gives way to the smaller copy asked for meanwhile', () async {
      await analysed();
      late Future<void> picked;
      engine.videoFailureAt = (_) {
        engine.videoFailureAt = null;
        picked = service.request(
          v1,
          byHand: true,
          fresh: true,
          resolveVideo: (_) async => smaller,
        );
        return const VisionEngineException(VisionEngineException.notForeground);
      };
      await scanOriginal();
      await picked;
      expect(service.isBusy('v1'), isFalse);
      service.appResumed();
      await pumpEventQueue();
      expect(service.isBusy('v1'), isFalse);
      expect((await stored()).runId, 'run-1');
      expect(record.contains('run-1'), isFalse);
    });

    test('by a device too warm keeps the results', () async {
      final before = await analysed();
      refuse(VisionEngineException.tooHot);
      await scanOriginal();
      expect((await stored()).runId, before.runId);
      expect((await stored()).rows, before.rows);
      expect(service.isBusy('v1'), isFalse);
      expect(service.originalUnreadable('v1'), isFalse);
    });
  });

  test('an original found unreadable is forgotten once the diver asks for '
      'the video again', () async {
    playerHoldsOriginal = true;
    engine.videoFailureAt = (_) =>
        const VisionEngineException(VisionEngineException.decodeFailed);
    await service.request(v1, byHand: true);
    expect(service.originalUnreadable('v1'), isTrue);
    playerHoldsOriginal = false;
    engine.videoFailureAt = null;
    await service.request(v1, byHand: true);
    expect(service.originalUnreadable('v1'), isFalse);
  });

  test('the scan of an original is over though a run waits for the same '
      'video', () async {
    final gate = engine.videoGate = Completer<void>();
    unawaited(scanOriginal(onScreen: false));
    await waitUntil(() async => engine.detectCalls.isNotEmpty);
    final run = service.requestFromRun(
      v1,
      resolveImage: (_) async => null,
      resolveVideo: (_) async => smaller,
    );
    // Another original has its turn before the run, and takes long.
    final other = Completer<void>();
    var otherBegan = false;
    unawaited(
      service.requestOriginal(
        photo('v2', type: MediaType.video),
        again: false,
        onScreen: false,
        resolveVideo: (item) async {
          otherBegan = true;
          await other.future;
          return theOriginal(item);
        },
      ),
    );
    var over = false;
    unawaited(service.originalScanOver('v1').then((_) => over = true));
    await pumpEventQueue();
    expect(over, isFalse);

    engine.videoGate = null;
    gate.complete();
    await waitUntil(() async => otherBegan);
    await pumpEventQueue();
    expect(over, isTrue);
    other.complete();
    expect(await run, RunItemOutcome.done);
  });
}
