import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_import/data/services/health_export_scheduler.dart';

void main() {
  test('runs once dives stop changing', () {
    fakeAsync((async) {
      var runs = 0;
      final changes = StreamController<void>.broadcast();
      final scheduler = HealthExportScheduler(
        run: () async => runs++,
        quietPeriod: const Duration(seconds: 10),
      )..follow(changes.stream);

      changes.add(null);
      async.elapse(const Duration(seconds: 5));
      changes.add(null);
      async.elapse(const Duration(seconds: 9));
      expect(runs, 0);

      async.elapse(const Duration(seconds: 1));
      expect(runs, 1);

      scheduler.dispose();
      changes.close();
    });
  });

  test('a poke runs at once', () {
    fakeAsync((async) {
      var runs = 0;
      final scheduler = HealthExportScheduler(run: () async => runs++);

      scheduler.poke();
      async.flushMicrotasks();

      expect(runs, 1);
      scheduler.dispose();
    });
  });

  test('a request during a run queues exactly one more', () {
    fakeAsync((async) {
      var runs = 0;
      final gate = Completer<void>();
      final scheduler = HealthExportScheduler(
        run: () async {
          runs++;
          if (runs == 1) await gate.future;
        },
      );

      scheduler.poke();
      async.flushMicrotasks();
      scheduler.poke();
      scheduler.poke();
      async.flushMicrotasks();
      expect(runs, 1);

      gate.complete();
      async.flushMicrotasks();
      expect(runs, 2);
      scheduler.dispose();
    });
  });

  test('stops after dispose', () {
    fakeAsync((async) {
      var runs = 0;
      final changes = StreamController<void>.broadcast();
      final scheduler = HealthExportScheduler(run: () async => runs++)
        ..follow(changes.stream);

      changes.add(null);
      scheduler.dispose();
      async.elapse(const Duration(minutes: 1));

      expect(runs, 0);
      changes.close();
    });
  });
}
