import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/single_flight.dart';

/// Issue #5492: a filesystem call on a share that stopped answering cannot
/// be cancelled, so a second caller waits on the call already running
/// rather than starting another.
void main() {
  test('a caller while a call runs shares it', () async {
    final flight = SingleFlight<bool>();
    final answer = Completer<bool>();
    var calls = 0;
    Future<bool> call() {
      calls++;
      return answer.future;
    }

    final first = flight.run('/Volumes/share/a.mp4', call);
    final second = flight.run('/Volumes/share/a.mp4', call);
    answer.complete(true);
    expect(await first, isTrue);
    expect(await second, isTrue);
    expect(calls, 1);
  });

  test('another key runs its own call', () async {
    final flight = SingleFlight<String>();
    final a = flight.run('a', () async => 'a');
    final b = flight.run('b', () async => 'b');
    expect([await a, await b], ['a', 'b']);
  });

  test('a call that has answered is run again next time', () async {
    final flight = SingleFlight<int>();
    var calls = 0;
    Future<int> call() async => ++calls;
    expect(await flight.run('a', call), 1);
    expect(await flight.run('a', call), 2);
  });

  test('a call that failed reaches its callers and is run again', () async {
    final flight = SingleFlight<int>();
    await expectLater(
      flight.run('a', () async => throw StateError('stale handle')),
      throwsStateError,
    );
    expect(await flight.run('a', () async => 7), 7);
  });

  group('with a cap on calls running', () {
    // Distinct files on a share that stopped answering each block a pool
    // thread: past the cap, a call waits for a slot instead of starting.
    test('a call past the cap waits for one to finish', () async {
      final flight = SingleFlight<String>(maxRunning: 2);
      final answers = {
        for (final k in ['a', 'b', 'c']) k: Completer<String>(),
      };
      final started = <String>[];
      Future<String> call(String key) {
        started.add(key);
        return answers[key]!.future;
      }

      final runs = [
        for (final k in ['a', 'b', 'c']) flight.run(k, () => call(k)),
      ];
      await pumpEventQueue();
      expect(started, ['a', 'b']);
      answers['a']!.complete('a');
      await pumpEventQueue();
      expect(started, ['a', 'b', 'c']);
      answers['b']!.complete('b');
      answers['c']!.complete('c');
      expect(await Future.wait(runs), ['a', 'b', 'c']);
    });

    test('a waiting call is shared by its key too', () async {
      final flight = SingleFlight<int>(maxRunning: 1);
      final first = Completer<int>();
      var calls = 0;
      final a = flight.run('a', () => first.future);
      final b1 = flight.run('b', () async => ++calls);
      final b2 = flight.run('b', () async => ++calls);
      first.complete(0);
      expect([await a, await b1, await b2], [0, 1, 1]);
      expect(calls, 1);
    });

    test('a call that fails frees its slot', () async {
      final flight = SingleFlight<int>(maxRunning: 1);
      await expectLater(
        flight.run('a', () async => throw StateError('stale handle')),
        throwsStateError,
      );
      expect(await flight.run('b', () async => 2), 2);
    });
  });

  group('a call that holds its slot too long (issue #5492)', () {
    // A share that stopped answering never finishes its calls: each would
    // hold a slot for good, and healthy files would queue behind them.
    test('hands its slot on and keeps running', () async {
      final flight = SingleFlight<String>(
        maxRunning: 1,
        slotBudget: const Duration(milliseconds: 20),
      );
      final hung = Completer<String>();
      final stuck = flight.run('/Volumes/gone/a.mp4', () => hung.future);
      final healthy = flight.run('/Users/diver/b.mp4', () async => 'b');
      expect(await healthy, 'b');
      hung.complete('a');
      expect(await stuck, 'a');
    });

    test('past the detached cap it keeps its slot, so work stays '
        'bounded', () async {
      final flight = SingleFlight<String>(
        maxRunning: 1,
        slotBudget: const Duration(milliseconds: 10),
        maxDetached: 1,
      );
      final started = <String>[];
      final hung = {
        for (final k in ['a', 'b']) k: Completer<String>(),
      };
      Future<String> call(String key) {
        started.add(key);
        return hung[key]?.future ?? Future.value(key);
      }

      final runs = [
        for (final k in ['a', 'b', 'c']) flight.run(k, () => call(k)),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 80));
      // 'a' detached and 'b' took the slot; one running and one detached is
      // all the caps allow, so 'c' still waits.
      expect(started, ['a', 'b']);
      hung['a']!.complete('a');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      // 'a' finishing frees the detached place, so 'b' detaches in turn.
      expect(started, ['a', 'b', 'c']);
      hung['b']!.complete('b');
      expect(await Future.wait(runs), ['a', 'b', 'c']);
    });
  });
}
