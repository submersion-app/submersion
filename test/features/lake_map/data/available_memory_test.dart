import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/data/available_memory.dart';

void main() {
  test('reads at once, then once per interval, until stopped', () {
    fakeAsync((async) {
      var reads = 0;
      final memory = AvailableMemory(read: () async => 1000 + reads++);
      memory.start();
      async.flushMicrotasks();
      expect(memory.bytes, 1000);

      async.elapse(const Duration(seconds: 2));
      expect(reads, 3);
      expect(memory.bytes, 1002);

      memory.stop();
      async.elapse(const Duration(seconds: 5));
      expect(reads, 3);
    });
  });

  test('a failed reading leaves no stale figure', () {
    fakeAsync((async) {
      var fail = false;
      final memory = AvailableMemory(
        read: () async => fail ? throw StateError('no channel') : 500,
      );
      memory.start();
      async.flushMicrotasks();
      expect(memory.bytes, 500);

      fail = true;
      async.elapse(const Duration(seconds: 1));
      expect(memory.bytes, isNull);
      memory.stop();
    });
  });

  test('a reading still on its way is not asked for again', () {
    fakeAsync((async) {
      var reads = 0;
      final pending = Completer<int?>();
      final memory = AvailableMemory(
        read: () {
          reads++;
          return pending.future;
        },
      );
      memory.start();
      async.elapse(const Duration(seconds: 3));
      expect(reads, 1);

      pending.complete(42);
      async.flushMicrotasks();
      expect(memory.bytes, 42);
      memory.stop();
    });
  });
}
