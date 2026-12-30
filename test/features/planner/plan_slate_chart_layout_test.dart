import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/planner/data/services/plan_slate_chart_layout.dart';

/// The slate chart's plot area, in points.
const _plotHeight = 62.0;
const _top = 5.0;
const _bottom = _top + _plotHeight;

void main() {
  group('planSlateDepthStep', () {
    test('ordinary depths keep the steps of the chart on screen', () {
      expect(planSlateDepthStep(44, plotHeight: _plotHeight), 10);
      expect(planSlateDepthStep(66, plotHeight: _plotHeight), 20);
      expect(planSlateDepthStep(144, plotHeight: _plotHeight), 30);
    });

    test('a single label height falls back to the widest step', () {
      // A 600 ft axis cannot fit even two labels in this space.
      expect(planSlateDepthStep(600, plotHeight: planSlateLabelHeight), 500);
    });

    test('labels stay legible in metres and feet down to 200 m', () {
      for (var metres = 3; metres <= 200; metres++) {
        for (final scale in [1.0, 3.28084]) {
          final maxDepth = metres * 1.1 * scale;
          final step = planSlateDepthStep(maxDepth, plotHeight: _plotHeight);
          expect(
            step / maxDepth * _plotHeight,
            greaterThanOrEqualTo(planSlateLabelHeight),
            reason: '$metres m at scale $scale',
          );
          // At least one depth is still marked below the surface.
          expect(step, lessThan(maxDepth), reason: '$metres m');
        }
      }
    });
  });

  group('placePlanSlateStopLabels', () {
    List<PlanSlateLabelSpot> place(List<PlanSlateLabelSpot> wanted) =>
        placePlanSlateStopLabels(wanted, top: _top, bottom: _bottom);

    test('labels with room keep their own places', () {
      final wanted = [
        (label: 'stop 1', x: 100.0, y: 30.0),
        (label: 'stop 2', x: 160.0, y: 20.0),
      ];
      expect(place(wanted), wanted);
    });

    test('a label that collides moves below its neighbour', () {
      final placed = place([
        (label: 'stop 1', x: 100.0, y: 30.0),
        (label: 'stop 2', x: 110.0, y: 28.0),
      ]);
      expect(placed.map((s) => s.label), ['stop 1', 'stop 2']);
      expect(placed.last.y, 40);
    });

    test('a label with nowhere near its stop to go is left out', () {
      // Two deep stops at the foot of the plot: no line left below.
      final placed = place([
        (label: 'stop 1', x: 100.0, y: 56.0),
        (label: 'stop 2', x: 108.0, y: 54.0),
        (label: 'stop 3', x: 150.0, y: 40.0),
      ]);
      expect(placed.map((s) => s.label), ['stop 1', 'stop 3']);
    });

    test('a label naming an air break keeps the next one off its end', () {
      final placed = place([
        (label: "20ft · 18' (+5')", x: 100.0, y: 20.0),
        (label: "10ft · 33'", x: 150.0, y: 18.0),
      ]);
      expect(placed.last.y, 30);
    });

    test('a deep trimix ascent never prints one label on another', () {
      // 13 stops from 42 m on a 75 m dive, closing up in time and depth.
      final placed = place([
        for (var i = 0; i < 13; i++)
          (
            label: "${42 - 3 * i}m · 2'",
            x: 133.0 + 8 * i + 1.6 * i * i,
            y: _top + _plotHeight * (42 - 3 * i) / 82.5 + 2,
          ),
      ]);
      expect(placed.length, greaterThan(3));
      for (final (i, a) in placed.indexed) {
        expect(a.y, inInclusiveRange(_top, _bottom - planSlateLabelHeight));
        for (final b in placed.skip(i + 1)) {
          final apart =
              a.x + planSlateLabelWidth(a.label) <= b.x ||
              (a.y - b.y).abs() >= planSlateLabelHeight - 1e-9;
          expect(apart, isTrue, reason: '${a.label} and ${b.label}');
        }
      }
    });
  });
}
