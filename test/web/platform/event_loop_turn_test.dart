@TestOn('browser')
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/platform/event_loop_turn.dart';

/// A long dive is analysed in slices on the browser's UI thread (#6050).
/// Browsers slow timers down in a hidden tab, so the pause between slices
/// must not be one.
void main() {
  test('a turn does not wait on a timer', () async {
    var timers = 0;
    await runZoned(
      () async {
        for (var i = 0; i < 50; i++) {
          await eventLoopTurn();
        }
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          timers++;
          return parent.createTimer(zone, duration, callback);
        },
      ),
    );
    expect(timers, 0);
  });

  test('timers run while turns are taken', () async {
    var fired = false;
    Timer(const Duration(milliseconds: 20), () => fired = true);
    final waited = Stopwatch()..start();
    while (!fired && waited.elapsed < const Duration(seconds: 5)) {
      await eventLoopTurn();
    }
    expect(fired, isTrue);
  });
}
