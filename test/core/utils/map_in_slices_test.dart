import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/map_in_slices.dart';

void main() {
  test('maps every item in order', () async {
    expect(await mapInSlices([3, 1, 2], (n) => n * 10), [30, 10, 20]);
    expect(await mapInSlices(<int>[], (n) => n), isEmpty);
  });

  test('lets waiting events run once a slice is used up', () async {
    var turns = 0;
    final timer = Timer.periodic(Duration.zero, (_) => turns++);
    addTearDown(timer.cancel);
    final seen = <int>[];

    await mapInSlices(
      List.generate(20, (i) => i),
      (_) => seen.add(turns),
      slice: Duration.zero,
    );

    expect(seen.first, 0);
    expect(seen.last, greaterThan(0));
  });

  test('keeps going without a pause inside a slice', () async {
    var turns = 0;
    final timer = Timer.periodic(Duration.zero, (_) => turns++);
    addTearDown(timer.cancel);

    final seen = await mapInSlices(
      List.generate(20, (i) => i),
      (_) => turns,
      slice: const Duration(minutes: 1),
    );

    expect(seen, everyElement(0));
  });

  test('an error stops the work and reaches the caller', () async {
    await expectLater(
      mapInSlices([1, 2], (n) => n == 2 ? throw StateError('two') : n),
      throwsStateError,
    );
  });
}
