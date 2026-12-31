import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/species_id/data/services/review_save_gate.dart';

/// Species to review holds its own reloads back while Save writes
/// (issue #5996): one tick when the save is over, not one per write.
void main() {
  late StreamController<void> source;
  late ReviewSaveGate gate;
  late List<int> seen;
  late StreamSubscription<void> sub;
  var count = 0;

  setUp(() {
    source = StreamController<void>.broadcast(sync: true);
    gate = ReviewSaveGate();
    seen = [];
    count = 0;
    sub = gate.quiet(source.stream).listen((_) => seen.add(++count));
  });

  tearDown(() async {
    await sub.cancel();
    await source.close();
  });

  test('a tick passes at once while no save runs', () async {
    source.add(null);
    source.add(null);
    await pumpEventQueue();
    expect(seen, [1, 2]);
  });

  test('ticks during a save come out as one, once it is over', () async {
    final release = Completer<void>();
    final save = gate.during(() async {
      for (var i = 0; i < 50; i++) {
        source.add(null);
      }
      await release.future;
    });
    await pumpEventQueue();
    expect(seen, isEmpty);

    release.complete();
    await save;
    await pumpEventQueue();
    expect(seen, [1]);
  });

  test('a save that writes nothing sends no tick', () async {
    await gate.during(() async {});
    await pumpEventQueue();
    expect(seen, isEmpty);
  });

  test('a failed save still lets its ticks out, and its error through', () {
    return expectLater(
      gate.during(() async {
        source.add(null);
        throw StateError('write failed');
      }),
      throwsStateError,
    ).then((_) async {
      await pumpEventQueue();
      expect(seen, [1]);
    });
  });

  test('overlapping saves hold ticks until the last is over', () async {
    final first = Completer<void>();
    final second = Completer<void>();
    final a = gate.during(() async {
      source.add(null);
      await first.future;
    });
    final b = gate.during(() async {
      source.add(null);
      await second.future;
    });
    first.complete();
    await a;
    await pumpEventQueue();
    expect(seen, isEmpty);

    second.complete();
    await b;
    await pumpEventQueue();
    expect(seen, [1]);
  });

  test('during returns what the body returns', () async {
    expect(await gate.during(() async => 42), 42);
  });
}
