import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/gps_log/data/repositories/gps_track_repository.dart';
import 'package:submersion/features/gps_log/data/services/gps_track_recorder.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/gps_log/domain/entities/gps_track.dart';

import '../../helpers/test_database.dart';

Position fix({
  required double lat,
  required double lon,
  double accuracy = 5,
  DateTime? time,
}) => Position(
  latitude: lat,
  longitude: lon,
  timestamp: time ?? DateTime.now().toUtc(),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

/// Records checkpoint and finalize calls in order, and can hold a checkpoint
/// open or make it fail.
class _ObservedRepository extends GpsTrackRepository {
  final events = <String>[];
  Completer<void>? gate;
  Object? checkpointError;

  @override
  Future<void> checkpoint(String trackId) async {
    events.add('checkpoint:start');
    final error = checkpointError;
    if (error != null) throw error;
    await gate?.future;
    await super.checkpoint(trackId);
    events.add('checkpoint:end');
  }

  @override
  Future<void> finalizeTrack(String trackId, {int? endTimeMs}) async {
    events.add('finalize');
    await super.finalizeTrack(trackId, endTimeMs: endTimeMs);
  }
}

/// Touches no database, so the recorder's timers can run under fakeAsync.
/// Each checkpoint waits on the next gate in [gates], if one is queued.
class _InMemoryRepository extends GpsTrackRepository {
  final checkpointStarts = <Duration>[];
  final gates = <Completer<void>>[];
  final Duration Function() _elapsed;

  _InMemoryRepository(this._elapsed);

  @override
  Future<String> startTrack({
    required int startTimeMs,
    required int tzOffsetMinutes,
    String? deviceName,
  }) async => 'track';

  @override
  Future<void> appendBufferPoint(String trackId, GpsTrackPoint point) async {}

  @override
  Future<void> checkpoint(String trackId) async {
    checkpointStarts.add(_elapsed());
    if (gates.isNotEmpty) await gates.removeAt(0).future;
  }

  @override
  Future<void> finalizeTrack(String trackId, {int? endTimeMs}) async {}

  @override
  Future<void> deleteTrack(String id) async {}
}

/// A position stream for fakeAsync tests. Its cancel() future belongs to
/// the fake zone; the shared completed future that `Stream.empty()` returns
/// resumes `stop()` on the real microtask queue, where fakeAsync never
/// reaches it.
Stream<Position> _fakeZoneStream() =>
    StreamController<Position>(onCancel: () async {}).stream;

/// Waits for [condition] instead of a fixed sleep, so a loaded runner that
/// delays timers slows the test down rather than failing it.
Future<void> _waitUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('condition not met within 10 seconds');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// Holds every track insert open until [gate] completes, and counts them.
class _GatedStartRepository extends GpsTrackRepository {
  final gate = Completer<void>();
  int starts = 0;

  @override
  Future<String> startTrack({
    required int startTimeMs,
    required int tzOffsetMinutes,
    String? deviceName,
  }) async {
    starts++;
    await gate.future;
    return super.startTrack(
      startTimeMs: startTimeMs,
      tzOffsetMinutes: tzOffsetMinutes,
      deviceName: deviceName,
    );
  }
}

void main() {
  late AppDatabase db;
  late GpsTrackRepository repo;
  late StreamController<Position> controller;
  late GpsTrackRecorder recorder;

  setUp(() async {
    db = await setUpTestDatabase();
    repo = GpsTrackRepository();
    controller = StreamController<Position>();
    recorder = GpsTrackRecorder(
      repository: repo,
      positionStreamFactory: (_) => controller.stream,
    );
  });

  tearDown(() async {
    await recorder.stop();
    // Not awaited: close() completes only once a listener sees the done
    // event, and the fakeAsync tests never listen to this controller.
    unawaited(controller.close());
    await tearDownTestDatabase();
  });

  test('start creates an active track and buffers incoming fixes', () async {
    await recorder.start(notificationTitle: 't', notificationText: 'x');
    expect(recorder.isRecording, isTrue);
    controller.add(fix(lat: 10, lon: 20));
    controller.add(fix(lat: 10.001, lon: 20.001));
    await pumpEventQueue();
    expect(recorder.state.pointCount, 2);
    final buffered = await repo.getBufferPoints(recorder.state.trackId!);
    expect(buffered, hasLength(2));
  });

  test('drops fixes with accuracy worse than 100 m', () async {
    await recorder.start(notificationTitle: 't', notificationText: 'x');
    controller.add(fix(lat: 10, lon: 20, accuracy: 250));
    await pumpEventQueue();
    expect(recorder.state.pointCount, 0);
    expect(await repo.getBufferPoints(recorder.state.trackId!), isEmpty);
  });

  test('stop finalizes the track and resets to idle', () async {
    await recorder.start(notificationTitle: 't', notificationText: 'x');
    controller.add(fix(lat: 10, lon: 20));
    await pumpEventQueue();
    final trackId = recorder.state.trackId!;
    await recorder.stop();
    expect(recorder.isRecording, isFalse);
    expect(recorder.state.trackId, isNull);
    final track = await repo.getTrack(trackId);
    expect(track!.endTime, isNotNull);
    expect(track.pointCount, 1);
    expect(await repo.getBufferPoints(trackId), isEmpty);
  });

  test('stop stamps endTime from the stop time, not the last fix', () async {
    await recorder.start(notificationTitle: 't', notificationText: 'x');
    // The last accepted fix arrived long before the diver stopped recording
    // (a stationary phone stops emitting once the distance filter is unmet).
    // endTime must reflect when recording stopped, so the session duration
    // does not collapse toward zero.
    controller.add(
      fix(lat: 10, lon: 20, time: DateTime.utc(2020, 1, 1, 12, 0, 0)),
    );
    await pumpEventQueue();
    final trackId = recorder.state.trackId!;
    final startTime = (await repo.getTrack(trackId))!.startTime;
    await recorder.stop();
    final track = await repo.getTrack(trackId);
    expect(track!.endTime, isNotNull);
    expect(
      track.endTime! >= startTime,
      isTrue,
      reason: 'endTime should be the stop time, not the stale last fix',
    );
  });

  test('stop invokes onTrackFinalized with the track id', () async {
    String? finalized;
    final r = GpsTrackRecorder(
      repository: repo,
      positionStreamFactory: (_) => controller.stream,
      onTrackFinalized: (id) async => finalized = id,
    );
    await r.start(notificationTitle: 't', notificationText: 'x');
    controller.add(fix(lat: 10, lon: 20));
    await pumpEventQueue();
    final trackId = r.state.trackId;
    await r.stop();
    expect(finalized, trackId);
  });

  test('stop on an empty session discards the track', () async {
    await recorder.start(notificationTitle: 't', notificationText: 'x');
    final trackId = recorder.state.trackId!;
    await recorder.stop();
    expect(await repo.getTrack(trackId), isNull);
  });

  test('two starts while the first track insert is pending make one '
      'recording, which stop then ends', () async {
    final gated = _GatedStartRepository();
    final fixes = StreamController<Position>.broadcast();
    var streams = 0;
    final r = GpsTrackRecorder(
      repository: gated,
      positionStreamFactory: (_) {
        streams++;
        return fixes.stream;
      },
    );
    // A failed expectation must not leave a start waiting on the gate, or
    // the recorder's timers running into later tests.
    addTearDown(() async {
      if (!gated.gate.isCompleted) gated.gate.complete();
      await r.stop();
      await fixes.close();
    });

    // Start dive day and Entered water tapped a moment apart: the second
    // arrives before the first has its track.
    final first = r.start(notificationTitle: 't', notificationText: 'x');
    final second = r.start(notificationTitle: 't', notificationText: 'x');
    gated.gate.complete();
    await Future.wait([first, second]);

    expect(gated.starts, 1);
    expect(streams, 1);
    expect(r.isRecording, isTrue);
    final trackId = r.state.trackId!;

    fixes.add(fix(lat: 10, lon: 20));
    await pumpEventQueue();
    expect(r.state.pointCount, 1);

    await r.stop();
    expect(r.isRecording, isFalse);
    // Nothing is left listening: a fix after the stop is recorded nowhere.
    expect(fixes.hasListener, isFalse);
    expect((await gated.getTrack(trackId))?.endTime, isNotNull);
  });

  test('a start that fails leaves nothing recording, and does not block '
      'the next one', () async {
    var fail = true;
    final r = GpsTrackRecorder(
      repository: repo,
      positionStreamFactory: (_) {
        if (fail) throw StateError('no location plugin');
        return controller.stream;
      },
    );
    // A failed expectation must not leave the recorder's timers running
    // into later tests.
    addTearDown(r.stop);

    await expectLater(
      r.start(notificationTitle: 't', notificationText: 'x'),
      throwsStateError,
    );
    // No recording that takes no fixes, and no empty track left behind:
    // the page that asked would show a day under way, and the next start
    // would be taken for a repeat of this one.
    expect(r.isRecording, isFalse);
    expect(r.state.trackId, isNull);
    expect(await db.select(db.gpsTracks).get(), isEmpty);

    fail = false;
    await r.start(notificationTitle: 't', notificationText: 'x');

    expect(r.isRecording, isTrue);
    await r.stop();
  });

  test('start while recording is a no-op', () async {
    await recorder.start(notificationTitle: 't', notificationText: 'x');
    final id = recorder.state.trackId;
    await recorder.start(notificationTitle: 't', notificationText: 'x');
    expect(recorder.state.trackId, id);
  });

  test('position stream errors are absorbed and recording continues', () async {
    await recorder.start(notificationTitle: 't', notificationText: 'x');
    controller.addError(StateError('provider lost'));
    controller.add(fix(lat: 10, lon: 20));
    await pumpEventQueue();
    expect(recorder.isRecording, isTrue);
    expect(recorder.state.pointCount, 1);
  });

  group('lastRealFix (#6052)', () {
    test('is null before any fix and after stop', () async {
      expect(recorder.lastRealFix, isNull);
      await recorder.start(notificationTitle: 't', notificationText: 'x');
      expect(recorder.lastRealFix, isNull);
      controller.add(fix(lat: 10, lon: 20));
      await pumpEventQueue();
      expect(recorder.lastRealFix, isNotNull);
      await recorder.stop();
      expect(recorder.lastRealFix, isNull);
    });

    test('is the last position the stream delivered', () async {
      await recorder.start(notificationTitle: 't', notificationText: 'x');
      final before = DateTime.now().toUtc();
      controller.add(fix(lat: 10, lon: 20));
      controller.add(fix(lat: 10.5, lon: 20.5));
      await pumpEventQueue();
      final last = recorder.lastRealFix!;
      expect(last.position, const GeoPoint(10.5, 20.5));
      expect(last.at.isUtc, isTrue);
      expect(last.at.isBefore(before), isFalse);
    });

    test('a cached position handed over as the stream starts keeps its own '
        'age, not the moment it arrived', () async {
      await recorder.start(notificationTitle: 't', notificationText: 'x');
      // iOS hands a stream its last known position first: where the phone
      // was an hour ago, at the harbour.
      final taken = DateTime.now().toUtc().subtract(const Duration(hours: 1));
      controller.add(fix(lat: 10, lon: 20, time: taken));
      await pumpEventQueue();

      expect(recorder.lastRealFix!.position, const GeoPoint(10, 20));
      expect(recorder.lastRealFix!.at, taken);
    });

    test('a fix stamped ahead of the clock is as old as its arrival', () async {
      await recorder.start(notificationTitle: 't', notificationText: 'x');
      final ahead = DateTime.now().toUtc().add(const Duration(hours: 1));
      controller.add(fix(lat: 10, lon: 20, time: ahead));
      await pumpEventQueue();

      expect(recorder.lastRealFix!.at.isBefore(ahead), isTrue);
    });

    test('ignores a fix too inaccurate to record', () async {
      await recorder.start(notificationTitle: 't', notificationText: 'x');
      controller.add(fix(lat: 10, lon: 20));
      controller.add(fix(lat: 50, lon: 60, accuracy: 250));
      await pumpEventQueue();
      expect(recorder.lastRealFix!.position, const GeoPoint(10, 20));
    });

    test('a keepalive point does not move it', () async {
      final r = GpsTrackRecorder(
        repository: repo,
        positionStreamFactory: (_) => controller.stream,
        keepaliveInterval: const Duration(milliseconds: 40),
      );
      // A failed expectation must not leave the keepalive timer running
      // into later tests.
      addTearDown(r.stop);
      await r.start(notificationTitle: 't', notificationText: 'x');
      controller.add(fix(lat: 10, lon: 20));
      await pumpEventQueue();
      final real = r.lastRealFix!;
      final firstFixAt = r.state.lastFixAt!;

      // Waited for, not slept through: a loaded runner delays the timer.
      await _waitUntil(() => r.state.pointCount >= 2);
      // The fabricated point refreshed the state's fix time, not the real
      // fix.
      expect(r.state.lastFixAt!.isAfter(firstFixAt), isTrue);
      expect(r.lastRealFix!.at, real.at);
      expect(r.lastRealFix!.position, real.position);
      await r.stop();
    });
  });

  test('keepalive re-records the last position while fixes are fresh, '
      'then stops after provider loss', () async {
    final r = GpsTrackRecorder(
      repository: repo,
      positionStreamFactory: (_) => controller.stream,
      keepaliveInterval: const Duration(milliseconds: 40),
      checkpointInterval: const Duration(milliseconds: 60),
    );
    await r.start(notificationTitle: 't', notificationText: 'x');
    controller.add(fix(lat: 10, lon: 20));
    await pumpEventQueue();
    expect(r.state.pointCount, 1);

    // Within 2x keepalive of the real fix: the first tick fabricates a
    // point from the last known position (and the checkpoint timer runs).
    await Future<void>.delayed(const Duration(milliseconds: 55));
    final fabricated = r.state.pointCount;
    expect(fabricated, greaterThanOrEqualTo(2));

    // Long after the last REAL fix: the provider-loss guard stops
    // fabricating (fabricated points must not refresh the guard).
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final afterLoss = r.state.pointCount;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(r.state.pointCount, afterLoss);
    await r.stop();
  });

  group('checkpoints (#4255)', () {
    test('stop waits for an in-flight checkpoint before finalizing, and '
        'ticks do not stack up behind a slow one', () async {
      final gate = Completer<void>();
      final observed = _ObservedRepository()..gate = gate;
      final r = GpsTrackRecorder(
        repository: observed,
        positionStreamFactory: (_) => controller.stream,
        checkpointInterval: const Duration(milliseconds: 20),
      );
      // A failed expectation must not leave the timer running into later
      // files in the same isolate, or stop() waiting on the gate forever.
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
        return r.stop();
      });
      await r.start(notificationTitle: 't', notificationText: 'x');
      controller.add(fix(lat: 10, lon: 20));
      await pumpEventQueue();

      // Several intervals pass while the first checkpoint is held open.
      await _waitUntil(() => observed.events.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 70));
      expect(observed.events, ['checkpoint:start']);

      final stopping = r.stop();
      await pumpEventQueue();
      expect(observed.events, isNot(contains('finalize')));

      gate.complete();
      await stopping;
      expect(observed.events, [
        'checkpoint:start',
        'checkpoint:end',
        'finalize',
      ]);
    });

    test('a tick missed behind a slow checkpoint is caught up as soon as it '
        'finishes, not a whole interval later', () {
      fakeAsync((async) {
        final repo = _InMemoryRepository(() => async.elapsed);
        final slow = Completer<void>();
        repo.gates.add(slow);
        final r = GpsTrackRecorder(
          repository: repo,
          positionStreamFactory: (_) => _fakeZoneStream(),
          keepaliveInterval: const Duration(hours: 1),
        );
        r.start(notificationTitle: 't', notificationText: 'x');
        async.flushMicrotasks();

        // The 10 min checkpoint is still running when the 20 min tick fires.
        async.elapse(const Duration(minutes: 25));
        expect(repo.checkpointStarts, [const Duration(minutes: 10)]);

        slow.complete();
        async.flushMicrotasks();
        expect(repo.checkpointStarts, [
          const Duration(minutes: 10),
          const Duration(minutes: 25),
        ]);

        // Back on the regular cadence afterwards, with no extra catch-up.
        async.elapse(const Duration(minutes: 5));
        expect(repo.checkpointStarts, hasLength(3));
        expect(repo.checkpointStarts.last, const Duration(minutes: 30));

        var stopped = false;
        r.stop().then((_) => stopped = true);
        async.flushMicrotasks();
        expect(stopped, isTrue);
        expect(repo.checkpointStarts, hasLength(3));
      });
    });

    test('stop does not start a catch-up for a tick it missed', () {
      fakeAsync((async) {
        final repo = _InMemoryRepository(() => async.elapsed);
        final slow = Completer<void>();
        repo.gates.add(slow);
        final r = GpsTrackRecorder(
          repository: repo,
          positionStreamFactory: (_) => _fakeZoneStream(),
          keepaliveInterval: const Duration(hours: 1),
        );
        r.start(notificationTitle: 't', notificationText: 'x');
        async.flushMicrotasks();
        async.elapse(const Duration(minutes: 25));

        var stopped = false;
        r.stop().then((_) => stopped = true);
        async.flushMicrotasks();
        slow.complete();
        async.flushMicrotasks();
        expect(stopped, isTrue);
        expect(repo.checkpointStarts, hasLength(1));
      });
    });

    test('a failed checkpoint is logged, not thrown', () async {
      final observed = _ObservedRepository()
        ..checkpointError = StateError('disk full');
      final r = GpsTrackRecorder(
        repository: observed,
        positionStreamFactory: (_) => controller.stream,
        checkpointInterval: const Duration(milliseconds: 20),
      );
      addTearDown(r.stop);
      await r.start(notificationTitle: 't', notificationText: 'x');
      controller.add(fix(lat: 10, lon: 20));
      // Each tick still runs after a failure, and recording carries on.
      await _waitUntil(
        () => observed.events.where((e) => e == 'checkpoint:start').length >= 2,
      );
      expect(r.isRecording, isTrue);
      await r.stop();
      expect(observed.events.last, 'finalize');
    });
  });

  test('a failed point write is logged, not thrown', () async {
    // Local recorder: it is deliberately left un-stopped so the shared
    // tearDown does not try to finalize against the closed database.
    final r = GpsTrackRecorder(
      repository: repo,
      positionStreamFactory: (_) => controller.stream,
    );
    await r.start(notificationTitle: 't', notificationText: 'x');
    await db.close();
    controller.add(fix(lat: 10, lon: 20));
    await pumpEventQueue();
    // The write failed silently; state still shows no accepted point.
    expect(r.state.pointCount, 0);
  });

  test('state stream emits recording transitions', () async {
    final states = <GpsRecorderStatus>[];
    final sub = recorder.states.listen((s) => states.add(s.status));
    await recorder.start(notificationTitle: 't', notificationText: 'x');
    controller.add(fix(lat: 10, lon: 20));
    await pumpEventQueue();
    await recorder.stop();
    // Broadcast-stream delivery is a microtask; let the idle event land.
    await pumpEventQueue();
    await sub.cancel();
    expect(states.first, GpsRecorderStatus.recording);
    expect(states.last, GpsRecorderStatus.idle);
  });
}
