import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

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
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/services/vision_engine.dart';

import '../../../helpers/temp_dir.dart';
import '../../../helpers/wait_until.dart';
import 'fake_vision_engine.dart';
import 'media_identification_service_fixtures.dart';

/// A video's scan carries on in the background after the diver leaves it
/// (issue #5334): it reads the video only from a copy on this device, waits
/// behind whatever the diver is looking at, and goes before a Find species
/// run's media.
void main() {
  late AppDatabase library;
  late LocalCacheDatabase local;
  late Directory support;
  late MediaIdentificationRepository identifications;
  late FakeEngine engine;
  late MediaIdentificationService service;
  late List<String> storedReads;
  late BackgroundHolds holds;
  var ids = 0;
  var generation = 0;
  var onOpen = true;
  var onDevice = true;
  var foreground = false;
  late List<String> settled;

  Future<VideoFileReader?> storedVideo(MediaItem item) async {
    storedReads.add(item.id);
    if (!onDevice) return null;
    return <T>(Future<T> Function(String path) read) =>
        read('/stored/${item.id}.mp4');
  }

  MediaIdentificationService make({
    bool carryOn = true,
    Duration holdQuiet = Duration.zero,
  }) => MediaIdentificationService(
    engine: engine,
    loadPack: () async => pack(),
    identifications: identifications,
    embeddings: IdentificationEmbeddingRepository(database: local),
    crops: IdentificationCropStore(supportPath: () async => support.path),
    resolveImage: (item) async =>
        IdentificationImage.path('/photos/${item.id}.jpeg'),
    resolveVideo: (item) async =>
        <T>(Future<T> Function(String path) read) =>
            read('/videos/${item.id}.mp4'),
    resolveStoredVideo: carryOn ? storedVideo : null,
    holds: holds,
    isForeground: () => foreground,
    holdQuiet: holdQuiet,
    onItemSettled: (item, _) async => settled.add(item.id),
    taggedSpecies: (_) async => const [],
    enabled: () => onOpen,
    runEnabled: () => true,
    databaseGeneration: () => generation,
    now: () => DateTime.utc(2026, 12, 4),
    newId: () => 'id-${ids++}',
    idleUnload: const Duration(milliseconds: 50),
    firstVideoChunkMs: 10000,
  );

  setUp(() async {
    library = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    local = LocalCacheDatabase(NativeDatabase.memory());
    support = await Directory.systemTemp.createTemp('identification_carry_on');
    identifications = MediaIdentificationRepository(database: library);
    engine = FakeEngine();
    storedReads = [];
    holds = BackgroundHolds();
    ids = 0;
    generation = 0;
    onOpen = true;
    onDevice = true;
    foreground = false;
    settled = [];
    service = make();
  });
  tearDown(() async {
    await service.dispose();
    holds.dispose();
    await library.close();
    await local.close();
    await deleteTempDir(support);
  });

  MediaItem video(String id) => photo(id, type: MediaType.video);

  /// A fish in view from 1 s to 4 s, named in pass 2 of the first chunk.
  void oneFish() {
    engine.videoFrames = {
      for (var ms = 1000; ms < 4000; ms += 250)
        ms: [
          const DetectedBox(
            box: IdentificationBox(x: 0.1, y: 0.4, width: 0.2, height: 0.1),
            score: 0.9,
          ),
        ],
    };
  }

  /// Queues [ids] in the background lane, with no place known.
  void carry(List<String> ids) => service.carryOn([
    for (final id in ids) (item: video(id), location: null),
  ]);

  Future<bool> complete(String id) async =>
      (await identifications.runFor(id))?.scanComplete ?? false;

  /// Opens [id], waits for its first chunk to start, and leaves it while
  /// that chunk is held: the scan stops part-way.
  Future<void> openAndLeave(String id, {bool byHand = false}) async {
    engine.videoGate = Completer<void>();
    final calls = engine.detectCalls.length;
    final viewer = service.request(video(id), byHand: byHand);
    await waitUntil(() async => engine.detectCalls.length > calls);
    expect(service.cancelPending(id), isTrue);
    final gate = engine.videoGate!;
    engine.videoGate = null;
    gate.complete();
    await viewer;
  }

  test('leaving a video mid-scan carries the scan on to the end', () async {
    oneFish();
    await openAndLeave('v1');
    await waitUntil(() async => !service.isBusy('v1'));
    expect(await complete('v1'), isTrue);
    expect(storedReads, ['v1']);
  });

  test(
    'without a stored-video resolver, leaving stops the scan as before',
    () async {
      await service.dispose();
      service = make(carryOn: false);
      oneFish();
      await openAndLeave('v1');
      await waitUntil(() async => !service.isBusy('v1'));
      expect(await complete('v1'), isFalse);
      expect(storedReads, isEmpty);
    },
  );

  test('a video with no copy on this device stays unfinished', () async {
    onDevice = false;
    oneFish();
    await openAndLeave('v1');
    await waitUntil(() async => !service.isBusy('v1'));
    expect(await complete('v1'), isFalse);
    expect(storedReads, ['v1']);
  });

  test('a request that never started is dropped on leaving', () async {
    oneFish();
    engine.videoGate = Completer<void>();
    final first = service.request(video('v1'));
    await waitUntil(() async => engine.detectCalls.length == 1);
    unawaited(service.request(video('v2')));
    expect(service.cancelPending('v2'), isTrue);
    final gate = engine.videoGate!;
    engine.videoGate = null;
    gate.complete();
    await first;
    await waitUntil(() async => !service.isBusy('v1'));
    expect(await identifications.runFor('v2'), isNull);
    expect(service.isBusy('v2'), isFalse);
  });

  test(
    'a scan put back for a pack change carries on when it is left',
    () async {
      oneFish();
      engine.videoGate = Completer<void>();
      final viewer = service.request(video('v1'));
      await waitUntil(() async => engine.detectCalls.length == 1);
      // A pack change puts the started scan back in the viewer's queue.
      final changing = Completer<void>();
      final change = service.changePack(() => changing.future);
      final gate = engine.videoGate!;
      engine.videoGate = null;
      gate.complete();
      await waitUntil(() async => service.progressOf('v1') == null);
      // The diver leaves while it waits there.
      expect(service.cancelPending('v1'), isTrue);
      await viewer;
      changing.complete();
      await change;
      await waitUntil(() async => !service.isBusy('v1'));
      expect(await complete('v1'), isTrue);
      expect(storedReads, ['v1']);
    },
  );

  test('a started scan put back keeps being started when its place '
      'arrives late', () async {
    oneFish();
    engine.videoGate = Completer<void>();
    final viewer = service.request(video('v1'));
    await waitUntil(() async => engine.detectCalls.length == 1);
    final changing = Completer<void>();
    final change = service.changePack(() => changing.future);
    final gate = engine.videoGate!;
    engine.videoGate = null;
    gate.complete();
    await waitUntil(() async => service.progressOf('v1') == null);
    // The dive finished loading: the queued request takes its place.
    unawaited(
      service.request(video('v1'), location: const GeoPoint(20.5, -86.9)),
    );
    expect(service.cancelPending('v1'), isTrue);
    await viewer;
    changing.complete();
    await change;
    await waitUntil(() async => !service.isBusy('v1'));
    expect(storedReads, ['v1']);
    expect(await complete('v1'), isTrue);
  });

  test('a photo the diver opens comes before a carried-on scan', () async {
    oneFish();
    carry(['v1']);
    engine.videoGate = Completer<void>();
    await waitUntil(() async => engine.detectCalls.isNotEmpty);
    final viewer = service.request(photo('p1'));
    final gate = engine.videoGate!;
    engine.videoGate = null;
    gate.complete();
    await viewer;
    expect(engine.analysed, hasLength(1));
    // The video is not done yet: it waited for the photo.
    expect(service.isBusy('v1'), isTrue);
    await waitUntil(() async => !service.isBusy('v1'));
    expect(await complete('v1'), isTrue);
  });

  test('coming back to a queued carry-on runs it as the viewer scan, '
      'once', () async {
    oneFish();
    engine.videoGate = Completer<void>();
    carry(['v1', 'v2']);
    await waitUntil(() async => engine.detectCalls.isNotEmpty);
    final viewer = service.request(video('v2'));
    final gate = engine.videoGate!;
    engine.videoGate = null;
    gate.complete();
    await viewer;
    await waitUntil(() async => !service.isBusy('v1') && !service.isBusy('v2'));
    expect(await complete('v2'), isTrue);
    // v2 was read through the viewer's player, never as a carry-on.
    expect(storedReads.where((id) => id == 'v2'), isEmpty);
  });

  test('a Find species run item waits behind a carried-on scan', () async {
    oneFish();
    engine.videoGate = Completer<void>();
    carry(['v1']);
    await waitUntil(() async => engine.detectCalls.isNotEmpty);
    final run = service.requestFromRun(
      photo('p2'),
      resolveImage: (_) async => const IdentificationImage.path('/run/p2.jpeg'),
      resolveVideo: (_) async => null,
    );
    final gate = engine.videoGate!;
    engine.videoGate = null;
    gate.complete();
    await run;
    expect(await complete('v1'), isTrue);
    expect(
      engine.events.indexOf('analyze:/run/p2.jpeg'),
      greaterThan(engine.events.lastIndexOf('detectVideo:20000')),
    );
  });

  test(
    'identify on opening off still finishes a scan already started',
    () async {
      onOpen = false;
      oneFish();
      await openAndLeave('v1', byHand: true);
      await waitUntil(() async => !service.isBusy('v1'));
      expect(await complete('v1'), isTrue);
    },
  );

  test('another logbook drops queued carry-ons', () async {
    oneFish();
    engine.videoGate = Completer<void>();
    unawaited(service.request(video('v0')));
    await waitUntil(() async => engine.detectCalls.isNotEmpty);
    carry(['v1']);
    generation++;
    final gate = engine.videoGate!;
    engine.videoGate = null;
    gate.complete();
    await waitUntil(() async => !service.isBusy('v1'));
    expect(await identifications.runFor('v1'), isNull);
  });

  test('settle drops a queued carry-on and stops a running one for '
      'good', () async {
    oneFish();
    engine.videoGate = Completer<void>();
    carry(['v1', 'v2']);
    await waitUntil(() async => engine.detectCalls.isNotEmpty);
    await service.settle(['v2']);
    expect(service.isBusy('v2'), isFalse);
    final settling = service.settle(['v1']);
    final gate = engine.videoGate!;
    engine.videoGate = null;
    gate.complete();
    await settling;
    expect(service.isBusy('v1'), isFalse);
    expect(await complete('v1'), isFalse);
  });

  test('a pack change puts a running carry-on back, and it carries on '
      'after', () async {
    oneFish();
    engine.videoGate = Completer<void>();
    carry(['v1']);
    await waitUntil(() async => engine.detectCalls.isNotEmpty);
    final change = service.changePack(() async {});
    final gate = engine.videoGate!;
    engine.videoGate = null;
    gate.complete();
    await change;
    await waitUntil(() async => !service.isBusy('v1'));
    expect(await complete('v1'), isTrue);
  });

  test('carryOn skips media already queued or running', () async {
    oneFish();
    engine.videoGate = Completer<void>();
    carry(['v1']);
    await waitUntil(() async => engine.detectCalls.isNotEmpty);
    carry(['v1']);
    final gate = engine.videoGate!;
    engine.videoGate = null;
    gate.complete();
    await waitUntil(() async => !service.isBusy('v1'));
    expect(storedReads, ['v1']);
  });

  group('holding back (issue #5334)', () {
    test('a hold keeps a carry-on from starting until it is let go', () async {
      oneFish();
      final release = holds.hold();
      carry(['v1']);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(engine.detectCalls, isEmpty);
      expect(service.isBusy('v1'), isTrue);
      release();
      await waitUntil(() async => !service.isBusy('v1'));
      expect(await complete('v1'), isTrue);
    });

    test(
      'a hold mid-scan stops the carry-on, which carries on after',
      () async {
        oneFish();
        engine.videoGate = Completer<void>();
        carry(['v1']);
        await waitUntil(() async => engine.detectCalls.isNotEmpty);
        final release = holds.hold();
        final gate = engine.videoGate!;
        engine.videoGate = null;
        gate.complete();
        await waitUntil(() async => service.progressOf('v1') == null);
        expect(service.isBusy('v1'), isTrue);
        expect(await complete('v1'), isFalse);
        release();
        await waitUntil(() async => !service.isBusy('v1'));
        expect(await complete('v1'), isTrue);
      },
    );

    test('coming back to a running carry-on makes it the viewer scan, '
        'which playing the video does not hold', () async {
      oneFish();
      engine.videoGate = Completer<void>();
      carry(['v1']);
      await waitUntil(() async => engine.detectCalls.isNotEmpty);
      final viewer = service.request(video('v1'));
      // The diver plays the video: that holds background scans only.
      final release = holds.hold();
      addTearDown(release);
      final gate = engine.videoGate!;
      engine.videoGate = null;
      gate.complete();
      await viewer;
      expect(await complete('v1'), isTrue);
      expect(service.isBusy('v1'), isFalse);
    });

    test('leaving again after taking over a running carry-on carries it '
        'on again', () async {
      oneFish();
      engine.videoGate = Completer<void>();
      carry(['v1']);
      await waitUntil(() async => engine.detectCalls.isNotEmpty);
      final viewer = service.request(video('v1'));
      expect(service.cancelPending('v1'), isTrue);
      final gate = engine.videoGate!;
      engine.videoGate = null;
      gate.complete();
      await viewer;
      await waitUntil(() async => !service.isBusy('v1'));
      expect(await complete('v1'), isTrue);
    });

    test('a Find species item is served while carry-ons are held', () async {
      oneFish();
      final release = holds.hold();
      addTearDown(release);
      carry(['v1']);
      final outcome = await service.requestFromRun(
        photo('p2'),
        resolveImage: (_) async =>
            const IdentificationImage.path('/run/p2.jpeg'),
        resolveVideo: (_) async => null,
      );
      expect(outcome, RunItemOutcome.done);
      expect(engine.detectCalls, isEmpty);
    });

    test(
      'in the background a carry-on waits for the app to come back',
      () async {
        oneFish();
        engine.videoFailure = const VisionEngineException(
          VisionEngineException.notForeground,
        );
        carry(['v1']);
        await waitUntil(() async => engine.detectCalls.isNotEmpty);
        await waitUntil(() async => service.progressOf('v1') == null);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(engine.detectCalls, hasLength(1));
        expect(service.isBusy('v1'), isTrue);
        service.appResumed();
        await waitUntil(() async => !service.isBusy('v1'));
        expect(await complete('v1'), isTrue);
      },
    );

    test('a background stop seen once the app is back carries straight '
        'on', () async {
      oneFish();
      foreground = true;
      engine.videoFailure = const VisionEngineException(
        VisionEngineException.notForeground,
      );
      carry(['v1']);
      await waitUntil(() async => !service.isBusy('v1'));
      expect(await complete('v1'), isTrue);
    });

    test('too hot stops carry-ons for the session, not Find species', () async {
      oneFish();
      engine.videoFailure = const VisionEngineException(
        VisionEngineException.tooHot,
      );
      carry(['v1', 'v2']);
      await waitUntil(
        () async => !service.isBusy('v1') && !service.isBusy('v2'),
      );
      expect(engine.detectCalls, hasLength(1));
      expect(await identifications.runFor('v2'), isNull);
      // Nothing more is carried on this session.
      carry(['v2']);
      expect(service.isBusy('v2'), isFalse);
      final outcome = await service.requestFromRun(
        photo('p3'),
        resolveImage: (_) async =>
            const IdentificationImage.path('/run/p3.jpeg'),
        resolveVideo: (_) async => null,
      );
      expect(outcome, RunItemOutcome.done);
    });

    test('live naming holds carry-ons while it lasts', () async {
      expect(await service.liveNaming(), isNotNull);
      expect(holds.held, isTrue);
      service.releaseLiveNaming();
      expect(holds.held, isFalse);
    });
  });

  group('Find species and a carry-on (issue #5334)', () {
    late List<String> runReads;

    Future<RunItemOutcome> fromRun(String id) => service.requestFromRun(
      video(id),
      resolveImage: (_) async => null,
      resolveVideo: (item) async {
        runReads.add(item.id);
        return <T>(Future<T> Function(String path) read) =>
            read('/run/${item.id}.mp4');
      },
    );

    setUp(() => runReads = []);

    test(
      'a run takes over a queued carry-on with its own file rules',
      () async {
        oneFish();
        engine.videoGate = Completer<void>();
        carry(['v1', 'v2']);
        await waitUntil(() async => engine.detectCalls.isNotEmpty);
        final run = fromRun('v2');
        final gate = engine.videoGate!;
        engine.videoGate = null;
        gate.complete();
        expect(await run, RunItemOutcome.done);
        expect(runReads, ['v2']);
        expect(storedReads, ['v1']);
        expect(await complete('v2'), isTrue);
      },
    );

    test('cancelling a run that took over a carry-on hands it back', () async {
      oneFish();
      engine.videoGate = Completer<void>();
      carry(['v1', 'v2']);
      await waitUntil(() async => engine.detectCalls.isNotEmpty);
      final run = fromRun('v2');
      expect(service.cancelRun('v2'), isTrue);
      expect(await run, RunItemOutcome.skipped);
      final gate = engine.videoGate!;
      engine.videoGate = null;
      gate.complete();
      await waitUntil(
        () async => !service.isBusy('v1') && !service.isBusy('v2'),
      );
      expect(runReads, isEmpty);
      expect(storedReads, ['v1', 'v2']);
      expect(await complete('v2'), isTrue);
    });

    test('a run asking for a running carry-on takes it over', () async {
      oneFish();
      engine.videoGate = Completer<void>();
      carry(['v1']);
      await waitUntil(() async => engine.detectCalls.isNotEmpty);
      final run = fromRun('v1');
      final gate = engine.videoGate!;
      engine.videoGate = null;
      gate.complete();
      expect(await run, RunItemOutcome.done);
      expect(runReads, ['v1']);
      expect(await complete('v1'), isTrue);
    });

    test('a run that took over a running carry-on is not held', () async {
      oneFish();
      engine.videoGate = Completer<void>();
      carry(['v1']);
      await waitUntil(() async => engine.detectCalls.isNotEmpty);
      final run = fromRun('v1');
      final release = holds.hold();
      addTearDown(release);
      final gate = engine.videoGate!;
      engine.videoGate = null;
      gate.complete();
      expect(await run, RunItemOutcome.done);
      expect(holds.held, isTrue);
      expect(await complete('v1'), isTrue);
    });

    test(
      'a run joining a carry-on with no copy here reads it itself',
      () async {
        oneFish();
        onDevice = false;
        engine.videoGate = Completer<void>();
        unawaited(service.request(video('v0')));
        await waitUntil(() async => engine.detectCalls.isNotEmpty);
        carry(['v1']);
        final gate = engine.videoGate!;
        engine.videoGate = null;
        gate.complete();
        await waitUntil(() async => storedReads.contains('v1'));
        final outcome = await fromRun('v1');
        expect(outcome, RunItemOutcome.done);
        expect(runReads, ['v1']);
        expect(await complete('v1'), isTrue);
      },
    );
  });

  group('xhigh review (issue #5334)', () {
    test(
      'Analyse again, then leaving, never lets the app tag species',
      () async {
        oneFish();
        engine.videoGate = Completer<void>();
        final viewer = service.request(video('v1'), byHand: true, fresh: true);
        await waitUntil(() async => engine.detectCalls.length == 1);
        expect(service.cancelPending('v1'), isTrue);
        final gate = engine.videoGate!;
        engine.videoGate = null;
        gate.complete();
        await viewer;
        await waitUntil(() async => !service.isBusy('v1'));
        expect(await complete('v1'), isTrue);
        expect(settled, isEmpty);
      },
    );

    test('a carry-on settled for good stays dropped when the background '
        'stops it too', () async {
      oneFish();
      engine.videoGate = Completer<void>();
      carry(['v1']);
      await waitUntil(() async => engine.detectCalls.isNotEmpty);
      final settling = service.settle(['v1']);
      engine.videoFailure = const VisionEngineException(
        VisionEngineException.notForeground,
      );
      final gate = engine.videoGate!;
      engine.videoGate = null;
      gate.complete();
      await settling;
      service.appResumed();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(service.isBusy('v1'), isFalse);
      expect(engine.detectCalls, hasLength(1));
    });

    test('a rejoined carry-on put back still finishes with identify on '
        'opening off', () async {
      onOpen = false;
      oneFish();
      engine.videoGate = Completer<void>();
      final first = service.request(video('v1'), byHand: true);
      await waitUntil(() async => engine.detectCalls.length == 1);
      expect(service.cancelPending('v1'), isTrue);
      final gate1 = engine.videoGate!;
      engine.videoGate = Completer<void>();
      gate1.complete();
      await first;
      // The carry-on has started its own chunk.
      await waitUntil(() async => engine.detectCalls.length == 2);
      final back = service.request(video('v1'));
      final changing = Completer<void>();
      final change = service.changePack(() => changing.future);
      final gate2 = engine.videoGate!;
      engine.videoGate = null;
      gate2.complete();
      await waitUntil(() async => service.progressOf('v1') == null);
      changing.complete();
      await change;
      await back;
      expect(await complete('v1'), isTrue);
    });

    test('carry-ons wait a quiet spell after the last hold ends', () async {
      await service.dispose();
      service = make(holdQuiet: const Duration(milliseconds: 1500));
      oneFish();
      final release = holds.hold();
      carry(['v1']);
      release();
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(storedReads, isEmpty);
      await waitUntil(() async => !service.isBusy('v1'));
      expect(await complete('v1'), isTrue);
    });

    test('a background stop seen in the foreground after progress carries '
        'straight on again', () async {
      foreground = true;
      oneFish();
      final failed = <int>{};
      engine.videoFailureAt = (startMs) => failed.add(startMs)
          ? const VisionEngineException(VisionEngineException.notForeground)
          : null;
      carry(['v1']);
      await waitUntil(() async => !service.isBusy('v1'));
      expect(await complete('v1'), isTrue);
      expect(failed, containsAll(<int>[0, 10000]));
    });
  });

  group('second Copilot review (issue #5334)', () {
    test('media being settled is never carried on', () async {
      oneFish();
      engine.videoGate = Completer<void>();
      unawaited(service.request(video('v0')));
      await waitUntil(() async => engine.detectCalls.isNotEmpty);
      final settling = service.settle(['v0', 'v1']);
      carry(['v1']);
      final gate = engine.videoGate!;
      engine.videoGate = null;
      gate.complete();
      await settling;
      expect(service.isBusy('v1'), isFalse);
      expect(await identifications.runFor('v1'), isNull);
    });

    test(
      'another logbook replaces a queued carry-on of the same media',
      () async {
        oneFish();
        engine.videoGate = Completer<void>();
        unawaited(service.request(video('v0')));
        await waitUntil(() async => engine.detectCalls.isNotEmpty);
        carry(['v1']);
        generation++;
        carry(['v1']);
        expect(service.cancelPending('v0'), isTrue);
        final gate = engine.videoGate!;
        engine.videoGate = null;
        gate.complete();
        await waitUntil(() async => !service.isBusy('v1'));
        expect(await complete('v1'), isTrue);
      },
    );

    test('a queued carry-on the viewer takes over still carries on when '
        'left before it starts', () async {
      oneFish();
      engine.videoGate = Completer<void>();
      unawaited(service.request(video('v0')));
      await waitUntil(() async => engine.detectCalls.isNotEmpty);
      carry(['v1']);
      unawaited(service.request(video('v1')));
      expect(service.cancelPending('v1'), isTrue);
      expect(service.isBusy('v1'), isTrue);
      final gate = engine.videoGate!;
      engine.videoGate = null;
      gate.complete();
      await waitUntil(() async => !service.isBusy('v1'));
      expect(await complete('v1'), isTrue);
    });
  });

  test('Analyse again stays untagged through a viewer takeover and a second '
      'leave (issue #5334)', () async {
    oneFish();
    engine.videoGate = Completer<void>();
    unawaited(service.request(video('v1'), byHand: true, fresh: true));
    await waitUntil(() async => engine.detectCalls.length == 1);
    // The diver moves to v0: v1 carries on in the background, queued.
    unawaited(service.request(video('v0')));
    expect(service.cancelPending('v1'), isTrue);
    final gate1 = engine.videoGate!;
    engine.videoGate = Completer<void>();
    gate1.complete();
    await waitUntil(() async => engine.detectCalls.length == 2);
    // Back on v1 while v0 still runs, then away again before it starts.
    unawaited(service.request(video('v1')));
    expect(service.cancelPending('v1'), isTrue);
    expect(service.cancelPending('v0'), isTrue);
    final gate2 = engine.videoGate!;
    engine.videoGate = null;
    gate2.complete();
    await waitUntil(() async => !service.isBusy('v1') && !service.isBusy('v0'));
    expect(await complete('v1'), isTrue);
    expect(settled, isNot(contains('v1')));
  });
}
