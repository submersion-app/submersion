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
}
