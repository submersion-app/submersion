import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/data/repositories/identification_embedding_repository.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';

import '../../../helpers/temp_dir.dart';
import 'fake_vision_engine.dart';
import 'media_identification_service_fixtures.dart';

/// A timer that ends only when the test says so. On the real clock, a busy
/// machine used up the wait while a photo's crops were still being saved.
class _HeldTimer implements Timer {
  _HeldTimer(this._callback);

  void Function()? _callback;

  @override
  bool get isActive => _callback != null;

  @override
  int get tick => 0;

  @override
  void cancel() => _callback = null;

  /// Ends the wait. Does nothing once cancelled, as a real one would.
  void fire() {
    final callback = _callback;
    _callback = null;
    callback?.call();
  }
}

/// A run's next photo is prepared while the one before it is analysed
/// (issue #6264).
void main() {
  const aheadKeptFor = Duration(seconds: 10);

  late AppDatabase library;
  late LocalCacheDatabase local;
  late Directory support;
  late FakeEngine engine;
  late LoadedPack installed;
  late int generation;
  late DateTime clock;
  late List<String> resolved;
  late Set<String> away;
  late Map<String, Object> resolveFailure;
  late MediaIdentificationService service;

  /// Each wait for a prepared photo's turn, in order.
  late List<_HeldTimer> waits;

  Future<IdentificationImage?> runImage(MediaItem item) async {
    resolved.add(item.id);
    final failure = resolveFailure.remove(item.id);
    if (failure != null) throw failure;
    return IdentificationImage.path('/run/${item.id}.jpeg');
  }

  /// Runs [body] with the waits for a photo's turn held in [waits]; every
  /// other timer is real, and so is the saving of the crops.
  T holdingWaits<T>(T Function() body) => runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, duration, callback) {
        if (duration != aheadKeptFor) {
          return parent.createTimer(zone, duration, callback);
        }
        final wait = _HeldTimer(callback);
        waits.add(wait);
        return wait;
      },
    ),
  );

  MediaIdentificationService serviceOver(FakeEngine engine) {
    var ids = 0;
    return MediaIdentificationService(
      engine: engine,
      loadPack: () async => installed,
      identifications: MediaIdentificationRepository(database: library),
      embeddings: IdentificationEmbeddingRepository(database: local),
      crops: IdentificationCropStore(supportPath: () async => support.path),
      resolveImage: (item) async =>
          IdentificationImage.path('/viewer/${item.id}.jpeg'),
      taggedSpecies: (_) async => const [],
      enabled: () => true,
      databaseGeneration: () => generation,
      now: () => clock,
      aheadKeptFor: aheadKeptFor,
      newId: () => 'id-${ids++}',
    );
  }

  /// Asks for [id] as a run does, with [next] the photo after it.
  Future<RunItemOutcome> ask(String id, {String? next, bool fresh = false}) {
    service.photoUpNext(
      asked: photo(id),
      next: next == null ? null : photo(next),
      fresh: fresh,
      readHere: (item) async =>
          away.contains(item.id) ? null : await runImage(item),
    );
    return holdingWaits(
      () => service.requestFromRun(
        photo(id),
        resolveImage: runImage,
        resolveVideo: (_) async => null,
        fresh: fresh,
      ),
    );
  }

  void over() => service.photoUpNext(
    asked: null,
    next: null,
    fresh: false,
    readHere: runImage,
  );

  setUp(() async {
    library = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    local = LocalCacheDatabase(NativeDatabase.memory());
    support = await Directory.systemTemp.createTemp('identification_ahead');
    engine = FakeAheadEngine();
    installed = pack();
    generation = 0;
    clock = DateTime.utc(2026, 12, 28);
    resolved = [];
    away = {};
    resolveFailure = {};
    waits = [];
    service = serviceOver(engine);
  });
  tearDown(() async {
    // A test that failed half-way must not leave a photo waiting.
    final gate = engine.gate;
    if (gate != null && !gate.isCompleted) gate.complete();
    await service.dispose();
    await library.close();
    await local.close();
    await deleteTempDir(support);
  });

  test('the next photo is prepared once the one before it is being '
      'analysed, and then asked for by its ticket', () async {
    engine.gate = Completer<void>();
    final first = ask('p1', next: 'p2');
    await pumpEventQueue();
    // The first photo is still in the engine.
    expect(engine.events, [
      'load',
      'analyze:/run/p1.jpeg',
      'prepare 1:/run/p2.jpeg',
    ]);
    engine.gate!.complete();
    expect(await first, RunItemOutcome.done);
    expect(await ask('p2', next: 'p3'), RunItemOutcome.done);
    expect(await ask('p3'), RunItemOutcome.done);

    expect(engine.events, [
      'load',
      'analyze:/run/p1.jpeg',
      'prepare 1:/run/p2.jpeg',
      'ticket 1',
      'analyze:/run/p2.jpeg',
      'prepare 2:/run/p3.jpeg',
      'ticket 2',
      'analyze:/run/p3.jpeg',
    ]);
    // Each was fetched once.
    expect(resolved, ['p1', 'p2', 'p3']);
  });

  test('a photo with nothing left to do is not prepared', () async {
    await ask('p2');
    engine.events.clear();
    resolved.clear();

    await ask('p1', next: 'p2');
    await pumpEventQueue();
    expect(engine.events, ['analyze:/run/p1.jpeg']);
    expect(resolved, ['p1']);
  });

  test('one to be checked again from the start is', () async {
    await ask('p2');
    engine.events.clear();

    await ask('p1', next: 'p2', fresh: true);
    await ask('p2', fresh: true);
    expect(engine.events, [
      'analyze:/run/p1.jpeg',
      'prepare 1:/run/p2.jpeg',
      'ticket 1',
      'analyze:/run/p2.jpeg',
    ]);
  });

  test('so is one an older detector looked at', () async {
    await ask('p2');
    installed = pack(version: '2026.12.1', detector: 'det-b');
    await service.packChanged();
    engine.events.clear();

    await ask('p1', next: 'p2');
    await ask('p2');
    expect(engine.events, contains('prepare 1:/run/p2.jpeg'));
    expect(engine.events, contains('ticket 1'));
  });

  test('one not on this device is left until its turn: nothing is '
      'fetched early', () async {
    away = {'p2'};
    await ask('p1', next: 'p2');
    await pumpEventQueue();
    expect(resolved, ['p1']);
    expect(engine.events, isNot(contains(startsWith('prepare'))));
    expect(await ask('p2'), RunItemOutcome.done);
    expect(engine.analysed, ['/run/p1.jpeg', '/run/p2.jpeg']);
  });

  test('one that cannot be fetched early is fetched again in its '
      'turn', () async {
    resolveFailure['p2'] = const FileSystemException('busy');
    await ask('p1', next: 'p2');
    expect(await ask('p2'), RunItemOutcome.done);
    expect(resolved, ['p1', 'p2', 'p2']);
    expect(engine.analysed, ['/run/p1.jpeg', '/run/p2.jpeg']);
    expect(engine.events, isNot(contains(startsWith('ticket'))));
  });

  test('a photo opened in the viewer in between neither takes it nor '
      'loses it', () async {
    engine.gate = Completer<void>();
    final first = ask('p1', next: 'p2');
    await pumpEventQueue();
    final viewer = service.request(photo('p2'));
    engine.gate!.complete();
    await Future.wait([first, viewer]);
    expect(engine.events.last, 'analyze:/viewer/p2.jpeg');

    // The run's own turn at it, asked to look again.
    await ask('p2', fresh: true);
    expect(engine.events, contains('ticket 1'));
  });

  test('one read too long before its turn is read again: the run was paused '
      'meanwhile, or waited for the viewer', () async {
    await ask('p1', next: 'p2');
    await pumpEventQueue();
    clock = clock.add(const Duration(seconds: 11));

    expect(await ask('p2'), RunItemOutcome.done);
    expect(resolved, ['p1', 'p2', 'p2']);
    expect(engine.events, isNot(contains(startsWith('ticket'))));
  });

  // Its whole file can be in memory meanwhile, and the wait has no end.
  test('one whose turn does not come is let go of', () async {
    await ask('p1', next: 'p2');
    await pumpEventQueue();
    expect(engine.events, contains(startsWith('prepare')));
    waits.single.fire();

    // By the clock it was read just now.
    expect(await ask('p2'), RunItemOutcome.done);
    expect(resolved, ['p1', 'p2', 'p2']);
    expect(engine.events, isNot(contains(startsWith('ticket'))));
  });

  test('the wait for one photo does not end the next one\'s', () async {
    await ask('p1', next: 'p2');
    await ask('p2', next: 'p3');
    await pumpEventQueue();
    expect(engine.events, contains('prepare 2:/run/p3.jpeg'));
    // When the first photo's wait would have ended, the second's has not.
    expect(waits, hasLength(2));
    waits.first.fire();
    expect(waits.last.isActive, isTrue);

    expect(await ask('p3'), RunItemOutcome.done);
    expect(engine.events, containsAll(['ticket 1', 'ticket 2']));
  });

  test('one read a moment before its turn is not', () async {
    await ask('p1', next: 'p2');
    await pumpEventQueue();
    clock = clock.add(const Duration(seconds: 9));

    expect(await ask('p2'), RunItemOutcome.done);
    expect(resolved, ['p1', 'p2']);
    expect(engine.events, contains('ticket 1'));
  });

  test('one left over when the run ends is let go', () async {
    await ask('p1', next: 'p2');
    over();
    await ask('p2');
    expect(engine.events, isNot(contains(startsWith('ticket'))));
    expect(engine.analysed, ['/run/p1.jpeg', '/run/p2.jpeg']);
  });

  test('a run that ends while its next photo is fetched prepares '
      'nothing', () async {
    final fetching = Completer<void>();
    service.photoUpNext(
      asked: photo('p1'),
      next: photo('p2'),
      fresh: false,
      readHere: (item) async {
        await fetching.future;
        return IdentificationImage.path('/run/${item.id}.jpeg');
      },
    );
    await service.requestFromRun(
      photo('p1'),
      resolveImage: runImage,
      resolveVideo: (_) async => null,
    );
    over();
    fetching.complete();
    await pumpEventQueue();
    expect(engine.events, isNot(contains(startsWith('prepare'))));
  });

  test('one prepared in another logbook is not used', () async {
    await ask('p1', next: 'p2');
    generation = 1;
    service.photoUpNext(
      asked: photo('p2'),
      next: null,
      fresh: false,
      readHere: runImage,
    );
    await service.requestFromRun(
      photo('p2'),
      resolveImage: (_) async =>
          const IdentificationImage.path('/other/p2.jpeg'),
      resolveVideo: (_) async => null,
    );
    expect(engine.analysed.last, '/other/p2.jpeg');
    expect(engine.events, isNot(contains(startsWith('ticket'))));
  });

  test('models the system unloaded are loaded again for it', () async {
    await ask('p1', next: 'p2');
    engine.loaded = false;
    expect(await ask('p2'), RunItemOutcome.done);
    expect(engine.analysed, ['/run/p1.jpeg', '/run/p2.jpeg']);
    expect(engine.loads, hasLength(2));
  });

  test('an engine that prepares nothing is asked photo by photo', () async {
    await service.dispose();
    engine = FakeEngine();
    service = serviceOver(engine);
    await ask('p1', next: 'p2');
    await ask('p2');
    expect(resolved, ['p1', 'p2']);
    expect(engine.events, [
      'load',
      'analyze:/run/p1.jpeg',
      'analyze:/run/p2.jpeg',
    ]);
  });
}
