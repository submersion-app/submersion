import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/services/recorded_reading_gaps.dart';

/// A computer that reads every few samples draws one line; a computer that
/// went quiet leaves a gap (#5299).
void main() {
  List<int> every(int seconds, int count) => [
    for (var i = 0; i < count; i++) i * seconds,
  ];

  test('holds a reading across the samples between two readings', () {
    final readings = <int?>[600, null, 540, null, 480];

    expect(holdShortReadingGaps(readings, every(10, 5)), [
      600,
      600,
      540,
      540,
      480,
    ]);
  });

  test('leaves a stretch of more than a minute blank', () {
    final readings = <int?>[
      600, 590, 580, null, null, null, null, null, null, 300, 290, 280, //
    ];

    final held = holdShortReadingGaps(readings, every(10, readings.length));

    expect(held.sublist(3, 9), everyElement(isNull));
    expect(held[2], 580);
    expect(held[9], 300);
  });

  test('bridges three of the usual intervals for a slow computer', () {
    // Readings every 30 s, then a 90 s stretch that holds and a 120 s one
    // that breaks.
    final values = {0: 1.0, 3: 2.0, 6: 3.0, 15: 4.0, 27: 5.0, 30: 6.0, 33: 7.0};
    final readings = <double?>[for (var i = 0; i < 34; i++) values[i]];

    final held = holdShortReadingGaps(readings, every(10, readings.length));

    expect(held[4], 2.0);
    expect(held[10], 3.0);
    expect(held[20], isNull);
    expect(held[28], 5.0);
  });

  test('keeps the samples before the first reading blank', () {
    final readings = <int?>[null, null, 600, null, 540];

    final held = holdShortReadingGaps(readings, every(10, 5));

    expect(held.take(2), everyElement(isNull));
    expect(held[3], 600);
  });

  test('holds the last reading for a minute, then goes blank', () {
    final readings = <int?>[600, null, null, null, null, null, null, null];

    final held = holdShortReadingGaps(readings, every(10, 8));

    expect(held.sublist(1, 7), everyElement(600));
    expect(held[7], isNull);
  });

  test('returns a curve without readings as it is', () {
    final readings = <int?>[null, null];

    expect(holdShortReadingGaps(readings, every(10, 2)), same(readings));
  });
}
