import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_measure_line.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

void main() {
  final frame = LocalFrame(9.05, 47.05);

  LakeSpot spot(double x, double z) {
    final (lon, lat) = frame.toGeo(x, z);
    return LakeSpot(longitude: lon, latitude: lat, elevationMeters: 0);
  }

  LakeMeasureLine line(List<LakeSpot> points, {double exaggeration = 1}) =>
      LakeMeasureLine(
        LakeMeasure(points),
        frame: frame,
        exaggeration: exaggeration,
      );

  group('the points', () {
    final a = spot(0, 0), b = spot(10, 0), c = spot(20, 0);

    test('are added, moved and taken back without changing the old ones', () {
      final one = LakeMeasure([a]);
      final two = one.add(b);
      expect(one.points, [a]);
      expect(two.points, [a, b]);
      expect(two.move(0, c).points, [c, b]);
      expect(two.move(5, c).points, [a, b]);
      expect(two.removeLast().points, [a]);
      expect(const LakeMeasure([]).removeLast().points, isEmpty);
      expect(two.copyWith(points: [c]).points, [c]);
    });
  });

  test('distances are level, along every section', () {
    final l = line([spot(0, 0), spot(30, 40), spot(30, 140)])
      ..read((x, z) => (height: -z, zoom: 1));
    final p = l.profile;
    expect(p.length, closeTo(150, 1e-3));
    expect(p.sections[0], closeTo(50, 1e-3));
    expect(p.sections[1], closeTo(100, 1e-3));
    expect(p.greatestDepth, closeTo(140, 1e-3));
    expect(p.elevationAt(50), closeTo(-40, 1e-3));
    expect(p.elevationAt(100), closeTo(-90, 1e-3));
    expect(p.elevationAt(-1), isNull);
    expect(p.elevationAt(151), isNull);
    final (x, z) = l.pointAt(100)!;
    expect(x, closeTo(30, 1e-3));
    expect(z, closeTo(90, 1e-3));
  });

  test('every corner is sampled and the samples run along the line', () {
    final l = line([spot(0, 0), spot(1, 0), spot(1000, 0)]);
    final at = l.samples.map((s) => s.distance).toList();
    for (final stop in l.stops) {
      expect(at.any((d) => (d - stop).abs() < 1e-6), isTrue);
    }
    for (var i = 1; i < at.length; i++) {
      expect(at[i], greaterThan(at[i - 1]));
    }
    expect(at.length, lessThan(LakeMeasureLine.sampleCount * 1.2));
  });

  test('an exaggerated terrain gives the true depth', () {
    final l = line([spot(0, 0), spot(10, 0)], exaggeration: 3)
      ..read((_, _) => (height: -90, zoom: 1));
    expect(l.profile.greatestDepth, closeTo(30, 1e-9));
  });

  test('the way along the bed, the straight way and the difference', () {
    // Down 30 m over 40 m, level for 60 m.
    double bed(double x) => x < 40 ? -x * 0.75 : -30;
    final two = line([spot(0, 0), spot(100, 0)])
      ..read((x, _) => (height: bed(x), zoom: 1));
    expect(two.profile.length, closeTo(100, 1e-3));
    expect(two.profile.bedLength, closeTo(110, 0.1));
    expect(two.profile.drops, [closeTo(30, 1e-6)]);
    expect(two.profile.straightLength, closeTo(104.403, 1e-2));

    final three = line([spot(0, 0), spot(40, 0), spot(100, 0)])
      ..read((x, _) => (height: bed(x), zoom: 1));
    expect(three.profile.bedSections.first, closeTo(50, 0.05));
    expect(three.profile.bedSections.last, closeTo(60, 0.05));
    expect(three.profile.straightLength, closeTo(110, 0.05));
    expect(three.profile.drops, [closeTo(30, 1e-6), closeTo(0, 1e-6)]);
    expect(three.profile.straightSections, [
      closeTo(50, 0.05),
      closeTo(60, 0.05),
    ]);
  });

  test('a gap leaves the way along the bed unknown, there only', () {
    final l = line([spot(0, 0), spot(100, 0), spot(200, 0)])
      ..read((x, _) => x > 40 && x < 60 ? null : (height: -10, zoom: 1));
    expect(l.profile.bedSections, [isNull, closeTo(100, 1e-3)]);
    expect(l.profile.bedLength, isNull);
    expect(l.profile.straightLength, closeTo(200, 1e-3));
  });

  test('a gap in the survey stays a gap', () {
    final l = line([spot(0, 0), spot(100, 0)])
      ..read((x, _) => x > 40 && x < 60 ? null : (height: -10, zoom: 1));
    expect(l.profile.elevationAt(50), isNull);
    expect(l.profile.elevationAt(20), closeTo(-10, 1e-9));
    expect(l.profile.greatestDepth, closeTo(10, 1e-9));
  });

  test('finer terrain replaces coarse, never the other way round', () {
    final l = line([spot(0, 0), spot(100, 0)]);
    expect(l.read((_, _) => (height: -10, zoom: 12)), isTrue);
    expect(l.read((_, _) => (height: -99, zoom: 12)), isFalse);
    expect(l.read((_, _) => (height: -12, zoom: 15)), isTrue);
    expect(l.read((_, _) => (height: -10, zoom: 12)), isFalse);
    expect(l.profile.greatestDepth, closeTo(12, 1e-9));
  });

  test('a longer line keeps what was known of the sections it shares', () {
    LakeMeasureLine grown(List<LakeSpot> points, LakeMeasureLine before) =>
        LakeMeasureLine(
          LakeMeasure(points),
          frame: frame,
          exaggeration: 1,
          before: before,
        );
    final a = spot(0, 0), b = spot(100, 0), c = spot(500, 0);
    final fine = line([a, b])..read((x, _) => (height: -x, zoom: 15));
    // Seen from afar now: everything is coarse and too shallow.
    final more = grown([a, b, c], fine)..read((_, _) => (height: -1, zoom: 10));
    expect(more.profile.elevationAt(50), closeTo(-50, 1e-6));
    expect(more.profile.elevationAt(99), closeTo(-99, 1.5));
    expect(more.profile.elevationAt(400), closeTo(-1, 1e-6));
    // A moved point changes the sections beside it, those only.
    final moved = grown([a, b, spot(400, 100)], more)
      ..read((_, _) => (height: -2, zoom: 9));
    expect(moved.profile.elevationAt(50), closeTo(-50, 1e-6));
    expect(moved.profile.elevationAt(300), closeTo(-2, 1e-6));
    // Finer terrain still wins, and a taken back point leaves no trace.
    final back = grown([a, b], moved)..read((_, _) => (height: -7, zoom: 16));
    expect(back.profile.greatestDepth, closeTo(7, 1e-6));
  });

  test('a point keeps its height though no section beside it stays', () {
    LakeMeasureLine after(List<LakeSpot> points, LakeMeasureLine before) =>
        LakeMeasureLine(
          LakeMeasure(points),
          frame: frame,
          exaggeration: 1,
          before: before,
        );
    final a = spot(0, 0), b = spot(100, 0), c = spot(200, 0);
    final one = line([a])..read((_, _) => (height: -83.5, zoom: 15));
    // Its tile is gone when the second point is set, or a coarse one is there.
    final gap = after([a, b], one)
      ..read((x, _) => x < 50 ? null : (height: -20, zoom: 15));
    expect(gap.profile.stopElevations, [-83.5, -20]);
    expect(gap.profile.straightLength, isNotNull);
    final coarse = after([a, b], one)..read((_, _) => (height: -80, zoom: 10));
    expect(coarse.profile.stopElevations, [-83.5, -80]);
    // Of three points the middle one is dragged, then taken out.
    final three = after([a, b, c], one)
      ..read((_, _) => (height: -50, zoom: 14));
    final moved = after([a, spot(100, 60), c], three)
      ..read((_, _) => (height: -1, zoom: 9));
    expect(moved.profile.stopElevations, [-83.5, -1, -50]);
    final out = after([a, c], moved)..read((_, _) => (height: -1, zoom: 9));
    expect(out.profile.stopElevations, [-83.5, -50]);
    // Finer terrain still wins.
    out.read((_, _) => (height: -84, zoom: 16));
    expect(out.profile.stopElevations, [-84, -84]);
  });

  test('points on the same spot can be added to', () {
    final a = spot(0, 0), b = spot(100, 0);
    var l = line([a])..read((_, _) => (height: -30, zoom: 15));
    for (final points in [
      [a, a],
      [a, a, a],
      [a, a, b],
      [a, a, b, b],
      [a, a],
    ]) {
      l = LakeMeasureLine(
        LakeMeasure(points),
        frame: frame,
        exaggeration: 1,
        before: l,
      )..read((_, _) => (height: -1, zoom: 9));
      expect(l.profile.stops, hasLength(points.length));
      expect(l.profile.stopElevations, [
        for (final p in points) p == a ? -30 : -1,
      ]);
    }
  });

  test('a far point takes no detail from the sections before it', () {
    LakeMeasureLine after(List<LakeSpot> points, LakeMeasureLine before) =>
        LakeMeasureLine(
          LakeMeasure(points),
          frame: frame,
          exaggeration: 1,
          before: before,
        );
    // A hole 3 m wide, 40 m deep, in terrain that is loaded no more later.
    double bed(double x) => (x - 101).abs() < 1.5 ? -40 : -10;
    final a = spot(0, 0), b = spot(200, 0);
    final near = line([a, b])..read((x, _) => (height: bed(x), zoom: 15));
    final bottom = near.profile.bedLength!;
    var l = near;
    for (final far in [20000.0, 900.0, 5000.0]) {
      l = after([a, b, spot(far, 0)], l)..read((_, _) => (height: -5, zoom: 9));
      expect(l.profile.greatestDepth, closeTo(40, 1e-6), reason: '$far');
      expect(l.profile.bedSections.first, closeTo(bottom, 1e-3));
      expect(l.samples.length, lessThan(LakeMeasureLine.sampleCount * 2.5));
    }
    // A section with more room than it was read with keeps its spots as well.
    final coarse = line([a, b, spot(1200, 0)])
      ..read((x, _) => (height: bed(x), zoom: 12));
    final held = coarse.profile.greatestDepth;
    final alone = after([a, b], coarse)..read((_, _) => (height: -1, zoom: 9));
    expect(alone.profile.greatestDepth, held);
    expect(alone.samples.length, greaterThan(LakeMeasureLine.sampleCount));
    // What lies between them gives way to equally fine terrain.
    expect(alone.read((x, _) => (height: -12, zoom: 12)), isTrue);
    expect(alone.profile.samples.map((s) => s.elevation), contains(-12));
  });

  test('a point beside a gap keeps its own height', () {
    final l = line([spot(0, 0), spot(100, 0), spot(200, 0)])
      ..read((x, _) => x > 100.5 && x < 150 ? null : (height: -x, zoom: 1));
    expect(l.profile.drops, [closeTo(100, 0.6), closeTo(100, 0.6)]);
    expect(l.profile.straightSections.first, isNotNull);
  });

  test('a section squeezed by a far point comes back as it was', () {
    LakeMeasureLine after(List<LakeSpot> points, LakeMeasureLine before) =>
        LakeMeasureLine(
          LakeMeasure(points),
          frame: frame,
          exaggeration: 1,
          before: before,
        );
    // A hole between the points, 30 m deep.
    double bed(double x) => x > 80 && x < 120 ? -40 : -10;
    final a = spot(0, 0), b = spot(200, 0), far = spot(20000, 0);
    var l = line([a, b])..read((x, _) => (height: bed(x), zoom: 12));
    final bottom = l.profile.bedLength!;
    for (var i = 0; i < 5; i++) {
      l = after([a, b, far], l)..read((x, _) => (height: bed(x), zoom: 9));
      l = after([a, b], l)..read((_, _) => (height: -1, zoom: 9));
    }
    expect(l.profile.greatestDepth, closeTo(40, 1e-6));
    expect(l.profile.bedLength, closeTo(bottom, 1e-3));
    // What lies between two readings gives way to the terrain itself.
    final odd = after([a, b, spot(260, 0)], l)
      ..read((_, _) => (height: -5, zoom: 12));
    expect(odd.profile.samples.map((s) => s.elevation), contains(-5));
    expect(odd.read((_, _) => (height: -6, zoom: 12)), isFalse);
  });

  test('no point, one point and two on the same spot draw no section', () {
    for (final points in [
      <LakeSpot>[],
      [spot(5, 5)],
      [spot(5, 5), spot(5, 5)],
    ]) {
      final l = line(points)..read((_, _) => (height: -10, zoom: 1));
      expect(l.profile.length, 0);
      expect(l.stops, hasLength(points.length));
      expect(l.profile.elevationAt(0), points.isEmpty ? isNull : isNotNull);
      expect(l.pointAt(0), points.isEmpty ? isNull : isNotNull);
    }
  });

  test('a line on land has no depth', () {
    final l = line([spot(0, 0), spot(100, 0)])
      ..read((_, _) => (height: 20, zoom: 1));
    expect(l.profile.greatestDepth, isNull);
  });
}
