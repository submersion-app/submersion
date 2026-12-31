import 'dart:ui';

import 'package:fl_chart/fl_chart.dart';

/// A gas switch marker on the profile: a dot in the colour of the gas
/// switched to, inside a ring in the switch colour the legend shows, with an
/// outer ring in the colour behind the chart that punches it out of the lines
/// beneath (issue #5500).
///
/// The gas colour alone was not enough: Air is orange, the colour of the
/// cylinder pressure lines a sidemount diver's switches sit beside, and the
/// legend showed the switches green.
class GasSwitchDotPainter extends FlDotPainter {
  const GasSwitchDotPainter({
    required this.gasColor,
    required this.ringColor,
    required this.backdropColor,
    this.fillRadius = 4.5,
    this.ringWidth = 2.5,
    this.backdropWidth = 1.5,
  });

  /// The colour of the gas switched to.
  final Color gasColor;

  /// The switch colour, the one the legend's gas switch entry shows.
  final Color ringColor;

  /// The colour behind the chart.
  final Color backdropColor;

  /// Radius of the gas colour fill.
  final double fillRadius;

  /// Width of the switch ring around the fill.
  final double ringWidth;

  /// Width of the backdrop ring around the switch ring.
  final double backdropWidth;

  double get _outerRadius => fillRadius + ringWidth + backdropWidth;

  @override
  void draw(Canvas canvas, FlSpot spot, Offset offsetInCanvas) {
    canvas
      ..drawCircle(offsetInCanvas, _outerRadius, Paint()..color = backdropColor)
      ..drawCircle(
        offsetInCanvas,
        fillRadius + ringWidth,
        Paint()..color = ringColor,
      )
      ..drawCircle(offsetInCanvas, fillRadius, Paint()..color = gasColor);
  }

  @override
  Size getSize(FlSpot spot) => Size.square(_outerRadius * 2);

  @override
  Color get mainColor => gasColor;

  @override
  FlDotPainter lerp(FlDotPainter a, FlDotPainter b, double t) {
    if (a is! GasSwitchDotPainter || b is! GasSwitchDotPainter) return b;
    return GasSwitchDotPainter(
      gasColor: Color.lerp(a.gasColor, b.gasColor, t)!,
      ringColor: Color.lerp(a.ringColor, b.ringColor, t)!,
      backdropColor: Color.lerp(a.backdropColor, b.backdropColor, t)!,
      fillRadius: lerpDouble(a.fillRadius, b.fillRadius, t)!,
      ringWidth: lerpDouble(a.ringWidth, b.ringWidth, t)!,
      backdropWidth: lerpDouble(a.backdropWidth, b.backdropWidth, t)!,
    );
  }

  @override
  List<Object?> get props => [
    gasColor,
    ringColor,
    backdropColor,
    fillRadius,
    ringWidth,
    backdropWidth,
  ];
}
