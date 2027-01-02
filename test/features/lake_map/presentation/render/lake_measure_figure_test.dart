import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_measure_figure.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

void main() {
  LakeLabelPlacer placer({Iterable<Rect> taken = const []}) => LakeLabelPlacer(
    area: const Rect.fromLTWH(0, 0, 400, 200),
    style: const TextStyle(fontSize: 10),
    plate: const Color(0xFFFFFFFF),
    textScaler: TextScaler.noScaling,
    taken: taken,
  );

  List<Rect> plates(void Function(Canvas canvas) paint) {
    final canvas = TestRecordingCanvas();
    paint(canvas);
    return [
      for (final i in canvas.invocations)
        if (i.invocation.memberName == #drawRRect)
          (i.invocation.positionalArguments.first as RRect).outerRect,
    ];
  }

  test('an arrow says deeper or shallower than the first point, and none is '
      'level with it', () {
    final labels = lakeSectionLabels(
      const LakeProfile(
        stops: [0, 100, 200, 300],
        samples: [
          (distance: 0, elevation: -50),
          (distance: 100, elevation: -60),
          (distance: 200, elevation: -50.01),
          (distance: 300, elevation: -40),
        ],
      ),
      const UnitFormatter(AppSettings()),
    );
    expect(labels.map((l) => l.drop), [
      '1–2: ↓ 10.0m',
      '1–3: 0.0m',
      '1–4: ↑ 10.0m',
    ]);
  });

  test('two points need no numbers to say which two are compared', () {
    final labels = lakeSectionLabels(
      const LakeProfile(
        stops: [0, 100],
        samples: [
          (distance: 0, elevation: -50),
          (distance: 100, elevation: -60),
        ],
      ),
      const UnitFormatter(AppSettings()),
    );
    expect(labels.single.drop, '↓ 10.0m');
  });

  test('with more than two points a difference is beside its point, not on '
      'the line down from the highest one', () {
    // Depths of 10, 2 and 6 m: the line down to point 3 is as long as the
    // difference to point 1, but goes down where that goes up.
    const points = [Offset(20, 180), Offset(200, 20), Offset(380, 100)];
    const figure = LakeMeasureFigure(
      points: points,
      levels: [Offset(20, 20), Offset(200, 20), Offset(380, 20)],
    );
    const labels = <LakeSectionLabels>[
      (level: '', straight: null, drop: '1–2: ↑ 8.0m'),
      (level: '', straight: null, drop: '1–3: ↑ 4.0m'),
    ];
    for (final (beside, dot) in [(false, 0.0), (true, 11.0)]) {
      final dots = [
        for (final p in points) Rect.fromCircle(center: p, radius: dot),
      ];
      final shown = plates(
        (canvas) => figure.paintLabels(
          canvas,
          labels,
          placer(taken: dots),
          beside: beside,
        ),
      ).where((plate) => plate.width > 20).toList();
      expect(shown, hasLength(2), reason: '$beside');
      for (final (i, plate) in shown.indexed) {
        final point = points[i + 1];
        final nearest = Offset(
          point.dx.clamp(plate.left, plate.right),
          point.dy.clamp(plate.top, plate.bottom),
        );
        final off = (nearest - point).distance;
        expect(off, inInclusiveRange(math.max(1, dot), 12), reason: '$beside');
      }
      expect(shown.last.contains(const Offset(380, 60)), isFalse);
    }
  });

  test('a difference may be wider than its section, which it names', () {
    List<Rect> of(double section) => plates(
      (canvas) =>
          LakeMeasureFigure(
            points: [for (var i = 0; i < 3; i++) Offset(100 + i * section, 60)],
            levels: [for (var i = 0; i < 3; i++) Offset(100 + i * section, 60)],
          ).paintLabels(canvas, const [
            (level: '', straight: null, drop: null),
            (level: '', straight: null, drop: '1–3: ↑ 4.0m'),
          ], placer()),
    ).where((plate) => plate.width > 20).toList();
    final shown = of(80);
    expect(shown, hasLength(1));
    expect(shown.single.width, inInclusiveRange(80, 160));
    expect(of(20), isEmpty, reason: 'seen from far away');
  });

  test('beside a point at the edge a label does not cover it', () {
    for (final point in const [
      Offset(0, 199),
      Offset(400, 199),
      Offset(400, 1),
      Offset(200, 199),
    ]) {
      final shown = plates(
        (canvas) => placer().write(
          canvas,
          '1–3: ↑ 4.0m',
          point,
          room: 300,
          around: true,
        ),
      );
      expect(shown, hasLength(1), reason: '$point');
      expect(shown.single.contains(point), isFalse, reason: '$point');
      expect(shown.single.left, greaterThanOrEqualTo(0));
      expect(shown.single.right, lessThanOrEqualTo(400));
    }
  });

  test('the differences add up from the first point, the straight ways do '
      'not', () {
    LakeProfile of(double? first) => LakeProfile(
      stops: const [0, 40, 100],
      samples: [
        (distance: 0, elevation: first),
        (distance: 40, elevation: -12),
        (distance: 100, elevation: -20),
      ],
    );
    const units = UnitFormatter(AppSettings());
    expect(lakeSectionLabels(of(-5), units), [
      (level: '40 m', straight: '41 m', drop: '1–2: ↓ 7.0m'),
      (level: '60 m', straight: '61 m', drop: '1–3: ↓ 15.0m'),
    ]);
    // Without a depth at the first point there is nothing to compare with.
    expect(lakeSectionLabels(of(null), units).map((l) => l.drop), [null, null]);
  });

  test('labels give way to each other, and stay inside', () {
    final shown = plates((canvas) {
      final p = placer(taken: [const Rect.fromLTWH(180, 90, 40, 20)]);
      for (var i = 0; i < 3; i++) {
        p.write(canvas, '120 m', const Offset(200, 100), room: 300);
      }
      p.write(canvas, '120 m', const Offset(400, 50), room: 300);
    });
    expect(shown, hasLength(greaterThan(1)));
    for (final (i, a) in shown.indexed) {
      expect(a.right, lessThanOrEqualTo(400));
      expect(shown.skip(i + 1).any(a.overlaps), isFalse);
    }
  });

  test('a section too small on the screen, or off it, has no label', () {
    final shown = plates((canvas) {
      placer()
        ..write(canvas, '120 m', const Offset(200, 100), room: 20)
        ..write(canvas, '120 m', const Offset(900, 100), room: 300);
    });
    expect(shown, isEmpty);
  });

  test('two points get all three sizes, flat ones too', () {
    for (final deep in [60.0, 180.0]) {
      final figure = LakeMeasureFigure(
        points: [const Offset(10, 60), Offset(390, deep)],
        levels: const [Offset(10, 60), Offset(390, 60)],
      );
      final shown = plates(
        (canvas) => figure.paintLabels(canvas, const [
          (level: '333 m', straight: '337 m', drop: '↓ 47.5m'),
        ], placer()),
      );
      expect(shown, hasLength(3), reason: '$deep');
    }
  });

  test('the difference stays on the upright side when the terrain drawn is '
      'coarser than the one read', () {
    // The shallower second point is drawn a little off its level spot.
    const figure = LakeMeasureFigure(
      points: [Offset(20, 180), Offset(300, 62)],
      levels: [Offset(20, 60), Offset(300, 60)],
    );
    final shown = plates(
      (canvas) => figure.paintLabels(canvas, const [
        (level: '333 m', straight: '337 m', drop: '↑ 20.0m'),
      ], placer()),
    );
    expect(shown, hasLength(3));
    expect(shown.last.center.dx, lessThan(60));
    expect(shown.last.center.dy, closeTo(120, 15));
  });

  test('from above each distance is on the outer side of its line', () {
    // A point, one far above it and back down to the left: a narrow angle.
    const spots = [Offset(220, 180), Offset(200, 60), Offset(160, 190)];
    const figure = LakeMeasureFigure(points: spots, levels: spots);
    final shown = plates(
      (canvas) => figure.paintLabels(
        canvas,
        const [
          (level: '333 m', straight: null, drop: null),
          (level: '411 m', straight: null, drop: null),
        ],
        placer(),
        beside: true,
      ),
    );
    expect(shown, hasLength(2));
    expect(shown.first.left, greaterThan(210));
    expect(shown.last.right, lessThan(180));
  });

  test('beside a small figure the labels leave it free', () {
    const figure = LakeMeasureFigure(
      points: [Offset(150, 60), Offset(220, 130)],
      levels: [Offset(150, 60), Offset(220, 90)],
    );
    final shown = plates(
      (canvas) => figure.paintLabels(
        canvas,
        const [(level: '33 m', straight: '37 m', drop: '↓ 9m')],
        placer(),
        beside: true,
      ),
    );
    expect(shown, hasLength(3));
    for (final plate in shown) {
      expect(plate.contains(const Offset(197, 93)), isFalse, reason: '$plate');
    }
  });

  test('parts that are not known or not in view are left out', () {
    const figure = LakeMeasureFigure(
      points: [Offset(10, 60), null, Offset(390, 90)],
      levels: [Offset(10, 60), Offset(200, 60), null],
    );
    final canvas = TestRecordingCanvas();
    figure
      ..paintFill(canvas, const Color(0xFF000000))
      ..paintLines(canvas, const Color(0xFF000000), 2)
      ..paintLabels(canvas, const [
        (level: '190 m', straight: null, drop: null),
        (level: '190 m', straight: null, drop: null),
      ], placer());
    final lines = canvas.invocations.where(
      (i) => i.invocation.memberName == #drawLine,
    );
    expect(lines, hasLength(1), reason: 'the first part of the level line');
  });
}
