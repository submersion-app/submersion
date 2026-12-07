import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/profile/event_depth_at_time.dart';

/// The depth an event is given from the profile around it.
void main() {
  double? at(List<(int, double)> points, int timestamp) => eventDepthAtTime(
    points,
    timestamp,
    time: (p) => p.$1,
    depth: (p) => p.$2,
  );

  const profile = [(0, 0.0), (600, 30.0), (1200, 10.0)];

  test('no profile gives no depth', () {
    expect(at(const [], 300), isNull);
  });

  test('an event on a sample takes its depth', () {
    expect(at(profile, 600), 30.0);
    expect(at(profile, 0), 0.0);
  });

  test('an event between samples is interpolated', () {
    expect(at(profile, 300), 15.0);
    expect(at(profile, 900), 20.0);
  });

  test('an event on a sample takes its depth in unsorted samples too', () {
    // The point at the event comes first, so the one read as before it is
    // the earlier sample listed after it.
    expect(at(const [(300, 20.0), (100, 5.0)], 300), 20.0);
  });

  test('samples sharing a time give the last one listed before the event', () {
    // A repeated second keeps the depth read last at that second, as a
    // sorted profile always has.
    expect(
      at(const [(0, 0.0), (600, 30.0), (600, 32.0), (1200, 10.0)], 600),
      32.0,
    );
    expect(at(const [(0, 0.0), (0, 2.0), (600, 30.0)], 300), 16.0);
  });

  test('an event between unsorted samples is interpolated by time', () {
    expect(at(const [(1200, 10.0), (0, 0.0), (600, 30.0)], 300), 15.0);
    expect(at(const [(600, 30.0), (1200, 10.0), (0, 0.0)], 900), 20.0);
  });

  test('an event past either end of unsorted samples takes the nearest', () {
    expect(at(const [(120, 8.0), (60, 5.0)], 10), 5.0);
    expect(at(const [(120, 8.0), (60, 5.0)], 200), 8.0);
  });

  test('an event past either end takes the nearest sample', () {
    expect(at(profile, 1500), 10.0);
    expect(at(const [(60, 5.0), (120, 8.0)], 10), 5.0);
  });
}
