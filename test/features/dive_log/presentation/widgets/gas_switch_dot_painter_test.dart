import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_colors.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_switch_dot_painter.dart';

/// Records the circles a painter draws, in order.
class _RecordingCanvas implements Canvas {
  final circles = <(Offset, double, Color)>[];

  @override
  void drawCircle(Offset c, double radius, Paint paint) =>
      circles.add((c, radius, paint.color));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// Issue #5500: a switch marker is its gas colour inside the legend's green
// ring, punched out of the lines beneath by the colour behind the chart.
void main() {
  const backdrop = Color(0xFF101418);
  const painter = GasSwitchDotPainter(
    gasColor: GasColors.air,
    ringColor: GasColors.switchMarker,
    backdropColor: backdrop,
  );

  test('draws the backdrop, then the ring, then the gas, each smaller', () {
    final canvas = _RecordingCanvas();
    const at = Offset(40, 12);

    painter.draw(canvas, const FlSpot(0, 0), at);

    expect(canvas.circles.map((c) => c.$1), everyElement(at));
    // Paint holds colours as floats, so compare them as 32-bit ARGB.
    expect(canvas.circles.map((c) => c.$3.toARGB32()), [
      backdrop.toARGB32(),
      GasColors.switchMarker.toARGB32(),
      GasColors.air.toARGB32(),
    ]);
    expect(canvas.circles.map((c) => c.$2), [8.5, 7.0, 4.5]);
  });

  test('its size spans the outer ring', () {
    expect(painter.getSize(const FlSpot(0, 0)), const Size.square(17));
  });

  test('its main colour is the gas', () {
    expect(painter.mainColor, GasColors.air);
  });

  test('lerps every colour and width between two markers', () {
    const to = GasSwitchDotPainter(
      gasColor: GasColors.nitrox,
      ringColor: GasColors.oxygen,
      backdropColor: Colors.white,
      fillRadius: 6.5,
      ringWidth: 4.5,
      backdropWidth: 3.5,
    );

    final mid = painter.lerp(painter, to, 0.5) as GasSwitchDotPainter;

    expect(mid.gasColor, Color.lerp(GasColors.air, GasColors.nitrox, 0.5));
    expect(
      mid.ringColor,
      Color.lerp(GasColors.switchMarker, GasColors.oxygen, 0.5),
    );
    expect(mid.backdropColor, Color.lerp(backdrop, Colors.white, 0.5));
    expect(mid.fillRadius, 5.5);
    expect(mid.ringWidth, 3.5);
    expect(mid.backdropWidth, 2.5);
  });

  test('lerping to another kind of dot gives that dot', () {
    final circle = FlDotCirclePainter(radius: 4);
    expect(painter.lerp(painter, circle, 0.5), same(circle));
    expect(painter.lerp(circle, painter, 0.5), same(painter));
  });

  test('two markers with the same look are equal', () {
    expect(
      painter,
      const GasSwitchDotPainter(
        gasColor: GasColors.air,
        ringColor: GasColors.switchMarker,
        backdropColor: backdrop,
      ),
    );
    expect(
      painter,
      isNot(
        const GasSwitchDotPainter(
          gasColor: GasColors.nitrox,
          ringColor: GasColors.switchMarker,
          backdropColor: backdrop,
        ),
      ),
    );
  });
}
