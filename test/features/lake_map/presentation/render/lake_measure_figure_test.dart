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
    expect(labels.map((l) => l.drop), ['↓ 10.0m', '0.0m', '↑ 10.0m']);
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
      (level: '40 m', straight: '41 m', drop: '↓ 7.0m'),
      (level: '60 m', straight: '61 m', drop: '↓ 15.0m'),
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
