import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/resolvers/media_fetch_gate.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';

/// The store read path's concurrency cap and request coalescing (#1175).
void main() {
  MediaSourceData result(String path) => FileData(
    file: File(path),
    servedFrom: ServedFrom.storeNetwork,
    servedTier: ServedTier.thumbnail,
  );

  test('caps in-flight fetches at maxConcurrent', () async {
    final gate = MediaFetchGate(maxConcurrent: 2);
    final blockers = <Completer<MediaSourceData?>>[];
    var maxObserved = 0;

    final futures = [
      for (var i = 0; i < 6; i++)
        gate.run('key-$i', () {
          maxObserved = maxObserved > gate.runningCount
              ? maxObserved
              : gate.runningCount;
          final blocker = Completer<MediaSourceData?>();
          blockers.add(blocker);
          return blocker.future;
        }),
    ];

    await Future<void>.delayed(Duration.zero);
    expect(blockers, hasLength(2), reason: 'only two may be running');
    expect(gate.waitingCount, 4);
    expect(maxObserved, lessThanOrEqualTo(2));

    // Draining one admits exactly one waiter.
    blockers[0].complete(result('a'));
    await Future<void>.delayed(Duration.zero);
    expect(blockers, hasLength(3));

    // Drain by index: completing one admits a waiter, which appends to
    // `blockers` mid-loop.
    for (var i = 1; i < blockers.length; i++) {
      if (!blockers[i].isCompleted) blockers[i].complete(result('x'));
      await Future<void>.delayed(Duration.zero);
    }
    await Future.wait(futures);
    expect(gate.runningCount, 0);
  });

  test('duplicate keys share one fetch', () async {
    final gate = MediaFetchGate(maxConcurrent: 4);
    var calls = 0;
    final blocker = Completer<MediaSourceData?>();

    Future<MediaSourceData?> ask() => gate.run('same-hash#thumb', () {
      calls++;
      return blocker.future;
    });

    final first = ask();
    final second = ask();
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1, reason: 'the second caller must join the first fetch');

    blocker.complete(result('shared'));
    expect((await first as FileData).file.path, 'shared');
    expect((await second as FileData).file.path, 'shared');
  });

  test('a key is refetchable once its fetch finishes', () async {
    final gate = MediaFetchGate(maxConcurrent: 4);
    var calls = 0;

    Future<MediaSourceData?> ask() => gate.run('k', () async {
      calls++;
      return result('f');
    });

    await ask();
    await ask();
    expect(calls, 2, reason: 'coalescing is for in-flight requests only');
  });

  test('a failed fetch releases its slot and clears the key', () async {
    final gate = MediaFetchGate(maxConcurrent: 1);

    await expectLater(
      gate.run('k', () async => throw const FileSystemException('boom')),
      throwsA(isA<FileSystemException>()),
    );

    expect(gate.runningCount, 0);
    // A leaked in-flight entry would hand this caller the FAILED future
    // forever, so the tile could never recover.
    expect(await gate.run('k', () async => result('later')), isNotNull);
  });

  test('waiters are served in arrival order', () async {
    final gate = MediaFetchGate(maxConcurrent: 1);
    final started = <String>[];
    final blockers = <String, Completer<MediaSourceData?>>{};

    Future<MediaSourceData?> ask(String key) => gate.run(key, () {
      started.add(key);
      return (blockers[key] = Completer<MediaSourceData?>()).future;
    });

    final futures = [ask('a'), ask('b'), ask('c')];
    await Future<void>.delayed(Duration.zero);
    expect(started, ['a']);

    blockers['a']!.complete(result('a'));
    await Future<void>.delayed(Duration.zero);
    expect(started, ['a', 'b'], reason: 'FIFO: b queued before c');

    blockers['b']!.complete(result('b'));
    await Future<void>.delayed(Duration.zero);
    blockers['c']!.complete(result('c'));
    await Future.wait(futures);
  });

  /// Time budgets: a cap with no deadline turns one unreachable item into a
  /// stalled gallery, because a permit held by a fetch against a dead share is
  /// a permit no live tile can have.
  group('budgets', () {
    test('a fetch that overruns the slot budget hands the slot on', () {
      fakeAsync((async) {
        final gate = MediaFetchGate(
          maxConcurrent: 1,
          slotBudget: const Duration(seconds: 5),
          totalBudget: const Duration(seconds: 30),
        );
        final stuck = Completer<MediaSourceData?>();
        var secondStarted = false;

        gate.run('stuck', () => stuck.future);
        async.flushMicrotasks();
        gate.run('live', () async {
          secondStarted = true;
          return result('live');
        });
        async.flushMicrotasks();
        expect(
          secondStarted,
          isFalse,
          reason: 'the only slot is held by the stuck fetch',
        );

        async.elapse(const Duration(seconds: 5));
        async.flushMicrotasks();
        expect(
          secondStarted,
          isTrue,
          reason: 'the slot budget expired and handed the slot on',
        );
        expect(gate.detachedCount, 1);

        stuck.complete(null);
        async.flushMicrotasks();
        expect(gate.detachedCount, 0);
      });
    });

    test('a fetch that finishes inside the slot budget never detaches', () {
      fakeAsync((async) {
        final gate = MediaFetchGate(
          maxConcurrent: 1,
          slotBudget: const Duration(seconds: 5),
        );
        gate.run('quick', () async => result('quick'));
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();

        expect(gate.detachedCount, 0);
        expect(gate.runningCount, 0);

        // The slot timer must be cancelled, not merely ignored: a stale
        // firing would release a slot this fetch no longer holds and let
        // maxConcurrent drift upward for the life of the process.
        async.elapse(const Duration(seconds: 30));
        expect(gate.runningCount, 0);
      });
    });

    test('the caller gives up at the total budget with stillFetching', () {
      fakeAsync((async) {
        final gate = MediaFetchGate(
          maxConcurrent: 1,
          slotBudget: const Duration(seconds: 5),
          totalBudget: const Duration(seconds: 30),
        );
        final never = Completer<MediaSourceData?>();
        MediaSourceData? seen;
        gate.run('never', () => never.future).then((v) => seen = v);

        async.elapse(const Duration(seconds: 29));
        async.flushMicrotasks();
        expect(seen, isNull);

        async.elapse(const Duration(seconds: 2));
        async.flushMicrotasks();
        expect(seen, isA<UnavailableData>());
        expect((seen! as UnavailableData).kind, UnavailableKind.stillFetching);

        // Giving up is not cancelling: the fetch is still live, and its late
        // completion must not throw into a listener that has gone away.
        never.complete(null);
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 1));
      });
    });

    test('detaching is capped so outstanding work cannot grow unbounded', () {
      fakeAsync((async) {
        final gate = MediaFetchGate(
          maxConcurrent: 1,
          maxDetached: 2,
          slotBudget: const Duration(seconds: 5),
          totalBudget: const Duration(minutes: 5),
        );
        final held = <Completer<MediaSourceData?>>[];

        for (var i = 0; i < 4; i++) {
          final blocker = Completer<MediaSourceData?>();
          held.add(blocker);
          gate.run('k$i', () => blocker.future);
          async.flushMicrotasks();
          async.elapse(const Duration(seconds: 5));
          async.flushMicrotasks();
        }

        expect(
          gate.detachedCount,
          2,
          reason: 'at the cap a fetch keeps its slot instead of detaching',
        );
        expect(gate.runningCount, 1);

        for (final blocker in held) {
          blocker.complete(null);
        }
        async.flushMicrotasks();
        async.elapse(const Duration(minutes: 6));
      });
    });

    test('a retry after the total budget joins the fetch still in flight', () {
      fakeAsync((async) {
        final gate = MediaFetchGate(
          maxConcurrent: 4,
          slotBudget: const Duration(seconds: 5),
          totalBudget: const Duration(seconds: 30),
        );
        final slow = Completer<MediaSourceData?>();
        var starts = 0;
        Future<MediaSourceData?> fetch() {
          starts++;
          return slow.future;
        }

        gate.run('k', fetch);
        async.elapse(const Duration(seconds: 31));
        async.flushMicrotasks();

        MediaSourceData? retried;
        gate.run('k', fetch).then((v) => retried = v);
        async.flushMicrotasks();
        expect(
          starts,
          1,
          reason: 'a second download of bytes already on the way is waste',
        );

        slow.complete(result('arrived'));
        async.flushMicrotasks();
        expect((retried! as FileData).file.path, 'arrived');
      });
    });
  });

  /// Teardown. The budgets above are what keep a stalled fetch from freezing
  /// the gallery, and they are implemented with timers that outlive the fetch
  /// they bound. Once the container that owns the gate is gone those timers
  /// are pure dead weight: nothing will read their answer, and in a widget
  /// test they trip the binding's "a Timer is still pending even after the
  /// widget tree was disposed" invariant, which is how this surfaced: as a
  /// load-dependent failure in an unrelated media widget test whenever a tile
  /// resolution was still in flight at teardown.
  group('dispose', () {
    testWidgets('leaves no pending timer behind', (tester) async {
      final gate = MediaFetchGate(maxConcurrent: 1);
      // Never completes: both budget timers stay armed for their full
      // duration, exactly as an unreachable share behaves.
      gate.run('never', () => Completer<MediaSourceData?>().future).ignore();
      await tester.pump();
      expect(gate.runningCount, 1, reason: 'the fetch holds a slot');

      gate.dispose();

      // The assertion is the binding's own: reaching the end of this test
      // with either budget timer still armed fails it during teardown.
    });

    test('answers an outstanding caller with stillFetching', () {
      fakeAsync((async) {
        final gate = MediaFetchGate(maxConcurrent: 1);
        MediaSourceData? seen;
        gate
            .run('never', () => Completer<MediaSourceData?>().future)
            .then((v) => seen = v);
        async.flushMicrotasks();
        expect(seen, isNull);

        gate.dispose();
        async.flushMicrotasks();

        // The same answer the total budget would have given, just earlier:
        // a caller is never left waiting on a gate that no longer exists.
        expect(
          seen,
          isA<UnavailableData>().having(
            (d) => d.kind,
            'kind',
            UnavailableKind.stillFetching,
          ),
        );
      });
    });

    test('answers a later caller without starting the fetch', () {
      fakeAsync((async) {
        final gate = MediaFetchGate(maxConcurrent: 1);
        gate.dispose();

        var started = false;
        MediaSourceData? seen;
        gate
            .run('late', () async {
              started = true;
              return result('late');
            })
            .then((v) => seen = v);
        async.flushMicrotasks();

        expect(started, isFalse);
        expect(
          seen,
          isA<UnavailableData>().having(
            (d) => d.kind,
            'kind',
            UnavailableKind.stillFetching,
          ),
        );
        // And no timer to elapse into: a disposed gate arms nothing.
        async.elapse(const Duration(minutes: 1));
      });
    });

    test('a fetch settling after dispose disturbs nothing', () {
      fakeAsync((async) {
        final gate = MediaFetchGate(maxConcurrent: 1);
        final late_ = Completer<MediaSourceData?>();
        gate.run('k', () => late_.future).ignore();
        async.flushMicrotasks();

        gate.dispose();
        late_.complete(result('arrived late'));
        async.flushMicrotasks();
        async.elapse(const Duration(minutes: 1));

        // Counters stay put rather than drifting negative: the fetch's
        // bookkeeping is skipped wholesale once the gate is torn down.
        expect(gate.runningCount, 0);
        expect(gate.detachedCount, 0);
      });
    });

    /// A caller parked behind the concurrency cap is suspended inside
    /// _acquire, which only its completer can resume. Dropping that completer
    /// would leave the inner _withSlot future permanently incomplete: nothing
    /// observes it today, but it is the kind of orphan that hangs whoever
    /// holds one next.
    test('a caller parked behind the cap unwinds instead of hanging', () async {
      final gate = MediaFetchGate(maxConcurrent: 1);
      var parkedFetchRan = false;

      // Occupies the only slot and never settles, so the second call parks.
      final running = gate.run('a', () => Completer<MediaSourceData?>().future);
      final parked = gate.run('b', () {
        parkedFetchRan = true;
        return Completer<MediaSourceData?>().future;
      });
      await Future<void>.delayed(Duration.zero);
      expect(gate.waitingCount, 1, reason: 'the second call must be parked');

      gate.dispose();

      // Drain well past the microtask that resumes the parked waiter. Without
      // this the assertion below passes vacuously: the fetch starts a turn
      // later than a single await settles.
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }

      // Both answer rather than hanging, and the parked fetch never started.
      expect(
        await running,
        isA<UnavailableData>().having(
          (d) => d.kind,
          'kind',
          UnavailableKind.stillFetching,
        ),
      );
      expect(
        await parked,
        isA<UnavailableData>().having(
          (d) => d.kind,
          'kind',
          UnavailableKind.stillFetching,
        ),
      );
      expect(parkedFetchRan, isFalse);
      expect(gate.waitingCount, 0);
    });

    test('is idempotent', () {
      final gate = MediaFetchGate(maxConcurrent: 1);
      gate.dispose();
      expect(gate.dispose, returnsNormally);
    });
  });

  test('with no detached allowance a fetch that overruns keeps its slot, so '
      'background work never exceeds its cap (issue #5587)', () async {
    final gate = MediaFetchGate(
      maxConcurrent: 1,
      maxDetached: 0,
      slotBudget: const Duration(milliseconds: 10),
      totalBudget: const Duration(seconds: 5),
    );
    addTearDown(gate.dispose);
    var secondStarted = false;

    unawaited(gate.run('stuck', () => Completer<MediaSourceData?>().future));
    unawaited(
      gate.run('next', () async {
        secondStarted = true;
        return result('n');
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(secondStarted, isFalse);
    expect(gate.detachedCount, 0);
    expect(gate.waitingCount, 1);
  });

  // Issue #5587: tiles made from local files and network shares are served
  // newest first, so the ones on screen after a fling go before the ones
  // scrolled past.
  group('newest first', () {
    /// Asks for p0..p3 in turn on a one-slot gate whose first fetch holds the
    /// slot until [release] completes, then [extra] keys, recording the order
    /// in which fetches start.
    Future<List<String>> startOrder(
      MediaFetchGate gate, {
      List<String> extra = const [],
    }) async {
      final order = <String>[];
      final release = Completer<void>();
      Future<MediaSourceData?> ask(String key) => gate.run(key, () async {
        order.add(key);
        if (order.length == 1) await release.future;
        return result(key);
      });

      final all = <Future<MediaSourceData?>>[];
      for (final key in ['p0', 'p1', 'p2', 'p3', ...extra]) {
        all.add(ask(key));
        await Future<void>.delayed(Duration.zero);
      }
      release.complete();
      await Future.wait(all);
      return order;
    }

    test('serves the waiter asked for last first', () async {
      final gate = MediaFetchGate(maxConcurrent: 1, newestFirst: true);
      addTearDown(gate.dispose);

      expect(await startOrder(gate), ['p0', 'p3', 'p2', 'p1']);
    });

    test(
      'moves a waiting key to the front when it is asked for again, so '
      'a tile scrolled back into view is not left at its old place',
      () async {
        final gate = MediaFetchGate(maxConcurrent: 1, newestFirst: true);
        addTearDown(gate.dispose);

        expect(await startOrder(gate, extra: ['p1']), ['p0', 'p1', 'p3', 'p2']);
      },
    );

    test('is off by default: the store gate stays first come, first '
        'served', () async {
      final gate = MediaFetchGate(maxConcurrent: 1);
      addTearDown(gate.dispose);

      expect(await startOrder(gate, extra: ['p1']), ['p0', 'p1', 'p2', 'p3']);
    });
  });
}
