import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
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

/// A record that is slow to write: [onStarted] runs before it is done.
class _SlowRecord extends OriginalScanRecord {
  _SlowRecord(super.prefs);

  void Function()? onStarted;

  @override
  Future<void> started(
    String runId, {
    required bool original,
    bool hasOriginal = false,
  }) async {
    await super.started(runId, original: original, hasOriginal: hasOriginal);
    onStarted?.call();
  }
}

/// A scan reads one version of a server video from start to end, and
/// nothing automatic swaps the original's results for the smaller copy's
/// (issue #6158).
void main() {
  late AppDatabase library;
  late LocalCacheDatabase local;
  late Directory support;
  late MediaIdentificationRepository identifications;
  late FakeEngine engine;
  late _SlowRecord record;
  late int logbook;
  late BackgroundHolds holds;
  late MediaIdentificationService service;

  /// The version each chunk was read from, in order.
  late List<String> reads;

  /// What the player holds, and so what an ordinary scan reads.
  late bool playerHoldsOriginal;
  late bool storedIsOriginal;

  /// Whether the player could open the original of a video before scans
  /// were recorded, as it could a share's.
  late bool originalPlayable;
  late String packVersion;
  late List<String> settled;
  var ids = 0;
  var runs = 0;

  VideoFileReader readerOf({required bool original, String? as}) {
    Future<T?> read<T>(Future<T> Function(String path) use) {
      reads.add(as ?? (original ? 'original' : 'smaller'));
      return use(original ? '/original.mp4' : '/smaller.mp4');
    }

    return original ? markOriginalReader(read) : read;
  }

  Future<VideoFileReader?> theOriginal(MediaItem _) async =>
      readerOf(original: true);
  Future<VideoFileReader?> theSmaller(MediaItem _) async =>
      readerOf(original: false);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    logbook = 0;
    record = _SlowRecord(await SharedPreferences.getInstance());
    library = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    local = LocalCacheDatabase(NativeDatabase.memory());
    support = await Directory.systemTemp.createTemp('identification_original');
    identifications = MediaIdentificationRepository(database: library);
    engine = FakeEngine();
    holds = BackgroundHolds();
    reads = [];
    settled = [];
    playerHoldsOriginal = false;
    storedIsOriginal = false;
    originalPlayable = false;
    packVersion = '2026.11.1';
    ids = 0;
    runs = 0;
    service = MediaIdentificationService(
      engine: engine,
      loadPack: () async => pack(
        version: packVersion,
        detector: packVersion == '2026.11.1' ? 'det-a' : 'det-b',
      ),
      identifications: identifications,
      embeddings: IdentificationEmbeddingRepository(database: local),
      crops: IdentificationCropStore(supportPath: () async => support.path),
      resolveImage: (item) async =>
          IdentificationImage.path('/photos/${item.id}.jpeg'),
      resolveVideo: (_) async => readerOf(original: playerHoldsOriginal),
      resolveStoredVideo: (_) async =>
          readerOf(original: storedIsOriginal, as: 'stored'),
      holds: holds,
      holdQuiet: Duration.zero,
      originalScans: record,
      originalPlayable: (_) => originalPlayable,
      onItemSettled: (item, _) async => settled.add(item.id),
      taggedSpecies: (_) async => const [],
      enabled: () => true,
      databaseGeneration: () => logbook,
      now: () => DateTime.utc(2026, 12, 25),
      newId: () => 'id-${ids++}',
      newRunId: () => 'run-${runs++}',
      idleUnload: const Duration(milliseconds: 50),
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

  Future<void> scanOriginal({bool again = false, bool onScreen = true}) =>
      service.requestOriginal(
        v1,
        again: again,
        onScreen: onScreen,
        resolveVideo: theOriginal,
      );

  Future<({String? runId, bool complete, List<String> rows})> stored() async {
    final run = await identifications.runFor('v1');
    return (
      runId: run?.runId,
      complete: run?.scanComplete ?? false,
      rows: [for (final i in await identifications.forMedia('v1')) i.id],
    );
  }

  /// Starts [ask], holds its first chunk, and runs [during] before the
  /// chunk goes on.
  Future<void> partWay(
    Future<void> Function() ask,
    FutureOr<void> Function() during,
  ) async {
    final gate = engine.videoGate = Completer<void>();
    final calls = engine.detectCalls.length;
    final asked = ask();
    await waitUntil(() async => engine.detectCalls.length > calls);
    await during();
    engine.videoGate = null;
    gate.complete();
    await asked;
  }

  /// A scan stopped after its first chunk, and not carried on.
  Future<void> leavePartWay(Future<void> Function() ask) async {
    final held = holds.hold();
    await partWay(ask, () => service.cancelPending('v1'));
    await waitUntil(() async => service.progressOf('v1') == null);
    await service.settle(['v1']);
    held();
    expect((await stored()).complete, isFalse);
    expect((await stored()).runId, isNotNull);
    reads.clear();
  }

  group('a scan that starts over', () {
    test('records what it read, and forgets the scan it replaced', () async {
      await scanOriginal();
      expect(reads.toSet(), {'original'});
      expect(record.contains('run-0'), isTrue);
      expect((await stored()).complete, isTrue);

      await service.request(
        v1,
        byHand: true,
        fresh: true,
        resolveVideo: theSmaller,
      );
      expect((await stored()).runId, 'run-1');
      expect(record.contains('run-0'), isFalse);
      expect(record.contains('run-1'), isFalse);
    });

    test('stores nothing in a logbook opened while it was being '
        'recorded', () async {
      record.onStarted = () => logbook++;
      await scanOriginal();
      expect((await stored()).runId, isNull);
      expect(record.contains('run-0'), isFalse);
    });

    test('counts as one of the original when the file played is', () async {
      playerHoldsOriginal = true;
      await service.request(v1);
      expect(record.contains((await stored()).runId), isTrue);
    });
  });

  group('requestOriginal', () {
    test('a video never scanned starts as an ordinary Analyse', () async {
      await scanOriginal();
      // Ordinary: it settles, which a scan asked for again does not.
      expect(settled, ['v1']);
    });

    test('starts over a finished scan of the smaller copy', () async {
      await service.request(v1);
      settled.clear();
      reads.clear();
      await scanOriginal();
      expect((await stored()).runId, 'run-1');
      expect(reads.toSet(), {'original'});
      expect(settled, isEmpty);
    });

    test('carries on a part scan of the original', () async {
      await leavePartWay(scanOriginal);
      await scanOriginal();
      expect((await stored()).runId, 'run-0');
      expect((await stored()).complete, isTrue);
      expect(reads.toSet(), {'original'});
    });

    test('starts a finished scan of the original over when asked to '
        'again', () async {
      await scanOriginal();
      await scanOriginal(again: true);
      expect((await stored()).runId, 'run-1');
      expect(record.contains('run-1'), isTrue);
    });

    test('coming back to it part way takes up the scan under way', () async {
      late Future<void> back;
      await partWay(scanOriginal, () {
        expect(service.scansOriginal('v1'), isTrue);
        service.cancelPending('v1');
        back = scanOriginal();
      });
      // Not cut short, and not scanned a second time.
      expect((await stored()).complete, isTrue);
      final chunks = reads.length;
      await back;
      await waitUntil(() async => !service.isBusy('v1'));
      expect(reads, hasLength(chunks));
      expect((await stored()).runId, 'run-0');
      expect(service.scansOriginal('v1'), isFalse);
    });

    test('is answered at once, unscanned, when the device is too warm to '
        'scan off screen', () async {
      engine.videoFailure = const VisionEngineException(
        VisionEngineException.tooHot,
      );
      service.carryOn([
        (item: photo('v0', type: MediaType.video), location: null),
      ]);
      await waitUntil(() async => !service.isBusy('v0'));
      engine.videoFailure = null;
      reads.clear();

      await scanOriginal(onScreen: false).timeout(const Duration(seconds: 5));
      expect(service.isBusy('v1'), isFalse);
      expect(reads, isEmpty);
      // One the diver is looking at still is.
      await scanOriginal();
      expect((await stored()).complete, isTrue);
    });
  });

  group('an original this device cannot decode', () {
    setUp(
      () =>
          engine.videoFailureAt = (_) =>
              const VisionEngineException(VisionEngineException.decodeFailed),
    );

    test('leaves the video as the smaller copy left it', () async {
      engine.videoFailureAt = null;
      await service.request(v1);
      final before = await stored();
      expect(before.rows, isNotEmpty);
      engine.videoFailureAt = (_) =>
          const VisionEngineException(VisionEngineException.decodeFailed);
      for (final again in [false, true]) {
        await scanOriginal(again: again);
        final after = await stored();
        expect(after.runId, before.runId);
        expect(after.rows, before.rows);
        expect(after.complete, isTrue);
        expect(service.originalUnreadable('v1'), isTrue);
      }
    });

    test('stores nothing of a video never scanned, whose smaller copy is '
        'scanned when it is next opened', () async {
      await scanOriginal();
      expect((await stored()).runId, isNull);
      expect(service.isBusy('v1'), isFalse);
      engine.videoFailureAt = null;
      reads.clear();
      await service.request(v1);
      expect(reads.toSet(), {'smaller'});
      expect((await stored()).complete, isTrue);
    });

    test('is tried again when asked for again', () async {
      await scanOriginal();
      engine.videoFailureAt = null;
      await scanOriginal();
      expect(service.originalUnreadable('v1'), isFalse);
      expect((await stored()).complete, isTrue);
    });
  });

  test('an original asked for as the app goes to the background is scanned '
      'when the diver comes back', () async {
    engine.videoFailureAt = (_) =>
        const VisionEngineException(VisionEngineException.notForeground);
    await scanOriginal();
    expect(service.originalUnreadable('v1'), isFalse);
    expect((await stored()).runId, 'run-0');
    engine.videoFailureAt = null;
    storedIsOriginal = true;
    await service.request(v1);
    expect((await stored()).runId, 'run-0');
    expect((await stored()).complete, isTrue);
  });

  group('the smaller copy picked by name while the video is scanned', () {
    Future<void> pickSmallerDuring(Future<void> Function() scan) async {
      late Future<void> picked;
      await partWay(scan, () {
        // Not waited for here: the scan is still held.
        picked = service.request(v1, byHand: true, resolveVideo: theSmaller);
      });
      await picked;
    }

    test('from the original the player holds is read in its place', () async {
      playerHoldsOriginal = true;
      await pickSmallerDuring(() => service.request(v1));
      expect((await stored()).runId, 'run-1');
      expect((await stored()).complete, isTrue);
      expect(reads.last, 'smaller');
      expect(record.contains('run-1'), isFalse);
      // The scan of the original gives way rather than run to its end.
      expect(reads.where((r) => r == 'original').length, lessThan(3));
    });

    test('from an original downloaded for it too', () async {
      await pickSmallerDuring(scanOriginal);
      expect((await stored()).runId, 'run-1');
      expect(reads.last, 'smaller');
    });

    test('from the smaller copy already joins that scan', () async {
      await pickSmallerDuring(() => service.request(v1));
      expect((await stored()).runId, 'run-0');
      expect((await stored()).complete, isTrue);
      expect(settled, ['v1']);
    });
  });

  group('a part scan is left alone', () {
    test('of the original, when an opening would read the smaller '
        'copy', () async {
      await leavePartWay(scanOriginal);
      final before = await stored();
      await service.request(v1);
      expect(reads, isEmpty);
      expect((await stored()).rows, before.rows);
      expect((await stored()).runId, before.runId);
    });

    test('of the smaller copy, when an opening would read the '
        'original', () async {
      await leavePartWay(() => service.request(v1));
      playerHoldsOriginal = true;
      await service.request(v1);
      expect(reads, isEmpty);
      expect((await stored()).complete, isFalse);
    });

    test('unless the diver asks for the other version, which starts '
        'over', () async {
      await leavePartWay(() => service.request(v1));
      playerHoldsOriginal = true;
      await service.request(v1, byHand: true);
      expect(reads.toSet(), {'original'});
      expect((await stored()).runId, 'run-1');
      expect(record.contains('run-1'), isTrue);
    });

    test('by a scan carried on from another version', () async {
      await leavePartWay(scanOriginal);
      service.carryOn([(item: v1, location: null)]);
      await waitUntil(() async => !service.isBusy('v1'));
      expect(reads, isEmpty);
      expect((await stored()).complete, isFalse);
    });

    test('but carries on from the original when that is what is '
        'here', () async {
      await leavePartWay(scanOriginal);
      storedIsOriginal = true;
      service.carryOn([(item: v1, location: null)]);
      await waitUntil(() async => !service.isBusy('v1'));
      expect(reads.toSet(), {'stored'});
      expect((await stored()).complete, isTrue);
    });
  });

  group('a scan of the original cut short by the app going to the '
      'background', () {
    Future<void> cutShort() async {
      engine.videoFailureAt = (startMs) => startMs > 0
          ? const VisionEngineException(VisionEngineException.notForeground)
          : null;
      await scanOriginal();
      engine.videoFailureAt = null;
      expect((await stored()).complete, isFalse);
      expect((await stored()).runId, 'run-0');
      reads.clear();
    }

    test('carries on when the diver comes back to it, as a scan of the '
        'original', () async {
      await cutShort();
      storedIsOriginal = true;
      await partWay(
        () => service.request(v1),
        () => expect(service.scansOriginal('v1'), isTrue),
      );
      expect(reads.toSet(), {'stored'});
      expect((await stored()).runId, 'run-0');
      expect((await stored()).complete, isTrue);
      expect(service.scansOriginal('v1'), isFalse);
    });

    test('goes on in the background from the original when left '
        'again', () async {
      await cutShort();
      storedIsOriginal = true;
      await partWay(
        () => service.request(v1),
        () => service.cancelPending('v1'),
      );
      await waitUntil(() async => !service.isBusy('v1'));
      expect(reads.toSet(), {'stored'});
      expect((await stored()).runId, 'run-0');
      expect((await stored()).complete, isTrue);
    });

    test('stays as it is once the original is gone', () async {
      await cutShort();
      await service.request(v1);
      expect(reads, isEmpty);
      expect((await stored()).complete, isFalse);
    });
  });

  group('a part scan from before scans were recorded, which may have read '
      'the original', () {
    setUp(() async {
      originalPlayable = true;
      await leavePartWay(() => service.request(v1));
      await record.replaced('run-0');
    });

    test('is not carried on, on screen or in the background', () async {
      final before = await stored();
      await service.request(v1);
      service.carryOn([(item: v1, location: null)]);
      await waitUntil(() async => !service.isBusy('v1'));
      expect(reads, isEmpty);
      expect((await stored()).rows, before.rows);
      expect((await stored()).complete, isFalse);
    });

    test('is nothing to do for a Find species run, which leaves it '
        'alone', () async {
      expect(
        await service.requestFromRun(
          v1,
          resolveImage: (_) async => null,
          resolveVideo: theSmaller,
        ),
        RunItemOutcome.skipped,
      );
      expect(reads, isEmpty);
      Future<Set<String>> current({required bool originalsAsDone}) =>
          service.upToDate(
            [v1],
            manifest: pack().pack.manifest,
            locationOf: (_) => null,
            originalsAsDone: originalsAsDone,
          );
      expect(await current(originalsAsDone: true), {'v1'});
      expect(await current(originalsAsDone: false), isEmpty);
    });

    test('starts over when the diver taps Analyse', () async {
      await service.request(v1, byHand: true);
      expect(reads.toSet(), {'smaller'});
      expect((await stored()).runId, 'run-1');
      expect((await stored()).complete, isTrue);
    });
  });

  test('a recorded part scan of a video whose original can be played still '
      'carries on', () async {
    originalPlayable = true;
    await leavePartWay(() => service.request(v1));
    await service.request(v1);
    expect(reads.toSet(), {'smaller'});
    expect((await stored()).runId, 'run-0');
    expect((await stored()).complete, isTrue);
  });

  group('new models', () {
    test('no opening scans an original again', () async {
      await scanOriginal();
      final before = await stored();
      packVersion = '2027.1.1';
      await service.packChanged();
      reads.clear();
      await service.request(v1);
      expect(reads, isEmpty);
      expect((await stored()).runId, before.runId);
      expect((await stored()).rows, before.rows);
    });

    test('the diver can', () async {
      await scanOriginal();
      packVersion = '2027.1.1';
      await service.packChanged();
      await service.request(v1, byHand: true, resolveVideo: theSmaller);
      expect((await stored()).runId, 'run-1');
      expect(record.contains('run-1'), isFalse);
    });

    test('the original asked for again is still scanned once the diver has '
        'left', () async {
      await scanOriginal();
      packVersion = '2027.1.1';
      await service.packChanged();
      final calls = engine.detectCalls.length;
      final gate = engine.videoGate = Completer<void>();
      unawaited(service.request(photo('v0', type: MediaType.video)));
      await waitUntil(() async => engine.detectCalls.length > calls);
      final original = scanOriginal();
      expect(service.cancelPending('v1'), isTrue);
      engine.videoGate = null;
      gate.complete();
      await original;
      await waitUntil(() async => !service.isBusy('v1'));
      expect((await identifications.runFor('v1'))?.packVersion, '2027.1.1');
      expect(record.contains((await stored()).runId), isTrue);
    });

    test('the smaller copy is scanned again on opening, as before', () async {
      await service.request(v1);
      packVersion = '2027.1.1';
      await service.packChanged();
      await service.request(v1);
      expect((await stored()).runId, 'run-1');
    });
  });

  test('the smaller copy picked by name is read though the original only '
      'needed new names', () async {
    await scanOriginal();
    reads.clear();
    await service.request(
      v1,
      location: const GeoPoint(12.1, -68.3),
      byHand: true,
      resolveVideo: theSmaller,
    );
    expect(reads.toSet(), {'smaller'});
    expect((await stored()).runId, 'run-1');
    expect(record.contains('run-1'), isFalse);
  });

  group('a Find species run', () {
    Future<RunItemOutcome> run({bool fresh = false}) => service.requestFromRun(
      v1,
      resolveImage: (_) async => null,
      resolveVideo: theSmaller,
      fresh: fresh,
    );

    test('leaves a video scanned from the original alone, asked for again '
        'or not', () async {
      await scanOriginal();
      reads.clear();
      expect(await run(), RunItemOutcome.done);
      expect(await run(fresh: true), RunItemOutcome.done);
      expect(reads, isEmpty);
      expect((await stored()).runId, 'run-0');
    });

    test('hands back the scan it took over', () async {
      await leavePartWay(scanOriginal);
      storedIsOriginal = true;
      final held = holds.hold();
      service.carryOn([(item: v1, location: null)]);
      expect(await run(), RunItemOutcome.done);
      expect(reads, isEmpty);
      expect(service.isBusy('v1'), isTrue);
      held();
      await waitUntil(() async => !service.isBusy('v1'));
      expect((await stored()).complete, isTrue);
      expect(reads.toSet(), {'stored'});
    });

    test('does not take the place of an original waiting its turn', () async {
      final held = holds.hold();
      final original = scanOriginal(onScreen: false);
      // Nothing looked at it yet, so the run does not count it.
      expect(await run(), RunItemOutcome.skipped);
      expect(reads, isEmpty);
      held();
      await original;
      expect(reads.toSet(), {'original'});
      expect((await stored()).complete, isTrue);
    });
  });

  group('a run that reaches only the original of a video part scanned from '
      'the smaller copy', () {
    Future<RunItemOutcome> run() => service.requestFromRun(
      v1,
      resolveImage: (_) async => null,
      resolveVideo: theOriginal,
    );

    test('has not checked it', () async {
      await leavePartWay(() => service.request(v1));
      expect(await run(), RunItemOutcome.skipped);
    });

    test('hands back the scan it took over', () async {
      await leavePartWay(() => service.request(v1));
      final held = holds.hold();
      service.carryOn([(item: v1, location: null)]);
      reads.clear();
      expect(await run(), RunItemOutcome.skipped);
      expect((await stored()).complete, isFalse);
      held();
      await waitUntil(() async => (await stored()).complete);
      expect(reads.toSet(), {'stored'});
    });
  });

  test('a run stopped for an original has not checked the video', () async {
    late RunItemOutcome outcome;
    await partWay(
      () async => outcome = await service.requestFromRun(
        v1,
        resolveImage: (_) async => null,
        resolveVideo: theSmaller,
      ),
      () => service.awaitOriginal('v1'),
    );
    expect(outcome, RunItemOutcome.skipped);
  });

  group('while the original is on its way', () {
    test('a scan nobody asked for stops, and is not carried on', () async {
      await partWay(
        () => service.request(v1),
        () => service.awaitOriginal('v1'),
      );
      await waitUntil(() async => !service.isBusy('v1'));
      expect(reads, ['smaller']);
      expect((await stored()).complete, isFalse);
    });

    test('an opening scans nothing, until it is given up', () async {
      service.awaitOriginal('v1');
      await service.request(v1);
      expect(reads, isEmpty);
      expect(service.isBusy('v1'), isFalse);
      service.originalAbandoned('v1');
      await service.request(v1);
      expect(reads, isNotEmpty);
      expect((await stored()).complete, isTrue);
    });

    test('coming back to a scan being stopped does not revive it', () async {
      late Future<void> back;
      await partWay(() => service.request(v1), () {
        service.awaitOriginal('v1');
        back = service.request(v1);
      });
      await back;
      expect(reads, ['smaller']);
    });

    test('a scan of the smaller copy asked for by name goes ahead', () async {
      service.awaitOriginal('v1');
      await service.request(v1, byHand: true, resolveVideo: theSmaller);
      expect((await stored()).complete, isTrue);
    });
  });

  group('off screen', () {
    test('the scan waits for what the diver is using', () async {
      final held = holds.hold();
      final original = scanOriginal(onScreen: false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(reads, isEmpty);
      expect(service.isBusy('v1'), isTrue);
      held();
      await original;
      expect((await stored()).complete, isTrue);
    });

    test('opening the video takes it up at once, still from the '
        'original', () async {
      await service.request(v1);
      reads.clear();
      final held = holds.hold();
      unawaited(scanOriginal(onScreen: false));
      await service.request(v1);
      held();
      expect(reads.toSet(), {'original'});
      // Still starting over the smaller copy's scan.
      expect((await stored()).runId, 'run-1');
      expect((await stored()).complete, isTrue);
    });
  });

  group('leaving the video', () {
    test('carries on from the original', () async {
      await partWay(scanOriginal, () => service.cancelPending('v1'));
      await waitUntil(() async => !service.isBusy('v1'));
      expect(reads.toSet(), {'original'});
      expect((await stored()).complete, isTrue);
    });

    test('before its scan began still scans it', () async {
      final gate = engine.videoGate = Completer<void>();
      unawaited(service.request(photo('v0', type: MediaType.video)));
      await waitUntil(() async => engine.detectCalls.isNotEmpty);
      final original = scanOriginal();
      expect(service.cancelPending('v1'), isTrue);
      engine.videoGate = null;
      gate.complete();
      await original;
      await waitUntil(() async => !service.isBusy('v1'));
      expect((await stored()).complete, isTrue);
      expect(record.contains((await stored()).runId), isTrue);
    });
  });

  test('its file is free once nothing scans it, on screen or not', () async {
    var over = false;
    await partWay(scanOriginal, () {
      service.cancelPending('v1');
      unawaited(service.originalScanOver('v1').then((_) => over = true));
    });
    // Its caller is answered when the diver leaves; the scan goes on.
    expect(over, isFalse);
    await waitUntil(() async => over);
    expect((await stored()).complete, isTrue);
  });

  test('nobody waits for the scan of a service that closed', () async {
    final held = holds.hold();
    unawaited(scanOriginal(onScreen: false));
    final over = service.originalScanOver('v1');
    await service.dispose();
    await over.timeout(const Duration(seconds: 5));
    held();
  });

  test('a run has nothing to do on a video scanned from the original, and '
      'its menu can still say it is outdated', () async {
    await leavePartWay(scanOriginal);
    final manifest = pack(version: '2027.1.1', detector: 'det-b').pack.manifest;
    Future<Set<String>> current({required bool originalsAsDone}) =>
        service.upToDate(
          [v1],
          manifest: manifest,
          locationOf: (_) => null,
          originalsAsDone: originalsAsDone,
        );
    expect(await current(originalsAsDone: true), {'v1'});
    expect(await current(originalsAsDone: false), isEmpty);
  });
}
