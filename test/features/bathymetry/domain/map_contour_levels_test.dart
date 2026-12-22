import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/bathymetry/domain/map_contour_levels.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';

void main() {
  List<double> depths(
    double gridMax, {
    double scale = 60,
    double unit = 1.0,
    String symbol = 'm',
    SeascapeAppearance appearance = const SeascapeAppearance(),
  }) => mapContourLevels(
    scaleMaxMeters: scale,
    gridMaxDepthMeters: gridMax,
    displayUnitInMeters: unit,
    depthSymbol: symbol,
    appearance: appearance,
  ).map((l) => l.depthMeters).toList();

  test('the scale is 60 m unless the diver set a ramp range', () {
    expect(mapDepthScaleMeters(const SeascapeAppearance()), 60);
    expect(
      mapDepthScaleMeters(const SeascapeAppearance(rampMaxDepthMeters: 30)),
      30,
    );
  });

  test('auto levels take their step from the scale, not the square', () {
    expect(depths(12), [5, 10]);
    expect(depths(40).first, 5);
    expect(depths(40)[1], 10);
  });

  test('lines continue past the end of the scale', () {
    final deep = depths(100);
    expect(deep.first, 5);
    expect(deep.last, 100);
    expect(deep, hasLength(20));
  });

  test('far below the scale only every 25th line is drawn', () {
    // A wall to 2,000 m: every 5 m line to five times the scale (300 m),
    // then one every 125 m, instead of 400 lines merging into one band.
    final abyss = depths(2000);
    expect(abyss.where((d) => d <= 300), [for (var d = 5; d <= 300; d += 5) d]);
    expect(abyss.where((d) => d > 300), [
      for (var d = 375; d <= 2000; d += 125) d,
    ]);
    expect(abyss.length, lessThan(80));
  });

  test('the levels of a shallower square are those of a deeper one', () {
    // Neighbouring squares must draw the same lines where they meet.
    final deeper = depths(2000);
    final shallower = depths(900);
    expect(deeper.take(shallower.length), shallower);
  });

  test('every fifth line is major and every line is labelled', () {
    final levels = mapContourLevels(
      scaleMaxMeters: 60,
      gridMaxDepthMeters: 30,
      displayUnitInMeters: 1.0,
      depthSymbol: 'm',
      appearance: const SeascapeAppearance(),
    );
    expect(levels.map((l) => l.isMajor), [
      false,
      false,
      false,
      false,
      true,
      false,
    ]);
    expect(levels.map((l) => l.label), [
      '5 m',
      '10 m',
      '15 m',
      '20 m',
      '25 m',
      '30 m',
    ]);
  });

  test('a feet diver gets a feet step and feet labels', () {
    final levels = mapContourLevels(
      scaleMaxMeters: 60,
      gridMaxDepthMeters: 15,
      displayUnitInMeters: 0.3048,
      depthSymbol: 'ft',
      appearance: const SeascapeAppearance(),
    );
    expect(levels.map((l) => l.label), ['20 ft', '40 ft']);
    expect(levels.first.depthMeters, closeTo(6.096, 1e-9));
  });

  test('custom levels are used as the diver set them', () {
    const appearance = SeascapeAppearance(
      contourMode: SeascapeContourMode.custom,
      customLevels: [
        SeascapeContourLevel(depthMeters: 18),
        SeascapeContourLevel(depthMeters: 3),
      ],
    );
    expect(depths(5, appearance: appearance), [3, 18]);
  });

  test('a dry square gets no lines', () {
    expect(depths(0), isEmpty);
  });
}
