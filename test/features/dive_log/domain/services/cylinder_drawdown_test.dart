import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_drawdown.dart';

const _env = DiveEnvironment.standard;

List<DiveProfilePoint> _profile(List<(int, double)> samples) => [
  for (final (t, d) in samples) DiveProfilePoint(timestamp: t, depth: d),
];

List<TankPressurePoint> _series(List<(int, double)> samples) => [
  for (final (t, bar) in samples)
    TankPressurePoint(tankId: 't1', timestamp: t, pressure: bar),
];

/// One cylinder's logged drop spread over the time it was breathed (#5308).
void main() {
  // A flat 10 m dive: every minute weighs the same.
  final flat = _profile([(0, 10), (600, 10), (1200, 10)]);

  test('without a series the drop follows time and ambient pressure', () {
    final drawdown = cylinderDrawdown(
      startBar: 200,
      endBar: 80,
      windows: const [(start: 0, end: 1200)],
      profile: flat,
      environment: _env,
    )!;
    expect(drawdown.totalDrop, 120);
    expect(drawdown.dropBetween(0, 600), closeTo(60, 1e-9));
    expect(drawdown.dropBetween(600, 1200), closeTo(60, 1e-9));
    expect(drawdown.seriesCoverage, 0);
  });

  test('deeper time draws more of the drop than shallow time', () {
    final profile = _profile([(0, 20), (600, 20), (601, 0.0), (1200, 0.0)]);
    final drawdown = cylinderDrawdown(
      startBar: 200,
      endBar: 100,
      windows: const [(start: 0, end: 1200)],
      profile: profile,
      environment: _env,
    )!;
    // 3 bar ambient against about 1 bar: three quarters of the gas.
    expect(drawdown.dropBetween(0, 600), greaterThan(70));
    expect(drawdown.totalDrop, 100);
  });

  test('a full series shapes the drop and is scaled to the logged one', () {
    final drawdown = cylinderDrawdown(
      startBar: 200,
      endBar: 80,
      windows: const [(start: 0, end: 1200)],
      profile: flat,
      environment: _env,
      // The series says 3/4 of its drop came in the first half, and ends at
      // 90 bar where the gauge read 80.
      series: _series([(0, 200), (600, 117.5), (1200, 90)]),
    )!;
    expect(drawdown.seriesCoverage, 1);
    expect(drawdown.dropBetween(0, 600), closeTo(90, 1e-9));
    expect(drawdown.dropBetween(600, 1200), closeTo(30, 1e-9));
    expect(drawdown.totalDrop, 120);
  });

  test('a series that ends early keeps its readings (#5308 A)', () {
    final drawdown = cylinderDrawdown(
      startBar: 200,
      endBar: 80,
      windows: const [(start: 0, end: 1200)],
      profile: flat,
      environment: _env,
      // Readings only for the first five minutes, then nothing.
      series: _series([(0, 200), (300, 190)]),
    )!;
    expect(drawdown.seriesCoverage, closeTo(0.25, 1e-9));
    // What the series read stands; the rest of the logged drop goes over
    // the time it did not read.
    expect(drawdown.dropBetween(0, 300), closeTo(10, 1e-9));
    expect(drawdown.dropBetween(300, 750), closeTo(55, 1e-9));
    expect(drawdown.dropBetween(750, 1200), closeTo(55, 1e-9));
    expect(drawdown.partialSeries, isTrue);
  });

  test('a flat series says nothing and the drop follows time', () {
    final drawdown = cylinderDrawdown(
      startBar: 200,
      endBar: 80,
      windows: const [(start: 0, end: 1200)],
      profile: flat,
      environment: _env,
      series: _series([(0, 200), (1200, 200)]),
    )!;
    expect(drawdown.dropBetween(0, 600), closeTo(60, 1e-9));
  });

  test('no drop is drawn outside the breathing windows', () {
    final drawdown = cylinderDrawdown(
      startBar: 200,
      endBar: 140,
      windows: const [(start: 0, end: 300), (start: 900, end: 1200)],
      profile: flat,
      environment: _env,
    )!;
    expect(drawdown.dropBetween(300, 900), 0);
    expect(drawdown.dropBetween(0, 300), closeTo(30, 1e-9));
    expect(drawdown.pressureAt(1200), closeTo(140, 1e-9));
    expect(drawdown.breathedSecondsBetween(0, 1200), 600);
  });

  test('a rise in pressure is no gas used', () {
    final drawdown = cylinderDrawdown(
      startBar: 100,
      endBar: 120,
      windows: const [(start: 0, end: 1200)],
      profile: flat,
      environment: _env,
    )!;
    expect(drawdown.totalDrop, 0);
    expect(drawdown.dropBetween(0, 1200), 0);
  });

  test('no breathing windows give no drawdown', () {
    expect(
      cylinderDrawdown(
        startBar: 200,
        endBar: 100,
        windows: const [],
        profile: flat,
        environment: _env,
      ),
      isNull,
    );
  });

  test('a series that fell more than the gauge is scaled down', () {
    final drawdown = cylinderDrawdown(
      startBar: 200,
      endBar: 180,
      windows: const [(start: 0, end: 1200)],
      profile: flat,
      environment: _env,
      series: _series([(0, 200), (300, 160)]),
    )!;
    expect(drawdown.dropBetween(0, 300), closeTo(20, 1e-9));
    expect(drawdown.dropBetween(300, 1200), 0);
  });

  test('a series covering most of the dive spreads the edges at its rate', () {
    final drawdown = cylinderDrawdown(
      startBar: 200,
      endBar: 80,
      windows: const [(start: 0, end: 1200)],
      profile: flat,
      environment: _env,
      // Readings to 1140 s, at 0.1 bar/s, ending at 86 where the gauge read
      // 80: the last minute goes at the series' rate, then all is scaled.
      series: _series([(0, 200), (1140, 86)]),
    )!;
    expect(drawdown.partialSeries, isFalse);
    expect(drawdown.dropBetween(1140, 1200), closeTo(6, 1e-9));
    expect(drawdown.totalDrop, 120);
  });
}
